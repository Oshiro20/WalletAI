import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:showcaseview/showcaseview.dart';
import 'package:home_widget/home_widget.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'data/datasources/notification_service.dart';
import 'data/datasources/auto_sync_service.dart';
import 'core/services/fcm_update_service.dart';
import 'app.dart';

// Callback de background para refrescar widgets desde el sistema
@pragma('vm:entry-point')
Future<void> _homeWidgetBackgroundCallback(Uri? uri) async {
  // No es necesario hacer nada especial aquí —
  // los widgets leen directamente de SharedPreferences.
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Cargar variables de entorno (opcional, solo en desarrollo)
  try {
    await dotenv.load(fileName: '.env');
  } catch (e) {
    // Si no encuentra el .env, continúa normalmente
    // Las API keys pueden estar configuradas por el usuario en ajustes
  }

  await initializeDateFormatting('es_PE', null);

  // Registrar callback de background para home_widget
  HomeWidget.registerInteractivityCallback(_homeWidgetBackgroundCallback);

  // Inicializar servicio de notificaciones
  final notificationService = NotificationService();
  await notificationService.initialize();
  await notificationService.requestPermissions();
  await notificationService
      .rescheduleIfEnabled(); // reactivar recordatorio al reiniciar app

  // Inicializar servicio de sincronización automática y alertas en segundo plano (Workmanager)
  await AutoSyncService().initialize();
  await AutoSyncService().registerBackgroundAlertsTask();
  await AutoSyncService().registerBackgroundUpdatesTask();

  // Inicializar push instantáneo FCM (silencioso si aún falta google-services.json)
  await FcmUpdateService.initialize();

  // Configurar manejo de errores global para UI
  ErrorWidget.builder = (FlutterErrorDetails details) {
    assert(() {
      debugPrint('ErrorWidget: ${details.exception}\n${details.stack}');
      return true;
    }());
    return const Material(
      color: Color(0xFF0F172A),
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                color: Color(0xFFF59E0B),
                size: 56,
              ),
              SizedBox(height: 16),
              Text(
                '¡Ups! Algo salió mal.',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 8),
              Text(
                'No pudimos mostrar esta pantalla. Cierra y vuelve a abrir la app o regresa a la pantalla anterior.',
                style: TextStyle(color: Colors.white70, fontSize: 14),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  };

  ShowcaseView.register();

  runApp(const ProviderScope(child: MyApp()));
}
