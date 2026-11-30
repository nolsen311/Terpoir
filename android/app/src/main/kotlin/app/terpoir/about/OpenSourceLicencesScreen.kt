// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

package app.terpoir.about

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import app.terpoir.R
import app.terpoir.privacy.SettingsGroupTitle
import app.terpoir.privacy.SettingsRow
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Settings, About, "Open-source licences": every bundled third-party
 * component by section, and on tapping one, its licence texts. Read from
 * the lists the build bundles ([OpenSourceLicences]); nothing is fetched,
 * and links are shown as text, never opened.
 */
@Composable
fun OpenSourceLicencesScreen(onClose: () -> Unit) {
    val context = LocalContext.current
    val notices by produceState<List<Notice>?>(null) {
        value = withContext(Dispatchers.IO) { OpenSourceLicences.load(context.assets) }
    }
    var open by remember { mutableStateOf<Notice?>(null) }
    BackHandler(onBack = onClose)
    // Declared later, so it wins: Back from a licence returns to the list.
    BackHandler(enabled = open != null) { open = null }
    val shown = open
    if (shown != null) {
        NoticePage(shown, onBack = { open = null })
        return
    }
    val sections = remember(notices) { OpenSourceLicences.sections(notices.orEmpty()) }
    LazyColumn(contentPadding = PaddingValues(24.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        item { Text(stringResource(R.string.licences_title), style = MaterialTheme.typography.headlineMedium) }
        item { Text(stringResource(R.string.licences_intro), style = MaterialTheme.typography.bodyMedium) }
        for ((section, items) in sections) {
            item(key = "section:$section") {
                Column(modifier = Modifier.padding(top = 16.dp)) { SettingsGroupTitle(section) }
            }
            items(items, key = { "${it.section}:${it.note}:${it.name}:${it.version}" }) { notice ->
                Surface(color = MaterialTheme.colorScheme.surfaceContainer, shape = MaterialTheme.shapes.small) {
                    SettingsRow(title(notice), notice.license, onClick = { open = notice })
                }
            }
        }
        item { TextButton(onClick = onClose) { Text(stringResource(R.string.privacy_close)) } }
    }
}

private fun title(notice: Notice): String =
    if (notice.version.isEmpty()) notice.name else "${notice.name} ${notice.version}"

/** One component: what it is, then each of its licence texts as written. */
@Composable
private fun NoticePage(notice: Notice, onBack: () -> Unit) {
    Column(
        modifier = Modifier.verticalScroll(rememberScrollState()).padding(24.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(title(notice), style = MaterialTheme.typography.headlineSmall)
        Text(stringResource(R.string.licences_licence, notice.license), style = MaterialTheme.typography.bodyMedium)
        if (notice.note.isNotEmpty()) Text(notice.note, style = MaterialTheme.typography.bodyMedium)
        if (notice.url.isNotEmpty()) {
            Text(notice.url, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        for ((i, text) in notice.texts.withIndex()) {
            if (i > 0) HorizontalDivider()
            SelectionContainer {
                Text(
                    text,
                    modifier = Modifier.fillMaxWidth(),
                    style = MaterialTheme.typography.bodySmall,
                    fontFamily = FontFamily.Monospace,
                )
            }
        }
        TextButton(onClick = onBack) { Text(stringResource(R.string.back)) }
    }
}
