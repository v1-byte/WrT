package com.frostbyte.identityshield

import android.content.Intent
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.core.app.ActivityScenario
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class LauncherIntegrationTest {
    @Test
    fun mainActivityLaunches() {
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            scenario.onActivity { activity ->
                assertEquals("com.frostbyte.identityshield", activity.packageName)
            }
        }
    }

    @Test
    fun homeIntentIsDiscoverableByAndroid() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val homeIntent = Intent(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_HOME)
            .addCategory(Intent.CATEGORY_DEFAULT)
        val activities = context.packageManager.queryIntentActivities(homeIntent, 0)
        assertTrue(
            "Identity Shield must be listed as a candidate Home app",
            activities.any { it.activityInfo.packageName == context.packageName }
        )
    }
}
