package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Tombol AI melayang: ada di luar WRT, tidak ada di dalam WRT, dan ikut AI on/off. Di luar WRT hanya ada satu
 * pintu, AICC: ketuk → PIN → chat, tanpa tab Kopilot.
 */
class DockRuleTest {
    @Test fun visibleOutsideWrtWhenAiOn() {
        assertTrue(DockRule.visible(aiEnabled = true, appInForeground = false))
    }

    @Test fun capsuleOnlyShownOutsideWrt() {
        assertTrue(DockRule.capsuleVisible(appInForeground = false))
        assertFalse(DockRule.capsuleVisible(appInForeground = true))
    }

    @Test fun hiddenInsideWrt() {
        assertFalse(DockRule.visible(aiEnabled = true, appInForeground = true))
    }

    @Test fun hiddenWhenAiOffEverywhere() {
        assertFalse(DockRule.visible(aiEnabled = false, appInForeground = false))
        assertFalse(DockRule.visible(aiEnabled = false, appInForeground = true))
    }

    @Test fun kopilotTabHiddenOutsideWrtShownInside() {
        assertFalse(DockRule.kopilotTabVisible(appInForeground = false))
        assertTrue(DockRule.kopilotTabVisible(appInForeground = true))
    }

    @Test fun tapOnFreshSessionAsksPinFirst() {
        assertEquals(
            DockRule.Tap.ASK_PIN,
            DockRule.tap(drawerShowing = false, chatShowing = false, sessionOpen = false)
        )
    }

    @Test fun tapWhilePinOrSettingsOrChatShowingCloses() {
        assertEquals(DockRule.Tap.CLOSE, DockRule.tap(drawerShowing = true, chatShowing = false, sessionOpen = false))
        assertEquals(DockRule.Tap.CLOSE, DockRule.tap(drawerShowing = true, chatShowing = false, sessionOpen = true))
        assertEquals(DockRule.Tap.CLOSE, DockRule.tap(drawerShowing = false, chatShowing = true, sessionOpen = true))
    }

    @Test fun tapGoesStraightToChatOnlyWhenSessionAlreadyUnlocked() {
        assertEquals(
            DockRule.Tap.OPEN_CHAT,
            DockRule.tap(drawerShowing = false, chatShowing = false, sessionOpen = true)
        )
    }

    @Test fun closingEndsTheSessionSoNextTapAsksPinAgain() {
        // Ketuk saat chat terbuka = tutup (CLOSE); setelah ditutup sesi berakhir, jadi ketukan berikutnya ASK_PIN.
        assertEquals(DockRule.Tap.CLOSE, DockRule.tap(drawerShowing = false, chatShowing = true, sessionOpen = true))
        assertEquals(DockRule.Tap.ASK_PIN, DockRule.tap(drawerShowing = false, chatShowing = false, sessionOpen = false))
    }
}
