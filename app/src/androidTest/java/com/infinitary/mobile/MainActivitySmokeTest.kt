package com.infinitary.mobile

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Rect
import android.view.ViewGroup
import android.view.ViewTreeObserver
import android.widget.TextView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class MainActivitySmokeTest {
    @Test
    fun testRequestedPlaceholderLaunchWithoutNetworkPermission() {
        val appInstrumentation = InstrumentationRegistry.getInstrumentation()
        val targetContext = appInstrumentation.targetContext
        val launchIntent = targetContext.packageManager.getLaunchIntentForPackage(targetContext.packageName)
        assertNotNull("The installed app must expose a launcher intent", launchIntent)
        val activity = appInstrumentation.startActivitySync(
            launchIntent!!.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        try {
            val layoutCompleted = CountDownLatch(1)
            var layoutFailure: AssertionError? = null
            appInstrumentation.runOnMainSync {
                val content = activity.findViewById<ViewGroup>(android.R.id.content)
                val greeting = content.getChildAt(0) as? TextView
                if (greeting == null) {
                    layoutFailure = AssertionError("The placeholder greeting must be present")
                    layoutCompleted.countDown()
                } else {
                    val verifyGreeting = {
                        try {
                            val visibleBounds = Rect()
                            val hasVisibleRegion =
                                greeting.isShown && greeting.getGlobalVisibleRect(visibleBounds) &&
                                    visibleBounds.width() > 0 && visibleBounds.height() > 0
                            assertTrue("The placeholder greeting must have visible bounds", hasVisibleRegion)
                            assertEquals(
                                "The placeholder text should appear",
                                "Infinitary Mobile\nAndroid project skeleton",
                                greeting.text.toString(),
                            )
                        } catch (failure: AssertionError) {
                            layoutFailure = failure
                        } finally {
                            layoutCompleted.countDown()
                        }
                    }
                    if (greeting.isLaidOut) {
                        verifyGreeting()
                    } else {
                        val treeObserver = greeting.viewTreeObserver
                        val layoutListener = object : ViewTreeObserver.OnGlobalLayoutListener {
                            override fun onGlobalLayout() {
                                if (!greeting.isLaidOut) return
                                if (treeObserver.isAlive) {
                                    treeObserver.removeOnGlobalLayoutListener(this)
                                }
                                verifyGreeting()
                            }
                        }
                        treeObserver.addOnGlobalLayoutListener(layoutListener)
                    }
                }
            }
            assertTrue(
                "The placeholder greeting did not finish layout",
                layoutCompleted.await(5, TimeUnit.SECONDS),
            )
            layoutFailure?.let { throw it }

            @Suppress("DEPRECATION")
            val packageInfo = targetContext.packageManager.getPackageInfo(
                targetContext.packageName,
                PackageManager.GET_PERMISSIONS,
            )
            assertFalse(
                "The app must not request Internet access",
                packageInfo.requestedPermissions.orEmpty().contains(Manifest.permission.INTERNET),
            )
        } finally {
            appInstrumentation.runOnMainSync { activity.finish() }
        }
    }
}
