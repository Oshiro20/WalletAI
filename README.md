# 💰 Control Financiero - WalletAI (MyLifeOS Finance)

> [!IMPORTANT]
> **Estado del Proyecto**: 🟢 PRODUCCIÓN ACTIVA
> **Versión Actual**: v1.8.12
> **Repositorio**: `Oshiro20/WalletAI`

Aplicativo inteligente de control de gastos, ingresos, presupuestos y patrimonio con IA integrada y detección automática de transacciones bancarias peruanas, desarrollado en Flutter con enfoque **Offline-First**.

## ✨ Características Principales

- 📱 **Multiplataforma**: Android (producción OTA + FCM) y soporte Desktop/Web.
- 🏦 **Detector automático de bancos y billeteras peruanas (v1.8.3)**:
  - Listener nativo Android (`NotificationListenerService`) con lista blanca estricta de 16 apps financieras (Yape, Plin, Interbank, BCP, BBVA, Scotiabank, Agora, IzipayYA, BanBif, Pichincha, Falabella, Ripley, Caja Huancayo, Prex y Lemon).
  - Parser 100 % local (PEN/USD, filtro anti-OTP y publicidad), notificación accionable (`Revisar / Guardar` e `Ignorar`) y tarjeta rápida en el Home.
  - Recepción directa de comprobantes vía **Compartir → WalletAI** (`ACTION_SEND` imagen/texto + OCR ML Kit).
- 🤖 **IA Avanzada (Backend Proxy Multi-Proveedor + ML Kit)**:
  - Registro por voz (con deduplicación de transcripción Android), texto natural y escaneo OCR de boletas/vouchers.
  - Memoria histórica de subcategorías y categorización inteligente.
- 🔄 **Sincronización y Respaldo**:
  - Cuenta unificada con respaldo en la nube, clave de recuperación, backups locales cifrados y puente de ecosistema con **MyLifeOS**.
- 🔔 **Actualizaciones OTA Automáticas**:
  - Chequeo periódico en segundo plano cada 2 h (WorkManager) + notificación push instantánea vía **Firebase Cloud Messaging (FCM)** y limpieza de tareas fantasma en Recientes de Android.
- 📊 **Análisis**: Dashboards dinámicos, patrimonio neto, cuotas de tarjeta de crédito, presupuestos y metas.

## 🏗️ Mapa de Arquitectura (Clean Architecture)

```text
Aplicativo_Gastos/
├── android/ ios/ web/   # Plataformas nativas (incl. NotificationListenerService y FCM)
├── docs/                # Documentación del proyecto y reportes
├── lib/
│   ├── core/            # Configuración, parser bancario, OTA/FCM, ecosistema y temas
│   ├── data/            # Fuentes de datos (Drift SQLite cifrado, OCR, API proxy)
│   ├── domain/          # Entidades y Casos de Uso
│   ├── presentation/    # Pantallas, widgets y estado (Riverpod + GoRouter)
│   └── l10n/            # Internacionalización
├── server/              # Proxy backend Node.js/Express para IA y cuenta en la nube (sin .env)
├── scripts/             # Utilidades de prueba y mantenimiento
└── test/                # Pruebas unitarias (parser bancario, voz, etc.)
```

## 🔐 Configuración y Seguridad

Las credenciales nunca se suben al repositorio (bloqueadas en `.gitignore`):
- Raíz `.env` (ver `.env.example` como plantilla).
- `android/app/google-services.json` (Firebase / FCM, local únicamente).
- `android/key.properties` y `*.jks` (firma Android, local únicamente).
- `server/.env` (variables del backend proxy, local / Render únicamente).

## 🚀 Comandos de Desarrollo

```bash
# Instalar dependencias
flutter pub get

# Generación de código (Drift, Riverpod, etc.)
dart run build_runner build --delete-conflicting-outputs

# Análisis y pruebas
flutter analyze
flutter test

# Compilación de producción Android
flutter build apk --release
```

## 🗺️ Historial de Hitos Recientes

- [x] **v1.0 – v1.3**: Core Offline-First (Drift), IA por voz/OCR, Google Drive y rediseño Material 3.
- [x] **v1.7**: Memoria histórica de subcategorías y mejoras en clasificación inteligente.
- [x] **v1.8.0**: Perfil editable, clave de recuperación y cuenta unificada en la nube.
- [x] **v1.8.1 – v1.8.2**: Eliminación de tarjetas fantasma en Recientes, fix de voz duplicada, chequeo OTA 2 h y push instantáneo vía FCM.
- [x] **v1.8.3**: Detector automático de Yape/Plin/Bancos peruanos y flujo Compartir comprobante → WalletAI.
