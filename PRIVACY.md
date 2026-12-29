# Política de Privacidad — WalletAI (Beta Cerrada)

Última actualización: 2026

## 1. Datos en tu dispositivo
Tus cuentas, transacciones, presupuestos, metas y categorías se almacenan localmente en tu dispositivo. *Nota de beta:* la base de datos local SQLite aún no utiliza cifrado SQLCipher (planificado para una fase posterior); el token de sesión se almacena en almacenamiento seguro del sistema y Android Auto Backup está deshabilitado (`allowBackup="false"`).

## 2. Qué datos salen de tu dispositivo (solo en funciones conectadas)
- **Cuenta del Ecosistema y Respaldo en la Nube (opcional):** usuario, metadatos de cuenta y archivo de respaldo (≤ 10 MB). A partir de `v1.8.12`, los nuevos respaldos a la nube se cifran de extremo a extremo en tu dispositivo con `WALLETAI_ENC_V3` (`PBKDF2-HMAC-SHA256` 100k iteraciones + `AES-256-CBC` + `HMAC-SHA256` Encrypt-then-MAC) usando tu contraseña; el servidor almacena el blob cifrado sin poder leer su contenido.
- **Asistente IA, voz y OCR de recibos (opcional, requiere sesión):** el texto de tu consulta o texto OCR extraído del recibo se envía a través de nuestro proxy autenticado en Render hacia proveedores de IA externos.
- **Sin lectura de notificaciones ni correos:** WalletAI no solicita permiso de acceso a notificaciones del sistema ni lee correos electrónicos. Puedes registrar movimientos manualmente, por voz, escaneando boletas o usando “Compartir” hacia WalletAI.
- **Ubicación (opcional):** si activas la ubicación al registrar un movimiento, la app obtiene coordenadas GPS aproximadas/precisas para guardarlas localmente junto a la transacción y mostrar el mapa de análisis.
- **Google Drive (opcional):** si eliges Google Drive como destino de respaldo automático, el archivo de respaldo se guarda en tu propia cuenta de Google Drive (bajo las políticas de privacidad de Google) usando el alcance limitado `driveFileScope`.
- **Google Fonts:** algunas pantallas pueden descargar tipografías desde los servidores de Google (`fonts.gstatic.com`) al mostrarse por primera vez, lo que implica enviar tu dirección IP y metadatos técnicos estándar de red.
- **Integración con MyLifeOS, tasas de cambio, FCM y OTA:** resumen mensual hacia MyLifeOS (si tienes cuenta vinculada), tasas de cambio públicas, Firebase Cloud Messaging y GitHub Releases.

## 3. Tus derechos y eliminación de datos (Ley 29733 — Perú)
Puedes eliminar permanentemente tu cuenta y todos tus respaldos en la nube desde la gestión de cuenta en Ajustes (o vía `DELETE /api/auth/account`).
