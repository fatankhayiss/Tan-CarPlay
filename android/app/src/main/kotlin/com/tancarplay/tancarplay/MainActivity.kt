package com.tancarplay.tancarplay

import android.Manifest
import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Color
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Base64
import android.util.Log
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.security.MessageDigest
import java.util.Locale
import java.util.UUID

class MainActivity : FlutterActivity() {
    private val mediaChannelName = "com.tancarplay/media"
    private val voiceChannelName = "com.tancarplay/voice"
    private val whatsappChannelName = "com.tancarplay/whatsapp"
    private val micPermissionRequestCode = 9401
    private val systemVoiceRequestCode = 9402
    private val whatsappVoiceReplyRequestCode = 9403

    private val mainHandler = Handler(Looper.getMainLooper())
    private var voiceChannel: MethodChannel? = null
    private var whatsappChannel: MethodChannel? = null
    private var pendingWhatsAppReplyMessageId: String? = null
    private var speechRecognizer: SpeechRecognizer? = null
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var ttsUsingGoogle = false
    private var pendingMicResult: MethodChannel.Result? = null
    private var pendingVoiceDialogResult: MethodChannel.Result? = null
    private var voiceDialogResumeWatchdog: Runnable? = null
    private var audioFocusRequest: AudioFocusRequest? = null
    private var lastPartialTranscript: String = ""
    private var cachedArtTrackKey: String? = null
    private var cachedArtBase64: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // True edge-to-edge display including behind notch / display cutout
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val lp = window.attributes
            lp.layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            window.attributes = lp
        }
        // Keep display awake while driving in CarPlay dashboard mode
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        applyImmersiveMode()
        initTextToSpeech()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) applyImmersiveMode()
    }

    override fun onResume() {
        super.onResume()
        // Safety net: if Google Voice popup closed without delivering onActivityResult
        // (known Google App v16 + Android 11 FORWARD_RESULT quirk), never leave Dart hung!
        if (pendingVoiceDialogResult != null) {
            voiceDialogResumeWatchdog?.let { mainHandler.removeCallbacks(it) }
            val watchdog = Runnable {
                val pending = pendingVoiceDialogResult
                if (pending != null) {
                    Log.w("TanCarPlayVoice", "Google Voice dialog resumed without onActivityResult -> triggering direct fallback")
                    pendingVoiceDialogResult = null
                    abandonVoiceAudioFocus()
                    pending.success(mapOf("ok" to false, "dropped" to true))
                }
            }
            voiceDialogResumeWatchdog = watchdog
            mainHandler.postDelayed(watchdog, 750L)
        }
    }

    override fun onDestroy() {
        voiceDialogResumeWatchdog?.let { mainHandler.removeCallbacks(it) }
        voiceDialogResumeWatchdog = null
        pendingVoiceDialogResult = null
        WhatsAppBridge.onNewMessageListener = null
        speechRecognizer?.destroy()
        speechRecognizer = null
        tts?.stop()
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }

    private fun applyImmersiveMode() {
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        controller.systemBarsBehavior =
            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller.hide(WindowInsetsCompat.Type.systemBars())
    }

    private fun initTextToSpeech() {
        // Explicitly target Google TTS engine ("com.google.android.tts") so Samsung
        // phones do NOT fall back to robotic Samsung TTS (com.samsung.SMT)!
        val googleTtsPackage = "com.google.android.tts"
        val hasGoogleTts = try {
            packageManager.getPackageInfo(googleTtsPackage, 0)
            true
        } catch (_: Exception) {
            false
        }

        if (hasGoogleTts) {
            tts = TextToSpeech(this, { status ->
                if (status == TextToSpeech.SUCCESS) {
                    ttsUsingGoogle = true
                    configureIndonesianVoice()
                } else {
                    initFallbackTts()
                }
            }, googleTtsPackage)
        } else {
            initFallbackTts()
        }
    }

    private fun initFallbackTts() {
        tts?.shutdown()
        ttsUsingGoogle = false
        tts = TextToSpeech(this) { status ->
            if (status == TextToSpeech.SUCCESS) {
                configureIndonesianVoice()
            }
        }
    }

    private fun configureIndonesianVoice() {
        val engine = tts ?: return
        val idLocale = Locale("id", "ID")
        val langRes = engine.setLanguage(idLocale)
        if (langRes == TextToSpeech.LANG_MISSING_DATA ||
            langRes == TextToSpeech.LANG_NOT_SUPPORTED
        ) {
            engine.setLanguage(Locale.getDefault())
        }

        // Pick the highest-quality natural Google Indonesian voice (preferring network/neural voices)
        try {
            val voices = engine.voices
            if (voices != null) {
                val idVoices = voices.filter { v ->
                    v.locale.language.equals("id", ignoreCase = true) ||
                        v.locale.language.equals("in", ignoreCase = true)
                }
                val bestVoice = idVoices.maxByOrNull { v ->
                    var score = v.quality
                    val name = v.name.lowercase(Locale.US)
                    // Google's natural neural Indonesian voices (e.g. id-id-x-idc-network / dfz / ide)
                    if (name.contains("network")) score += 500
                    if (name.contains("idc") || name.contains("ide") || name.contains("dfz")) {
                        score += 200
                    }
                    if (!v.isNetworkConnectionRequired) score += 20
                    score
                }
                if (bestVoice != null) {
                    engine.voice = bestVoice
                }
            }
        } catch (_: Exception) {}

        engine.setSpeechRate(1.0f)
        engine.setPitch(1.0f)
        engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {
                mainHandler.post {
                    voiceChannel?.invokeMethod("onTtsStart", null)
                }
            }

            override fun onDone(utteranceId: String?) {
                abandonVoiceAudioFocus()
                mainHandler.post {
                    voiceChannel?.invokeMethod("onTtsDone", null)
                }
            }

            @Deprecated("Deprecated in Java")
            override fun onError(utteranceId: String?) {
                abandonVoiceAudioFocus()
                mainHandler.post {
                    voiceChannel?.invokeMethod("onTtsDone", null)
                }
            }
        })
        ttsReady = true
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 1. Android MediaSession Bridge (Music Control + Real Queue, 0% Ads)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, mediaChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isPermissionGranted" -> {
                        result.success(isNotificationListenerEnabled())
                    }
                    "getAppSignature" -> {
                        result.success(
                            mapOf(
                                "package" to packageName,
                                "sha1" to getAppCertSha1Hex()
                            )
                        )
                    }
                    "openPermissionSettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "getActiveMedia" -> {
                        val clientArtKey = call.argument<String>("lastArtKey")
                        result.success(getActiveMediaPayload(clientArtKey))
                    }
                    "playPause" -> {
                        val controller = getPrimaryController()
                        if (controller != null) {
                            val state = controller.playbackState?.state
                            if (state == PlaybackState.STATE_PLAYING) {
                                controller.transportControls.pause()
                            } else {
                                controller.transportControls.play()
                            }
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }
                    "play" -> {
                        val controller = getPrimaryController()
                        controller?.transportControls?.play()
                        result.success(controller != null)
                    }
                    "pause" -> {
                        val controller = getPrimaryController()
                        controller?.transportControls?.pause()
                        result.success(controller != null)
                    }
                    "next" -> {
                        val controller = getPrimaryController()
                        controller?.transportControls?.skipToNext()
                        result.success(controller != null)
                    }
                    "previous" -> {
                        val controller = getPrimaryController()
                        controller?.transportControls?.skipToPrevious()
                        result.success(controller != null)
                    }
                    "seekTo" -> {
                        val posMs = (call.argument<Number>("positionMs") ?: 0).toLong()
                        val controller = getPrimaryController()
                        controller?.transportControls?.seekTo(posMs)
                        result.success(controller != null)
                    }
                    "skipToQueueItem" -> {
                        val queueId = (call.argument<Number>("queueId") ?: -1L).toLong()
                        val controller = getPrimaryController()
                        if (controller != null && queueId >= 0L) {
                            controller.transportControls.skipToQueueItem(queueId)
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // 2. Native Android Voice Bridge (SpeechRecognizer + Indonesian TTS for Agnes AI)
        voiceChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, voiceChannelName)
        voiceChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasMicPermission" -> {
                    val granted = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.RECORD_AUDIO
                    ) == PackageManager.PERMISSION_GRANTED
                    result.success(granted)
                }
                "requestMicPermission" -> {
                    val granted = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.RECORD_AUDIO
                    ) == PackageManager.PERMISSION_GRANTED
                    if (granted) {
                        result.success(true)
                    } else {
                        pendingMicResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.RECORD_AUDIO),
                            micPermissionRequestCode
                        )
                    }
                }
                "startListening" -> {
                    val locale = call.argument<String>("locale") ?: "id-ID"
                    startVoiceListening(locale, result)
                }
                "startSystemVoiceDialog" -> {
                    val locale = call.argument<String>("locale") ?: "id-ID"
                    startSystemVoiceDialog(locale, result)
                }
                "isGoogleTtsActive" -> {
                    result.success(ttsUsingGoogle)
                }
                "stopListening" -> {
                    mainHandler.post {
                        try {
                            speechRecognizer?.stopListening()
                        } catch (_: Exception) {}
                        abandonVoiceAudioFocus()
                    }
                    result.success(true)
                }
                "speak" -> {
                    val text = call.argument<String>("text") ?: ""
                    speakIndonesian(text)
                    result.success(ttsReady)
                }
                "stopSpeaking" -> {
                    tts?.stop()
                    abandonVoiceAudioFocus()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // 3. Native Android WhatsApp CarPlay Bridge (Live Notification + Direct RemoteInput Reply)
        whatsappChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, whatsappChannelName)
        WhatsAppBridge.onNewMessageListener = { captured ->
            mainHandler.post {
                whatsappChannel?.invokeMethod("onNewMessage", captured.toMap())
            }
        }
        whatsappChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getMessages" -> {
                    result.success(WhatsAppBridge.getAllMaps())
                }
                "replyMessage" -> {
                    val id = call.argument<String>("id") ?: ""
                    val text = call.argument<String>("text") ?: ""
                    val ok = if (id.isNotEmpty() && text.isNotBlank()) {
                        WhatsAppBridge.sendDirectReply(this, id, text.trim())
                    } else {
                        false
                    }
                    result.success(ok)
                }
                "startVoiceReply" -> {
                    val id = call.argument<String>("id") ?: ""
                    val sender = call.argument<String>("sender") ?: "WhatsApp"
                    startWhatsAppVoiceReply(id, sender, result)
                }
                "clearMessages" -> {
                    WhatsAppBridge.clear()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == micPermissionRequestCode) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingMicResult?.success(granted)
            pendingMicResult = null
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == systemVoiceRequestCode) {
            voiceDialogResumeWatchdog?.let { mainHandler.removeCallbacks(it) }
            voiceDialogResumeWatchdog = null
            abandonVoiceAudioFocus()
            val matches = data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
            val spoken = matches?.firstOrNull()?.trim() ?: ""
            Log.d(
                "TanCarPlayVoice",
                "onActivityResult systemVoice resultCode=$resultCode spoken='$spoken'"
            )
            val pending = pendingVoiceDialogResult
            pendingVoiceDialogResult = null
            if (resultCode == Activity.RESULT_OK && spoken.isNotEmpty()) {
                if (pending != null) {
                    pending.success(mapOf("ok" to true, "text" to spoken))
                } else {
                    mainHandler.post {
                        voiceChannel?.invokeMethod("onSpeechFinal", spoken)
                    }
                }
                return
            }
            val errMsg = "Tidak ada suara yang tertangkap. Ketuk bola Tan! AI untuk coba lagi."
            if (pending != null) {
                pending.success(mapOf("ok" to false, "error" to errMsg))
            } else {
                mainHandler.post {
                    voiceChannel?.invokeMethod("onSpeechError", errMsg)
                }
            }
        } else if (requestCode == whatsappVoiceReplyRequestCode) {
            abandonVoiceAudioFocus()
            val targetId = pendingWhatsAppReplyMessageId
            pendingWhatsAppReplyMessageId = null
            if (resultCode == Activity.RESULT_OK && data != null && !targetId.isNullOrEmpty()) {
                val matches = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
                val spoken = matches?.firstOrNull()?.trim() ?: ""
                if (spoken.isNotEmpty()) {
                    val sent = WhatsAppBridge.sendDirectReply(this, targetId, spoken)
                    mainHandler.post {
                        whatsappChannel?.invokeMethod(
                            "onVoiceReplyCompleted",
                            mapOf("id" to targetId, "text" to spoken, "sent" to sent)
                        )
                    }
                    return
                }
            }
            mainHandler.post {
                whatsappChannel?.invokeMethod(
                    "onVoiceReplyCompleted",
                    mapOf("id" to (targetId ?: ""), "text" to "", "sent" to false)
                )
            }
        }
    }

    private fun startWhatsAppVoiceReply(
        messageId: String,
        sender: String,
        result: MethodChannel.Result
    ) {
        try {
            tts?.stop()
            requestVoiceAudioFocus()
            pendingWhatsAppReplyMessageId = messageId
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                )
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, "id-ID")
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, "id-ID")
                putExtra(RecognizerIntent.EXTRA_PROMPT, "Balas pesan $sender...")
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, whatsappVoiceReplyRequestCode)
            result.success(true)
        } catch (_: Exception) {
            pendingWhatsAppReplyMessageId = null
            abandonVoiceAudioFocus()
            result.success(false)
        }
    }

    private fun requestVoiceAudioFocus() {
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ASSISTANT)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
                val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                    .setAudioAttributes(attrs)
                    .build()
                audioFocusRequest = req
                am.requestAudioFocus(req)
            } else {
                @Suppress("DEPRECATION")
                am.requestAudioFocus(
                    null,
                    AudioManager.STREAM_MUSIC,
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK
                )
            }
        } catch (_: Exception) {}
    }

    private fun abandonVoiceAudioFocus() {
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                audioFocusRequest?.let { am.abandonAudioFocusRequest(it) }
                audioFocusRequest = null
            } else {
                @Suppress("DEPRECATION")
                am.abandonAudioFocus(null)
            }
        } catch (_: Exception) {}
    }

    private fun startSystemVoiceDialog(locale: String, result: MethodChannel.Result) {
        try {
            tts?.stop()
            voiceDialogResumeWatchdog?.let { mainHandler.removeCallbacks(it) }
            voiceDialogResumeWatchdog = null
            // Cancel any previous unresolved dialog request cleanly
            pendingVoiceDialogResult?.success(mapOf("ok" to false, "cancelled" to true))
            pendingVoiceDialogResult = result

            requestVoiceAudioFocus()
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                )
                putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, packageName)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, locale)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 3)
                putExtra(RecognizerIntent.EXTRA_PROMPT, "Bicara dengan Tan! AI...")
            }
            Log.d("TanCarPlayVoice", "Launching Google Voice dialog locale=$locale")
            @Suppress("DEPRECATION")
            startActivityForResult(intent, systemVoiceRequestCode)
        } catch (e: Exception) {
            Log.e("TanCarPlayVoice", "Failed to launch Google Voice dialog: ${e.message}")
            pendingVoiceDialogResult = null
            abandonVoiceAudioFocus()
            result.success(
                mapOf(
                    "ok" to false,
                    "dropped" to true,
                    "error" to "Dialog suara sistem tidak tersedia di perangkat ini."
                )
            )
        }
    }

    private fun startVoiceListening(locale: String, result: MethodChannel.Result) {
        val granted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED
        if (!granted) {
            result.success(false)
            return
        }

        mainHandler.post {
            try {
                tts?.stop()
                lastPartialTranscript = ""
                requestVoiceAudioFocus()

                if (!SpeechRecognizer.isRecognitionAvailable(this)) {
                    abandonVoiceAudioFocus()
                    voiceChannel?.invokeMethod(
                        "onSpeechError",
                        "Layanan pengenalan suara Google tidak tersedia."
                    )
                    result.success(false)
                    return@post
                }

                speechRecognizer?.destroy()
                // Prefer GoogleRecognitionService explicitly on Samsung/Android 11 devices
                val googleService = ComponentName(
                    "com.google.android.googlequicksearchbox",
                    "com.google.android.voicesearch.serviceapi.GoogleRecognitionService"
                )
                val hasGoogleService = try {
                    packageManager.getServiceInfo(googleService, 0)
                    true
                } catch (_: Exception) {
                    false
                }
                val recognizer = if (hasGoogleService) {
                    SpeechRecognizer.createSpeechRecognizer(this, googleService)
                } else {
                    SpeechRecognizer.createSpeechRecognizer(this)
                }
                speechRecognizer = recognizer
                Log.d("TanCarPlayVoice", "Starting direct SpeechRecognizer googleService=$hasGoogleService")

                recognizer.setRecognitionListener(object : RecognitionListener {
                    override fun onReadyForSpeech(params: Bundle?) {
                        Log.d("TanCarPlayVoice", "Direct recognizer ready")
                        voiceChannel?.invokeMethod("onSpeechReady", null)
                    }

                    override fun onBeginningOfSpeech() {}

                    override fun onRmsChanged(rmsdB: Float) {
                        voiceChannel?.invokeMethod("onRmsChanged", rmsdB.toDouble())
                    }

                    override fun onBufferReceived(buffer: ByteArray?) {}

                    override fun onEndOfSpeech() {
                        voiceChannel?.invokeMethod("onSpeechEnd", null)
                    }

                    override fun onError(error: Int) {
                        Log.w("TanCarPlayVoice", "Direct recognizer error=$error partial='$lastPartialTranscript'")
                        // Rescue partial transcript if Samsung/Android 11 dropped before final callback
                        if (lastPartialTranscript.isNotEmpty() &&
                            (error == SpeechRecognizer.ERROR_NO_MATCH ||
                                error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT)
                        ) {
                            val rescued = lastPartialTranscript
                            lastPartialTranscript = ""
                            abandonVoiceAudioFocus()
                            voiceChannel?.invokeMethod("onSpeechFinal", rescued)
                            return
                        }
                        abandonVoiceAudioFocus()
                        val msg = when (error) {
                            SpeechRecognizer.ERROR_NO_MATCH -> "Suara belum terdengar jelas. Ketuk bola Tan! AI untuk bicara lagi."
                            SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "Waktu dengar habis. Ketuk bola Tan! AI untuk bicara."
                            SpeechRecognizer.ERROR_NETWORK,
                            SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "Koneksi internet dibutuhkan untuk pengenalan suara."
                            SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "Izin mikrofon diperlukan."
                            else -> "Gagal mengenali suara (kode $error). Ketuk bola Tan! AI untuk coba lagi."
                        }
                        voiceChannel?.invokeMethod("onSpeechError", msg)
                    }

                    override fun onResults(results: Bundle?) {
                        val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        val text = matches?.firstOrNull()?.trim().orEmpty()
                        val finalSpoken = if (text.isNotEmpty()) text else lastPartialTranscript
                        Log.d("TanCarPlayVoice", "Direct recognizer final='$finalSpoken'")
                        lastPartialTranscript = ""
                        abandonVoiceAudioFocus()
                        voiceChannel?.invokeMethod("onSpeechFinal", finalSpoken)
                    }

                    override fun onPartialResults(partialResults: Bundle?) {
                        val matches = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        val text = matches?.firstOrNull()?.trim() ?: ""
                        if (text.isNotEmpty()) {
                            lastPartialTranscript = text
                            voiceChannel?.invokeMethod("onSpeechPartial", text)
                        }
                    }

                    override fun onEvent(eventType: Int, params: Bundle?) {}
                })

                val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                    putExtra(
                        RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                        RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                    )
                    putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, packageName)
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, locale)
                    putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                    putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 3)
                }
                recognizer.startListening(intent)
                result.success(true)
            } catch (e: Exception) {
                Log.e("TanCarPlayVoice", "Direct recognizer exception: ${e.message}")
                abandonVoiceAudioFocus()
                voiceChannel?.invokeMethod("onSpeechError", e.message ?: "Error mikrofon")
                result.success(false)
            }
        }
    }

    private fun speakIndonesian(text: String) {
        if (!ttsReady || text.isBlank()) {
            abandonVoiceAudioFocus()
            mainHandler.post {
                voiceChannel?.invokeMethod("onTtsDone", null)
            }
            return
        }
        requestVoiceAudioFocus()
        val utteranceId = UUID.randomUUID().toString()
        tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, utteranceId)
    }

    private fun getAppCertSha1Hex(): String {
        return try {
            val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val info = packageManager.getPackageInfo(
                    packageName,
                    PackageManager.GET_SIGNING_CERTIFICATES
                )
                val signingInfo = info.signingInfo
                if (signingInfo != null) {
                    if (signingInfo.hasMultipleSigners()) {
                        signingInfo.apkContentsSigners
                    } else {
                        signingInfo.signingCertificateHistory
                    }
                } else {
                    emptyArray()
                }
            } else {
                @Suppress("DEPRECATION")
                val info = packageManager.getPackageInfo(
                    packageName,
                    PackageManager.GET_SIGNATURES
                )
                @Suppress("DEPRECATION")
                info.signatures ?: emptyArray()
            }
            val certBytes = signatures.firstOrNull()?.toByteArray() ?: return ""
            val digest = MessageDigest.getInstance("SHA-1").digest(certBytes)
            digest.joinToString("") { "%02X".format(it) }
        } catch (_: Exception) {
            ""
        }
    }

    private fun isNotificationListenerEnabled(): Boolean {
        val enabled = Settings.Secure.getString(
            contentResolver,
            "enabled_notification_listeners"
        ) ?: return false
        return enabled.contains(packageName)
    }

    private fun getPrimaryController(): MediaController? {
        if (!isNotificationListenerEnabled()) return null
        return try {
            val manager = getSystemService(Context.MEDIA_SESSION_SERVICE) as MediaSessionManager
            val component = ComponentName(this, CarPlayMediaNotificationListener::class.java)
            val controllers = manager.getActiveSessions(component)
            if (controllers.isEmpty()) return null
            controllers.firstOrNull {
                it.playbackState?.state == PlaybackState.STATE_PLAYING
            } ?: controllers.first()
        } catch (e: SecurityException) {
            null
        } catch (e: Exception) {
            null
        }
    }

    private fun getActiveMediaPayload(clientArtKey: String? = null): Map<String, Any?>? {
        val controller = getPrimaryController() ?: return null
        val metadata = controller.metadata ?: return null
        val playback = controller.playbackState

        val title = metadata.getString(MediaMetadata.METADATA_KEY_TITLE)
            ?: metadata.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE)
            ?: return null
        val artist = metadata.getString(MediaMetadata.METADATA_KEY_ARTIST)
            ?: metadata.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST)
            ?: ""
        val album = metadata.getString(MediaMetadata.METADATA_KEY_ALBUM) ?: ""
        val durationMs = metadata.getLong(MediaMetadata.METADATA_KEY_DURATION)
        val isPlaying = playback?.state == PlaybackState.STATE_PLAYING
        var positionMs = playback?.position ?: 0L
        if (isPlaying && playback != null && playback.lastPositionUpdateTime > 0) {
            val delta = SystemClock.elapsedRealtime() - playback.lastPositionUpdateTime
            if (delta > 0) {
                val speed = if (playback.playbackSpeed > 0f) playback.playbackSpeed else 1f
                positionMs += (delta * speed).toLong()
            }
        }
        if (durationMs > 0 && positionMs > durationMs) {
            positionMs = durationMs
        }

        // Cache album art thumbnail by track key so we NEVER re-scale/JPEG-compress/Base64
        // on the main UI thread every second (prevents 100ms+ Android GC stutters!).
        val artTrackKey = "$title|$artist|$album"
        val artUnchanged = clientArtKey != null &&
            clientArtKey == artTrackKey &&
            cachedArtTrackKey == artTrackKey
        val artBase64: String? = if (artUnchanged) {
            null
        } else {
            if (cachedArtTrackKey != artTrackKey) {
                val rawBitmap = metadata.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
                    ?: metadata.getBitmap(MediaMetadata.METADATA_KEY_ART)
                cachedArtBase64 = rawBitmap?.let { encodeThumbnail(it) }
                cachedArtTrackKey = artTrackKey
            }
            cachedArtBase64
        }

        val activeQueueId = playback?.activeQueueItemId ?: -1L
        val rawQueue = controller.queue
        val queueList = mutableListOf<Map<String, Any?>>()
        if (rawQueue != null && rawQueue.isNotEmpty()) {
            val activeIdx = rawQueue.indexOfFirst { it.queueId == activeQueueId }
            val startIdx = if (activeIdx > 3) activeIdx - 2 else 0
            val endIdx = minOf(rawQueue.size, startIdx + 25)
            for (i in startIdx until endIdx) {
                val item = rawQueue[i]
                val desc = item.description
                val qTitle = desc.title?.toString()?.trim() ?: ""
                if (qTitle.isEmpty()) continue
                queueList.add(
                    mapOf(
                        "queueId" to item.queueId,
                        "title" to qTitle,
                        "artist" to (desc.subtitle?.toString()?.trim() ?: ""),
                        "isCurrent" to (item.queueId == activeQueueId)
                    )
                )
            }
        }

        return mapOf(
            "title" to title,
            "artist" to artist,
            "album" to album,
            "packageName" to controller.packageName,
            "isPlaying" to isPlaying,
            "durationMs" to durationMs,
            "positionMs" to positionMs,
            "artKey" to artTrackKey,
            "artUnchanged" to artUnchanged,
            "artBase64" to artBase64,
            "queue" to queueList
        )
    }

    private fun encodeThumbnail(bitmap: Bitmap): String? {
        return try {
            val scaled = Bitmap.createScaledBitmap(bitmap, 200, 200, true)
            val out = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.JPEG, 74, out)
            if (scaled != bitmap) {
                scaled.recycle()
            }
            Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
        } catch (e: Exception) {
            null
        }
    }
}
