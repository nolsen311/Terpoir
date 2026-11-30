// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

package app.terpoir.about

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** The generated licence lists ship in the app, with the notices the licences ask for. */
@RunWith(AndroidJUnit4::class)
class OpenSourceLicencesTest {
    private val notices = OpenSourceLicences.load(InstrumentationRegistry.getInstrumentation().targetContext.assets)

    private fun named(note: String) = notices.single { it.note == note || it.name == note }

    @Test
    fun everyComponentHasALicenceText() {
        assertTrue(notices.size > 100)
        assertTrue(notices.all { it.texts.isNotEmpty() && it.texts.all(String::isNotBlank) })
    }

    @Test
    fun theMapCarriesItsBsdNotice() {
        val mapLibre = named("org.maplibre.gl:android-sdk-opengl")
        assertTrue(mapLibre.texts.single().contains("Copyright (c) 2021 MapLibre contributors"))
        assertTrue(mapLibre.texts.single().contains("Redistributions in binary form must reproduce"))
    }

    @Test
    fun theCoreAndTheBundledDataAreListed() {
        assertTrue(notices.any { it.section == "Rust core" && it.name == "rusqlite" })
        assertTrue(notices.any { it.section == "Rust core" && it.name == "sqlcipher-src" && it.texts.any { t -> t.contains("ZETETIC LLC") } })
        assertTrue(named("Kushy cannabis dataset (strain catalog)").texts.single().contains("Copyright (c) 2016-present, Kushy."))
        assertTrue(notices.any { it.section == "Fonts" && it.name == "Fraunces" })
    }
}
