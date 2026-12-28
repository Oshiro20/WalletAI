package com.finanzas.aplicativo_gastos

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/**
 * Escucha exclusivamente notificaciones de apps bancarias y billeteras peruanas
 * autorizadas por el usuario (lista blanca estricta), descarta códigos OTP y
 * publicidad, encola el movimiento localmente y muestra una alerta rápida en WalletAI.
 */
class BankNotificationListenerService : NotificationListenerService() {

    companion object {
        const val PREFS_NAME = "FlutterSharedPreferences"
        const val KEY_ENABLED = "flutter.bank_notif_listener_enabled"
        const val KEY_PENDING_EVENTS = "flutter.walletai_pending_bank_events_v1"
        const val CHANNEL_ID = "walletai_bank_detected"
        const val ACTION_DISMISS_EVENT = "com.finanzas.aplicativo_gastos.DISMISS_BANK_EVENT"
        const val EXTRA_EVENT_ID = "event_id"
        const val EXTRA_NOTIF_ID = "notif_id"

        @Volatile
        var onLiveBankEvent: (() -> Unit)? = null

        private val recentFingerprints = LinkedHashMap<String, Long>()
        private const val DEDUP_WINDOW_MS = 90_000L

        val SUPPORTED_BANKS: Map<String, String> = mapOf(
            "com.bcp.innovacxion.yapeapp" to "Yape",
            "pe.com.interbank.mobilebanking" to "Interbank",
            "com.bcp.bank.bcp" to "BCP",
            "com.bbva.nxt_peru" to "BBVA",
            "com.bbva.bbvacontigo" to "BBVA",
            "pe.com.scotiabank.blpm.android.client" to "Scotiabank",
            "com.scotiabank.pe" to "Scotiabank",
            "com.agora.pay" to "Agora",
            "pe.com.banbif.app" to "BanBif",
            "pe.com.pichincha.bancamovil" to "Pichincha",
            "pe.com.falabella.bf.android" to "Banco Falabella",
            "pe.com.bancoripley.app" to "Banco Ripley",
            "com.izipay.izipayya" to "IzipayYA",
            "pe.com.cmac.huancayo" to "Caja Huancayo",
            "com.prex.android" to "Prex",
            "com.lemoncash" to "Lemon",
        )

        private val BLOCKED_KEYWORDS = listOf(
            "código",
            "codigo",
            "clave",
            "token",
            "otp",
            "verificación",
            "verificacion",
            "pin ",
            "contraseña",
            "iniciaste sesión",
            "inicio de sesión",
            "promoción",
            "promocion",
            "descuento",
            "cuotas sin intereses",
            "préstamo preaprobado",
            "prestamo preaprobado",
            "sorteo",
            "beneficio exclusivo",
            "te regalamos",
            "cashback disponible",
        )

        private val AMOUNT_REGEX = Regex(
            """(?i)(?:S/\s*|US\$\s*|\$\s*|PEN\s*|USD\s*)(\d{1,3}(?:,\d{3})*(?:\.\d{1,2})?|\d+(?:[.,]\d{1,2})?)""",
        )

        fun removePendingEvent(context: Context, eventId: String) {
            try {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_PENDING_EVENTS, "[]") ?: "[]"
                val arr = JSONArray(raw)
                val next = JSONArray()
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    if (obj.optString("id") != eventId) {
                        next.put(obj)
                    }
                }
                prefs.edit().putString(KEY_PENDING_EVENTS, next.toString()).apply()
                onLiveBankEvent?.invoke()
            } catch (_: Exception) {
            }
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (pkg == packageName) return

        val bankLabel = SUPPORTED_BANKS[pkg] ?: return

        val prefs = applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_ENABLED, true)) return

        val extras = sbn.notification?.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim() ?: ""
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim()
        val normalText = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim()
        val text = (if (!bigText.isNullOrBlank()) bigText else normalText) ?: ""
        val combined = "$title $text".trim()
        if (combined.isBlank()) return

        val lower = combined.lowercase()
        if (BLOCKED_KEYWORDS.any { lower.contains(it) }) return

        val amountMatch = AMOUNT_REGEX.find(combined) ?: return
        val matchedAmount = amountMatch.value.trim()

        // Deduplicar notificaciones idénticas o actualizadas en ventana de 90s
        val now = System.currentTimeMillis()
        val fingerprint = "$pkg|${lower.replace(Regex("\\s+"), " ")}"
        synchronized(recentFingerprints) {
            recentFingerprints.entries.removeIf { now - it.value > DEDUP_WINDOW_MS }
            if (recentFingerprints.containsKey(fingerprint)) return
            recentFingerprints[fingerprint] = now
        }

        val eventId = UUID.randomUUID().toString()
        // Sanitizar texto antes de persistir: ocultar números de cuenta/tarjeta/DNI y acotar longitud
        val safeTitle = sanitizeSensitiveText(title, maxLen = 80)
        val safeText = sanitizeSensitiveText(text, maxLen = 140)
        val eventObj = JSONObject().apply {
            put("id", eventId)
            put("packageName", pkg)
            put("bankLabel", bankLabel)
            put("matchedAmount", matchedAmount)
            put("title", safeTitle)
            put("text", safeText)
            put("timestampMs", now)
        }

        try {
            val raw = prefs.getString(KEY_PENDING_EVENTS, "[]") ?: "[]"
            val arr = try {
                JSONArray(raw)
            } catch (_: Exception) {
                JSONArray()
            }
            val updated = JSONArray()
            updated.put(eventObj)
            val maxKeep = 9
            val cutoffMs = now - 24L * 60L * 60L * 1000L
            for (i in 0 until arr.length()) {
                if (updated.length() > maxKeep) break
                val prev = arr.optJSONObject(i) ?: continue
                if (prev.optLong("timestampMs", 0L) >= cutoffMs) {
                    updated.put(prev)
                }
            }
            prefs.edit().putString(KEY_PENDING_EVENTS, updated.toString()).apply()
        } catch (_: Exception) {
        }

        showDetectedTransactionNotification(
            eventId = eventId,
            bankLabel = bankLabel,
            amountText = matchedAmount,
            summary = if (safeText.isNotBlank()) safeText else safeTitle,
        )
        onLiveBankEvent?.invoke()
    }

    private fun sanitizeSensitiveText(raw: String, maxLen: Int): String {
        if (raw.isBlank()) return ""
        // Ocultar secuencias de 6+ dígitos (cuentas, tarjetas, DNI, códigos de operación)
        var cleaned = raw.replace(Regex("""\b\d{6,}\b"""), "***")
        cleaned = cleaned.replace(Regex("""\s+"""), " ").trim()
        return if (cleaned.length > maxLen) cleaned.substring(0, maxLen) else cleaned
    }

    private fun showDetectedTransactionNotification(
        eventId: String,
        bankLabel: String,
        amountText: String,
        summary: String,
    ) {
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "Movimientos bancarios detectados",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    description = "Detecta pagos y transferencias de Yape, Plin, Interbank, BCP y otros bancos."
                }
                nm.createNotificationChannel(channel)
            }

            val notifId = 8100 + (eventId.hashCode() and 0x3FF)

            val openIntent = Intent(this, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = Uri.parse("walletai://bank-detected?id=$eventId")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }
            val openPending = PendingIntent.getActivity(
                this,
                notifId,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val dismissIntent = Intent(this, BankNotificationActionReceiver::class.java).apply {
                action = ACTION_DISMISS_EVENT
                putExtra(EXTRA_EVENT_ID, eventId)
                putExtra(EXTRA_NOTIF_ID, notifId)
            }
            val dismissPending = PendingIntent.getBroadcast(
                this,
                notifId + 1,
                dismissIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val notification = NotificationCompat.Builder(this, CHANNEL_ID)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle("💳 $bankLabel · $amountText detectado")
                .setContentText(summary)
                .setStyle(NotificationCompat.BigTextStyle().bigText(summary))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .setContentIntent(openPending)
                .addAction(0, "✏️ Revisar / Guardar", openPending)
                .addAction(0, "❌ Ignorar", dismissPending)
                .build()

            nm.notify(notifId, notification)
        } catch (_: Exception) {
        }
    }
}
