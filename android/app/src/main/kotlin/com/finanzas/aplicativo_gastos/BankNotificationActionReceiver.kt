package com.finanzas.aplicativo_gastos

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Ejecuta acciones rápidas de notificaciones bancarias sin abrir la app
 * (ej. botón "Ignorar" descarta el evento pendiente y cierra la notificación).
 */
class BankNotificationActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != BankNotificationListenerService.ACTION_DISMISS_EVENT) return
        val eventId = intent.getStringExtra(BankNotificationListenerService.EXTRA_EVENT_ID)
        val notifId = intent.getIntExtra(BankNotificationListenerService.EXTRA_NOTIF_ID, -1)

        if (!eventId.isNullOrBlank()) {
            BankNotificationListenerService.removePendingEvent(context, eventId)
        }
        if (notifId != -1) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.cancel(notifId)
        }
    }
}
