// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

package app.terpoir.journal

import app.terpoir.core.TagRefData
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class FromWhatYouSaidTest {
    private val sleepy = TagRefData.Builtin("sleepy")
    private val relaxed = TagRefData.Builtin("relaxed")
    private val heard = Heard(
        products = listOf("p1" to "Doozie", "p2" to "pink diesel"),
        effects = listOf(sleepy to "sleepy", relaxed to "relaxed"),
    )

    @Test
    fun offersOnlyWhatIsNeitherInTheEntryNorRefused() {
        val offered = heard.offered(setOf("p2"), setOf(relaxed), setOf(Heard.key("p1")))
        assertEquals(emptyList<Pair<String, String>>(), offered.products)
        assertEquals(listOf(sleepy to "sleepy"), offered.effects)
        assertTrue(heard.offered(setOf("p1", "p2"), setOf(sleepy, relaxed), emptySet()).isEmpty())
    }

    @Test
    fun quotesTheCoresUtf16Spans() {
        val text = "Had half a Doozie 🌿 before bed"
        assertEquals("Doozie", text.quote(11u, 17u))
        // Out-of-range spans are clamped, never thrown.
        assertEquals("bed", text.quote(text.length.toUInt() - 3u, 999u))
        assertEquals("", text.quote(999u, 5u))
    }
}
