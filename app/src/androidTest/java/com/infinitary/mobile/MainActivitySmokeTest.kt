package com.infinitary.mobile

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.test.InstrumentationTestCase
import android.view.ViewGroup
import android.widget.TextView

class MainActivitySmokeTest : InstrumentationTestCase() {
    fun testRequestedPlaceholderLaunchWithoutNetworkPermission() {
        val appInstrumentation = instrumentation
        val targetContext = appInstrumentation.targetContext
        val activity = appInstrumentation.startActivitySync(
            Intent(targetContext, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        ) as MainActivity
        try {
            var displayedText: String? = null
            runTestOnUiThread {
                val content = activity.findViewById<ViewGroup>(android.R.id.content)
                displayedText = (content.getChildAt(0) as? TextView)?.text?.toString()
            }
            assertEquals(
                "The placeholder text should appear",
                "Infinitary Mobile\nAndroid project skeleton",
                displayedText,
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
