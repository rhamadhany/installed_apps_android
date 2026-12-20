package com.BNeoTech.installed_apps_android

import android.content.Context
import android.content.pm.ApplicationInfo
import android.content.pm.LauncherApps
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.drawable.Drawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.UserHandle
import android.util.Log
import androidx.core.content.pm.PackageInfoCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.cancel
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ConcurrentLinkedQueue
import kotlin.math.max

private const val TAG = "InstalledApps"
private const val ICON_TARGET_PX = 144
private const val ICON_WEBP_QUALITY = 85
private const val ICON_BUFFER_INIT_BYTES = 4096
private val EMPTY_ICON = ByteArray(0)

/** InstalledAppsAndroidPlugin */
class InstalledAppsAndroidPlugin :
    FlutterPlugin,
    MethodCallHandler,
    EventChannel.StreamHandler {
    private lateinit var context: Context
    private var scope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private lateinit var channel: MethodChannel
    private lateinit var eventChannel: EventChannel
    private var eventSink: EventChannel.EventSink? = null
    private var launcherApps: LauncherApps? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    private val packageCallback = object : LauncherApps.Callback() {
        override fun onPackageAdded(
            packageName: String,
            user: UserHandle,
        ) {
            InstalledApps.invalidatePackage(packageName)
            emitPackageEvent("added", packageName)
        }

        override fun onPackageRemoved(
            packageName: String,
            user: UserHandle,
        ) {
            InstalledApps.invalidatePackage(packageName)
            emitPackageEvent("removed", packageName)
        }

        override fun onPackageChanged(
            packageName: String,
            user: UserHandle,
        ) {
            InstalledApps.invalidatePackage(packageName)
            emitPackageEvent("changed", packageName)
        }

        override fun onPackagesAvailable(
            packageNames: Array<out String>,
            user: UserHandle,
            replacing: Boolean,
        ) {
            InstalledApps.invalidatePackages(packageNames)
            val eventType = if (replacing) "changed" else "added"
            for (pkg in packageNames) {
                emitPackageEvent(eventType, pkg)
            }
        }

        override fun onPackagesUnavailable(
            packageNames: Array<out String>,
            user: UserHandle,
            replacing: Boolean,
        ) {
            InstalledApps.invalidatePackages(packageNames)
            if (!replacing) {
                for (pkg in packageNames) {
                    emitPackageEvent("removed", pkg)
                }
            }
        }
    }

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        context = flutterPluginBinding.applicationContext
        if (!scope.isActive) {
            scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        }
        channel = MethodChannel(
            flutterPluginBinding.binaryMessenger,
            "com.BNeoTech.installed_apps_android/channel",
        )
        channel.setMethodCallHandler(this)

        eventChannel = EventChannel(
            flutterPluginBinding.binaryMessenger,
            "com.BNeoTech.installed_apps_android/events",
        )
        eventChannel.setStreamHandler(this)

        registerPackageCallback()
    }

    override fun onMethodCall(
        call: MethodCall,
        result: Result,
    ) {
        when (call.method) {
            "getInstalledApps" -> {
                val includeIcons = call.argument<Boolean>("includeIcons") ?: true
                InstalledApps.getInstalledApps(context, scope, result, includeIcons)
            }

            "getAppsByPackages" -> {
                val packageNames = call.argument<List<String>>("packageNames").orEmpty()
                val includeIcons = call.argument<Boolean>("includeIcons") ?: true
                InstalledApps.getAppsByPackages(context, scope, packageNames, result, includeIcons)
            }

            "clearCache" -> {
                InstalledApps.clearCache()
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }

    override fun onListen(
        arguments: Any?,
        events: EventChannel.EventSink?,
    ) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        unregisterPackageCallback()
        eventChannel.setStreamHandler(null)
        eventSink = null
        channel.setMethodCallHandler(null)
        scope.cancel()
    }

    private fun registerPackageCallback() {
        runCatching {
            val service = context.getSystemService(Context.LAUNCHER_APPS_SERVICE) as? LauncherApps
            if (service != null) {
                service.registerCallback(packageCallback, mainHandler)
                launcherApps = service
            }
        }.onFailure { error ->
            Log.w(TAG, "Unable to register LauncherApps callback: ${error.message}")
        }
    }

    private fun unregisterPackageCallback() {
        val service = launcherApps ?: return
        launcherApps = null
        runCatching {
            service.unregisterCallback(packageCallback)
        }.onFailure { error ->
            Log.w(TAG, "Unable to unregister LauncherApps callback: ${error.message}")
        }
    }

    private fun emitPackageEvent(
        type: String,
        packageName: String,
    ) {
        val sink = eventSink ?: return
        val payload = mapOf(
            "type" to type,
            "packageName" to packageName,
        )
        if (Looper.myLooper() == Looper.getMainLooper()) {
            sink.success(payload)
        } else {
            mainHandler.post { eventSink?.success(payload) }
        }
    }
}

private class CachedAppEntry(
    val lastUpdateTime: Long,
    val metadata: Map<String, Any>,
    val iconBytes: ByteArray?,
    val withoutIconMap: Map<String, Any>,
    val withIconMap: Map<String, Any>?,
)

object InstalledApps {
    private val appCache = ConcurrentHashMap<String, CachedAppEntry>()

    fun clearCache() {
        appCache.clear()
    }

    fun invalidatePackage(packageName: String) {
        appCache.remove(packageName)
    }

    fun invalidatePackages(packageNames: Array<out String>) {
        for (pkg in packageNames) {
            appCache.remove(pkg)
        }
    }

    fun getInstalledApps(
        context: Context,
        scope: CoroutineScope,
        result: Result,
        includeIcons: Boolean = true,
    ) {
        scope.launch {
            val bitmapPool = ConcurrentLinkedQueue<Bitmap>()
            try {
                val pm = context.packageManager
                val packages = withContext(Dispatchers.IO) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        pm.getInstalledPackages(PackageManager.PackageInfoFlags.of(0))
                    } else {
                        @Suppress("DEPRECATION")
                        pm.getInstalledPackages(0)
                    }
                }

                val currentPackages = HashSet<String>(packages.size * 2)
                val resultSlots = arrayOfNulls<Map<String, Any>>(packages.size)
                val misses = ArrayList<Pair<Int, PackageInfo>>()

                for (i in packages.indices) {
                    val pkg = packages[i]
                    val pkgName = pkg.packageName
                    currentPackages.add(pkgName)

                    val cached = appCache[pkgName]
                    if (cached != null && cached.lastUpdateTime == pkg.lastUpdateTime) {
                        if (!includeIcons) {
                            resultSlots[i] = cached.withoutIconMap
                            continue
                        }
                        val withIconMap = cached.withIconMap
                        if (withIconMap != null && cached.iconBytes != null) {
                            resultSlots[i] = withIconMap
                            continue
                        }
                    }
                    misses.add(i to pkg)
                }

                if (misses.isNotEmpty()) {
                    val concurrency = max(2, Runtime.getRuntime().availableProcessors())
                    val semaphore = Semaphore(concurrency)
                    misses.map { (idx, pkg) ->
                        async(Dispatchers.IO) {
                            semaphore.withPermit {
                                resultSlots[idx] = processMiss(pkg, pm, includeIcons, bitmapPool)
                            }
                        }
                    }.awaitAll()
                }

                val results = ArrayList<Map<String, Any>>(packages.size)
                for (entry in resultSlots) {
                    if (entry != null) {
                        results.add(entry)
                    }
                }

                appCache.keys.retainAll(currentPackages)

                withContext(Dispatchers.Main) {
                    result.success(results)
                }
            } catch (e: Exception) {
                Log.e(TAG, "getInstalledApps failed", e)
                withContext(Dispatchers.Main) {
                    result.error("getInstalledAppsFailed", e.message, null)
                }
            } finally {
                while (true) {
                    val bmp = bitmapPool.poll() ?: break
                    if (!bmp.isRecycled) {
                        bmp.recycle()
                    }
                }
            }
        }
    }

    fun getAppsByPackages(
        context: Context,
        scope: CoroutineScope,
        packageNames: List<String>,
        result: Result,
        includeIcons: Boolean = true,
    ) {
        val uniquePackages = LinkedHashSet<String>(packageNames.size)
        for (pkg in packageNames) {
            if (pkg.isNotEmpty()) {
                uniquePackages.add(pkg)
            }
        }
        if (uniquePackages.isEmpty()) {
            result.success(emptyList<Map<String, Any>>())
            return
        }

        scope.launch {
            val bitmapPool = ConcurrentLinkedQueue<Bitmap>()
            try {
                val pm = context.packageManager
                val pkgList = uniquePackages.toList()
                val resultSlots = arrayOfNulls<Map<String, Any>>(pkgList.size)
                val misses = ArrayList<Pair<Int, PackageInfo>>()

                for (i in pkgList.indices) {
                    val pkgName = pkgList[i]
                    val pkgInfo = withContext(Dispatchers.IO) {
                        getPackageInfoCompat(pm, pkgName)
                    } ?: continue

                    val cached = appCache[pkgName]
                    if (cached != null && cached.lastUpdateTime == pkgInfo.lastUpdateTime) {
                        if (!includeIcons) {
                            resultSlots[i] = cached.withoutIconMap
                            continue
                        }
                        val withIconMap = cached.withIconMap
                        if (withIconMap != null && cached.iconBytes != null) {
                            resultSlots[i] = withIconMap
                            continue
                        }
                    }
                    misses.add(i to pkgInfo)
                }

                if (misses.isNotEmpty()) {
                    val concurrency = max(2, Runtime.getRuntime().availableProcessors())
                    val semaphore = Semaphore(concurrency)
                    misses.map { (idx, pkgInfo) ->
                        async(Dispatchers.IO) {
                            semaphore.withPermit {
                                resultSlots[idx] = processMiss(pkgInfo, pm, includeIcons, bitmapPool)
                            }
                        }
                    }.awaitAll()
                }

                val results = ArrayList<Map<String, Any>>(pkgList.size)
                for (entry in resultSlots) {
                    if (entry != null) {
                        results.add(entry)
                    }
                }

                withContext(Dispatchers.Main) {
                    result.success(results)
                }
            } catch (e: Exception) {
                Log.e(TAG, "getAppsByPackages failed", e)
                withContext(Dispatchers.Main) {
                    result.error("getAppsByPackagesFailed", e.message, null)
                }
            } finally {
                while (true) {
                    val bmp = bitmapPool.poll() ?: break
                    if (!bmp.isRecycled) {
                        bmp.recycle()
                    }
                }
            }
        }
    }

    private fun getPackageInfoCompat(
        pm: PackageManager,
        packageName: String,
    ): PackageInfo? =
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(packageName, 0)
            }
        } catch (_: PackageManager.NameNotFoundException) {
            null
        }

    private fun processMiss(
        appInfo: PackageInfo,
        pm: PackageManager,
        includeIcons: Boolean,
        bitmapPool: ConcurrentLinkedQueue<Bitmap>,
    ): Map<String, Any>? =
        try {
            val pkgName = appInfo.packageName
            val lastUpdateTime = appInfo.lastUpdateTime
            val cached = appCache[pkgName]

            val metadata = if (cached != null && cached.lastUpdateTime == lastUpdateTime) {
                cached.metadata
            } else {
                val name = appInfo.applicationInfo?.loadLabel(pm)?.toString() ?: pkgName
                val isSystem = appInfo.applicationInfo?.flags
                    ?.and(ApplicationInfo.FLAG_SYSTEM) != 0

                mapOf<String, Any>(
                    "name" to name,
                    "packageName" to pkgName,
                    "isSystem" to isSystem,
                    "versionName" to (appInfo.versionName ?: ""),
                    "versionCode" to PackageInfoCompat.getLongVersionCode(appInfo),
                    "installTime" to appInfo.firstInstallTime,
                    "lastUpdateTime" to lastUpdateTime,
                )
            }

            val withoutIconMap = if (cached != null && cached.lastUpdateTime == lastUpdateTime) {
                cached.withoutIconMap
            } else {
                metadata + ("icon" to EMPTY_ICON)
            }

            val iconBytes = if (includeIcons) {
                val drawable = runCatching { appInfo.applicationInfo?.loadIcon(pm) }.getOrNull()
                createIconBytes(drawable, bitmapPool)
            } else {
                null
            }

            val withIconMap = iconBytes?.let { metadata + ("icon" to it) }

            appCache[pkgName] = CachedAppEntry(
                lastUpdateTime = lastUpdateTime,
                metadata = metadata,
                iconBytes = iconBytes,
                withoutIconMap = withoutIconMap,
                withIconMap = withIconMap,
            )

            withIconMap ?: withoutIconMap
        } catch (e: Exception) {
            Log.w(TAG, "skip package ${appInfo.packageName}: ${e.message}")
            null
        }

    private fun createIconBytes(
        drawable: Drawable?,
        bitmapPool: ConcurrentLinkedQueue<Bitmap>,
    ): ByteArray {
        if (drawable == null) return EMPTY_ICON
        val pooled = bitmapPool.poll()
        val target = if (pooled != null && !pooled.isRecycled) {
            pooled.eraseColor(Color.TRANSPARENT)
            pooled
        } else {
            Bitmap.createBitmap(
                ICON_TARGET_PX,
                ICON_TARGET_PX,
                Bitmap.Config.ARGB_8888,
            )
        }
        return try {
            val canvas = Canvas(target)
            drawable.setBounds(0, 0, ICON_TARGET_PX, ICON_TARGET_PX)
            drawable.draw(canvas)

            ByteArrayOutputStream(ICON_BUFFER_INIT_BYTES).use { stream ->
                target.compress(iconCompressFormat(), ICON_WEBP_QUALITY, stream)
                stream.toByteArray()
            }
        } catch (e: Exception) {
            Log.w(TAG, "createIconBytes failed: ${e.message}")
            EMPTY_ICON
        } finally {
            if (!target.isRecycled) {
                bitmapPool.offer(target)
            }
        }
    }

    private fun iconCompressFormat(): Bitmap.CompressFormat =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Bitmap.CompressFormat.WEBP_LOSSY
        } else {
            @Suppress("DEPRECATION")
            Bitmap.CompressFormat.WEBP
        }
}
