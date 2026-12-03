package com.tancarplay.tancarplay

import android.app.Notification
import android.app.RemoteInput
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import java.util.concurrent.CopyOnWriteArrayList

data class CapturedWhatsAppMessage(
    val id: String,
    val sender: String,
    val message: String,
    val timestampMs: Long,
    val isBusiness: Boolean,
    val replyAction: Notification.Action?
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "id" to id,
        "sender" to sender,
        "message" to message,
        "timestampMs" to timestampMs,
        "isBusiness" to isBusiness,
        "canReply" to (replyAction != null)
    )
}

/**
 * Shared in-memory bridge connecting Android's NotificationListenerService
 * to MainActivity's Flutter MethodChannel for real-time WhatsApp CarPlay
 * reading & direct RemoteInput replies (100% official Android API).
 */
object WhatsAppBridge {
    private val messages = CopyOnWriteArrayList<CapturedWhatsAppMessage>()
    @Volatile
    var onNewMessageListener: ((CapturedWhatsAppMessage) -> Unit)? = null

    fun addOrUpdate(msg: CapturedWhatsAppMessage) {
        // Deduplicate exact same sender + message posted within 5 seconds
        val dup = messages.any {
            it.sender == msg.sender &&
                it.message == msg.message &&
                kotlin.math.abs(it.timestampMs - msg.timestampMs) < 5000L
        }
        if (dup) return

        messages.add(0, msg)
        while (messages.size > 30) {
            messages.removeAt(messages.size - 1)
        }
        onNewMessageListener?.invoke(msg)
    }

    fun getAllMaps(): List<Map<String, Any?>> = messages.map { it.toMap() }

    fun clear() {
        messages.clear()
    }

    fun sendDirectReply(context: Context, messageId: String, replyText: String): Boolean {
        val target = messages.firstOrNull { it.id == messageId } ?: return false
        val action = target.replyAction ?: return false
        val remoteInputs = action.remoteInputs
        if (remoteInputs == null || remoteInputs.isEmpty()) return false

        return try {
            val intent = Intent()
            val bundle = Bundle()
            for (input in remoteInputs) {
                bundle.putCharSequence(input.resultKey, replyText)
            }
            RemoteInput.addResultsToIntent(remoteInputs, intent, bundle)
            action.actionIntent.send(context, 0, intent)
            true
        } catch (_: Exception) {
            false
        }
    }
}

/**
 * Required by Android's MediaSessionManager.getActiveSessions() AND captures
 * incoming WhatsApp notifications for CarPlay voice read-aloud & RemoteInput replies.
 */
class CarPlayMediaNotificationListener : NotificationListenerService() {
    override fun onListenerConnected() {
        super.onListenerConnected()
        try {
            activeNotifications?.forEach { captureIfWhatsApp(it) }
        } catch (_: Exception) {}
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        super.onNotificationPosted(sbn)
        if (sbn != null) {
            captureIfWhatsApp(sbn)
        }
    }

    private fun captureIfWhatsApp(sbn: StatusBarNotification) {
        val pkg = sbn.packageName ?: return
        val isWa = pkg == "com.whatsapp" || pkg == "com.whatsapp.w4b"
        if (!isWa) return

        val notification = sbn.notification ?: return
        // Ignore bundled summary headers like "3 messages from 2 chats"
        if ((notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return

        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim() ?: ""
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim()
        val text = (if (!bigText.isNullOrEmpty()) bigText else extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim()) ?: ""

        if (title.isEmpty() || text.isEmpty()) return
        if (title.equals("WhatsApp", ignoreCase = true) &&
            (text.contains("checking for", ignoreCase = true) ||
                text.contains("memeriksa", ignoreCase = true) ||
                text.contains("backup", ignoreCase = true))
        ) {
            return
        }

        val replyAction = notification.actions?.firstOrNull { act ->
            val inputs = act.remoteInputs
            inputs != null && inputs.isNotEmpty()
        }

        val captured = CapturedWhatsAppMessage(
            id = "${sbn.key}_${sbn.postTime}",
            sender = title,
            message = text,
            timestampMs = sbn.postTime,
            isBusiness = pkg == "com.whatsapp.w4b",
            replyAction = replyAction
        )
        WhatsAppBridge.addOrUpdate(captured)
    }
}
