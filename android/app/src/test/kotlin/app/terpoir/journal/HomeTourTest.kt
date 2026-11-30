// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

package app.terpoir.journal

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class HomeTourTest {
    @Test
    fun everyControlIsRingedOnceAndTheLastStepOffersTheSample() {
        val home = TOUR_STEPS.dropLast(1).map { it.target }
        val shelf = PRODUCTS_TOUR_STEPS.map { it.target }
        // Between them the two tours ring every target, each once.
        assertEquals(TourTarget.entries.toSet(), (home + shelf).toSet())
        assertEquals(home.size + shelf.size, (home + shelf).toSet().size)
        assertNull(TOUR_STEPS.last().target)
    }

    @Test
    fun theBubbleSitsOnTheFarSideOfTheRing() {
        assertTrue(bubbleAbove(targetCenterY = 1_800f, screenHeight = 2_400f))
        assertFalse(bubbleAbove(targetCenterY = 300f, screenHeight = 2_400f))
    }

    @Test
    fun theSampleAsksForAProductAndARatingOnly() {
        assertFalse(sampleCanContinue(SampleStep.PRODUCT, product = null, rating = null))
        assertTrue(sampleCanContinue(SampleStep.PRODUCT, product = 0, rating = null))
        assertTrue(sampleCanContinue(SampleStep.EFFECTS, product = 0, rating = null))
        assertFalse(sampleCanContinue(SampleStep.RATING, product = 0, rating = null))
        assertTrue(sampleCanContinue(SampleStep.RATING, product = 0, rating = 4))
    }

    @Test
    fun sampleProductsUseRealMethods() {
        for (p in SAMPLE_PRODUCTS) assertTrue(p.method, hasLabel(p.method))
    }
}
