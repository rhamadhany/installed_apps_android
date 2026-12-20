package com.BNeoTech.installed_apps_android

import android.content.Context
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.os.Build
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.test.runTest
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.ArgumentCaptor
import org.mockito.Mockito
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [33])
internal class InstalledAppsAndroidPluginTest {
    private lateinit var testScope: CoroutineScope

    @Before
    fun setUp() {
        InstalledApps.clearCache()
        testScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    }

    @After
    fun tearDown() {
        testScope.cancel()
    }

    private fun buildPackageInfo(
        pkg: String,
        label: String,
        isSystem: Boolean,
        versionName: String? = "1.0.0",
        versionCode: Long = 10L,
        throwOnIcon: Boolean = false,
        nullAppInfo: Boolean = false,
    ): PackageInfo {
        val info = PackageInfo().apply {
            packageName = pkg
            this.versionName = versionName
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                longVersionCode = versionCode
            } else {
                @Suppress("DEPRECATION")
                this.versionCode = versionCode.toInt()
            }
            firstInstallTime = 1700000000000L
            lastUpdateTime = 1700000100000L
        }
        if (!nullAppInfo) {
            val appInfo = Mockito.spy(
                ApplicationInfo().apply {
                    packageName = pkg
                    flags = if (isSystem) ApplicationInfo.FLAG_SYSTEM else 0
                },
            )
            Mockito.doReturn(label).`when`(appInfo).loadLabel(Mockito.any(PackageManager::class.java))
            if (throwOnIcon) {
                Mockito.doThrow(RuntimeException("Broken APK icon"))
                    .`when`(appInfo)
                    .loadIcon(Mockito.any(PackageManager::class.java))
            } else {
                Mockito.doReturn(ColorDrawable(Color.BLUE))
                    .`when`(appInfo)
                    .loadIcon(Mockito.any(PackageManager::class.java))
            }
            info.applicationInfo = appInfo
        }
        return info
    }

    private fun mockContextWithPackages(packages: List<PackageInfo>): Context {
        val pm = Mockito.mock(PackageManager::class.java)
        Mockito.`when`(pm.getInstalledPackages(Mockito.any(PackageManager.PackageInfoFlags::class.java)))
            .thenReturn(packages)
        @Suppress("DEPRECATION")
        Mockito.`when`(pm.getInstalledPackages(Mockito.anyInt()))
            .thenReturn(packages)

        val context = Mockito.mock(Context::class.java)
        Mockito.`when`(context.packageManager).thenReturn(pm)
        return context
    }

    private fun awaitMainLooperResult(latch: CountDownLatch, timeoutSeconds: Long = 10) {
        val deadline = System.currentTimeMillis() + TimeUnit.SECONDS.toMillis(timeoutSeconds)
        while (latch.count > 0 && System.currentTimeMillis() < deadline) {
            shadowOf(Looper.getMainLooper()).idle()
            if (latch.count > 0) {
                Thread.sleep(10)
            }
        }
        assertEquals(0L, latch.count, "Timed out waiting for MethodChannel.Result on main thread")
    }

    @Test
    fun onMethodCall_unknownMethod_returnsNotImplemented() {
        val plugin = InstalledAppsAndroidPlugin()
        val mockResult = Mockito.mock(MethodChannel.Result::class.java)

        plugin.onMethodCall(MethodCall("unknownMethod", null), mockResult)

        Mockito.verify(mockResult).notImplemented()
    }

    @Test
    fun lifecycle_stressAttachDetachCycles_doNotCrash() {
        val plugin = InstalledAppsAndroidPlugin()
        val binding = Mockito.mock(FlutterPlugin.FlutterPluginBinding::class.java)
        val messenger = Mockito.mock(BinaryMessenger::class.java)
        val appContext = mockContextWithPackages(emptyList())

        Mockito.`when`(binding.applicationContext).thenReturn(appContext)
        Mockito.`when`(binding.binaryMessenger).thenReturn(messenger)

        repeat(20) {
            plugin.onAttachedToEngine(binding)
            plugin.onDetachedFromEngine(binding)
        }
    }

    @Test
    fun getInstalledApps_emptyList_returnsEmptyListOnMainThread() = runTest {
        val context = mockContextWithPackages(emptyList())
        val latch = CountDownLatch(1)
        val result = Mockito.mock(MethodChannel.Result::class.java)
        Mockito.doAnswer {
            latch.countDown()
            null
        }.`when`(result).success(Mockito.any())

        InstalledApps.getInstalledApps(context, testScope, result)
        awaitMainLooperResult(latch)

        val captor = ArgumentCaptor.forClass(Any::class.java)
        Mockito.verify(result).success(captor.capture())
        val payload = captor.value as List<*>
        assertTrue(payload.isEmpty())
    }

    @Test
    fun getInstalledApps_stress300PackagesWithFaultyEntries_succeeds() = runTest {
        val packages = (0 until 300).map { i ->
            buildPackageInfo(
                pkg = "com.stress.pkg$i",
                label = "Stress App $i",
                isSystem = i % 3 == 0,
                versionName = if (i % 7 == 0) null else "1.$i",
                versionCode = 100L + i,
                throwOnIcon = i % 11 == 0,
                nullAppInfo = i % 29 == 0,
            )
        }
        val context = mockContextWithPackages(packages)
        val latch = CountDownLatch(1)
        val result = Mockito.mock(MethodChannel.Result::class.java)
        Mockito.doAnswer {
            latch.countDown()
            null
        }.`when`(result).success(Mockito.any())

        InstalledApps.getInstalledApps(context, testScope, result)
        awaitMainLooperResult(latch, timeoutSeconds = 20)

        val captor = ArgumentCaptor.forClass(Any::class.java)
        Mockito.verify(result).success(captor.capture())
        @Suppress("UNCHECKED_CAST")
        val payload = captor.value as List<Map<String, Any>>
        assertEquals(300, payload.size)

        val sample = payload.first()
        assertEquals("com.stress.pkg0", sample["packageName"])
        assertNotNull(sample["icon"])
        assertTrue(sample["isSystem"] is Boolean)
    }

    @Test
    fun getInstalledApps_concurrent10Calls_eachRepliesExactlyOnce() = runTest {
        val packages = (0 until 20).map { i ->
            buildPackageInfo(
                pkg = "com.concurrent.pkg$i",
                label = "App $i",
                isSystem = i % 2 == 0,
            )
        }
        val context = mockContextWithPackages(packages)
        val callCount = 10
        val latch = CountDownLatch(callCount)
        val replyCounter = AtomicInteger(0)

        val results = (0 until callCount).map {
            Mockito.mock(MethodChannel.Result::class.java).also { mock ->
                Mockito.doAnswer {
                    replyCounter.incrementAndGet()
                    latch.countDown()
                    null
                }.`when`(mock).success(Mockito.any())
            }
        }

        results.forEach { InstalledApps.getInstalledApps(context, testScope, it) }
        awaitMainLooperResult(latch, timeoutSeconds = 20)

        assertEquals(callCount, replyCounter.get())
        results.forEach { Mockito.verify(it, Mockito.times(1)).success(Mockito.any()) }
    }

    @Test
    fun getInstalledApps_packageManagerThrows_returnsError() = runTest {
        val pm = Mockito.mock(PackageManager::class.java)
        Mockito.`when`(pm.getInstalledPackages(Mockito.any(PackageManager.PackageInfoFlags::class.java)))
            .thenThrow(SecurityException("PM denied"))
        val context = Mockito.mock(Context::class.java)
        Mockito.`when`(context.packageManager).thenReturn(pm)

        val latch = CountDownLatch(1)
        val result = Mockito.mock(MethodChannel.Result::class.java)
        Mockito.doAnswer {
            latch.countDown()
            null
        }.`when`(result).error(Mockito.anyString(), Mockito.any(), Mockito.any())

        InstalledApps.getInstalledApps(context, testScope, result)
        awaitMainLooperResult(latch)

        Mockito.verify(result).error(
            Mockito.eq("getInstalledAppsFailed"),
            Mockito.eq("PM denied"),
            Mockito.isNull(),
        )
    }

    @Test
    fun getInstalledApps_warmCacheHit_skipsRepeatedLoadIcon() = runTest {
        val pkg = buildPackageInfo(
            pkg = "com.cache.hit",
            label = "Cached App",
            isSystem = false,
        )
        val appInfoSpy = pkg.applicationInfo!!
        val context = mockContextWithPackages(listOf(pkg))

        repeat(2) {
            val latch = CountDownLatch(1)
            val result = Mockito.mock(MethodChannel.Result::class.java)
            Mockito.doAnswer {
                latch.countDown()
                null
            }.`when`(result).success(Mockito.any())

            InstalledApps.getInstalledApps(context, testScope, result, includeIcons = true)
            awaitMainLooperResult(latch)
        }

        Mockito.verify(appInfoSpy, Mockito.times(1)).loadIcon(Mockito.any(PackageManager::class.java))
    }

    @Test
    fun getInstalledApps_includeIconsFalse_neverCallsLoadIcon() = runTest {
        val pkg = buildPackageInfo(
            pkg = "com.noicon.pkg",
            label = "Meta Only",
            isSystem = false,
        )
        val appInfoSpy = pkg.applicationInfo!!
        val context = mockContextWithPackages(listOf(pkg))

        val latch = CountDownLatch(1)
        val result = Mockito.mock(MethodChannel.Result::class.java)
        Mockito.doAnswer {
            latch.countDown()
            null
        }.`when`(result).success(Mockito.any())

        InstalledApps.getInstalledApps(context, testScope, result, includeIcons = false)
        awaitMainLooperResult(latch)

        val captor = ArgumentCaptor.forClass(Any::class.java)
        Mockito.verify(result).success(captor.capture())
        @Suppress("UNCHECKED_CAST")
        val payload = captor.value as List<Map<String, Any>>
        assertEquals(1, payload.size)
        assertEquals(0, (payload.first()["icon"] as ByteArray).size)
        Mockito.verify(appInfoSpy, Mockito.never()).loadIcon(Mockito.any(PackageManager::class.java))
    }

    @Test
    fun invalidatePackage_forcesIconReloadForThatPackageOnly() = runTest {
        val pkgA = buildPackageInfo(pkg = "com.cache.a", label = "App A", isSystem = false)
        val pkgB = buildPackageInfo(pkg = "com.cache.b", label = "App B", isSystem = false)
        val spyA = pkgA.applicationInfo!!
        val spyB = pkgB.applicationInfo!!
        val context = mockContextWithPackages(listOf(pkgA, pkgB))

        // First scan populates cache for both.
        run {
            val latch = CountDownLatch(1)
            val result = Mockito.mock(MethodChannel.Result::class.java)
            Mockito.doAnswer { latch.countDown(); null }.`when`(result).success(Mockito.any())
            InstalledApps.getInstalledApps(context, testScope, result, includeIcons = true)
            awaitMainLooperResult(latch)
        }

        // Invalidate only pkgA.
        InstalledApps.invalidatePackage("com.cache.a")

        // Second scan must reload only pkgA, keeping pkgB cached.
        run {
            val latch = CountDownLatch(1)
            val result = Mockito.mock(MethodChannel.Result::class.java)
            Mockito.doAnswer { latch.countDown(); null }.`when`(result).success(Mockito.any())
            InstalledApps.getInstalledApps(context, testScope, result, includeIcons = true)
            awaitMainLooperResult(latch)
        }

        Mockito.verify(spyA, Mockito.times(2)).loadIcon(Mockito.any(PackageManager::class.java))
        Mockito.verify(spyB, Mockito.times(1)).loadIcon(Mockito.any(PackageManager::class.java))
    }

    @Test
    fun getAppsByPackages_skipsMissingUsesCacheAndSkipsGetInstalledPackages() = runTest {
        val pkgA = buildPackageInfo(pkg = "com.target.a", label = "Target A", isSystem = false)
        val spyA = pkgA.applicationInfo!!
        val pm = Mockito.mock(PackageManager::class.java)
        Mockito.`when`(pm.getPackageInfo(Mockito.eq("com.target.a"), Mockito.any(PackageManager.PackageInfoFlags::class.java)))
            .thenReturn(pkgA)
        Mockito.`when`(pm.getPackageInfo(Mockito.eq("com.missing.app"), Mockito.any(PackageManager.PackageInfoFlags::class.java)))
            .thenThrow(PackageManager.NameNotFoundException("not installed"))

        val context = Mockito.mock(Context::class.java)
        Mockito.`when`(context.packageManager).thenReturn(pm)

        repeat(2) {
            val latch = CountDownLatch(1)
            val result = Mockito.mock(MethodChannel.Result::class.java)
            Mockito.doAnswer { latch.countDown(); null }.`when`(result).success(Mockito.any())

            InstalledApps.getAppsByPackages(
                context = context,
                scope = testScope,
                packageNames = listOf("com.target.a", "com.missing.app", "com.target.a", ""),
                result = result,
                includeIcons = true,
            )
            awaitMainLooperResult(latch)

            val captor = ArgumentCaptor.forClass(Any::class.java)
            Mockito.verify(result).success(captor.capture())
            @Suppress("UNCHECKED_CAST")
            val payload = captor.value as List<Map<String, Any>>
            assertEquals(1, payload.size)
            assertEquals("com.target.a", payload.first()["packageName"])
        }

        Mockito.verify(pm, Mockito.never()).getInstalledPackages(Mockito.any(PackageManager.PackageInfoFlags::class.java))
        Mockito.verify(spyA, Mockito.times(1)).loadIcon(Mockito.any(PackageManager::class.java))
    }
}
