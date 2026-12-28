package com.orbilink.mobile

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.os.SystemClock
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.facelandmarker.FaceLandmarker
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/** Native front-camera face capture + MediaPipe 3D facial landmark stream.
 * This is a face surface point-cloud, not a full-body volumetric scanner.
 */
class OrbilinkSpatialPlugin : FlutterPlugin, ActivityAware,
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private lateinit var methods: MethodChannel
    private lateinit var events: EventChannel
    private var activity: Activity? = null
    private var eventSink: EventChannel.EventSink? = null
    private var cameraProvider: ProcessCameraProvider? = null
    private var analyzer: ImageAnalysis? = null
    private var landmarker: FaceLandmarker? = null
    private var volumetricCapture: ArCoreVolumetricCapture? = null
    private val executor = Executors.newSingleThreadExecutor()
    private val capturing = AtomicBoolean(false)
    private var sequence = 0

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods = MethodChannel(binding.binaryMessenger, "orbilink/spatial_capture")
        events = EventChannel(binding.binaryMessenger, "orbilink/spatial_frames")
        methods.setMethodCallHandler(this)
        events.setStreamHandler(this)
    }
    override fun onAttachedToActivity(binding: ActivityPluginBinding) { activity = binding.activity }
    override fun onDetachedFromActivityForConfigChanges() { stop(); activity = null }
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) { activity = binding.activity }
    override fun onDetachedFromActivity() { stop(); activity = null }
    override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) { eventSink = sink }
    override fun onCancel(arguments: Any?) { eventSink = null }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAvailable" -> result.success(activity != null)
            "startCapture" -> {
                if (call.argument<Boolean>("consentGranted") != true) {
                    result.error("CONSENT_REQUIRED", "Consentimento explícito obrigatório", null); return
                }
                start(result)
            }
            "startVolumetricCapture" -> {
                if (call.argument<Boolean>("consentGranted") != true) {
                    result.error("CONSENT_REQUIRED", "Consentimento explícito obrigatório", null); return
                }
                val a = activity
                if (a == null) { result.success(false); return }
                if (ContextCompat.checkSelfPermission(a, Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
                    ActivityCompat.requestPermissions(a, arrayOf(Manifest.permission.CAMERA), 7316)
                    result.error("CAMERA_PERMISSION", "Autoriza a câmara e inicia novamente a captura volumétrica.", null); return
                }
                // ARCore and CameraX cannot own the same camera simultaneously.
                stopFaceCaptureOnly()
                val scanner = ArCoreVolumetricCapture(a, { payload -> eventSink?.success(payload) }, { message, code ->
                    android.os.Handler(android.os.Looper.getMainLooper()).post {
                        eventSink?.success(mapOf("kind" to "orbilink.spatial.status", "message" to message, "code" to (code ?: "")))
                    }
                })
                volumetricCapture = scanner
                result.success(scanner.start())
            }
            "stopVolumetricCapture" -> { volumetricCapture?.stop(); volumetricCapture = null; result.success(null) }
            "stopCapture" -> { stop(); result.success(null) }
            else -> result.notImplemented()
        }
    }

    private fun start(result: MethodChannel.Result) {
        val a = activity
        if (a == null) { result.success(false); return }
        if (capturing.get()) { result.success(true); return }
        if (ContextCompat.checkSelfPermission(a, Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            ActivityCompat.requestPermissions(a, arrayOf(Manifest.permission.CAMERA), 7315)
            result.error("CAMERA_PERMISSION", "Autoriza a câmara e inicia novamente a captura.", null); return
        }
        try {
            val base = BaseOptions.builder().setModelAssetPath("face_landmarker.task").build()
            val options = FaceLandmarker.FaceLandmarkerOptions.builder()
                .setBaseOptions(base)
                .setRunningMode(RunningMode.VIDEO)
                .setNumFaces(1)
                .setMinFaceDetectionConfidence(0.55f)
                .setMinFacePresenceConfidence(0.55f)
                .setMinTrackingConfidence(0.55f)
                .setOutputFaceBlendshapes(true)
                .setOutputFacialTransformationMatrixes(true)
                .build()
            landmarker = FaceLandmarker.createFromOptions(a, options)
            val future = ProcessCameraProvider.getInstance(a)
            future.addListener({
                try {
                    val provider = future.get(); cameraProvider = provider
                    val analysis = ImageAnalysis.Builder()
                        .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                        .build()
                    analysis.setAnalyzer(executor) { proxy -> analyze(proxy) }
                    provider.unbindAll()
                    provider.bindToLifecycle(a as androidx.lifecycle.LifecycleOwner,
                        CameraSelector.DEFAULT_FRONT_CAMERA, analysis)
                    analyzer = analysis; capturing.set(true); result.success(true)
                } catch (e: Exception) { stop(); result.error("CAMERA_START", e.message, null) }
            }, ContextCompat.getMainExecutor(a))
        } catch (e: Exception) { stop(); result.error("MODEL_INIT", e.message, null) }
    }

    private fun analyze(proxy: ImageProxy) {
        try {
            if (!capturing.get()) return
            val raw = proxy.toBitmap()
            val rotation = android.graphics.Matrix().apply { postRotate(proxy.imageInfo.rotationDegrees.toFloat()) }
            val bitmap = android.graphics.Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, rotation, true)
            val mpImage = BitmapImageBuilder(bitmap).build()
            val output = landmarker?.detectForVideo(mpImage, SystemClock.uptimeMillis())
            val face = output?.faceLandmarks()?.firstOrNull()
            if (face != null) {
                // Coordinates are normalized model-space landmarks. Z is relative depth,
                // not metric depth; calibration/depth sensing is required for true scale.
                val vertices = ArrayList<Double>(face.size * 3)
                face.forEach { p ->
                    vertices.add((p.x() - 0.5f).toDouble())
                    vertices.add((0.5f - p.y()).toDouble())
                    vertices.add((-p.z()).toDouble())
                }
                val blend = ArrayList<Double>()
                output.faceBlendshapes().orElse(emptyList()).firstOrNull()?.forEach {
                    blend.add(it.score().toDouble())
                }
                val payload = hashMapOf<String, Any>(
                    "sequence" to ++sequence,
                    "timestampUs" to (SystemClock.elapsedRealtimeNanos() / 1000L),
                    "vertices" to vertices,
                    "triangleIndices" to emptyList<Int>(),
                    "blendShapes" to blend,
                    "poseMatrix" to emptyList<Double>(),
                    "geometryType" to "mediapipe_face_landmark_cloud",
                    "landmarkCount" to face.size
                )
                android.os.Handler(android.os.Looper.getMainLooper()).post { eventSink?.success(payload) }
            }
        } catch (_: Exception) { /* Drop malformed/late frame; keep call alive. */ }
        finally { proxy.close() }
    }

    private fun stopFaceCaptureOnly() {
        capturing.set(false)
        try { cameraProvider?.unbindAll() } catch (_: Exception) {}
        analyzer = null
        try { landmarker?.close() } catch (_: Exception) {}
        landmarker = null
    }

    private fun stop() {
        volumetricCapture?.stop()
        volumetricCapture = null
        stopFaceCaptureOnly()
    }
    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        stop(); methods.setMethodCallHandler(null); events.setStreamHandler(null); executor.shutdown()
    }
}
