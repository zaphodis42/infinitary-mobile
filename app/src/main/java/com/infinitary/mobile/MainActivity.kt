package com.infinitary.mobile

import android.app.Activity
import android.os.Bundle
import android.view.Gravity
import android.widget.TextView

class MainActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val greeting = TextView(this).apply {
            text = "Infinitary Mobile\nAndroid project skeleton"
            textSize = 22f
            gravity = Gravity.CENTER
        }
        setContentView(greeting)
    }
}
