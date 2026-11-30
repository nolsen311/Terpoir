// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

package app.terpoir.about

import android.content.res.AssetManager
import org.json.JSONObject

/** One bundled third-party component and its licence texts. */
data class Notice(
    val section: String,
    val name: String,
    val version: String,
    val license: String,
    val url: String,
    val note: String,
    val texts: List<String>,
)

/**
 * The third-party components the app bundles, with their licence texts
 * (docs/design-decisions.md, "Open-source licences"). The build generates
 * the list from the dependency manifests into the assets' `notices/`
 * directory (app/build.gradle.kts, "Open-source licences"): the Android
 * libraries, and the Rust core's crates with everything else bundled.
 * Nothing is fetched.
 */
object OpenSourceLicences {
    /** The assets directory the build writes the lists to. */
    const val DIR = "notices"

    /** Every list in the assets, in file name order. */
    fun load(assets: AssetManager): List<Notice> =
        assets.list(DIR).orEmpty().filter { it.endsWith(".json") }.sorted().flatMap { file ->
            parse(assets.open("$DIR/$file").bufferedReader().use { it.readText() })
        }

    /** One generated list (format 1): components that point into a table of texts. */
    fun parse(json: String): List<Notice> {
        val root = JSONObject(json)
        require(root.getInt("format") == 1) { "Unknown notices format" }
        val table = root.getJSONArray("texts")
        val texts = (0 until table.length()).map { table.getString(it) }
        val components = root.getJSONArray("components")
        return (0 until components.length()).map { i ->
            val c = components.getJSONObject(i)
            val own = c.getJSONArray("texts")
            Notice(
                section = c.getString("section"),
                name = c.getString("name"),
                version = c.optString("version"),
                license = c.getString("license"),
                url = c.optString("url"),
                note = c.optString("note"),
                texts = (0 until own.length()).map { texts[own.getInt(it)] },
            )
        }
    }

    /** The notices by section, sections in the order they first appear. */
    fun sections(notices: List<Notice>): List<Pair<String, List<Notice>>> =
        notices.groupBy { it.section }.toList()
}
