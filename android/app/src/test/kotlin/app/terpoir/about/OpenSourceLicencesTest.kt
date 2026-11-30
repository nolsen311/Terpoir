// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

package app.terpoir.about

import org.junit.Assert.assertEquals
import org.junit.Test

class OpenSourceLicencesTest {
    private fun notice(section: String, name: String) = Notice(section, name, "1", "MIT", "", "", listOf("text"))

    @Test
    fun sectionsKeepTheirFirstOrder() {
        val sections = OpenSourceLicences.sections(
            listOf(notice("Android libraries", "b"), notice("Data", "z"), notice("Android libraries", "a"), notice("Rust core", "c")),
        )
        assertEquals(listOf("Android libraries", "Data", "Rust core"), sections.map { it.first })
        assertEquals(listOf("b", "a"), sections.first().second.map { it.name })
    }
}
