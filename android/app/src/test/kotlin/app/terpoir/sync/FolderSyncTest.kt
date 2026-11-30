// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

package app.terpoir.sync

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FolderSyncTest {
    private val own = setOf("a.terpoir", "b.terpoir")

    @Test
    fun writesOnlyWhenSomethingChangedOrOwnFilesAreMissing() {
        // Unchanged, and this device's files are all there: read only.
        assertFalse(mustWrite("f1", "f1", own, own + "other.terpoir"))
        // Changed since the last write.
        assertTrue(mustWrite("f2", "f1", own, own))
        // Never written here (a new folder).
        assertTrue(mustWrite("f1", null, emptySet(), emptySet()))
        assertTrue(mustWrite("f1", "f1", emptySet(), emptySet()))
        // One of this device's files was removed from the folder.
        assertTrue(mustWrite("f1", "f1", own, setOf("a.terpoir")))
    }

    @Test
    fun probesOnlyWhenNothingIsWrittenAndAtMostDaily() {
        val now = 10 * PROBE_EVERY_MS
        // Writing proves the folder takes files.
        assertFalse(mustProbe(writing = true, working = null, lastProbeMs = 0, nowMs = now))
        // Nothing to write: the first sync and after a failure, always.
        assertTrue(mustProbe(writing = false, working = null, lastProbeMs = now, nowMs = now))
        assertTrue(mustProbe(writing = false, working = false, lastProbeMs = now, nowMs = now))
        // While it works, once a day.
        assertFalse(mustProbe(writing = false, working = true, lastProbeMs = now - 1000, nowMs = now))
        assertTrue(mustProbe(writing = false, working = true, lastProbeMs = now - PROBE_EVERY_MS, nowMs = now))
        // A clock set back doesn't stop it for good.
        assertTrue(mustProbe(writing = false, working = true, lastProbeMs = now + 1000, nowMs = now))
    }
}
