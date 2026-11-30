<!-- SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception -->
<!-- Copyright (C) 2026 The Terpoir Authors -->

# Licence texts for Android libraries

Texts the "Open-source licences" screen shows for libraries whose notices
aren't the standard Apache-2.0 text, named in `libraryNoticeTexts` in
`../build.gradle.kts`. Each is copied unchanged from its project.

| File | Library | Source | SHA-256 |
|---|---|---|---|
| `maplibre-native-android-v13.7.1.md` | `org.maplibre.gl:android-sdk-opengl` 13.7.1 | `platform/android/LICENSE.md` in [maplibre/maplibre-native](https://github.com/maplibre/maplibre-native), tag `android-v13.7.1` | `db3cc41e2c79f394a1dddd890c55c263426175029a898d5167820498ddebf152` |
| `maplibre-gestures-android-0.0.4.md` | `org.maplibre.gl:maplibre-android-gestures` 0.0.4 | `LICENSE.md` in [maplibre/maplibre-gestures-android](https://github.com/maplibre/maplibre-gestures-android), tag `0.0.4` | `e82169bcba4d61ddb2d838aa154d153517e227efb07a60668efbcc472b18773f` |
| `libyuv.txt` | libyuv, in `androidx.camera:camera-core` | libyuv's `LICENSE`, read from the GitHub mirror [lemenkov/libyuv](https://github.com/lemenkov/libyuv) (the Chromium and Android source hosts were blocked; see `docs/follow-ups.md`) | `2b2cc1180c7e6988328ad2033b04b80117419db9c4c584918bbb3cfec7e9364f` |

An entry with a version fails the build when the library resolves to
another version, until its text here is replaced with that version's.
