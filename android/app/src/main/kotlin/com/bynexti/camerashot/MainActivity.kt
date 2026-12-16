package com.bynexti.camerashot

import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import com.ainirobot.coreservice.client.RobotSettings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import com.ainirobot.coreservice.client.ApiListener
import com.ainirobot.coreservice.client.RobotApi
import com.ainirobot.coreservice.client.Definition
import com.ainirobot.coreservice.client.listener.CommandListener
import com.ainirobot.coreservice.client.module.ModuleCallbackApi
import io.flutter.embedding.android.FlutterActivity
import org.json.JSONObject
import kotlin.math.abs

class MainActivity : FlutterActivity() {

    companion object {
        private const val TAG = "PhotoHeadAdjust"
        private const val PHOTO_HEAD_START_ANGLE = 60
        private val PHOTO_HEAD_ANGLES = listOf(50, 63, 77, 90)
        private const val HEAD_MOVE_TIMEOUT_MS = 10_000L
        private const val HEAD_RESTORE_WAIT_MS = 250L
        private const val HEAD_RESTORE_TIMEOUT_MS = 30_000L
        private const val HEAD_ANGLE_KEY = "vertical_angle"
    }

    private var robotConnected = false
    private var appVisible = false
    private var restoreDeadline = 0L
    private var restoreGeneration = 0
    private var headMoveRequest: Int? = null
    private var reqIdCounter = 100
    private val mainHandler = Handler(Looper.getMainLooper())
    private val headSettings by lazy { getSharedPreferences("photo_head", MODE_PRIVATE) }
    private val audioManager by lazy { getSystemService(AudioManager::class.java) }
    private var mutedMediaForPhotos = false

    private val restoreHead = object : Runnable {
        override fun run() {
            if (!appVisible || isDestroyed) return
            if (headMoveRequest == null && canMoveHead()) {
                movePhotoHead(savedHeadStage())
            } else if (SystemClock.uptimeMillis() < restoreDeadline) {
                mainHandler.postDelayed(this, HEAD_RESTORE_WAIT_MS)
            } else {
                Log.w(TAG, "RobotOS did not grant head control for restoration")
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        connectRobotForPhotoHead()
    }

    override fun onStart() {
        super.onStart()
        appVisible = true
        scheduleHeadRestore()
        val audio = audioManager ?: return
        // Os anúncios do OrionStar continuam tocando como mídia em segundo plano.
        if (!audio.isStreamMute(AudioManager.STREAM_MUSIC)) {
            audio.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_MUTE, 0)
            mutedMediaForPhotos = audio.isStreamMute(AudioManager.STREAM_MUSIC)
        }
    }

    override fun onStop() {
        appVisible = false
        mainHandler.removeCallbacks(restoreHead)
        // Restaura apenas se o app silenciou a mídia nesta abertura.
        if (mutedMediaForPhotos) {
            audioManager?.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_UNMUTE, 0)
            mutedMediaForPhotos = false
        }
        super.onStop()
    }

    // Identificação do robô para a licença (lib/robo_info.dart):
    // serial de fábrica e modelo
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "appfotos/robo")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "info" -> result.success(mapOf("serial" to serialDoRobo(), "modelo" to (Build.MODEL ?: "")))
                    "estagioCabeca" -> result.success(savedHeadStage())
                    "moverCabeca" -> {
                        val stage = call.argument<Any>("estagio") as? Int
                        if (stage == null) {
                            result.error("estagio_invalido", null, null)
                        } else {
                            movePhotoHead(stage, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // Serial de fábrica: o SDK do robô (ro.robot.serialno), senão as
    // propriedades padrão do Android. "" se nada estiver disponível.
    private fun serialDoRobo(): String {
        val candidatos = mutableListOf<String?>()
        try { candidatos.add(RobotSettings.getSystemSn()) } catch (e: Throwable) { Log.w(TAG, "getSystemSn: ${e.message}") }
        for (nome in listOf("ro.robot.serialno", "ro.serialno", "ro.boot.serialno")) {
            try {
                val classe = Class.forName("android.os.SystemProperties")
                candidatos.add(classe.getMethod("get", String::class.java).invoke(null, nome) as String?)
            } catch (e: Throwable) { }
        }
        for (valor in candidatos) {
            val limpo = valor?.trim() ?: continue
            if (limpo.isNotEmpty() && !limpo.equals("unknown", true) && !limpo.startsWith("Error")) return limpo
        }
        return ""
    }

    override fun onDestroy() {
        appVisible = false
        headMoveRequest = null
        mainHandler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    private fun connectRobotForPhotoHead() {
        try {
            Log.i(TAG, "Connecting to RobotApi...")
            RobotApi.getInstance().connectServer(this, object : ApiListener {
                override fun handleApiConnected() {
                    mainHandler.post {
                        if (isDestroyed) return@post
                        Log.i(TAG, "RobotApi connected")
                        robotConnected = true
                        RobotApi.getInstance().setCallback(object : ModuleCallbackApi() {
                            override fun onRecovery() {
                                Log.i(TAG, "Control recovered")
                                mainHandler.post { scheduleHeadRestore() }
                            }
                            override fun onSuspend() { Log.w(TAG, "Control suspended") }
                        })
                        scheduleHeadRestore()
                    }
                }

                override fun handleApiDisconnected() {
                    mainHandler.post { robotConnected = false }
                }

                override fun handleApiDisabled() {
                    mainHandler.post { robotConnected = false }
                }
            })
        } catch (e: Exception) {
            Log.e(TAG, "connectRobotForPhotoHead error: ${e.message}")
        }
    }

    private fun savedHeadStage(): Int {
        val angle = headSettings.getInt(HEAD_ANGLE_KEY, PHOTO_HEAD_START_ANGLE)
            .coerceIn(PHOTO_HEAD_ANGLES.first(), PHOTO_HEAD_ANGLES.last())
        return PHOTO_HEAD_ANGLES.indices.minBy { abs(PHOTO_HEAD_ANGLES[it] - angle) } + 1
    }

    private fun scheduleHeadRestore() {
        if (!appVisible || isDestroyed) return
        restoreGeneration++
        restoreDeadline = SystemClock.uptimeMillis() + HEAD_RESTORE_TIMEOUT_MS
        mainHandler.removeCallbacks(restoreHead)
        mainHandler.postDelayed(restoreHead, HEAD_RESTORE_WAIT_MS)
    }

    private fun canMoveHead(): Boolean {
        val robot = RobotApi.getInstance()
        return appVisible && !isDestroyed && robotConnected && robot.isApiConnectedService && robot.isActive
    }

    private fun movePhotoHead(stage: Int, result: MethodChannel.Result? = null) {
        val angle = PHOTO_HEAD_ANGLES.getOrNull(stage - 1)
        if (angle == null) {
            result?.error("estagio_invalido", null, null)
            return
        }
        if (!canMoveHead()) {
            Log.w(TAG, "Robot not ready for head movement")
            result?.error("controle_indisponivel", null, null)
            return
        }
        if (headMoveRequest != null) {
            result?.error("movimento_em_andamento", null, null)
            return
        }

        val followRequest = reqIdCounter++
        val request = reqIdCounter++
        val generation = restoreGeneration
        headMoveRequest = request
        fun finish(error: String?) {
            if (headMoveRequest != request) return
            headMoveRequest = null
            if (error == null) {
                if (generation == restoreGeneration) mainHandler.removeCallbacks(restoreHead)
                if (headSettings.getInt(HEAD_ANGLE_KEY, -1) != angle) {
                    headSettings.edit().putInt(HEAD_ANGLE_KEY, angle).apply()
                }
                result?.success(stage)
            } else {
                result?.error(error, null, null)
            }
        }

        val timeout = Runnable {
            Log.w(TAG, "Head movement $request timed out")
            finish("sem_resposta")
        }
        mainHandler.postDelayed(timeout, HEAD_MOVE_TIMEOUT_MS)
        fun complete(error: String?) {
            mainHandler.removeCallbacks(timeout)
            finish(error)
        }

        try {
            // Stop any follow action that might be holding the head up
            val robot = RobotApi.getInstance()
            robot.stopBodyFollowAction(followRequest)

            Log.i(TAG, "Sending moveHead: angle=$angle request=$request manual=${result != null}")
            val dispatch = robot.moveHead(
                request,
                "relative",
                "absolute",
                0,
                angle,
                object : CommandListener() {
                    override fun onResult(status: Int, responseString: String?) {
                        mainHandler.post {
                            if (headMoveRequest != request) return@post
                            Log.i(TAG, "Head movement $request result: $status $responseString")
                            val jsonStatus = responseString?.let {
                                runCatching { JSONObject(it).optString("status") }.getOrNull()
                            }
                            // O firmware do Buddy também confirma o movimento em texto simples.
                            val success = jsonStatus == Definition.CMD_STATUS_OK ||
                                (status == Definition.RESULT_OK && responseString == "turn head success")
                            complete(if (success) null else "falha_no_movimento")
                        }
                    }

                    override fun onResult(status: Int, responseString: String?, extraData: String?) {
                        onResult(status, responseString)
                    }

                    override fun onError(errorCode: Int, errorString: String?) {
                        mainHandler.post {
                            if (headMoveRequest != request) return@post
                            Log.w(TAG, "Head movement $request error: $errorCode $errorString")
                            complete("falha_no_movimento")
                        }
                    }

                    override fun onError(errorCode: Int, errorString: String?, extraData: String?) {
                        onError(errorCode, errorString)
                    }
                }
            )
            if (dispatch < 0) {
                Log.w(TAG, "Head movement $request rejected: $dispatch")
                complete("falha_no_movimento")
            }
        } catch (e: Exception) {
            Log.e(TAG, "Head movement failed", e)
            complete("falha_no_movimento")
        }
    }
}
