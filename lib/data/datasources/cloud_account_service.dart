import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/config/app_config.dart';
import '../database/drift_database.dart';
import 'backup_package_service.dart';

class WalletAiQuota {
  final bool unlimited;
  final int textUsed;
  final int? textLimit;
  final int? textRemaining;
  final int mediaUsed;
  final int? mediaLimit;
  final int? mediaRemaining;
  final String? resetsAt;

  const WalletAiQuota({
    this.unlimited = false,
    this.textUsed = 0,
    this.textLimit,
    this.textRemaining,
    this.mediaUsed = 0,
    this.mediaLimit,
    this.mediaRemaining,
    this.resetsAt,
  });

  factory WalletAiQuota.fromJson(Map<String, dynamic> json) {
    return WalletAiQuota(
      unlimited: json['unlimited'] == true,
      textUsed: (json['textUsed'] as num?)?.toInt() ?? 0,
      textLimit: (json['textLimit'] as num?)?.toInt(),
      textRemaining: (json['textRemaining'] as num?)?.toInt(),
      mediaUsed: (json['mediaUsed'] as num?)?.toInt() ?? 0,
      mediaLimit: (json['mediaLimit'] as num?)?.toInt(),
      mediaRemaining: (json['mediaRemaining'] as num?)?.toInt(),
      resetsAt: json['resetsAt'] as String?,
    );
  }
}

class WalletRemoteBetaConfig {
  final bool aiEnabled;
  final bool registrationOpen;
  final bool inviteOnly;
  final String minWalletAIVersion;
  final String? notice;

  const WalletRemoteBetaConfig({
    this.aiEnabled = true,
    this.registrationOpen = true,
    this.inviteOnly = false,
    this.minWalletAIVersion = '1.8.3',
    this.notice,
  });

  factory WalletRemoteBetaConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const WalletRemoteBetaConfig();
    return WalletRemoteBetaConfig(
      aiEnabled: json['aiEnabled'] != false,
      registrationOpen: json['registrationOpen'] != false,
      inviteOnly: json['inviteOnly'] == true,
      minWalletAIVersion:
          (json['minWalletAIVersion'] ?? '1.8.3').toString().trim(),
      notice: json['notice']?.toString().trim().isNotEmpty == true
          ? json['notice'].toString().trim()
          : null,
    );
  }
}

class CloudBackupMetadata {
  final bool exists;
  final String? deviceId;
  final String? deviceName;
  final int schemaVersion;
  final int accountsCount;
  final int transactionsCount;
  final int categoriesCount;
  final String? checksum;
  final int sizeBytes;
  final String? updatedAt;

  const CloudBackupMetadata({
    required this.exists,
    this.deviceId,
    this.deviceName,
    this.schemaVersion = 15,
    this.accountsCount = 0,
    this.transactionsCount = 0,
    this.categoriesCount = 0,
    this.checksum,
    this.sizeBytes = 0,
    this.updatedAt,
  });

  factory CloudBackupMetadata.fromJson(Map<String, dynamic>? json) {
    if (json == null || json['exists'] != true) {
      return const CloudBackupMetadata(exists: false);
    }
    return CloudBackupMetadata(
      exists: true,
      deviceId: json['deviceId'] as String?,
      deviceName: json['deviceName'] as String?,
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 15,
      accountsCount: (json['accountsCount'] as num?)?.toInt() ?? 0,
      transactionsCount: (json['transactionsCount'] as num?)?.toInt() ?? 0,
      categoriesCount: (json['categoriesCount'] as num?)?.toInt() ?? 0,
      checksum: json['checksum'] as String?,
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      updatedAt: json['updatedAt'] as String?,
    );
  }
}

class CloudOperationResult {
  final bool success;
  final String message;
  final bool hasConflict;
  final bool dbNotConfigured;
  final CloudBackupMetadata? serverBackup;
  final BackupPackageResult? restoreResult;

  const CloudOperationResult({
    required this.success,
    required this.message,
    this.hasConflict = false,
    this.dbNotConfigured = false,
    this.serverBackup,
    this.restoreResult,
  });
}

/// Servicio de Cuenta en la Nube (Usuario/Contraseña) + Bóveda Unificada en Backend.
class CloudAccountService {
  static const _tokenKey = 'cloud_auth_token';
  static const _e2ePassKey = 'walletai_cloud_e2e_pass_v1';
  static const _usernameKey = 'cloud_auth_username';
  static const _displayNameKey = 'cloud_auth_display_name';
  static const _emailKey = 'cloud_auth_email';
  static const _hasRecoveryKeyPref = 'cloud_auth_has_recovery_key';
  static const _serverUpdatedAtKey = 'cloud_auth_server_updated_at';
  static const _lastSyncedIsoKey = 'cloud_auth_last_synced_iso';
  static const _remoteConfigCacheKey = 'cloud_remote_config_json';
  static const _remoteConfigFetchedAtKey = 'cloud_remote_config_fetched_at';
  static const _maxWalletBackupBytes = 10 * 1024 * 1024; // 10 MB decodificados
  static const _secureStorage = FlutterSecureStorage();

  static String get _baseUrl => AppConfig.apiBaseUrl;

  static Future<void> _saveToken(String token) async {
    try {
      await _secureStorage.write(key: _tokenKey, value: token);
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_tokenKey);
    } catch (_) {}
  }

  static Future<String?> _readToken(SharedPreferences prefs) async {
    try {
      final secureToken = await _secureStorage.read(key: _tokenKey);
      if (secureToken != null && secureToken.isNotEmpty) {
        return secureToken;
      }
    } catch (_) {}
    // Migración transparente desde SharedPreferences a FlutterSecureStorage
    final legacyToken = prefs.getString(_tokenKey);
    if (legacyToken != null && legacyToken.isNotEmpty) {
      await _saveToken(legacyToken);
      return legacyToken;
    }
    return null;
  }

  static Future<void> _saveUserProfile(
    SharedPreferences prefs,
    Map<String, dynamic>? user,
  ) async {
    if (user == null) return;
    final username = user['username'] as String?;
    if (username != null && username.isNotEmpty) {
      await prefs.setString(_usernameKey, username);
    }
    final displayName = user['displayName'] as String?;
    if (displayName != null && displayName.trim().isNotEmpty) {
      await prefs.setString(_displayNameKey, displayName.trim());
    } else {
      await prefs.remove(_displayNameKey);
    }
    final email = user['email'] as String?;
    if (email != null && email.trim().isNotEmpty) {
      await prefs.setString(_emailKey, email.trim());
    } else {
      await prefs.remove(_emailKey);
    }
    if (user.containsKey('hasRecoveryKey')) {
      await prefs.setBool(_hasRecoveryKeyPref, user['hasRecoveryKey'] == true);
    }
  }

  static Future<
    ({
      String? token,
      String? username,
      String? displayName,
      String? email,
      bool hasRecoveryKey,
      String? serverUpdatedAt,
      String? lastSyncedAt,
    })
  >
  getSessionInfo() async {
    final prefs = await SharedPreferences.getInstance();
    final token = await _readToken(prefs);
    return (
      token: token,
      username: prefs.getString(_usernameKey),
      displayName: prefs.getString(_displayNameKey),
      email: prefs.getString(_emailKey),
      hasRecoveryKey: prefs.getBool(_hasRecoveryKeyPref) ?? false,
      serverUpdatedAt: prefs.getString(_serverUpdatedAtKey),
      lastSyncedAt: prefs.getString(_lastSyncedIsoKey),
    );
  }

  static Future<void> _saveE2ePassword(String password) async {
    try {
      await _secureStorage.write(key: _e2ePassKey, value: password);
    } catch (_) {}
  }

  static Future<String?> _readE2ePassword() async {
    try {
      final value = await _secureStorage.read(key: _e2ePassKey);
      if (value != null && value.isNotEmpty) return value;
    } catch (_) {}
    return null;
  }

  static Future<void> signOut() async {
    try {
      await _secureStorage.delete(key: _tokenKey);
      await _secureStorage.delete(key: _e2ePassKey);
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_usernameKey);
    await prefs.remove(_displayNameKey);
    await prefs.remove(_emailKey);
    await prefs.remove(_hasRecoveryKeyPref);
    await prefs.remove(_serverUpdatedAtKey);
    await prefs.remove(_lastSyncedIsoKey);
  }

  static Future<
    ({
      bool success,
      String message,
      CloudBackupMetadata? latestBackup,
      bool dbNotConfigured,
      String? recoveryKey,
      String? username,
    })
  >
  authenticate({
    required bool isRegister,
    required String username,
    required String password,
    String? displayName,
    String? email,
    String? inviteCode,
  }) async {
    try {
      final identity = await BackupPackageService.getOrCreateDeviceIdentity();
      final endpoint = isRegister ? 'auth/register' : 'auth/login';
      final response = await http
          .post(
            Uri.parse('$_baseUrl/$endpoint'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'username': username.trim(),
              'password': password,
              if (isRegister &&
                  displayName != null &&
                  displayName.trim().isNotEmpty)
                'displayName': displayName.trim(),
              if (isRegister && email != null && email.trim().isNotEmpty)
                'email': email.trim(),
              if (isRegister &&
                  inviteCode != null &&
                  inviteCode.trim().isNotEmpty)
                'inviteCode': inviteCode.trim().toUpperCase(),
              'deviceId': identity.deviceId,
              'deviceName': identity.deviceName,
            }),
          )
          .timeout(const Duration(seconds: 35));

      final body = jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;

      if (response.statusCode == 503 &&
          body['error'] == 'CLOUD_DB_NOT_CONFIGURED') {
        return (
          success: false,
          message:
              'La nube aún requiere configurar PostgreSQL (DATABASE_URL) en Render.',
          latestBackup: null,
          dbNotConfigured: true,
          recoveryKey: null,
          username: null,
        );
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final prefs = await SharedPreferences.getInstance();
        await _saveToken(body['token'] as String);
        await _saveE2ePassword(password);
        final userMap = body['user'] as Map<String, dynamic>?;
        await _saveUserProfile(prefs, userMap);
        final latest = CloudBackupMetadata.fromJson(
          body['latestBackup'] as Map<String, dynamic>?,
        );
        return (
          success: true,
          message: isRegister
              ? '✅ Cuenta del ecosistema creada'
              : '✅ Sesión iniciada en la nube',
          latestBackup: latest,
          dbNotConfigured: false,
          recoveryKey: body['recoveryKey'] as String?,
          username: (userMap?['username'] as String?) ?? username.trim(),
        );
      }

      return (
        success: false,
        message: (body['error'] ?? 'Error HTTP ${response.statusCode}')
            .toString(),
        latestBackup: null,
        dbNotConfigured: false,
        recoveryKey: null,
        username: null,
      );
    } catch (e) {
      return (
        success: false,
        message: 'Error de conexión con la nube: $e',
        latestBackup: null,
        dbNotConfigured: false,
        recoveryKey: null,
        username: null,
      );
    }
  }

  static Future<({bool success, String message})> fetchProfile() async {
    final session = await getSessionInfo();
    if (session.token == null || session.token!.isEmpty) {
      return (success: false, message: 'No hay sesión activa.');
    }
    try {
      final response = await http
          .get(
            Uri.parse('$_baseUrl/auth/me'),
            headers: {'Authorization': 'Bearer ${session.token}'},
          )
          .timeout(const Duration(seconds: 25));
      final body = jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;
      if (response.statusCode == 401) {
        await signOut();
        return (success: false, message: 'Sesión expirada.');
      }
      if (response.statusCode == 200) {
        final prefs = await SharedPreferences.getInstance();
        await _saveUserProfile(prefs, body['user'] as Map<String, dynamic>?);
        return (success: true, message: 'OK');
      }
      return (
        success: false,
        message: (body['error'] ?? 'HTTP ${response.statusCode}').toString(),
      );
    } catch (e) {
      return (success: false, message: 'Error consultando perfil: $e');
    }
  }

  static Future<({bool success, String message})> updateProfile({
    String? displayName,
    String? email,
    String? username,
    String? currentPassword,
  }) async {
    final session = await getSessionInfo();
    if (session.token == null || session.token!.isEmpty) {
      return (success: false, message: 'Inicia sesión primero.');
    }
    try {
      final payload = <String, dynamic>{};
      if (displayName != null) payload['displayName'] = displayName.trim();
      if (email != null) payload['email'] = email.trim();
      if (username != null) payload['username'] = username.trim();
      if (currentPassword != null && currentPassword.isNotEmpty) {
        payload['currentPassword'] = currentPassword;
      }

      final response = await http
          .patch(
            Uri.parse('$_baseUrl/auth/profile'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.token}',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 30));

      final body = jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;
      if (response.statusCode == 401) {
        await signOut();
        return (
          success: false,
          message: 'Tu sesión expiró. Vuelve a iniciar sesión.',
        );
      }
      if (response.statusCode == 200) {
        final prefs = await SharedPreferences.getInstance();
        final newToken = body['token'] as String?;
        if (newToken != null && newToken.isNotEmpty) {
          await _saveToken(newToken);
        }
        await _saveUserProfile(prefs, body['user'] as Map<String, dynamic>?);
        return (
          success: true,
          message: (body['message'] ?? 'Perfil actualizado correctamente.')
              .toString(),
        );
      }
      return (
        success: false,
        message: (body['error'] ?? 'HTTP ${response.statusCode}').toString(),
      );
    } catch (e) {
      return (success: false, message: 'Error actualizando perfil: $e');
    }
  }

  static Future<({bool success, String message})> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final session = await getSessionInfo();
    if (session.token == null || session.token!.isEmpty) {
      return (success: false, message: 'Inicia sesión primero.');
    }
    try {
      final response = await http
          .post(
            Uri.parse('$_baseUrl/auth/change-password'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.token}',
            },
            body: jsonEncode({
              'currentPassword': currentPassword,
              'newPassword': newPassword,
            }),
          )
          .timeout(const Duration(seconds: 30));
      final body = jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;
      if (response.statusCode == 200) {
        await _saveE2ePassword(newPassword);
        return (
          success: true,
          message: (body['message'] ?? 'Contraseña actualizada.').toString(),
        );
      }
      return (
        success: false,
        message: (body['error'] ?? 'HTTP ${response.statusCode}').toString(),
      );
    } catch (e) {
      return (success: false, message: 'Error cambiando contraseña: $e');
    }
  }

  static Future<({bool success, String message, String? recoveryKey})>
  regenerateRecoveryKey({required String currentPassword}) async {
    final session = await getSessionInfo();
    if (session.token == null || session.token!.isEmpty) {
      return (
        success: false,
        message: 'Inicia sesión primero.',
        recoveryKey: null,
      );
    }
    try {
      final response = await http
          .post(
            Uri.parse('$_baseUrl/auth/recovery-key/regenerate'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.token}',
            },
            body: jsonEncode({'currentPassword': currentPassword}),
          )
          .timeout(const Duration(seconds: 30));
      final body = jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;
      if (response.statusCode == 200) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_hasRecoveryKeyPref, true);
        return (
          success: true,
          message: (body['message'] ?? 'Clave de recuperación generada.')
              .toString(),
          recoveryKey: body['recoveryKey'] as String?,
        );
      }
      return (
        success: false,
        message: (body['error'] ?? 'HTTP ${response.statusCode}').toString(),
        recoveryKey: null,
      );
    } catch (e) {
      return (
        success: false,
        message: 'Error generando clave de recuperación: $e',
        recoveryKey: null,
      );
    }
  }

  static Future<({bool success, String message, String? username})>
  recoverPassword({
    required String identifier,
    required String recoveryKey,
    required String newPassword,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('$_baseUrl/auth/recover-password'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'identifier': identifier.trim(),
              'recoveryKey': recoveryKey.trim(),
              'newPassword': newPassword,
            }),
          )
          .timeout(const Duration(seconds: 30));
      final body = jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;
      if (response.statusCode == 200) {
        await _saveE2ePassword(newPassword);
        return (
          success: true,
          message: (body['message'] ?? 'Contraseña restablecida.').toString(),
          username: body['username'] as String?,
        );
      }
      return (
        success: false,
        message: (body['error'] ?? 'HTTP ${response.statusCode}').toString(),
        username: null,
      );
    } catch (e) {
      return (
        success: false,
        message: 'Error recuperando contraseña: $e',
        username: null,
      );
    }
  }

  static Future<
    ({bool success, String message, String? username, String? displayName})
  >
  recoverUsername({
    required String email,
    String? password,
    String? recoveryKey,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('$_baseUrl/auth/recover-username'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': email.trim(),
              if (password != null && password.isNotEmpty) 'password': password,
              if (recoveryKey != null && recoveryKey.trim().isNotEmpty)
                'recoveryKey': recoveryKey.trim(),
            }),
          )
          .timeout(const Duration(seconds: 30));
      final body = jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;
      if (response.statusCode == 200) {
        return (
          success: true,
          message: 'Tu usuario es: ${body['username']}',
          username: body['username'] as String?,
          displayName: body['displayName'] as String?,
        );
      }
      return (
        success: false,
        message: (body['error'] ?? 'HTTP ${response.statusCode}').toString(),
        username: null,
        displayName: null,
      );
    } catch (e) {
      return (
        success: false,
        message: 'Error recuperando usuario: $e',
        username: null,
        displayName: null,
      );
    }
  }

  static Future<
    ({
      bool success,
      String message,
      CloudBackupMetadata? latestBackup,
      bool dbNotConfigured,
    })
  >
  fetchStatus() async {
    final session = await getSessionInfo();
    if (session.token == null || session.token!.isEmpty) {
      return (
        success: false,
        message: 'No hay sesión activa en la nube.',
        latestBackup: null,
        dbNotConfigured: false,
      );
    }

    try {
      final response = await http
          .get(
            Uri.parse('$_baseUrl/backup/status'),
            headers: {'Authorization': 'Bearer ${session.token}'},
          )
          .timeout(const Duration(seconds: 30));

      final body = jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;
      if (response.statusCode == 401) {
        await signOut();
        return (
          success: false,
          message: 'Sesión expirada. Inicia sesión nuevamente.',
          latestBackup: null,
          dbNotConfigured: false,
        );
      }
      if (response.statusCode == 503 &&
          body['error'] == 'CLOUD_DB_NOT_CONFIGURED') {
        return (
          success: false,
          message:
              'La nube aún requiere configurar PostgreSQL (DATABASE_URL) en Render.',
          latestBackup: null,
          dbNotConfigured: true,
        );
      }
      if (response.statusCode == 200) {
        return (
          success: true,
          message: 'OK',
          latestBackup: CloudBackupMetadata.fromJson(
            body['latestBackup'] as Map<String, dynamic>?,
          ),
          dbNotConfigured: false,
        );
      }
      return (
        success: false,
        message: (body['error'] ?? 'HTTP ${response.statusCode}').toString(),
        latestBackup: null,
        dbNotConfigured: false,
      );
    } catch (e) {
      return (
        success: false,
        message: 'No se pudo consultar la nube: $e',
        latestBackup: null,
        dbNotConfigured: false,
      );
    }
  }

  static Future<CloudOperationResult> uploadUnifiedBackup({
    AppDatabase? activeDb,
    bool force = false,
  }) async {
    final session = await getSessionInfo();
    if (session.token == null || session.token!.isEmpty) {
      return const CloudOperationResult(
        success: false,
        message: 'Inicia sesión con tu usuario y contraseña primero.',
      );
    }

    try {
      final e2ePassword = await _readE2ePassword();
      final package = await BackupPackageService.buildPackage(
        activeDb: activeDb,
        password: e2ePassword,
      );
      if (package.bytes.length > _maxWalletBackupBytes) {
        return const CloudOperationResult(
          success: false,
          message:
              'El respaldo supera el límite máximo de 10 MB para la nube. Usa exportación local.',
        );
      }
      final response = await http
          .post(
            Uri.parse('$_baseUrl/backup/upload'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.token}',
            },
            body: jsonEncode({
              'deviceId': package.meta.deviceId,
              'deviceName': package.meta.deviceName,
              'schemaVersion': package.meta.schemaVersion,
              'accountsCount': package.meta.stats.accountsCount,
              'transactionsCount': package.meta.stats.transactionsCount,
              'categoriesCount': package.meta.stats.categoriesCount,
              'checksum': package.checksum,
              'payloadBase64': base64Encode(package.bytes),
              'baseUpdatedAt': session.serverUpdatedAt,
              'force': force,
            }),
          )
          .timeout(const Duration(seconds: 60));

      final body = jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;

      if (response.statusCode == 401) {
        await signOut();
        return const CloudOperationResult(
          success: false,
          message: 'Tu sesión expiró. Vuelve a iniciar sesión.',
        );
      }
      if (response.statusCode == 503 &&
          body['error'] == 'CLOUD_DB_NOT_CONFIGURED') {
        return const CloudOperationResult(
          success: false,
          dbNotConfigured: true,
          message:
              'La nube aún requiere configurar PostgreSQL (DATABASE_URL) en Render.',
        );
      }
      if (response.statusCode == 409 &&
          body['error'] == 'CONFLICT_NEWER_BACKUP') {
        return CloudOperationResult(
          success: false,
          hasConflict: true,
          serverBackup: CloudBackupMetadata.fromJson(
            body['latestBackup'] as Map<String, dynamic>?,
          ),
          message:
              (body['message'] ??
                      'Otro dispositivo guardó una copia más reciente.')
                  .toString(),
        );
      }
      if (response.statusCode == 200) {
        final latest = CloudBackupMetadata.fromJson(
          body['latestBackup'] as Map<String, dynamic>?,
        );
        final prefs = await SharedPreferences.getInstance();
        if (latest.updatedAt != null) {
          await prefs.setString(_serverUpdatedAtKey, latest.updatedAt!);
        }
        await prefs.setString(
          _lastSyncedIsoKey,
          DateTime.now().toIso8601String(),
        );
        return CloudOperationResult(
          success: true,
          serverBackup: latest,
          message:
              '☁️ Copia subida a tu cuenta (${package.meta.stats.accountsCount} cuentas, ${package.meta.stats.transactionsCount} movimientos).',
        );
      }
      return CloudOperationResult(
        success: false,
        message: (body['error'] ?? 'HTTP ${response.statusCode}').toString(),
      );
    } catch (e) {
      return CloudOperationResult(
        success: false,
        message: 'Error subiendo respaldo a la nube: $e',
      );
    }
  }

  static Future<CloudOperationResult> downloadAndRestore({
    WidgetRef? ref,
  }) async {
    final session = await getSessionInfo();
    if (session.token == null || session.token!.isEmpty) {
      return const CloudOperationResult(
        success: false,
        message: 'Inicia sesión con tu usuario y contraseña primero.',
      );
    }

    try {
      final response = await http
          .get(
            Uri.parse('$_baseUrl/backup/download'),
            headers: {'Authorization': 'Bearer ${session.token}'},
          )
          .timeout(const Duration(seconds: 60));

      final body = jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;

      if (response.statusCode == 401) {
        await signOut();
        return const CloudOperationResult(
          success: false,
          message: 'Tu sesión expiró. Vuelve a iniciar sesión.',
        );
      }
      if (response.statusCode != 200) {
        return CloudOperationResult(
          success: false,
          message: (body['error'] ?? 'HTTP ${response.statusCode}').toString(),
        );
      }

      final latest = CloudBackupMetadata.fromJson(
        body['latestBackup'] as Map<String, dynamic>?,
      );
      final bytes = Uint8List.fromList(
        base64Decode(body['payloadBase64'] as String),
      );
      final actualChecksum = sha256.convert(bytes).toString();
      if (latest.checksum != null &&
          latest.checksum!.isNotEmpty &&
          actualChecksum != latest.checksum) {
        return const CloudOperationResult(
          success: false,
          message:
              'El archivo descargado no coincide con la verificación SHA-256.',
        );
      }

      final e2ePassword = await _readE2ePassword();
      final restoreRes = await BackupPackageService.restoreFromBytes(
        bytes,
        password: e2ePassword,
        ref: ref,
      );
      if (restoreRes.success) {
        final prefs = await SharedPreferences.getInstance();
        if (latest.updatedAt != null) {
          await prefs.setString(_serverUpdatedAtKey, latest.updatedAt!);
        }
        await prefs.setString(
          _lastSyncedIsoKey,
          DateTime.now().toIso8601String(),
        );
      }

      return CloudOperationResult(
        success: restoreRes.success,
        message: restoreRes.message,
        serverBackup: latest,
        restoreResult: restoreRes,
      );
    } catch (e) {
      return CloudOperationResult(
        success: false,
        message: 'Error descargando respaldo: $e',
      );
    }
  }

  /// Consulta `GET /api/config` con caché TTL de 10 minutos y defaults seguros offline.
  static Future<WalletRemoteBetaConfig> fetchRemoteConfig({
    bool forceRefresh = false,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedJson = prefs.getString(_remoteConfigCacheKey);
      final fetchedIso = prefs.getString(_remoteConfigFetchedAtKey);
      if (!forceRefresh && cachedJson != null && fetchedIso != null) {
        final fetchedAt = DateTime.tryParse(fetchedIso);
        if (fetchedAt != null &&
            DateTime.now().difference(fetchedAt) <
                const Duration(minutes: 10)) {
          final decoded = jsonDecode(cachedJson);
          if (decoded is Map<String, dynamic>) {
            return WalletRemoteBetaConfig.fromJson(decoded);
          }
        }
      }

      final response = await http
          .get(Uri.parse('$_baseUrl/config'))
          .timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          await prefs.setString(_remoteConfigCacheKey, jsonEncode(decoded));
          await prefs.setString(
            _remoteConfigFetchedAtKey,
            DateTime.now().toIso8601String(),
          );
          return WalletRemoteBetaConfig.fromJson(decoded);
        }
      }

      if (cachedJson != null) {
        final decoded = jsonDecode(cachedJson);
        if (decoded is Map<String, dynamic>) {
          return WalletRemoteBetaConfig.fromJson(decoded);
        }
      }
    } catch (_) {}
    return const WalletRemoteBetaConfig();
  }

  /// Consulta el uso y límite diario de IA de la cuenta actual (`GET /api/ai/quota`).
  static Future<WalletAiQuota?> fetchAiQuota() async {
    final session = await getSessionInfo();
    if (session.token == null || session.token!.isEmpty) return null;
    try {
      final response = await http
          .get(
            Uri.parse('$_baseUrl/ai/quota'),
            headers: {'Authorization': 'Bearer ${session.token}'},
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          return WalletAiQuota.fromJson(decoded);
        }
      }
    } catch (_) {}
    return null;
  }

  /// Cierra todas las demás sesiones activas y actualiza el JWT del dispositivo actual.
  static Future<({bool success, String message})> logoutAllSessions() async {
    final session = await getSessionInfo();
    if (session.token == null || session.token!.isEmpty) {
      return (success: false, message: 'Inicia sesión primero.');
    }
    try {
      final response = await http
          .post(
            Uri.parse('$_baseUrl/auth/logout-all'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.token}',
            },
          )
          .timeout(const Duration(seconds: 30));
      final body = jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;
      if (response.statusCode == 401) {
        await signOut();
        return (success: false, message: 'Tu sesión expiró.');
      }
      if (response.statusCode == 200) {
        final newToken = body['token'] as String?;
        if (newToken != null && newToken.isNotEmpty) {
          await _saveToken(newToken);
        }
        return (
          success: true,
          message: (body['message'] ?? 'Demás sesiones cerradas.').toString(),
        );
      }
      return (
        success: false,
        message: (body['error'] ?? 'HTTP ${response.statusCode}').toString(),
      );
    } catch (e) {
      return (success: false, message: 'Error cerrando sesiones: $e');
    }
  }

  /// Elimina permanentemente la cuenta y todos los respaldos en la nube (`DELETE /api/auth/account`).
  static Future<({bool success, String message})> deleteAccount({
    required String currentPassword,
  }) async {
    final session = await getSessionInfo();
    if (session.token == null || session.token!.isEmpty) {
      return (success: false, message: 'Inicia sesión primero.');
    }
    try {
      final response = await http
          .delete(
            Uri.parse('$_baseUrl/auth/account'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.token}',
            },
            body: jsonEncode({'currentPassword': currentPassword}),
          )
          .timeout(const Duration(seconds: 30));
      final body = jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;
      if (response.statusCode == 200) {
        await signOut();
        return (
          success: true,
          message: (body['message'] ?? 'Cuenta eliminada permanentemente.')
              .toString(),
        );
      }
      return (
        success: false,
        message: (body['error'] ?? 'HTTP ${response.statusCode}').toString(),
      );
    } catch (e) {
      return (success: false, message: 'Error eliminando cuenta: $e');
    }
  }

  /// Envía feedback de beta (`POST /api/feedback`) sin datos sensibles.
  static Future<({bool success, String message})> sendBetaFeedback({
    required String message,
    required String appVersion,
    String? deviceModel,
  }) async {
    final session = await getSessionInfo();
    if (session.token == null || session.token!.isEmpty) {
      return (
        success: false,
        message: 'Inicia sesión en la nube para enviar feedback.',
      );
    }
    try {
      final response = await http
          .post(
            Uri.parse('$_baseUrl/feedback'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.token}',
            },
            body: jsonEncode({
              'app': 'walletai',
              'appVersion': appVersion,
              if (deviceModel != null) 'deviceModel': deviceModel,
              'message': message.trim(),
            }),
          )
          .timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return (
          success: true,
          message: (body['message'] ?? 'Gracias por tu reporte.').toString(),
        );
      }
      return (
        success: false,
        message: (body['error'] ?? 'HTTP ${response.statusCode}').toString(),
      );
    } catch (e) {
      return (success: false, message: 'Error enviando feedback: $e');
    }
  }
}
