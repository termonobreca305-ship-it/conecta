package com.orbilink.mobile

import android.app.Activity
import android.opengl.GLES20
import android.opengl.GLES11Ext
import android.opengl.GLSurfaceView
import android.os.Handler
import android.os.Looper
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import com.google.ar.core.ArCoreApk
import com.google.ar.core.Config
import com.google.ar.core.Frame
import com.google.ar.core.Session
import com.google.ar.core.exceptions.NotYetAvailableException
import java.nio.ByteOrder
import java.util.LinkedHashMap
import java.util.concurrent.atomic.AtomicBoolean
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10
import kotlin.math.floor

/**
 * Real metric-depth capture and temporal voxel fusion using ARCore Depth API.
 * The output is a measured scene surface, not a generated person/avatar.
 * A person-only result additionally requires a person segmentation mask.
 */
internal class ArCoreVolumetricCapture(
    private val activity: Activity,
    private val emit: (Map<String, Any>) -> Unit,
    private val status: (String, String?) -> Unit
) : GLSurfaceView.Renderer {
    private data class VoxelKey(val x: Int, val y: Int, val z: Int)
    private data class Voxel(var x: Double, var y: Double, var z: Double, var hits: Int)

    private val running = AtomicBoolean(false)
    private val main = Handler(Looper.getMainLooper())
    private var glView: GLSurfaceView? = null
    private var session: Session? = null
    private var textureId = 0
    private var sequence = 0
    private var lastEmitMs = 0L
    private val voxelSizeM = 0.025
    private val maxVoxels = 1800
    private val voxels = LinkedHashMap<VoxelKey, Voxel>()

    fun start(): Boolean {
        if (running.get()) return true
        try {
            val install = ArCoreApk.getInstance().requestInstall(activity, true)
            if (install == ArCoreApk.InstallStatus.INSTALL_REQUESTED) {
                status("ARCore está a ser instalado. Abre novamente a captura depois da instalação.", null)
                return false
            }
            val s = Session(activity)
            val config = s.config
            if (!s.isDepthModeSupported(Config.DepthMode.AUTOMATIC)) {
                s.close()
                status("Este dispositivo não suporta ARCore Depth API.", "DEPTH_UNSUPPORTED")
                return false
            }
            config.depthMode = Config.DepthMode.AUTOMATIC
            s.configure(config)
            session = s
            voxels.clear()
            sequence = 0
            val view = GLSurfaceView(activity).apply {
                setEGLContextClientVersion(2)
                setRenderer(this@ArCoreVolumetricCapture)
                renderMode = GLSurfaceView.RENDERMODE_CONTINUOUSLY
                // ARCore needs a live GL surface. It is kept transparent beneath Flutter UI.
                alpha = 0.01f
                isClickable = false
                isFocusable = false
                layoutParams = FrameLayout.LayoutParams(1, 1)
            }
            val root = activity.findViewById<ViewGroup>(android.R.id.content)
            root.addView(view, 0)
            glView = view
            running.set(true)
            view.onResume()
            status("Captura de profundidade iniciada. Move o telemóvel lentamente à volta da pessoa.", null)
            return true
        } catch (e: Exception) {
            stop()
            status("Não foi possível iniciar ARCore: ${e.message ?: e.javaClass.simpleName}", "ARCORE_START")
            return false
        }
    }

    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        val ids = IntArray(1)
        GLES20.glGenTextures(1, ids, 0)
        textureId = ids[0]
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, textureId)
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
        try {
            session?.setCameraTextureNames(intArrayOf(textureId))
            session?.resume()
        } catch (e: Exception) {
            status("Falha ao ativar câmara ARCore: ${e.message}", "ARCORE_CAMERA")
        }
    }

    override fun onSurfaceChanged(gl: GL10?, width: Int, height: Int) = Unit

    override fun onDrawFrame(gl: GL10?) {
        if (!running.get()) return
        val s = session ?: return
        try {
            val frame = s.update()
            val camera = frame.camera
            if (camera.trackingState != com.google.ar.core.TrackingState.TRACKING) return
            val depth = try { frame.acquireRawDepthImage16Bits() } catch (_: NotYetAvailableException) { return }
            val confidence = try { frame.acquireRawDepthConfidenceImage() } catch (_: NotYetAvailableException) { depth.close(); return }
            try {
                integrateDepth(frame, depth, confidence)
            } finally {
                confidence.close()
                depth.close()
            }
            val now = System.currentTimeMillis()
            // A fused surface is emitted twice per second; this is a scan stream, not a video codec.
            if (now - lastEmitMs >= 500 && voxels.isNotEmpty()) {
                lastEmitMs = now
                emitFusedMesh()
            }
        } catch (_: Exception) {
            // Depth is intermittently unavailable; keep the scan alive.
        }
    }

    private fun integrateDepth(frame: Frame, depth: android.media.Image, confidence: android.media.Image) {
        val plane = depth.planes[0]
        val depthBuffer = plane.buffer.order(ByteOrder.LITTLE_ENDIAN)
        val confPlane = confidence.planes[0]
        val confBuffer = confPlane.buffer
        val intrinsics = frame.camera.imageIntrinsics
        val focal = intrinsics.focalLength
        val principal = intrinsics.principalPoint
        val imageSize = intrinsics.imageDimensions
        val sx = depth.width.toDouble() / imageSize[0].toDouble()
        val sy = depth.height.toDouble() / imageSize[1].toDouble()
        val fx = focal[0] * sx
        val fy = focal[1] * sy
        val cx = principal[0] * sx
        val cy = principal[1] * sy
        val pose = frame.camera.pose
        val step = 3
        for (v in 0 until depth.height step step) {
            for (u in 0 until depth.width step step) {
                val di = v * plane.rowStride + u * plane.pixelStride
                if (di + 1 >= depthBuffer.capacity()) continue
                val mm = depthBuffer.getShort(di).toInt() and 0xffff
                if (mm !in 250..6000) continue
                val ci = v * confPlane.rowStride + u * confPlane.pixelStride
                if (ci >= confBuffer.capacity()) continue
                val conf = confBuffer.get(ci).toInt() and 0xff
                if (conf < 160) continue
                val z = mm / 1000.0
                val x = (u - cx) * z / fx
                val y = (cy - v) * z / fy
                val world = pose.transformPoint(floatArrayOf(x.toFloat(), y.toFloat(), -z.toFloat()))
                val key = VoxelKey(floor(world[0] / voxelSizeM).toInt(), floor(world[1] / voxelSizeM).toInt(), floor(world[2] / voxelSizeM).toInt())
                val existing = voxels[key]
                if (existing != null) {
                    val n = existing.hits.toDouble()
                    existing.x = (existing.x * n + world[0]) / (n + 1.0)
                    existing.y = (existing.y * n + world[1]) / (n + 1.0)
                    existing.z = (existing.z * n + world[2]) / (n + 1.0)
                    existing.hits = (existing.hits + 1).coerceAtMost(1000)
                } else if (voxels.size < maxVoxels) {
                    voxels[key] = Voxel(world[0].toDouble(), world[1].toDouble(), world[2].toDouble(), 1)
                }
            }
        }
    }

    private fun emitFusedMesh() {
        val vertices = ArrayList<Double>()
        val triangles = ArrayList<Int>()
        val occupied = voxels.keys
        val half = voxelSizeM / 2.0
        val faces = arrayOf(
            Triple(1, 0, 0) to arrayOf(doubleArrayOf(1.0,-1.0,-1.0), doubleArrayOf(1.0,1.0,-1.0), doubleArrayOf(1.0,1.0,1.0), doubleArrayOf(1.0,-1.0,1.0)),
            Triple(-1, 0, 0) to arrayOf(doubleArrayOf(-1.0,-1.0,1.0), doubleArrayOf(-1.0,1.0,1.0), doubleArrayOf(-1.0,1.0,-1.0), doubleArrayOf(-1.0,-1.0,-1.0)),
            Triple(0, 1, 0) to arrayOf(doubleArrayOf(-1.0,1.0,1.0), doubleArrayOf(1.0,1.0,1.0), doubleArrayOf(1.0,1.0,-1.0), doubleArrayOf(-1.0,1.0,-1.0)),
            Triple(0, -1, 0) to arrayOf(doubleArrayOf(-1.0,-1.0,-1.0), doubleArrayOf(1.0,-1.0,-1.0), doubleArrayOf(1.0,-1.0,1.0), doubleArrayOf(-1.0,-1.0,1.0)),
            Triple(0, 0, 1) to arrayOf(doubleArrayOf(-1.0,-1.0,1.0), doubleArrayOf(1.0,-1.0,1.0), doubleArrayOf(1.0,1.0,1.0), doubleArrayOf(-1.0,1.0,1.0)),
            Triple(0, 0, -1) to arrayOf(doubleArrayOf(1.0,-1.0,-1.0), doubleArrayOf(-1.0,-1.0,-1.0), doubleArrayOf(-1.0,1.0,-1.0), doubleArrayOf(1.0,1.0,-1.0))
        )
        val maxFaces = 1500
        var faceCount = 0
        for ((key, voxel) in voxels) {
            for ((delta, corners) in faces) {
                if (occupied.contains(VoxelKey(key.x + delta.first, key.y + delta.second, key.z + delta.third))) continue
                if (faceCount >= maxFaces) break
                val base = vertices.size / 3
                for (corner in corners) {
                    vertices.add(voxel.x + corner[0] * half)
                    vertices.add(voxel.y + corner[1] * half)
                    vertices.add(voxel.z + corner[2] * half)
                }
                triangles.addAll(listOf(base, base + 1, base + 2, base, base + 2, base + 3))
                faceCount++
            }
            if (faceCount >= maxFaces) break
        }
        if (vertices.isEmpty()) return
        val payload = hashMapOf<String, Any>(
            "sequence" to ++sequence,
            "timestampUs" to (System.nanoTime() / 1000L),
            "vertices" to vertices,
            "triangleIndices" to triangles,
            "blendShapes" to emptyList<Double>(),
            "poseMatrix" to emptyList<Double>(),
            "geometryType" to "arcore_metric_depth_voxel_surface",
            "depthMeters" to true,
            "voxelSizeMeters" to voxelSizeM,
            "integratedVoxelCount" to voxels.size,
            "surfaceFaceCount" to faceCount,
            "semanticClass" to "unsegmented_scene"
        )
        main.post { if (running.get()) emit(payload) }
    }

    fun stop() {
        if (!running.getAndSet(false) && session == null && glView == null) return
        try { glView?.onPause() } catch (_: Exception) {}
        try { session?.pause() } catch (_: Exception) {}
        try { session?.close() } catch (_: Exception) {}
        session = null
        val view = glView
        glView = null
        if (view != null) main.post { (view.parent as? ViewGroup)?.removeView(view) }
        voxels.clear()
        status("Captura volumétrica terminada.", null)
    }
}
