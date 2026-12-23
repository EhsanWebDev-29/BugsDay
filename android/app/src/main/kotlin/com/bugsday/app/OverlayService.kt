package com.bugsday.app

import android.app.ActivityOptions
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.app.NotificationCompat
import java.io.File
import java.io.FileOutputStream
import kotlin.math.hypot
import kotlin.math.max

class OverlayService : Service() {

    companion object {
        const val TAG = "BugsDayCapture"
        const val CHANNEL_ID = "bugsday_overlay_channel"
        const val NOTIFICATION_ID = 1001

        var projectionResultCode: Int = 0
        var projectionResultData: Intent? = null
        var currentBadgeCount: Int = 0
        var activeProjectName: String = "Project"
        var isServiceRunning: Boolean = false

        private var instance: OverlayService? = null

        fun updateBadge(count: Int) {
            currentBadgeCount = count
            instance?.updateBadgeUI()
        }

        fun stopSelfService(context: Context) {
            val intent = Intent(context, OverlayService::class.java)
            context.stopService(intent)
        }
    }

    private lateinit var windowManager: WindowManager
    private var floatingContainer: FrameLayout? = null
    private var menuCard: LinearLayout? = null
    private var badgeView: TextView? = null

    private var initialX: Int = 0
    private var initialY: Int = 0
    private var initialTouchX: Float = 0f
    private var initialTouchY: Float = 0f
    private var isDragging: Boolean = false

    private var layoutParams: WindowManager.LayoutParams? = null

    // Persistent projection resources for the entire testing session
    private var activeMediaProjection: MediaProjection? = null
    private var activeVirtualDisplay: VirtualDisplay? = null
    private var activeImageReader: ImageReader? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager
        createNotificationChannel()
        startForegroundServiceNotification()
        setupOverlayUI()
        Log.d(TAG, "1. OverlayService created & running as Foreground Service")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        intent?.let {
            if (it.hasExtra("project_name")) {
                activeProjectName = it.getStringExtra("project_name") ?: "Project"
            }
            if (it.hasExtra("badge_count")) {
                currentBadgeCount = it.getIntExtra("badge_count", 0)
                updateBadgeUI()
            }
        }
        // Try initializing persistent projection as soon as service starts
        setupPersistentProjection()
        return START_STICKY
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "BugsDay Foreground Service",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "BugsDay active testing session floating overlay"
            }
            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(channel)
        }
    }

    private fun startForegroundServiceNotification() {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_NEW_TASK
        }
        val pendingIntent = PendingIntent.getActivity(
            this, 0, openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification: Notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("BugsDay Active")
            .setContentText("Tap to open. Testing: $activeProjectName")
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val serviceType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            } else {
                0
            }
            if (serviceType != 0) {
                startForeground(NOTIFICATION_ID, notification, serviceType)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        isServiceRunning = true
        Log.d(TAG, "[SERVICE_READY] OverlayService startForeground completed cleanly.")
    }

    private fun setupOverlayUI() {
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        layoutParams = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = 100
            y = 300
        }

        floatingContainer = FrameLayout(this).apply {
            clipChildren = false
            clipToPadding = false
        }

        // 1. Floating Circular Button (56dp) with Soft Red Spotlight Glow
        val buttonSize = (56 * resources.displayMetrics.density).toInt()
        val glowMargin = (22 * resources.displayMetrics.density).toInt()

        val buttonView = FrameLayout(this).apply {
            clipChildren = false
            clipToPadding = false
            elevation = 12f
        }

        val buttonParams = FrameLayout.LayoutParams(buttonSize, buttonSize).apply {
            setMargins(glowMargin, glowMargin, glowMargin, glowMargin)
        }
        buttonView.layoutParams = buttonParams

        // Soft Red Spotlight Glow View (100dp) behind icon
        val glowSize = (100 * resources.displayMetrics.density).toInt()
        val glowView = ImageView(this).apply {
            setImageResource(R.drawable.bg_ladybug_glow)
            isClickable = false
            isFocusable = false
        }
        val glowParams = FrameLayout.LayoutParams(glowSize, glowSize).apply {
            gravity = Gravity.CENTER
        }
        buttonView.addView(glowView, glowParams)

        // Icon inside button (50dp)
        val iconView = ImageView(this).apply {
            setImageResource(R.drawable.ic_ladybug)
        }
        val iconParams = FrameLayout.LayoutParams(
            (50 * resources.displayMetrics.density).toInt(),
            (50 * resources.displayMetrics.density).toInt()
        ).apply {
            gravity = Gravity.CENTER
        }
        buttonView.addView(iconView, iconParams)

        // 2. Red Badge Count
        badgeView = TextView(this).apply {
            val badgeShape = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#D32F2F")) // Red
            }
            background = badgeShape
            setTextColor(Color.WHITE)
            textSize = 11f
            gravity = Gravity.CENTER
            visibility = View.GONE
        }

        val badgeSize = (22 * resources.displayMetrics.density).toInt()
        val badgeParams = FrameLayout.LayoutParams(badgeSize, badgeSize).apply {
            gravity = Gravity.TOP or Gravity.END
            topMargin = (-4 * resources.displayMetrics.density).toInt()
            marginEnd = (-4 * resources.displayMetrics.density).toInt()
        }
        buttonView.addView(badgeView, badgeParams)

        floatingContainer?.addView(buttonView)
        updateBadgeUI()

        // 3. Menu Card Layout
        menuCard = createMenuCardUI()
        menuCard?.visibility = View.GONE
        floatingContainer?.addView(menuCard)

        // Drag & Tap Listener on Floating Button
        buttonView.setOnTouchListener { _, event ->
            val lp = layoutParams ?: return@setOnTouchListener false
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    initialX = lp.x
                    initialY = lp.y
                    initialTouchX = event.rawX
                    initialTouchY = event.rawY
                    isDragging = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - initialTouchX
                    val dy = event.rawY - initialTouchY
                    if (hypot(dx.toDouble(), dy.toDouble()) > 10 * resources.displayMetrics.density) {
                        isDragging = true
                    }
                    if (isDragging) {
                        lp.x = initialX + dx.toInt()
                        lp.y = initialY + dy.toInt()
                        windowManager.updateViewLayout(floatingContainer, lp)
                    }
                    true
                }
                MotionEvent.ACTION_UP -> {
                    if (!isDragging) {
                        toggleMenu()
                    } else {
                        snapToEdge()
                    }
                    true
                }
                else -> false
            }
        }

        windowManager.addView(floatingContainer, layoutParams)
    }

    private fun updateBadgeUI() {
        badgeView?.post {
            if (currentBadgeCount > 0) {
                badgeView?.text = currentBadgeCount.toString()
                badgeView?.visibility = View.VISIBLE
            } else {
                badgeView?.visibility = View.GONE
            }
        }
    }

    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        snapToEdge()
    }

    private fun snapToEdge() {
        val lp = layoutParams ?: return
        val displayMetrics = resources.displayMetrics
        val screenWidth = displayMetrics.widthPixels
        val middle = screenWidth / 2

        lp.x = if (lp.x + (56 * displayMetrics.density / 2) < middle) 16 else screenWidth - (72 * displayMetrics.density).toInt()
        windowManager.updateViewLayout(floatingContainer, lp)
    }

    private fun toggleMenu() {
        if (menuCard?.visibility == View.VISIBLE) {
            menuCard?.visibility = View.GONE
        } else {
            menuCard?.visibility = View.VISIBLE
        }
    }

    private fun createMenuCardUI(): LinearLayout {
        val density = resources.displayMetrics.density
        val menu = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            val shape = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = 16 * density
                setColor(Color.WHITE)
                setStroke((1 * density).toInt(), Color.parseColor("#E0E0E0"))
            }
            background = shape
            elevation = 16f
            setPadding((12 * density).toInt(), (8 * density).toInt(), (12 * density).toInt(), (8 * density).toInt())
        }

        val menuParams = FrameLayout.LayoutParams(
            (220 * density).toInt(),
            FrameLayout.LayoutParams.WRAP_CONTENT
        ).apply {
            topMargin = (64 * density).toInt()
            gravity = Gravity.TOP or Gravity.START
        }
        menu.layoutParams = menuParams

        // Option 1: Capture Screen
        val optionCapture = createMenuItem(
            iconRes = android.R.drawable.ic_menu_camera,
            text = "Capture Screen / Screenshot",
            textColor = Color.parseColor("#2E312D")
        ) {
            Log.d(TAG, "[CAPTURE_EVENT] 'Capture Screen' option tapped in floating menu")
            menuCard?.visibility = View.GONE
            captureScreen()
        }
        menu.addView(optionCapture)

        // Divider
        menu.addView(createDivider())

        // Option 2: Take Photo
        val optionPhoto = createMenuItem(
            iconRes = android.R.drawable.ic_menu_camera,
            text = "Take Photo / Camera",
            textColor = Color.parseColor("#2E312D")
        ) {
            Log.d(TAG, "[CAMERA_EVENT] 'Take Photo' option tapped in floating menu")
            menuCard?.visibility = View.GONE
            triggerTakePhoto()
        }
        menu.addView(optionPhoto)

        // Divider
        menu.addView(createDivider())

        // Option 3: Stop Testing
        val optionStop = createMenuItem(
            iconRes = android.R.drawable.ic_menu_close_clear_cancel,
            text = "Stop Testing",
            textColor = Color.parseColor("#D32F2F")
        ) {
            Log.d(TAG, "[STOP_EVENT] 'Stop Testing' option tapped by user in floating menu")
            menuCard?.visibility = View.GONE
            triggerStopTesting()
        }
        menu.addView(optionStop)

        return menu
    }

    private fun createMenuItem(iconRes: Int, text: String, textColor: Int, onClick: () -> Unit): LinearLayout {
        val density = resources.displayMetrics.density
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding((8 * density).toInt(), (12 * density).toInt(), (8 * density).toInt(), (12 * density).toInt())
            setOnClickListener { onClick() }
        }

        val iconView = ImageView(this).apply {
            setImageResource(iconRes)
            setColorFilter(textColor)
        }
        val iconParams = LinearLayout.LayoutParams((20 * density).toInt(), (20 * density).toInt())
        row.addView(iconView, iconParams)

        val textView = TextView(this).apply {
            this.text = text
            setTextColor(textColor)
            textSize = 13f
            setPadding((10 * density).toInt(), 0, 0, 0)
        }
        val textParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        )
        row.addView(textView, textParams)

        return row
    }

    private fun createDivider(): View {
        val density = resources.displayMetrics.density
        return View(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                (1 * density).toInt()
            )
            setBackgroundColor(Color.parseColor("#EEEEEE"))
        }
    }

    /// Initializes 1 persistent MediaProjection, 1 ImageReader, and 1 VirtualDisplay for the whole session
    private fun setupPersistentProjection(): Boolean {
        if (activeMediaProjection != null && activeVirtualDisplay != null && activeImageReader != null) {
            Log.d(TAG, "[PROJECTION_SETUP] Persistent MediaProjection, VirtualDisplay & ImageReader are active & ready.")
            return true
        }

        Log.d(TAG, "[PROJECTION_SETUP] Initializing persistent MediaProjection session...")
        if (projectionResultCode == 0 || projectionResultData == null) {
            Log.e(TAG, "[PROJECTION_SETUP_FAIL] projectionResultCode or intent data is missing")
            return false
        }

        try {
            val mpManager = getSystemService(MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
            val mp = mpManager.getMediaProjection(projectionResultCode, projectionResultData!!)
            if (mp == null) {
                Log.e(TAG, "[PROJECTION_SETUP_FAIL] MediaProjectionManager returned null")
                projectionResultData = null
                projectionResultCode = 0
                notifyCaptureError("Screen capture permission expire ho gayi. Testing dobara start karo.")
                stopSelf()
                return false
            }

            mp.registerCallback(object : MediaProjection.Callback() {
                override fun onStop() {
                    Log.d(TAG, "[PROJECTION_CALLBACK] MediaProjection onStop triggered")
                    cleanupProjection()
                }
            }, Handler(Looper.getMainLooper()))
            activeMediaProjection = mp

            val metrics = resources.displayMetrics
            val width = metrics.widthPixels
            val height = metrics.heightPixels
            val density = metrics.densityDpi

            val reader = ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 2)
            activeImageReader = reader

            val vd = mp.createVirtualDisplay(
                "BugsDayCapture",
                width, height, density,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                reader.surface, null, null
            )

            if (vd == null) {
                Log.e(TAG, "[PROJECTION_SETUP_FAIL] createVirtualDisplay returned null")
                projectionResultData = null
                projectionResultCode = 0
                cleanupProjection()
                notifyCaptureError("Screen capture permission expire ho gayi. Testing dobara start karo.")
                stopSelf()
                return false
            }
            activeVirtualDisplay = vd

            Log.d(TAG, "[PROJECTION_SETUP_SUCCESS] Persistent VirtualDisplay created (${width}x${height} @ ${density}dpi)")
            return true
        } catch (e: Exception) {
            Log.e(TAG, "[PROJECTION_SETUP_FAIL] Exception during setup: ${e.message}", e)
            projectionResultData = null
            projectionResultCode = 0
            cleanupProjection()
            notifyCaptureError("Screen capture permission expire ho gayi. Testing dobara start karo.")
            stopSelf()
            return false
        }
    }

    private fun captureScreen() {
        Log.d(TAG, "[CAPTURE_START] Initiating screen capture from persistent VirtualDisplay...")
        floatingContainer?.visibility = View.INVISIBLE

        Handler(Looper.getMainLooper()).postDelayed({
            try {
                if (!setupPersistentProjection()) {
                    Log.e(TAG, "[CAPTURE_FAIL] Persistent projection setup failed")
                    floatingContainer?.visibility = View.VISIBLE
                    notifyCaptureError("Screen capture permission expire ho gayi. Testing dobara start karo.")
                    return@postDelayed
                }

                val reader = activeImageReader
                if (reader == null) {
                    Log.e(TAG, "[CAPTURE_FAIL] ImageReader is null")
                    floatingContainer?.visibility = View.VISIBLE
                    notifyCaptureError("ImageReader unavailable")
                    return@postDelayed
                }

                Log.d(TAG, "[CAPTURE_FRAME] Acquiring latest frame from persistent ImageReader...")
                val image = reader.acquireLatestImage()

                if (image == null) {
                    Log.e(TAG, "[CAPTURE_FAIL] acquireLatestImage() returned null frame")
                    floatingContainer?.visibility = View.VISIBLE
                    notifyCaptureError("Frame not ready. Please try again.")
                    return@postDelayed
                }

                Log.d(TAG, "[CAPTURE_FRAME_OK] Image frame acquired (${image.width}x${image.height}, format=${image.format})")

                val metrics = resources.displayMetrics
                val width = metrics.widthPixels
                val height = metrics.heightPixels

                val planes = image.planes
                val buffer = planes[0].buffer
                val pixelStride = planes[0].pixelStride
                val rowStride = planes[0].rowStride
                val rowPadding = rowStride - pixelStride * width

                val rawBitmap = Bitmap.createBitmap(
                    width + rowPadding / pixelStride,
                    height,
                    Bitmap.Config.ARGB_8888
                )
                rawBitmap.copyPixelsFromBuffer(buffer)
                val cleanBitmap = Bitmap.createBitmap(rawBitmap, 0, 0, width, height)
                
                // Always close the acquired image frame immediately!
                image.close()

                Log.d(TAG, "[CAPTURE_BITMAP_OK] Bitmap constructed cleanly (${cleanBitmap.width}x${cleanBitmap.height})")

                // Downscale bitmap if max side > 1440
                val maxSide = max(cleanBitmap.width, cleanBitmap.height)
                val finalBitmap = if (maxSide > 1440) {
                    val scale = 1440.0f / maxSide
                    Bitmap.createScaledBitmap(
                        cleanBitmap,
                        (cleanBitmap.width * scale).toInt(),
                        (cleanBitmap.height * scale).toInt(),
                        true
                    )
                } else {
                    cleanBitmap
                }

                // Save JPEG quality 80 to internal app files
                val screenshotsDir = File(filesDir, "screenshots").apply { if (!exists()) mkdirs() }
                val file = File(screenshotsDir, "bug_capture_${System.currentTimeMillis()}.jpg")
                FileOutputStream(file).use { out ->
                    finalBitmap.compress(Bitmap.CompressFormat.JPEG, 80, out)
                }

                Log.d(TAG, "[CAPTURE_SAVE_OK] Screenshot saved to ${file.absolutePath} (${file.length()} bytes)")

                floatingContainer?.visibility = View.VISIBLE
                onCaptureSuccess(file.absolutePath)

            } catch (e: Exception) {
                Log.e(TAG, "[CAPTURE_EXCEPTION] Exception in captureScreen: ${e.message}", e)
                floatingContainer?.visibility = View.VISIBLE
                notifyCaptureError("Screen capture error: ${e.message}")
            }
        }, 100)
    }

    private fun launchActivity(targetClass: Class<*>, action: String, extras: Map<String, String> = emptyMap()) {
        Log.d(TAG, "[FOREGROUND_LAUNCH] Launching ${targetClass.simpleName} with action='$action', extras=$extras")
        val intent = Intent(this, targetClass).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra("action", action)
            putExtra("project_name", activeProjectName)
            putExtra("badge_count", currentBadgeCount)
            extras.forEach { (key, value) -> putExtra(key, value) }
        }

        val pendingIntent = PendingIntent.getActivity(
            this,
            (System.currentTimeMillis() % 10000).toInt(),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val options = ActivityOptions.makeBasic().apply {
                    pendingIntentBackgroundActivityStartMode = ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
                }.toBundle()
                pendingIntent.send(this, 0, intent, null, null, null, options)
            } else {
                pendingIntent.send()
            }
        } catch (e: Exception) {
            Log.e(TAG, "[FOREGROUND_LAUNCH_FALLBACK] Exception sending PendingIntent: ${e.message}")
            startActivity(intent)
        }
    }

    private fun onCaptureSuccess(imagePath: String) {
        launchActivity(MainActivity::class.java, "screen_captured", mapOf("captured_image_path" to imagePath))
    }

    private fun notifyCaptureError(error: String) {
        Log.e(TAG, "[CAPTURE_ERROR_NOTIFY] Error during capture: $error")
        launchActivity(MainActivity::class.java, "capture_error", mapOf("error_message" to error))
    }

    private fun triggerTakePhoto() {
        launchActivity(MainActivity::class.java, "take_photo")
    }

    /// User explicitly clicked "Stop Testing" -> Cleanup VirtualDisplay, ImageReader, MediaProjection & Floating View together
    private fun triggerStopTesting() {
        Log.d(TAG, "[STOP_TESTING] User explicitly tapped 'Stop Testing'. Cleaning up all resources...")

        // 1. Remove floating overlay view
        floatingContainer?.let {
            try {
                windowManager.removeView(it)
            } catch (e: Exception) {
                Log.e(TAG, "Error removing floatingContainer view: ${e.message}")
            }
            floatingContainer = null
        }

        // 2. Clean up VirtualDisplay, ImageReader & MediaProjection together
        cleanupProjection()

        // 3. Stop foreground notification
        stopForeground(STOP_FOREGROUND_REMOVE)

        // 4. Bring MainActivity to foreground
        launchActivity(MainActivity::class.java, "stop_testing")

        // 5. Stop service
        stopSelf()
    }

    private fun cleanupProjection() {
        Log.d(TAG, "[CLEANUP_PROJECTION] Cleaning up active VirtualDisplay, ImageReader & MediaProjection...")
        try {
            activeVirtualDisplay?.release()
        } catch (e: Exception) {
            Log.e(TAG, "Error releasing VirtualDisplay: ${e.message}")
        }
        activeVirtualDisplay = null

        try {
            activeImageReader?.close()
        } catch (e: Exception) {
            Log.e(TAG, "Error closing ImageReader: ${e.message}")
        }
        activeImageReader = null

        try {
            activeMediaProjection?.stop()
        } catch (e: Exception) {
            Log.e(TAG, "Error stopping MediaProjection: ${e.message}")
        }
        activeMediaProjection = null
    }

    override fun onDestroy() {
        super.onDestroy()
        Log.d(TAG, "[SERVICE_DESTROY] OverlayService onDestroy called")
        isServiceRunning = false
        instance = null

        cleanupProjection()
    }
}
