import 'dart:io';
import 'dart:math' as math;
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';
import 'package:open_filex/open_filex.dart';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/datasources/notification_service.dart';

/// Modelo simplificado para el lanzamiento de GitHub
class GithubRelease {
  final String tagName;
  final String body;
  final String apkUrl;
  final String fileName;
  final String? sha256Url;

  GithubRelease({
    required this.tagName,
    required this.body,
    required this.apkUrl,
    required this.fileName,
    this.sha256Url,
  });

  factory GithubRelease.fromJson(Map<String, dynamic> json) {
    final assets = (json['assets'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final apks = assets
        .where(
          (asset) {
            final name = (asset['name']?.toString().toLowerCase() ?? '');
            final state =
                (asset['state']?.toString().toLowerCase() ?? 'uploaded');
            final url = asset['browser_download_url']?.toString() ?? '';
            return name.endsWith('.apk') &&
                state == 'uploaded' &&
                url.isNotEmpty;
          },
        )
        .toList();
    if (apks.isEmpty) {
      throw Exception('No se encontró un archivo APK en el release.');
    }

    // Preferir APK universal o arm64 antes que builds armeabi/x86
    final abiHint = Platform.version.toLowerCase();
    final preferArm64 =
        !abiHint.contains('arm_x64') &&
        (abiHint.contains('arm64') || abiHint.contains('aarch64'));
    final apkAsset = apks.firstWhere(
      (a) {
        final name = a['name'].toString().toLowerCase();
        if (preferArm64 && name.contains('arm64')) return true;
        return !name.contains('armeabi') &&
            !name.contains('x86') &&
            !name.contains('arm64');
      },
      orElse: () => apks.first,
    );

    final apkFileName = apkAsset['name']?.toString() ?? 'WalletAI-update.apk';
    final expectedShaName = '${apkFileName.toLowerCase()}.sha256';
    final shaAsset = assets.firstWhere(
      (a) {
        final name = a['name']?.toString().toLowerCase() ?? '';
        final state = a['state']?.toString().toLowerCase() ?? 'uploaded';
        final url = a['browser_download_url']?.toString() ?? '';
        return state == 'uploaded' &&
            url.isNotEmpty &&
            (name == expectedShaName || name.endsWith('.sha256'));
      },
      orElse: () => const <String, dynamic>{},
    );
    final sha256Url = shaAsset['browser_download_url']?.toString();

    return GithubRelease(
      tagName: json['tag_name']?.toString() ?? '',
      body: json['body']?.toString() ?? '',
      apkUrl: apkAsset['browser_download_url']?.toString() ?? '',
      fileName: apkFileName,
      sha256Url: (sha256Url != null && sha256Url.isNotEmpty) ? sha256Url : null,
    );
  }
}

class UpdateService {
  static const _notifPrefKey = 'walletai_notif_last_notified_version';
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 12),
    ),
  );
  final _logger = Logger();
  final String repoPath = 'Oshiro20/WalletAI';

  /// Verifica si hay una nueva versión disponible
  Future<GithubRelease?> checkForUpdate({
    bool rethrowOnNetworkError = false,
  }) async {
    try {
      final response = await _dio.get(
        'https://api.github.com/repos/$repoPath/releases/latest',
        options: Options(headers: {'Accept': 'application/vnd.github+json'}),
      );

      if (response.statusCode == 200) {
        final release = GithubRelease.fromJson(response.data);
        final packageInfo = await PackageInfo.fromPlatform();

        if (isVersionGreater(release.tagName, packageInfo.version)) {
          return release;
        }
      }
    } catch (e) {
      _logger.e('Error al verificar actualización: $e');
      if (rethrowOnNetworkError) rethrow;
    }

    return null;
  }

  /// Verifica actualizaciones en segundo plano y dispara notificación local
  /// deduplicada solo cuando el APK ya está subido y disponible.
  Future<bool> checkForUpdateAndNotify({
    bool rethrowOnNetworkError = false,
  }) async {
    final release = await checkForUpdate(
      rethrowOnNetworkError: rethrowOnNetworkError,
    );
    if (release == null) return false;
    return notifyIfNewerVersion(release.tagName);
  }

  /// Dispara notificación de actualización si [latestTag] es superior a la
  /// instalada y aún no fue notificada (reutilizable desde WorkManager y FCM).
  Future<bool> notifyIfNewerVersion(
    String latestTag, {
    String? customBody,
  }) async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      if (!isVersionGreater(latestTag, packageInfo.version)) {
        return false;
      }
      final prefs = await SharedPreferences.getInstance();
      final lastNotified = prefs.getString(_notifPrefKey);
      if (lastNotified == latestTag) return false;

      await prefs.setString(_notifPrefKey, latestTag);
      await NotificationService().showUpdateNotification(
        version: latestTag,
        customBody: customBody,
      );
      return true;
    } catch (e) {
      _logger.e('Error en notifyIfNewerVersion: $e');
      return false;
    }
  }

  /// Compara dos versiones semánticas soportando prefijo 'v' y sufijos +build / -pre.
  static bool isVersionGreater(String latest, String current) {
    List<int> parse(String raw) {
      final clean = raw.trim().replaceFirst(
        RegExp(r'^v', caseSensitive: false),
        '',
      );
      final base = clean.split('+').first.split('-').first;
      return base.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    }

    final latestParts = parse(latest);
    final currentParts = parse(current);
    final maxLen = math.max(latestParts.length, currentParts.length);

    for (var i = 0; i < maxLen; i++) {
      final l = i < latestParts.length ? latestParts[i] : 0;
      final c = i < currentParts.length ? currentParts[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }

  static const _bgChannel = MethodChannel('walletai/background_permissions');

  /// Descarga e instala el APK
  Future<void> downloadAndInstall({
    required String url,
    required String fileName,
    required Function(double) onProgress,
    String? sha256Url,
  }) async {
    try {
      final tempDir = await getTemporaryDirectory();
      final savePath = p.join(tempDir.path, fileName);

      await _dio.download(
        url,
        savePath,
        onReceiveProgress: (received, total) {
          if (total != -1) {
            onProgress(received / total);
          }
        },
      );

      // Verificar integridad SHA-256 en streaming (fail-closed)
      final file = File(savePath);
      if (sha256Url == null || sha256Url.isEmpty) {
        if (await file.exists()) {
          await file.delete();
        }
        throw Exception(
          'Error de integridad: el release no incluye archivo SHA-256 oficial.',
        );
      }
      final shaResp = await _dio.get<String>(
        sha256Url,
        options: Options(responseType: ResponseType.plain),
      );
      final match = RegExp(r'[a-fA-F0-9]{64}').firstMatch(shaResp.data ?? '');
      if (match == null) {
        if (await file.exists()) {
          await file.delete();
        }
        throw Exception(
          'Error de integridad: formato SHA-256 inválido en el release.',
        );
      }
      final expectedHash = match.group(0)!.toLowerCase();
      final actualHash = (await sha256.bind(file.openRead()).first).toString();
      if (actualHash != expectedHash) {
        if (await file.exists()) {
          await file.delete();
        }
        throw Exception(
          'Error de integridad: el archivo APK no coincide con su SHA-256 oficial.',
        );
      }

      // En Android, lanzar el instalador vía canal nativo para limpiar la tarea
      // anterior de Recientes (evita tarjeta fantasma tras actualizar).
      if (Platform.isAndroid) {
        try {
          final launched = await _bgChannel.invokeMethod<bool>(
            'installApkAndFinishTask',
            {'filePath': savePath},
          );
          if (launched == true) return;
        } catch (_) {}
      }

      // Fallback estándar con OpenFilex
      await OpenFilex.open(savePath);
    } catch (e) {
      _logger.e('Error durante descarga/instalación: $e');
      rethrow;
    }
  }
}

final updateServiceProvider = Provider<UpdateService>((ref) {
  return UpdateService();
});
