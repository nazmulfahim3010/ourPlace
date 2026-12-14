package com.ourplace.nest

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity

class MainActivity : FlutterFragmentActivity() {
    companion object {
        // Temporarily false so users/testers can take screenshots and screen recordings.
        // Flip back to true before public store release to enforce FLAG_SECURE.
        private const val ENFORCE_FLAG_SECURE = false
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (ENFORCE_FLAG_SECURE) {
            window.setFlags(
                WindowManager.LayoutParams.FLAG_SECURE,
                WindowManager.LayoutParams.FLAG_SECURE
            )
        }
    }
}
