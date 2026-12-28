package com.orbilink.mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.os.Build
import io.flutter.plugin.common.MethodChannel
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(OrbilinkSpatialPlugin())
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orbilink/notify").setMethodCallHandler { call, result ->
            val manager = getSystemService(NotificationManager::class.java)
            val builder = if (Build.VERSION.SDK_INT >= 26) {
                manager.createNotificationChannel(NotificationChannel("orbilink", "ORBILINK", NotificationManager.IMPORTANCE_HIGH))
                Notification.Builder(this, "orbilink")
            } else Notification.Builder(this)
            val open = PendingIntent.getActivity(this, 0, packageManager.getLaunchIntentForPackage(packageName), PendingIntent.FLAG_IMMUTABLE)
            manager.notify(call.argument<Int>("id") ?: 0, builder.setSmallIcon(applicationInfo.icon)
                .setContentTitle(call.argument<String>("title")).setContentText(call.argument<String>("text"))
                .setContentIntent(open).setAutoCancel(true).build())
            result.success(null)
        }
    }
}
