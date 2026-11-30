import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'update_service.dart';

/// Handler top-level de mensajes FCM cuando WalletAI está en segundo plano o cerrada.
@pragma('vm:entry-point')
Future<void> walletAiFcmBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  await FcmUpdateService.handleRemoteUpdateMessage(message);
}

/// Servicio resiliente de push instantáneo (FCM) para avisos de nueva versión
/// de WalletAI. Si todavía no existe `google-services.json`, se desactiva en
/// silencio sin afectar el arranque ni el respaldo de WorkManager cada 2h.
class FcmUpdateService {
  static const String walletAiTopic = 'releases_walletai';
  static bool _initialized = false;

  static Future<void> initialize() async {
    if (_initialized) return;
    try {
      await Firebase.initializeApp();
      _initialized = true;
    } catch (e) {
      debugPrint(
        '[WalletAI.FCM] Sin configuración Firebase local (usando WorkManager 2h): $e',
      );
      return;
    }

    try {
      FirebaseMessaging.onBackgroundMessage(walletAiFcmBackgroundHandler);
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      unawaited(messaging.subscribeToTopic(walletAiTopic));

      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        unawaited(handleRemoteUpdateMessage(message));
      });

      debugPrint('[WalletAI.FCM] Inicializado y suscrito a $walletAiTopic');
    } catch (e) {
      debugPrint('[WalletAI.FCM] Error configurando FCM: $e');
    }
  }

  static Future<void> handleRemoteUpdateMessage(RemoteMessage message) async {
    final data = message.data;
    if (data['type']?.toString() != 'app_update') return;

    final version = (data['version'] ?? '').toString().trim();
    final body = data['body']?.toString();
    if (version.isEmpty) return;

    await UpdateService().notifyIfNewerVersion(version, customBody: body);
  }
}
