<!-- SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception -->
<!-- Copyright (C) 2026 The Terpoir Authors -->

# Licence texts for the iOS app's Swift packages

Texts that `../notices.toml` names for the "Open-source licences" screen,
because the packages don't carry them in a form the build can read. Each
is copied unchanged from its project.

| File | Source | SHA-256 |
|---|---|---|
| `maplibre-native-ios-v7.0.0.md` | `platform/ios/LICENSE.md` in [maplibre/maplibre-native](https://github.com/maplibre/maplibre-native), tag `ios-v7.0.0` | `88adc1c42d7b0656580d8f42d81fc0f6ec1ab12417b68c7d3a20598d9bbcea19` |

When a package's pin changes in `../project.yml`, the build fails until the
text here is replaced with the new version's and `pin` in
`../notices.toml` is updated.
