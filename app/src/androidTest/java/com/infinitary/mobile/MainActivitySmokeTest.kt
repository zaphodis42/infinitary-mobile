package com.infinitary.mobile

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.test.InstrumentationTestCase
import android.view.View
import android.view.ViewGroup
import android.widget.TextView

class MainActivitySmokeTest : InstrumentationTestCase() {
    fun testRequestedPlaceholderLaunchWithoutNetworkPermission() {
        val appInstrumentation = instrumentation
        val targetContext = appInstrumentation.targetContext
        val launchIntent = targetContext.packageManager.getLaunchIntentForPackage(targetContext.packageName)
        assertNotNull("The installed app must expose a launcher intent", launchIntent)
        val activity = appInstrumentation.startActivitySync(
            launchIntent!!.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        try {
            var greetingView: TextView? = null
            runTestOnUiThread {
                val content = activity.findViewById<ViewGroup>(android.R.id.content)
                greetingView = content.getChildAt(0) as? TextView
            }
            assertNotNull("The placeholder greeting must be present", greetingView)
            val visibleGreeting = greetingView!!
            assertTrue(
                "The placeholder greeting should be visible",
                visibleGreeting.isShown && visibleGreeting.visibility == View.VISIBLE,
            )
            assertEquals(
                "The placeholder text should appear",
                "Infinitary Mobile\nAndroid project skeleton",
                visibleGreeting.text.toString(),
            )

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
            runTestOnUiThread { activity.finish() }
        }
    }
}
