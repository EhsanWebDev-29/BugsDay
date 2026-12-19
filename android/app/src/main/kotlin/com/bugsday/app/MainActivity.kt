package com.bugsday.app

import android.content.Context
import android.content.Intent
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val TAG = "BugsDayCapture"
    private val CHANNEL = "com.bugsday.app/overlay_capture"
    private val REQUEST_CODE_MEDIA_PROJECTION = 1001
    private var pendingProjectionResult: MethodChannel.Result? = null
    private var methodChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "checkOverlayPermission" -> {
                    result.success(checkOverlayPermission())
                }
                "requestOverlayPermission" -> {
                    requestOverlayPermission()
                    result.success(null)
                }
                "requestMediaProjection" -> {
                    Log.d(TAG, "Requesting MediaProjection consent dialog...")
                    if (pendingProjectionResult != null) {
                        result.error("BUSY", "Media projection request in progress", null)
                        return@setMethodCallHandler
                    }
                    pendingProjectionResult = result
                    val mediaProjectionManager = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                    val permissionIntent = mediaProjectionManager.createScreenCaptureIntent()
                    startActivityForResult(permissionIntent, REQUEST_CODE_MEDIA_PROJECTION)
                }
                "startOverlayService" -> {
                    val projectName = call.argument<String>("projectName") ?: "Project"
                    val badgeCount = call.argument<Int>("badgeCount") ?: 0
                    Log.d(TAG, "Starting OverlayService for project '$projectName'...")

                    val initiated = startOverlayService(projectName, badgeCount)
                    if (!initiated) {
                        result.success(false)
                        return@setMethodCallHandler
                    }

                    val handler = android.os.Handler(android.os.Looper.getMainLooper())
                    val startTime = System.currentTimeMillis()
                    val pollRunnable = object : Runnable {
                        override fun run() {
                            if (OverlayService.isServiceRunning) {
                                Log.d(TAG, "[SERVICE_READY] OverlayService confirmed running in ${System.currentTimeMillis() - startTime}ms")
                                result.success(true)
                            } else if (System.currentTimeMillis() - startTime > 3000) {
                                Log.e(TAG, "[SERVICE_TIMEOUT] Timed out waiting for OverlayService.isServiceRunning")
                                result.success(false)
                            } else {
                                handler.postDelayed(this, 100)
                            }
                        }
                    }
                    handler.post(pollRunnable)
                }
                "stopOverlayService" -> {
                    Log.d(TAG, "Stopping OverlayService...")
                    stopOverlayService()
                    result.success(true)
                }
                "updateBadgeCount" -> {
                    val count = call.argument<Int>("badgeCount") ?: 0
                    OverlayService.updateBadge(count)
                    result.success(true)
                }
                "minimizeApp" -> {
                    Log.d(TAG, "Minimizing app to background...")
                    moveTaskToBack(true)
                    result.success(true)
                }
                "isOverlayServiceRunning" -> {
                    result.success(OverlayService.isServiceRunning)
                }
                "openPdfFile" -> {
                    val filePath = call.argument<String>("filePath")
                    Log.d(TAG, "[OPEN_PDF] openPdfFile called for path: $filePath")
                    if (filePath != null) {
                        val file = java.io.File(filePath)
                        if (file.exists()) {
                            try {
                                val uri = androidx.core.content.FileProvider.getUriForFile(
                                    this,
                                    "$packageName.fileprovider",
                                    file
                                )
                                Log.d(TAG, "[OPEN_PDF] Generated FileProvider content URI: $uri")
                                val intent = Intent(Intent.ACTION_VIEW).apply {
                                    setDataAndType(uri, "application/pdf")
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                val chooser = Intent.createChooser(intent, "Open PDF Report")
                                startActivity(chooser)
                                result.success(true)
                            } catch (e: Exception) {
                                Log.e(TAG, "[OPEN_PDF_ERROR] Error opening PDF via Intent: ${e.message}", e)
                                result.error("CANNOT_OPEN", "Could not open PDF viewer: ${e.message}", null)
                            }
                        } else {
                            Log.e(TAG, "[OPEN_PDF_ERROR] File not found at path: $filePath")
                            result.error("NOT_FOUND", "PDF file not found at path: $filePath", null)
                        }
                    } else {
                        result.error("INVALID_PATH", "PDF file path is null", null)
                    }
                }
                else -> {
                    result.notImplemented()
                }
            }
        }

        // Process any pending intent that arrived before engine configuration
        intent?.let { handleIntent(it) }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        intent?.let { handleIntent(it) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    private fun handleIntent(intent: Intent) {
        val action = intent.getStringExtra("action") ?: return
        intent.removeExtra("action")
        Log.d(TAG, "MainActivity handling action intent: '$action'")

        when (action) {
            "screen_captured" -> {
                val imagePath = intent.getStringExtra("captured_image_path")
                intent.removeExtra("captured_image_path")
                Log.d(TAG, "Notifying Flutter 'onScreenCaptured' path: $imagePath")
                methodChannel?.invokeMethod("onScreenCaptured", mapOf("imagePath" to imagePath))
            }
            "take_photo" -> {
                Log.d(TAG, "Notifying Flutter 'onTakePhotoRequested'")
                methodChannel?.invokeMethod("onTakePhotoRequested", null)
            }
            "stop_testing" -> {
                Log.d(TAG, "Notifying Flutter 'onStopTestingRequested'")
                methodChannel?.invokeMethod("onStopTestingRequested", null)
            }
            "capture_error" -> {
                val errorMsg = intent.getStringExtra("error_message")
                intent.removeExtra("error_message")
                Log.e(TAG, "Notifying Flutter 'onCaptureError': $errorMsg")
                methodChannel?.invokeMethod("onCaptureError", mapOf("error" to errorMsg))
            }
        }
    }

    private fun checkOverlayPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Settings.canDrawOverlays(this)
        } else {
            true
        }
    }

    private fun requestOverlayPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val intent = Intent(
                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                Uri.parse("package:$packageName")
            )
            startActivity(intent)
        }
    }

    private fun startOverlayService(projectName: String, badgeCount: Int): Boolean {
        return try {
            val intent = Intent(this, OverlayService::class.java).apply {
                putExtra("project_name", projectName)
                putExtra("badge_count", badgeCount)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(intent)
            } else {
                startService(intent)
            }
            Log.d(TAG, "[SERVICE_START] Foreground service start initiated successfully for project '$projectName'")
            true
        } catch (e: Exception) {
            Log.e(TAG, "[SERVICE_START_FAILED] Could not start OverlayService: ${e.message}", e)
            false
        }
    }

    private fun stopOverlayService() {
        val intent = Intent(this, OverlayService::class.java)
        stopService(intent)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_CODE_MEDIA_PROJECTION) {
            if (resultCode == RESULT_OK && data != null) {
                Log.d(TAG, "MediaProjection consent granted by user (resultCode=$resultCode)")
                OverlayService.projectionResultCode = resultCode
                OverlayService.projectionResultData = data
                pendingProjectionResult?.success(true)
            } else {
                Log.e(TAG, "MediaProjection consent denied by user (resultCode=$resultCode)")
                pendingProjectionResult?.success(false)
            }
            pendingProjectionResult = null
        }
    }
}
