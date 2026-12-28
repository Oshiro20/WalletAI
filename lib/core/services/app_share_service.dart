import 'dart:io';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';

/// Permite compartir WalletAI instalada (archivo APK universal o enlace de GitHub Releases).
class AppShareService {
  static const _channel = MethodChannel('walletai/background_permissions');
  static const _latestReleaseUrl =
      'https://github.com/Oshiro20/WalletAI/releases/latest';

  /// Copia el APK universal instalado a caché y abre el selector nativo de Android
  /// (WhatsApp, Bluetooth, Quick Share, Telegram, etc.).
  static Future<({bool success, String message})> shareApk() async {
    if (!Platform.isAndroid) {
      return (
        success: false,
        message: 'Compartir archivo APK solo está disponible en Android.',
      );
    }
    try {
      final info = await PackageInfo.fromPlatform();
      final version =
          info.version.trim().isNotEmpty ? info.version.trim() : 'latest';
      final fileName = 'WalletAI-v$version.apk';
      final apkPath = await _channel.invokeMethod<String>(
        'exportInstalledApk',
        {'fileName': fileName},
      );
      if (apkPath == null || apkPath.isEmpty) {
        return (
          success: false,
          message: 'No se pudo preparar el archivo APK para compartir.',
        );
      }
      await Share.shareXFiles(
        [
          XFile(
            apkPath,
            mimeType: 'application/vnd.android.package-archive',
            name: fileName,
          ),
        ],
        subject: 'WalletAI v$version',
        text:
            'Te comparto WalletAI v$version (APK universal para Android). Al abrirlo, activa "Instalar apps de fuentes desconocidas".',
      );
      return (success: true, message: 'Selector para compartir abierto.');
    } catch (e) {
      return (
        success: false,
        message: 'No se pudo compartir el APK: $e',
      );
    }
  }

  /// Comparte el enlace ligero al último release oficial en GitHub (ideal para correo).
  static Future<void> shareDownloadLink() async {
    String version = '';
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.trim().isNotEmpty) {
        version = ' v${info.version.trim()}';
      }
    } catch (_) {}
    await Share.share(
      'Descarga WalletAI$version para Android aquí:\n$_latestReleaseUrl',
      subject: 'Descarga WalletAI',
    );
  }
}
