// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

package app.terpoir.journal

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedCard
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import app.terpoir.R
import app.terpoir.core.Vocabulary

/** A made-up product for the sample session; never a record in the journal. */
data class SampleProduct(@StringRes val name: Int, @StringRes val detail: Int, val method: String)

/** The sample session's products: made-up names, so no real brand appears. */
val SAMPLE_PRODUCTS = listOf(
    SampleProduct(R.string.sample_product_flower, R.string.sample_product_flower_detail, "vaped_flower"),
    SampleProduct(R.string.sample_product_edible, R.string.sample_product_edible_detail, "edible"),
    SampleProduct(R.string.sample_product_cart, R.string.sample_product_cart_detail, "vape_cart"),
)

/** The sample session's steps, in order. */
enum class SampleStep { PRODUCT, EFFECTS, RATING, DONE }

/** Whether Next is allowed: a product must be picked, and a rating given. */
fun sampleCanContinue(step: SampleStep, product: Int?, rating: Int?): Boolean = when (step) {
    SampleStep.PRODUCT -> product != null
    SampleStep.RATING -> rating != null
    else -> true
}

/**
 * A pretend session, offered at the end of the home tour (prototype B's
 * flow inside option C): pick a sample product, tap effects, pick a face,
 * and see how the journal would show it. Nothing is saved, and every step
 * can be skipped.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SampleSession(vocab: Vocabulary, onDone: () -> Unit) {
    var step by rememberSaveable { mutableStateOf(SampleStep.PRODUCT) }
    var product by rememberSaveable { mutableStateOf<Int?>(null) }
    var effects by remember { mutableStateOf(emptySet<String>()) }
    var rating by rememberSaveable { mutableStateOf<Int?>(null) }
    val chosen = product?.let { SAMPLE_PRODUCTS[it] }
    EditorScaffold(title = stringResource(R.string.sample_title), onClose = onDone, onSave = null) {
        Text(
            stringResource(R.string.sample_not_saved),
            style = MaterialTheme.typography.labelLarge,
            color = MaterialTheme.colorScheme.onTertiaryContainer,
            modifier = Modifier
                .padding(bottom = 4.dp),
        )
        when (step) {
            SampleStep.PRODUCT -> {
                SectionTitle(stringResource(R.string.sample_pick_title))
                Text(stringResource(R.string.sample_pick_hint), style = MaterialTheme.typography.bodyMedium)
                SAMPLE_PRODUCTS.forEachIndexed { i, p ->
                    val selected = product == i
                    val colors = if (selected) {
                        CardDefaults.outlinedCardColors(containerColor = MaterialTheme.colorScheme.primaryContainer)
                    } else {
                        CardDefaults.outlinedCardColors()
                    }
                    OutlinedCard(onClick = { product = i }, colors = colors, modifier = Modifier.fillMaxWidth()) {
                        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(stringResource(p.name), style = MaterialTheme.typography.titleMedium)
                            Text(stringResource(p.detail), style = MaterialTheme.typography.bodySmall)
                        }
                    }
                }
            }
            SampleStep.EFFECTS -> {
                SectionTitle(stringResource(R.string.sample_effects_title))
                Text(stringResource(R.string.sample_effects_hint), style = MaterialTheme.typography.bodyMedium)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    for (effect in vocab.coreEffects) {
                        FilterChip(
                            selected = effect in effects,
                            onClick = { effects = if (effect in effects) effects - effect else effects + effect },
                            label = { Text(label(effect)) },
                        )
                    }
                }
            }
            SampleStep.RATING -> {
                SectionTitle(stringResource(R.string.sample_rating_title))
                Text(stringResource(R.string.sample_rating_hint), style = MaterialTheme.typography.bodyMedium)
                RatingStepper(rating) { rating = it }
            }
            SampleStep.DONE -> {
                SectionTitle(stringResource(R.string.sample_done_title))
                Text(stringResource(R.string.sample_done_hint), style = MaterialTheme.typography.bodyMedium)
                Card(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                            chosen?.let { Text(stringResource(it.name), style = MaterialTheme.typography.titleMedium) }
                            rating?.let { Text(ratingFace(it), style = MaterialTheme.typography.titleLarge) }
                        }
                        chosen?.let { Text(label(it.method), style = MaterialTheme.typography.bodySmall) }
                        if (effects.isNotEmpty()) {
                            Text(
                                vocab.coreEffects.filter { it in effects }.map { label(it) }.joinToString(", "),
                                style = MaterialTheme.typography.bodyMedium,
                            )
                        }
                    }
                }
            }
        }
        Row(
            Modifier.fillMaxWidth().padding(top = 8.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (step != SampleStep.DONE) {
                TextButton(onClick = onDone) { Text(stringResource(R.string.tour_skip)) }
                Button(
                    onClick = { step = SampleStep.entries[step.ordinal + 1] },
                    enabled = sampleCanContinue(step, product, rating),
                ) { Text(stringResource(R.string.tour_next)) }
            } else {
                Text(stringResource(R.string.sample_step, SampleStep.entries.size, SampleStep.entries.size), style = MaterialTheme.typography.labelMedium)
                Button(onClick = onDone) { Text(stringResource(R.string.sample_start)) }
            }
        }
    }
}
