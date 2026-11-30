// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

//! Lists the third-party code the apps bundle, with its licence texts, for
//! their "Open-source licences" screens (docs/design-decisions.md,
//! "Open-source licences"). Run at build time; never shipped.
//!
//! The list comes from the dependency manifests, not a hand-kept copy:
//!
//! - **The Rust core:** every crate `terpoir-ffi` links for the given
//!   targets (`cargo tree`, normal dependencies, no proc macros, the same
//!   features as `cargo build -p terpoir-ffi`), plus the build dependencies
//!   that compile vendored C into it (OpenSSL, SQLCipher). Each crate's own
//!   licence files; a crate that ships none gets the standard text of its
//!   licence from `licenses/`, and the tool fails if there is none there.
//! - **Extras** (`--extra`, TOML): bundled things no package manager
//!   describes, such as the strain catalog's data. An extra with `spm` is a
//!   Swift package, kept only when `--spm` (the iOS `project.yml`) names it;
//!   a Swift package there without an extra fails the tool, so a new one
//!   can't ship without its notice.
//!
//! ```sh
//! cargo run -p terpoir-notices -- --target aarch64-linux-android \
//!     --extra notices.toml --out notices-core.json
//! ```
//!
//! The output is deterministic (sorted, no paths or dates), so reproducible
//! builds stay reproducible:
//! `{"format":1,"components":[{"section","name","version","license","url","note","texts":[i…]}],"texts":["…"]}`.

use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode};

use serde::{Deserialize, Serialize};

/// The section the core's crates are listed under.
const RUST_SECTION: &str = "Rust core";

/// Build dependencies whose vendored C code is compiled into the core, with
/// the licence files of that code (inside the crate) and a note for the
/// screen.
const VENDORED: &[(&str, &[&str], &str)] = &[
    ("openssl-src", &["openssl/LICENSE.txt"], "Includes OpenSSL"),
    // SQLCipher and SQLite (public domain); libtomcrypt, also in the crate,
    // is only compiled for wasm32.
    (
        "sqlcipher-src",
        &["sqlcipher/LICENSE-sqlcipher"],
        "Includes SQLCipher and SQLite",
    ),
];

/// File names (upper-cased prefixes) taken as a crate's licence files.
const LICENCE_FILES: &[&str] = &[
    "LICENSE",
    "LICENCE",
    "COPYING",
    "COPYRIGHT",
    "NOTICE",
    "UNLICENSE",
];

fn main() -> ExitCode {
    match run(std::env::args().skip(1).collect()) {
        Ok(()) => ExitCode::SUCCESS,
        Err(message) => {
            #[allow(clippy::print_stderr)] // A build tool reporting why it failed.
            {
                eprintln!("terpoir-notices: {message}");
            }
            ExitCode::FAILURE
        }
    }
}

/// The command line.
#[derive(Default)]
struct Args {
    targets: Vec<String>,
    extras: Vec<PathBuf>,
    spm: Option<PathBuf>,
    out: Option<PathBuf>,
}

fn parse_args(args: Vec<String>) -> Result<Args, String> {
    let mut parsed = Args::default();
    let mut args = args.into_iter();
    while let Some(flag) = args.next() {
        let mut value = || args.next().ok_or_else(|| format!("{flag} needs a value"));
        match flag.as_str() {
            "--target" => parsed.targets.push(value()?),
            "--extra" => parsed.extras.push(value()?.into()),
            "--spm" => parsed.spm = Some(value()?.into()),
            "--out" => parsed.out = Some(value()?.into()),
            other => return Err(format!("unknown argument {other}")),
        }
    }
    if parsed.targets.is_empty() {
        return Err("give at least one --target".into());
    }
    Ok(parsed)
}

fn run(args: Vec<String>) -> Result<(), String> {
    let args = parse_args(args)?;
    let out = args.out.clone().ok_or("give --out")?;
    let packages = match &args.spm {
        Some(project) => swift_packages(
            &std::fs::read_to_string(project).map_err(|e| format!("{}: {e}", project.display()))?,
        ),
        None => BTreeMap::new(),
    };
    let mut notices = Notices::default();
    let mut described = BTreeSet::new();
    for extra in &args.extras {
        described.extend(add_extras(&mut notices, extra, &packages)?);
    }
    check_packages(&packages, &described)?;
    add_crates(&mut notices, &args.targets)?;
    let json = serde_json::to_string(&notices.finish()).map_err(|e| e.to_string())?;
    std::fs::write(&out, json + "\n").map_err(|e| format!("{}: {e}", out.display()))
}

// --- Output ----------------------------------------------------------------

/// One bundled component, as the apps show it.
#[derive(Serialize, Clone, PartialEq, Eq, PartialOrd, Ord)]
struct Component {
    section: String,
    name: String,
    version: String,
    license: String,
    #[serde(skip_serializing_if = "String::is_empty")]
    url: String,
    #[serde(skip_serializing_if = "String::is_empty")]
    note: String,
    /// Indexes into [Output::texts].
    texts: Vec<usize>,
}

#[derive(Serialize)]
struct Output {
    format: u32,
    components: Vec<Component>,
    texts: Vec<String>,
}

/// Components with their texts, before the texts are numbered.
#[derive(Default)]
struct Notices {
    components: Vec<(Component, Vec<String>)>,
}

impl Notices {
    fn add(&mut self, component: Component, texts: Vec<String>) {
        self.components.push((component, texts));
    }

    /// Sorts the components (extras' sections first, in file order; the
    /// core's crates last, by name) and stores each distinct text once.
    fn finish(self) -> Output {
        let mut order: Vec<String> = Vec::new();
        for (c, _) in &self.components {
            if c.section != RUST_SECTION && !order.contains(&c.section) {
                order.push(c.section.clone());
            }
        }
        order.push(RUST_SECTION.into());
        let rank = |s: &str| order.iter().position(|o| o == s).unwrap_or(order.len());
        let mut components = self.components;
        components.sort_by(|(a, _), (b, _)| {
            (rank(&a.section), a.name.to_lowercase(), &a.version).cmp(&(
                rank(&b.section),
                b.name.to_lowercase(),
                &b.version,
            ))
        });
        let mut texts: Vec<String> = Vec::new();
        let mut index: HashMap<String, usize> = HashMap::new();
        let components = components
            .into_iter()
            .map(|(mut component, own)| {
                component.texts = own
                    .into_iter()
                    .map(|text| {
                        *index.entry(text.clone()).or_insert_with(|| {
                            texts.push(text);
                            texts.len() - 1
                        })
                    })
                    .collect();
                component
            })
            .collect();
        Output {
            format: 1,
            components,
            texts,
        }
    }
}

/// A licence text as shown: Unix line ends, no trailing spaces, no blank
/// lines at either end.
fn normalize(text: &str) -> String {
    let lines: Vec<&str> = text
        .lines()
        .map(|l| l.trim_end_matches(['\r', ' ', '\t']))
        .collect();
    let start = lines.iter().position(|l| !l.is_empty()).unwrap_or(0);
    let end = lines
        .iter()
        .rposition(|l| !l.is_empty())
        .map_or(0, |i| i + 1);
    lines.get(start..end).unwrap_or_default().join("\n")
}

fn read_text(path: &Path) -> Result<String, String> {
    let bytes = std::fs::read(path).map_err(|e| format!("{}: {e}", path.display()))?;
    // A few licence files are Latin-1; show them rather than fail.
    Ok(normalize(&String::from_utf8_lossy(&bytes)))
}

// --- Extras ----------------------------------------------------------------

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ExtrasFile {
    component: Vec<Extra>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Extra {
    section: String,
    name: String,
    #[serde(default)]
    version: String,
    license: String,
    #[serde(default)]
    url: String,
    #[serde(default)]
    note: String,
    /// Licence files, relative to the TOML file.
    files: Vec<String>,
    /// A Swift package's URL: listed only when `--spm` names it.
    #[serde(default)]
    spm: Option<String>,
    /// How `--spm` must pin that package (its version or commit), so a
    /// change of version can't ship the old version's texts.
    #[serde(default)]
    pin: Option<String>,
}

/// Every Swift package in the project needs an extra that describes it,
/// so a new one can't ship without its notice.
fn check_packages(
    packages: &BTreeMap<String, String>,
    described: &BTreeSet<String>,
) -> Result<(), String> {
    match packages.keys().find(|url| !described.contains(*url)) {
        Some(url) => Err(format!(
            "the Swift package {url} has no notice: add it to ios/notices.toml"
        )),
        None => Ok(()),
    }
}

/// Adds one extras file's components (those with `spm` only when
/// `packages` has them) and returns the Swift packages it describes.
fn add_extras(
    notices: &mut Notices,
    file: &Path,
    packages: &BTreeMap<String, String>,
) -> Result<Vec<String>, String> {
    let source = std::fs::read_to_string(file).map_err(|e| format!("{}: {e}", file.display()))?;
    let extras: ExtrasFile =
        toml::from_str(&source).map_err(|e| format!("{}: {e}", file.display()))?;
    let described = extras
        .component
        .iter()
        .filter_map(|e| e.spm.clone())
        .collect();
    let base = file.parent().unwrap_or(Path::new("."));
    for extra in extras.component {
        let mut version = extra.version;
        if let Some(url) = &extra.spm {
            let Some(pinned) = packages.get(url) else {
                continue;
            };
            if let Some(pin) = &extra.pin
                && pin != pinned
            {
                return Err(format!(
                    "{}: the notice of {url} is for {pin}, but the project pins {pinned}: update its texts and pin",
                    file.display()
                ));
            }
            if version.is_empty() {
                version = pinned.clone();
            }
        }
        let texts = extra
            .files
            .iter()
            .map(|f| read_text(&base.join(f)))
            .collect::<Result<Vec<_>, _>>()?;
        if texts.is_empty() {
            return Err(format!(
                "{}: {} has no licence files",
                file.display(),
                extra.name
            ));
        }
        notices.add(
            Component {
                section: extra.section,
                name: extra.name,
                version,
                license: extra.license,
                url: extra.url,
                note: extra.note,
                texts: Vec::new(),
            },
            texts,
        );
    }
    Ok(described)
}

/// The remote Swift packages in an XcodeGen `project.yml` (its top-level
/// `packages:` block), each with how it is pinned (a version, branch or
/// commit). Local packages (`path:`) are ours and skipped.
fn swift_packages(yml: &str) -> BTreeMap<String, String> {
    let mut packages = BTreeMap::new();
    let mut in_packages = false;
    let mut url: Option<String> = None;
    let mut pin = String::new();
    let mut flush = |url: &mut Option<String>, pin: &mut String| {
        if let Some(u) = url.take() {
            packages.insert(u, std::mem::take(pin));
        }
        pin.clear();
    };
    for line in yml.lines() {
        let content = line.split(" #").next().unwrap_or("").trim_end();
        if content.trim().is_empty() || content.trim_start().starts_with('#') {
            continue;
        }
        let indent = content.len() - content.trim_start().len();
        if indent == 0 {
            flush(&mut url, &mut pin);
            in_packages = content == "packages:";
            continue;
        }
        if !in_packages {
            continue;
        }
        if indent <= 2 {
            // A new package's name.
            flush(&mut url, &mut pin);
            continue;
        }
        let Some((key, value)) = content.trim().split_once(':') else {
            continue;
        };
        let value = value.trim().trim_matches(['"', '\'']).to_string();
        match key.trim() {
            "url" => url = Some(value),
            "exactVersion" | "version" | "from" | "minorVersion" | "majorVersion" | "branch"
            | "revision" => pin = value,
            _ => {}
        }
    }
    flush(&mut url, &mut pin);
    packages
}

// --- The Rust core ---------------------------------------------------------

/// `name version` of every package `cargo tree` prints for `terpoir-ffi`.
fn cargo_tree(target: &str, edges: &str) -> Result<BTreeSet<(String, String)>, String> {
    let output = Command::new(std::env::var("CARGO").unwrap_or_else(|_| "cargo".into()))
        .args(["tree", "--locked", "-p", "terpoir-ffi", "--target", target])
        .args(["-e", edges, "--prefix", "none", "--format", "{p}"])
        .output()
        .map_err(|e| format!("cargo tree: {e}"))?;
    if !output.status.success() {
        return Err(format!(
            "cargo tree failed: {}",
            String::from_utf8_lossy(&output.stderr)
        ));
    }
    Ok(String::from_utf8_lossy(&output.stdout)
        .lines()
        .filter_map(|line| {
            let mut parts = line.split_whitespace();
            let name = parts.next()?;
            let version = parts.next()?.strip_prefix('v')?;
            Some((name.to_string(), version.to_string()))
        })
        .collect())
}

fn add_crates(notices: &mut Notices, targets: &[String]) -> Result<(), String> {
    let mut wanted = BTreeSet::new();
    for target in targets {
        wanted.extend(cargo_tree(target, "normal,no-proc-macro")?);
        wanted.extend(
            cargo_tree(target, "normal,build,no-proc-macro")?
                .into_iter()
                .filter(|(name, _)| VENDORED.iter().any(|(v, _, _)| v == name)),
        );
    }
    // Only the targets' packages, so no other platform's crates are needed.
    let mut options = vec!["--locked".to_string()];
    for target in targets {
        options.extend(["--filter-platform".to_string(), target.clone()]);
    }
    let metadata = cargo_metadata::MetadataCommand::new()
        .other_options(options)
        .exec()
        .map_err(|e| format!("cargo metadata: {e}"))?;
    let ours: BTreeSet<_> = metadata.workspace_members.iter().collect();
    let standard = Path::new(env!("CARGO_MANIFEST_DIR")).join("licenses");
    for package in &metadata.packages {
        let key = (package.name.to_string(), package.version.to_string());
        if !wanted.contains(&key) || ours.contains(&package.id) {
            continue;
        }
        let dir = package
            .manifest_path
            .parent()
            .ok_or("a package without a directory")?
            .as_std_path();
        let mut files = licence_files(dir)?;
        if let Some(file) = &package.license_file {
            let file = dir.join(file.as_std_path());
            if !files.contains(&file) {
                files.push(file);
            }
        }
        let vendored = VENDORED
            .iter()
            .find(|(v, _, _)| *v == package.name.as_str());
        if let Some((_, extra, _)) = vendored {
            files.extend(extra.iter().map(|f| dir.join(f)));
        }
        let license = package.license.clone().unwrap_or_default();
        let mut texts = files
            .iter()
            .map(|f| read_text(f))
            .collect::<Result<Vec<_>, _>>()?;
        if texts.is_empty() {
            // No file in the crate: the standard text of each licence named.
            for id in licence_ids(&license) {
                let path = standard.join(format!("{id}.txt"));
                if !path.is_file() {
                    return Err(format!(
                        "{} {} ships no licence file and there is no standard text for {id}: add tools/notices/licenses/{id}.txt",
                        key.0, key.1
                    ));
                }
                texts.push(read_text(&path)?);
            }
        }
        if texts.is_empty() {
            return Err(format!("{} {} has no licence", key.0, key.1));
        }
        notices.add(
            Component {
                section: RUST_SECTION.into(),
                name: key.0,
                version: key.1,
                license,
                url: package
                    .repository
                    .clone()
                    .or_else(|| package.homepage.clone())
                    .unwrap_or_default(),
                note: vendored.map(|(_, _, n)| n.to_string()).unwrap_or_default(),
                texts: Vec::new(),
            },
            texts,
        );
    }
    Ok(())
}

/// A crate's licence files, by name, in name order.
fn licence_files(dir: &Path) -> Result<Vec<PathBuf>, String> {
    let mut files: Vec<PathBuf> = std::fs::read_dir(dir)
        .map_err(|e| format!("{}: {e}", dir.display()))?
        .filter_map(Result::ok)
        .map(|entry| entry.path())
        .filter(|path| {
            path.is_file()
                && path.file_name().is_some_and(|name| {
                    let name = name.to_string_lossy().to_uppercase();
                    LICENCE_FILES.iter().any(|prefix| name.starts_with(prefix))
                })
        })
        .collect();
    files.sort();
    Ok(files)
}

/// The licence identifiers in an SPDX expression (`MIT OR Apache-2.0`,
/// `MIT/Apache-2.0`, `Apache-2.0 WITH LLVM-exception`), in order.
fn licence_ids(expression: &str) -> Vec<String> {
    let mut ids: Vec<String> = Vec::new();
    let mut skip_next = false;
    for word in expression.split(|c: char| c.is_whitespace() || "()/".contains(c)) {
        if word.is_empty() {
            continue;
        }
        if skip_next {
            skip_next = false;
            continue;
        }
        match word {
            "OR" | "AND" => {}
            "WITH" => skip_next = true,
            id => {
                if !ids.iter().any(|i| i == id) {
                    ids.push(id.to_string());
                }
            }
        }
    }
    ids
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalizes_texts() {
        assert_eq!(
            normalize("\r\n\nMIT License  \r\n\r\nText\t\n\n"),
            "MIT License\n\nText"
        );
        assert_eq!(normalize(""), "");
    }

    #[test]
    fn reads_licence_ids() {
        assert_eq!(licence_ids("MIT OR Apache-2.0"), ["MIT", "Apache-2.0"]);
        assert_eq!(licence_ids("MIT/Apache-2.0"), ["MIT", "Apache-2.0"]);
        assert_eq!(
            licence_ids("Apache-2.0 WITH LLVM-exception OR (Apache-2.0 OR MIT)"),
            ["Apache-2.0", "MIT"]
        );
        assert_eq!(licence_ids("MPL-2.0"), ["MPL-2.0"]);
    }

    #[test]
    fn finds_remote_swift_packages() {
        let yml = "name: Terpoir\n\npackages:\n  TerpoirCore:\n    path: TerpoirCore\n  # A comment\n  MapLibre:\n    url: https://github.com/maplibre/maplibre-gl-native-distribution\n    revision: c2e6e6bd24efa037a8ab13463d8ad047b929eb9f\n  Other:\n    url: \"https://example.org/other\"\n    exactVersion: 1.2.3 # pinned\n\nsettings:\n  base:\n    url: https://not-a-package\n";
        let found = swift_packages(yml);
        assert_eq!(found.len(), 2);
        assert_eq!(
            found["https://github.com/maplibre/maplibre-gl-native-distribution"],
            "c2e6e6bd24efa037a8ab13463d8ad047b929eb9f"
        );
        assert_eq!(found["https://example.org/other"], "1.2.3");
    }

    #[test]
    fn swift_packages_need_a_current_notice() {
        let dir = std::env::temp_dir().join(format!("terpoir-notices-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("LICENSE"), "BSD text\n").unwrap();
        let extras = dir.join("notices.toml");
        std::fs::write(
            &extras,
            "[[component]]\nsection = \"Map\"\nname = \"Map\"\nversion = \"7.0.0\"\nlicense = \"BSD-2-Clause\"\nspm = \"https://example.org/map\"\npin = \"abc\"\nfiles = [\"LICENSE\"]\n",
        )
        .unwrap();
        let run = |yml: &str| {
            let packages = swift_packages(yml);
            let mut notices = Notices::default();
            let described: BTreeSet<_> = add_extras(&mut notices, &extras, &packages)?
                .into_iter()
                .collect();
            check_packages(&packages, &described).map(|()| notices.finish())
        };

        // Not in the project: left out.
        let out = run("packages:\n  Core:\n    path: Core\n").unwrap();
        assert!(out.components.is_empty());
        // In it, as pinned: listed with the notice's version.
        let out = run("packages:\n  Map:\n    url: https://example.org/map\n    revision: abc\n")
            .unwrap();
        assert_eq!(out.components[0].version, "7.0.0");
        assert_eq!(out.texts, ["BSD text"]);
        // Pinned differently, or a package without a notice: fails.
        assert!(
            run("packages:\n  Map:\n    url: https://example.org/map\n    revision: def\n")
                .is_err()
        );
        assert!(
            run("packages:\n  New:\n    url: https://example.org/new\n    from: 1.0.0\n").is_err()
        );
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn stores_each_text_once_and_sorts() {
        let mut notices = Notices::default();
        let component = |section: &str, name: &str| Component {
            section: section.into(),
            name: name.into(),
            version: "1".into(),
            license: "MIT".into(),
            url: String::new(),
            note: String::new(),
            texts: Vec::new(),
        };
        notices.add(component(RUST_SECTION, "b"), vec!["same".into()]);
        notices.add(
            component(RUST_SECTION, "A"),
            vec!["same".into(), "other".into()],
        );
        notices.add(component("Data", "z"), vec!["data".into()]);
        let out = notices.finish();
        let names: Vec<_> = out.components.iter().map(|c| c.name.as_str()).collect();
        assert_eq!(names, ["z", "A", "b"]);
        assert_eq!(out.texts.len(), 3);
        assert_eq!(out.components[1].texts, [1, 2]);
        assert_eq!(out.components[2].texts, [1]);
    }
}
