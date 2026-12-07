package com.coachingkhata.bkash_listener

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * বিকাশের কনফার্মেশন SMS এলেই সার্ভারে (bkash-sms Edge Function) পাঠিয়ে দেয়।
 * সার্ভার TrxID + পরিমাণ + নম্বর মিলিয়ে রিচার্জ অনুরোধ অটো সম্পন্ন করে।
 *
 * সিক্রেট পড়া হয় Flutter অ্যাপের SharedPreferences থেকে
 * (ফাইল: FlutterSharedPreferences, কী: flutter.listener_secret) —
 * ব্যবহারকারী অ্যাপের UI-তে সিক্রেট সেভ করলেই এখানে পাওয়া যায়।
 */
class SmsReceiver : BroadcastReceiver() {

    companion object {
        // lib/config.dart-এর listenerEndpoint-এর সঙ্গে হুবহু মিলতে হবে
        private const val ENDPOINT =
            "https://zikewdwmqqvsoatkhzvy.supabase.co/functions/v1/bkash-sms"
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return

        val messages = Telephony.Sms.Intents.getMessagesFromIntent(intent)
        if (messages == null || messages.isEmpty()) return

        val from = messages[0].originatingAddress ?: ""
        val lower = from.lowercase()
        // শুধু বিকাশের SMS-ই ফরওয়ার্ড হবে (প্রেরক "bKash" অথবা 16247)
        if (!lower.contains("bkash") && !lower.contains("16247")) return

        val body = StringBuilder()
        for (m in messages) {
            body.append(m.messageBody ?: "")
        }

        val prefs = context.getSharedPreferences(
            "FlutterSharedPreferences", Context.MODE_PRIVATE
        )
        val secret = prefs.getString("flutter.listener_secret", null)
        if (secret.isNullOrBlank()) return

        val receivedAt = isoNow()
        val text = body.toString()
        val pending = goAsync()
        Thread {
            try {
                post(from, text, receivedAt, secret)
            } catch (e: Exception) {
                // একবার ব্যর্থ হলে ৩ সেকেন্ড পরে আরেকবার চেষ্টা
                try {
                    Thread.sleep(3000)
                } catch (_: Exception) {
                }
                try {
                    post(from, text, receivedAt, secret)
                } catch (_: Exception) {
                }
            } finally {
                pending.finish()
            }
        }.start()
    }

    private fun post(sender: String, body: String, receivedAt: String, secret: String) {
        val json = "{\"sender\":${jsonStr(sender)},\"body\":${jsonStr(body)}," +
            "\"received_at\":${jsonStr(receivedAt)}}"
        val conn = URL(ENDPOINT).openConnection() as HttpURLConnection
        try {
            conn.requestMethod = "POST"
            conn.connectTimeout = 15000
            conn.readTimeout = 15000
            conn.doOutput = true
            conn.setRequestProperty("Content-Type", "application/json")
            conn.setRequestProperty("x-listener-secret", secret)
            OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { w ->
                w.write(json)
            }
            val code = conn.responseCode
            if (code !in 200..299) {
                throw RuntimeException("HTTP $code")
            }
        } finally {
            conn.disconnect()
        }
    }

    private fun jsonStr(s: String): String {
        val sb = StringBuilder("\"")
        for (c in s) {
            when (c) {
                '"' -> sb.append("\\\"")
                '\\' -> sb.append("\\\\")
                '\n' -> sb.append("\\n")
                '\r' -> sb.append("\\r")
                '\t' -> sb.append("\\t")
                else -> {
                    if (c.code < 0x20) {
                        sb.append(String.format("\\u%04x", c.code))
                    } else {
                        sb.append(c)
                    }
                }
            }
        }
        sb.append("\"")
        return sb.toString()
    }

    private fun isoNow(): String {
        val fmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
        fmt.timeZone = TimeZone.getTimeZone("UTC")
        return fmt.format(Date())
    }
}
