// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

package app.terpoir.journal

import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import app.terpoir.R
import app.terpoir.core.ProductData
import app.terpoir.core.TagRefData
import java.time.Instant
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/*
 * Display names for the core's vocabulary slugs. The lists themselves come
 * from the core (`vocabulary()`); only their translations live here. A slug
 * this version does not know (from a newer app) is shown as is.
 */

private val LABELS: Map<String, Int> = mapOf(
    // Effects
    "relaxed" to R.string.effect_relaxed,
    "euphoric" to R.string.effect_euphoric,
    "focused" to R.string.effect_focused,
    "creative" to R.string.effect_creative,
    "sleepy" to R.string.effect_sleepy,
    "hungry" to R.string.effect_hungry,
    "anxious" to R.string.effect_anxious,
    "paranoid" to R.string.effect_paranoid,
    "dry_mouth" to R.string.effect_dry_mouth,
    "couch_lock" to R.string.effect_couch_lock,
    // Methods
    "smoked" to R.string.method_smoked,
    "vaped_flower" to R.string.method_vaped_flower,
    "vape_cart" to R.string.method_vape_cart,
    "dabbed" to R.string.method_dabbed,
    "edible" to R.string.method_edible,
    "tincture" to R.string.method_tincture,
    "beverage" to R.string.method_beverage,
    "topical" to R.string.method_topical,
    "transdermal" to R.string.method_transdermal,
    // Product subtypes
    "joint" to R.string.subtype_joint,
    "blunt" to R.string.subtype_blunt,
    "infused_pre_roll" to R.string.subtype_infused_pre_roll,
    "mini_pre_rolls" to R.string.subtype_mini_pre_rolls,
    "shatter" to R.string.subtype_shatter,
    "wax" to R.string.subtype_wax,
    "crumble" to R.string.subtype_crumble,
    "live_resin" to R.string.subtype_live_resin,
    "rosin" to R.string.subtype_rosin,
    "bubble_hash" to R.string.subtype_bubble_hash,
    "dry_sift" to R.string.subtype_dry_sift,
    "pressed_hash" to R.string.subtype_pressed_hash,
    "diamonds" to R.string.subtype_diamonds,
    "sauce" to R.string.subtype_sauce,
    "distillate" to R.string.subtype_distillate,
    "rso" to R.string.subtype_rso,
    "cartridge" to R.string.subtype_cartridge,
    "disposable" to R.string.subtype_disposable,
    "all_in_one" to R.string.subtype_all_in_one,
    "pod" to R.string.subtype_pod,
    "gummy" to R.string.subtype_gummy,
    "chocolate" to R.string.subtype_chocolate,
    "baked_good" to R.string.subtype_baked_good,
    "mint" to R.string.subtype_mint,
    "capsule" to R.string.subtype_capsule,
    "soda" to R.string.subtype_soda,
    "seltzer" to R.string.subtype_seltzer,
    "tea_coffee" to R.string.subtype_tea_coffee,
    "shot" to R.string.subtype_shot,
    "balm" to R.string.subtype_balm,
    "patch" to R.string.subtype_patch,
    // Dose units
    "hits" to R.string.unit_hits,
    "bowls" to R.string.unit_bowls,
    "puffs" to R.string.unit_puffs,
    "dabs" to R.string.unit_dabs,
    "mg" to R.string.unit_mg,
    "ml" to R.string.unit_ml,
    // Forms (vape_cart, edible, tincture, beverage and topical share the
    // method names above)
    "flower" to R.string.form_flower,
    "pre_roll" to R.string.form_pre_roll,
    "concentrate" to R.string.form_concentrate,
    // Label units
    "percent" to R.string.label_percent,
    "mg_per_unit" to R.string.label_mg_per_unit,
    "mg_total" to R.string.label_mg_total,
    // Strain types
    "indica" to R.string.strain_indica,
    "sativa" to R.string.strain_sativa,
    "hybrid" to R.string.strain_hybrid,
    "dominant" to R.string.level_dominant,
    "secondary" to R.string.level_secondary,
    "trace" to R.string.level_trace,
    "cbn" to R.string.cannabinoid_cbn,
    "cbg" to R.string.cannabinoid_cbg,
    "thca" to R.string.cannabinoid_thca,
    "cbdv" to R.string.cannabinoid_cbdv,
    // Intentions
    "sleep" to R.string.intention_sleep,
    "relax" to R.string.intention_relax,
    "create" to R.string.intention_create,
    "relief" to R.string.intention_relief,
    // Terpenes
    "myrcene" to R.string.terpene_myrcene,
    "limonene" to R.string.terpene_limonene,
    "caryophyllene" to R.string.terpene_caryophyllene,
    "linalool" to R.string.terpene_linalool,
    "alpha_pinene" to R.string.terpene_alpha_pinene,
    "beta_pinene" to R.string.terpene_beta_pinene,
    "humulene" to R.string.terpene_humulene,
    "terpinolene" to R.string.terpene_terpinolene,
    "ocimene" to R.string.terpene_ocimene,
    "bisabolol" to R.string.terpene_bisabolol,
    "nerolidol" to R.string.terpene_nerolidol,
    "terpineol" to R.string.terpene_terpineol,
    // Flavors
    "citrus" to R.string.flavor_citrus,
    "berry" to R.string.flavor_berry,
    "sweet" to R.string.flavor_sweet,
    "earthy" to R.string.flavor_earthy,
    "pine" to R.string.flavor_pine,
    "diesel" to R.string.flavor_diesel,
    "skunk" to R.string.flavor_skunk,
    "spicy" to R.string.flavor_spicy,
    "herbal" to R.string.flavor_herbal,
    "floral" to R.string.flavor_floral,
    "woody" to R.string.flavor_woody,
    "minty" to R.string.flavor_minty,
    // Moods
    "happy" to R.string.mood_happy,
    "calm" to R.string.mood_calm,
    "content" to R.string.mood_content,
    "energetic" to R.string.mood_energetic,
    "stressed" to R.string.mood_stressed,
    "irritable" to R.string.mood_irritable,
    "sad" to R.string.mood_sad,
    "tired" to R.string.mood_tired,
    // Targeted symptoms; "sleep" shares the intention's label.
    "pain" to R.string.symptom_pain,
    "anxiety" to R.string.symptom_anxiety,
    "appetite" to R.string.symptom_appetite,
    "nausea" to R.string.symptom_nausea,
    "focus" to R.string.symptom_focus,
    // Spot purposes
    "blaze" to R.string.purpose_blaze,
    "munch" to R.string.purpose_munch,
    "re_up" to R.string.purpose_re_up,
    "chill" to R.string.purpose_chill,
    // Scanned code kinds
    "barcode" to R.string.code_barcode,
    "qr" to R.string.code_qr,
    "package_tag" to R.string.code_package_tag,
    // Social
    "solo" to R.string.social_solo,
    "with_others" to R.string.social_with_others,
)

/** The display name of a vocabulary slug. */
@Composable
fun label(slug: String): String = LABELS[slug]?.let { stringResource(it) } ?: slug.replace('_', ' ')

/** Whether this version has a written label for [slug]. */
internal fun hasLabel(slug: String): Boolean = slug in LABELS

/** The display name of an effect: built-in by slug, custom by its tag's name. */
@Composable
fun tagLabel(tag: TagRefData, customNames: Map<String, String>): String = when (tag) {
    is TagRefData.Builtin -> label(tag.slug)
    is TagRefData.Custom -> customNames[tag.id] ?: stringResource(R.string.effect_unknown_custom)
}

/** "Sat, Oct 11, 2026, 8:40 PM" in the time zone the session was logged in. */
fun formatWhen(unixMs: Long, utcOffsetMin: Short): String =
    DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM, FormatStyle.SHORT)
        .format(Instant.ofEpochMilli(unixMs).atOffset(ZoneOffset.ofTotalSeconds(utcOffsetMin * 60)))

/**
 * How a product is named in running text (the timeline, receipts' linked
 * lines, shares): its brand, then its own name ("Fire Bros Block Berry
 * Cart"), so the name needn't repeat the brand. A name that already starts
 * with the brand is shown as it is. Pickers use [productPicks] instead.
 */
fun productLabel(name: String, brand: String?): String = productLabel(name, brand, emptyList())

/**
 * [productLabel], for a product that may have no name of its own (names are
 * optional, maintainer 2026-10-15): its strains stand in for the name.
 */
fun productLabel(name: String, brand: String?, strains: List<String>): String {
    val n = name.trim().ifEmpty { strains.filter { it.isNotBlank() }.joinToString(" / ") }
    val b = brand?.trim().orEmpty()
    return when {
        b.isEmpty() -> n
        n.isEmpty() -> b
        n.startsWith(b, ignoreCase = true) -> n
        else -> "$b $n"
    }
}

/**
 * How a product shows in the catalog: [title] with [brand] in the opposite
 * corner, and below them [detail] with [potency] at the other end. Empty
 * parts are left out.
 */
data class ProductTitle(val title: String, val brand: String, val detail: String, val potency: String)

/**
 * A product's catalog card (maintainer, 2026-10-15 and 22): its strains as
 * the title and its brand in the corner; below, its type and own name, and
 * its [potency]. With no strain, its own name is the title; with neither,
 * its brand, then its type.
 */
fun productTitle(name: String, strains: List<String>, brand: String?, form: String?, potency: List<String> = emptyList()): ProductTitle {
    val ownName = name.trim()
    val strainText = strains.filter { it.isNotBlank() }.joinToString(" / ")
    val b = brand?.trim().orEmpty()
    val f = form?.trim().orEmpty()
    val title = strainText.ifEmpty { ownName }.ifEmpty { b }.ifEmpty { f }
    val detail = listOf(f, ownName).filter { it.isNotEmpty() && it != title }.distinct().joinToString(" · ")
    return ProductTitle(title, b.takeIf { it != title }.orEmpty(), detail, potency.joinToString(" · "))
}

/**
 * The names a product's card is built from, as "What I track" shows them
 * (hidden brands and strains are left out): strain, brand and custom
 * subtype names by ID.
 */
data class ProductNames(
    val strains: Map<String, String> = emptyMap(),
    val brands: Map<String, String> = emptyMap(),
    val subtypes: Map<String, String> = emptyMap(),
)

/** A product's kind on its card: its subtype ("Bubble hash") says more than its type ("Concentrate"). */
@Composable
fun productKind(product: ProductData, names: ProductNames): String? = when (val st = product.subtype) {
    is TagRefData.Builtin -> label(st.slug)
    is TagRefData.Custom -> names.subtypes[st.id]
    null -> null
} ?: product.form?.let { label(it) }

/** A product's catalog card ([productTitle]) from its [names]. */
@Composable
fun productCard(product: ProductData, names: ProductNames, potency: List<String> = emptyList()): ProductTitle =
    productTitle(
        product.name,
        product.strains.mapNotNull(names.strains::get),
        product.brand?.let(names.brands::get),
        productKind(product, names),
        potency,
    )

/**
 * A product to pick (maintainer, 2026-11-13): named as its card on the
 * Products page names it, [title] (its strains), with its brand and kind
 * in [detail], so the same product looks the same in both places.
 */
data class ProductPick(val id: String, val title: String, val detail: String) {
    /** On one line, for a picker's closed field. */
    val line: String get() = listOf(title, detail).filter { it.isNotEmpty() }.joinToString(" · ")
}

/** [products] to pick from, in the Products page's order (by card title). */
@Composable
fun productPicks(products: List<Entry<ProductData>>, names: ProductNames): List<ProductPick> =
    picksOf(products.map { it.id to productCard(it.data, names) })

/** Picks from products' cards (ID, card), in the Products page's order; ties by brand and kind. */
fun picksOf(cards: List<Pair<String, ProductTitle>>): List<ProductPick> =
    cards.map { (id, card) ->
        ProductPick(id, card.title, listOf(card.brand, card.detail).filter { it.isNotEmpty() }.joinToString(" · "))
    }.sortedWith(compareBy({ it.title.lowercase() }, { it.detail.lowercase() }))
