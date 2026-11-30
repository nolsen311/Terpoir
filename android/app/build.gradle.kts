// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import com.android.build.api.artifact.SingleArtifact
import java.io.ByteArrayOutputStream
import java.nio.file.Files
import java.nio.file.Paths
import java.util.zip.ZipFile
import javax.inject.Inject

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

/**
 * The Google Maps keys, Play flavor only (docs/design-decisions.md, "Map
 * picker"): one for debug builds (restricted to the debug certificates) and
 * one for release builds (the release and Play App Signing certificates),
 * from the environment (CI has the debug one only) or Gradle properties.
 * Never committed. A variant without its key doesn't offer Google Maps.
 */
fun googleMapsKey(environment: String, property: String): String =
    providers.environmentVariable(environment)
        .orElse(providers.gradleProperty(property))
        .getOrElse("")
        .trim()
        .also { require(it.matches(Regex("[A-Za-z0-9_-]*"))) { "The Google Maps key may contain only letters, digits, - and _." } }

val googleMapsKeys = mapOf(
    "debug" to googleMapsKey("GOOGLE_MAPS_API_KEY_DEBUG", "terpoir.googleMapsDebugKey"),
    "release" to googleMapsKey("GOOGLE_MAPS_API_KEY_RELEASE", "terpoir.googleMapsReleaseKey"),
)

android {
    namespace = "app.terpoir"
    compileSdk = 37
    // Builds the Rust core (cargo-ndk); .github/scripts/setup-android-core.sh
    // reads this line.
    ndkVersion = "30.0.16248370"

    defaultConfig {
        applicationId = "app.terpoir"
        // Android 11: the oldest release where a Keystore key can require a
        // strong biometric or the device credential on every use, which the
        // crypto-bound unlock depends on (docs/design-decisions.md).
        minSdk = 30
        targetSdk = 37
        versionCode = 23
        versionName = "0.11.1"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"

        ndk {
            // 64-bit only. buildRustCore builds the core for exactly these.
            // CI's emulator job narrows them with -Pterpoir.abis=x86_64 to
            // skip a Rust build it can't run; releases never set it.
            abiFilters += providers.gradleProperty("terpoir.abis").orNull?.split(",")?.map(String::trim)
                ?: listOf("arm64-v8a", "x86_64")
        }
    }

    // Two distributions of the same app (docs/design-decisions.md, "Builds
    // and releases"). `foss` must never depend on Google Play services or
    // other proprietary Google libraries; `verifyFossDependencies` enforces
    // it.
    flavorDimensions += "distribution"
    productFlavors {
        create("play") {
            dimension = "distribution"
        }
        create("foss") {
            dimension = "distribution"
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Never signed in the build: release signing happens offline
            // with the maintainer's hardware key.
            signingConfig = null
        }
    }

    buildFeatures {
        compose = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    lint {
        warningsAsErrors = true
        abortOnError = true
        checkReleaseBuilds = true
        // Version freshness is Dependabot's job (with a 7-day cooldown);
        // these checks also query Maven Central during the build.
        disable += setOf("NewerVersionAvailable", "GradleDependency", "AndroidGradlePluginVersion")
        // Prefers Kotlin extension helpers from androidx.core-ktx; not worth
        // a dependency for syntax.
        disable += "UseKtx"
    }

    testOptions {
        // StoreScreenshots (Robolectric) draws the app's own resources; only
        // for its runs (see the end of this file), so other unit tests stay
        // as they were.
        unitTests.isIncludeAndroidResources = providers.gradleProperty("terpoir.screenshots").isPresent
    }

    androidResources {
        // The foss app's OCR model is read through a file descriptor (and
        // copied once), which needs it stored uncompressed.
        noCompress += "traineddata"
    }

    // Play only (APKs, as the foss build makes, contain neither): the
    // on-demand text recognition module and its model's asset pack
    // (docs/design-decisions.md, "Rapid product entry").
    dynamicFeatures += ":ocr"
    assetPacks += ":ocr-model"

    dependenciesInfo {
        // No signing-block blob of dependency metadata (Google-encrypted,
        // unverifiable by F-Droid); the SBOM covers this openly.
        includeInApk = false
        includeInBundle = false
    }
}

dependencies {
    implementation(libs.androidx.activity.compose)
    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.compose.material3)
    implementation(libs.androidx.lifecycle.process)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.camera.camera2)
    implementation(libs.androidx.camera.lifecycle)
    implementation(libs.androidx.camera.compose)
    implementation(libs.zxing.core)
    implementation(libs.maplibre)
    implementation(libs.okhttp)

    implementation(libs.jna) {
        artifact { type = "aar" }
    }

    "playImplementation"(libs.play.age.signals)

    // Text recognition. The foss app bundles Tesseract, from the AAR built
    // from pinned source by android/ocr-native/build.sh when given one
    // (F-Droid's build), otherwise from JitPack. The Play base app has no
    // Tesseract: the on-demand `:ocr` module carries it, and ML Kit (through
    // Play services) is the opt-in alternative.
    "fossImplementation"(project(":ocr-tesseract"))
    val ocrAar = rootProject.extra["ocrAar"] as String?
    if (ocrAar != null) {
        "fossImplementation"(files(ocrAar))
    } else {
        "fossImplementation"(libs.tesseract4android)
    }
    "playImplementation"(libs.play.feature.delivery)
    "playImplementation"(libs.play.asset.delivery)
    "playImplementation"(libs.play.mlkit.text.recognition)
    "playImplementation"(libs.play.services.location)
    "playImplementation"(libs.play.services.maps)

    testImplementation(libs.junit)
    testImplementation(libs.robolectric)
    testImplementation(platform(libs.androidx.compose.bom))
    testImplementation(libs.androidx.compose.ui.test.junit4)
    testImplementation(libs.androidx.compose.ui.test.manifest)
    testImplementation(libs.jna)
    androidTestImplementation(libs.androidx.test.runner)
    androidTestImplementation(libs.androidx.test.ext.junit)
}

// --- The Rust core -------------------------------------------------------
//
// buildRustCore cross-compiles ../core (terpoir-ffi) for each ABI with
// cargo-ndk; generateCoreBindings generates the Kotlin bindings from the
// built library with the core's own uniffi-bindgen. Both outputs are
// generated sources: nothing is committed.

/**
 * Cross-compiles the Rust core with cargo-ndk.
 *
 * With [reproducible] (`-Pterpoir.reproducible`, set by release builds and
 * F-Droid), the library is the same byte for byte on any machine: Rust's
 * paths into `$CARGO_HOME` are remapped to `/cargo`, and the build runs in
 * [REPRODUCIBLE_DIR] with the NDK linked there, because the vendored
 * OpenSSL compiles in its build directory and compiler path as plain
 * strings, which no prefix map reaches. `SOURCE_DATE_EPOCH` (the commit
 * time unless set) replaces OpenSSL's build date. One reproducible build
 * at a time per machine.
 */
abstract class CargoNdkBuild : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val sources: ConfigurableFileCollection

    @get:Internal
    abstract val coreDir: DirectoryProperty

    @get:Internal
    abstract val ndkDir: DirectoryProperty

    @get:Input
    abstract val abis: ListProperty<String>

    @get:Input
    abstract val platform: Property<Int>

    @get:Input
    abstract val reproducible: Property<Boolean>

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @get:Inject
    abstract val execOperations: ExecOperations

    companion object {
        /** Where reproducible builds of the core run: the same path on every machine. */
        const val REPRODUCIBLE_DIR = "/tmp/terpoir-android-core"
    }

    @TaskAction
    fun build() {
        val out = outputDir.get().asFile
        out.deleteRecursively()
        val core = coreDir.get().asFile
        var ndk = ndkDir.get().asFile.absolutePath
        val env = mutableMapOf<String, String>()
        if (reproducible.get()) {
            val fixed = File(REPRODUCIBLE_DIR).apply { mkdirs() }
            val link = fixed.resolve("ndk").toPath()
            Files.deleteIfExists(link)
            Files.createSymbolicLink(link, Paths.get(ndk))
            ndk = link.toString()
            val cargoHome = System.getenv("CARGO_HOME") ?: File(System.getProperty("user.home"), ".cargo").path
            env["CARGO_TARGET_DIR"] = fixed.resolve("target").path
            env["RUSTFLAGS"] = "--remap-path-prefix=$cargoHome=/cargo"
            env["SOURCE_DATE_EPOCH"] = System.getenv("SOURCE_DATE_EPOCH") ?: run {
                val time = ByteArrayOutputStream()
                execOperations.exec {
                    workingDir = core
                    commandLine("git", "log", "-1", "--format=%ct")
                    standardOutput = time
                }
                time.toString().trim()
            }
            // Cargo doesn't rerun OpenSSL's build script when only the date
            // changes, so a target directory left by a build of another
            // commit would keep that commit's date. Start over when it differs.
            val target = fixed.resolve("target")
            val stamp = target.resolve(".source-date-epoch")
            val epoch = env.getValue("SOURCE_DATE_EPOCH")
            if (!stamp.isFile || stamp.readText() != epoch) {
                target.deleteRecursively()
                target.mkdirs()
                stamp.writeText(epoch)
            }
        }
        execOperations.exec {
            workingDir = core
            environment(env)
            // Both names, so a different NDK in the environment (CI runners
            // set ANDROID_NDK_ROOT) can't be picked up instead.
            environment("ANDROID_NDK_HOME", ndk)
            environment("ANDROID_NDK_ROOT", ndk)
            commandLine(
                listOf("cargo", "ndk") +
                    abis.get().flatMap { listOf("-t", it) } +
                    listOf("-P", platform.get().toString(), "-o", out.absolutePath) +
                    listOf("build", "--release", "--locked", "-p", "terpoir-ffi"),
            )
        }
    }
}

/**
 * Generates the Kotlin bindings. UniFFI reads the interface from symbols
 * that release builds strip, so this builds the crate for the host (debug,
 * unstripped; the interface is the same on every platform) and generates
 * from that.
 */
abstract class UniffiBindgen : DefaultTask() {
    companion object {
        /**
         * The host build of the library and the build tools, the same for
         * every task that needs one of them (generateCoreNotices too), so
         * Cargo builds once.
         */
        val HOST_BUILD = listOf(
            "cargo", "build", "--locked", "-p", "terpoir-ffi", "-p", "uniffi-bindgen", "-p", "terpoir-notices",
        )
    }

    @get:InputFiles
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val sources: ConfigurableFileCollection

    @get:Internal
    abstract val coreDir: DirectoryProperty

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @get:Inject
    abstract val execOperations: ExecOperations

    @TaskAction
    fun generate() {
        val out = outputDir.get().asFile
        out.deleteRecursively()
        val core = coreDir.get().asFile
        // One build for the library and the host tools, so the dependencies
        // they share are compiled once (built separately, their features
        // differ and Cargo compiles the shared ones twice). The tool is then
        // run directly: `cargo run` would resolve it alone and rebuild them.
        execOperations.exec {
            workingDir = core
            commandLine(HOST_BUILD)
        }
        val library = core.resolve("target/debug/" + System.mapLibraryName("terpoir_ffi"))
        val exe = if (System.getProperty("os.name").startsWith("Windows")) ".exe" else ""
        val bindgen = core.resolve("target/debug/uniffi-bindgen$exe")
        execOperations.exec {
            workingDir = core
            commandLine(
                bindgen.absolutePath,
                "generate", "--library", library.absolutePath,
                "--language", "kotlin", "--no-format", "--out-dir", out.absolutePath,
            )
        }
    }
}

val rustCoreDir = rootProject.layout.projectDirectory.dir("../core")

val buildRustCore by tasks.registering(CargoNdkBuild::class) {
    description = "Cross-compiles the Rust core for Android with cargo-ndk."
    sources.from(
        rustCoreDir.files("Cargo.toml", "Cargo.lock", "rust-toolchain.toml", ".cargo/config.toml"),
        rustCoreDir.dir("crates"),
    )
    coreDir.set(rustCoreDir)
    ndkDir.set(androidComponents.sdkComponents.ndkDirectory)
    abis.set(android.defaultConfig.ndk.abiFilters.sorted())
    platform.set(android.defaultConfig.minSdk ?: error("minSdk unset"))
    reproducible.set(providers.gradleProperty("terpoir.reproducible").map { it.toBoolean() }.orElse(false))
    outputDir.set(layout.buildDirectory.dir("generated/rust/jniLibs"))
}

val generateCoreBindings by tasks.registering(UniffiBindgen::class) {
    description = "Generates the Kotlin bindings for the Rust core."
    sources.from(buildRustCore.map { it.sources })
    coreDir.set(rustCoreDir)
    outputDir.set(layout.buildDirectory.dir("generated/rust/kotlin"))
}

// --- The privacy policy ---------------------------------------------------
//
// The app shows the website's privacy policy as text (Play's User Data and
// Health policies ask for it inside the app). One source: site/privacy.html
// is copied into the assets at build time, never fetched.

/** Copies the website's privacy policy into a generated assets directory. */
abstract class CopyPrivacyPolicy : DefaultTask() {
    @get:InputFile
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val source: RegularFileProperty

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @TaskAction
    fun copy() {
        val out = outputDir.get().asFile
        out.deleteRecursively()
        out.mkdirs()
        source.get().asFile.copyTo(out.resolve("privacy.html"))
    }
}

val copyPrivacyPolicy by tasks.registering(CopyPrivacyPolicy::class) {
    description = "Copies site/privacy.html into the app's assets."
    source.set(rootProject.layout.projectDirectory.file("../site/privacy.html"))
    outputDir.set(layout.buildDirectory.dir("generated/privacy/assets"))
}

// --- The offline strain catalog ------------------------------------------
//
// The core's catalog file and its MIT notice, bundled as assets: the catalog
// is searched on the device and never downloaded (docs/design-decisions.md,
// "Catalog lookups").

/** Copies the strain catalog and its licence notice into a generated assets directory. */
abstract class CopyStrainCatalog : DefaultTask() {
    @get:InputFile
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val catalog: RegularFileProperty

    @get:InputFile
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val licence: RegularFileProperty

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @TaskAction
    fun copy() {
        val out = outputDir.get().asFile
        out.deleteRecursively()
        catalog.get().asFile.copyTo(out.resolve("catalog/strains-kushy.tsv"))
        licence.get().asFile.copyTo(out.resolve("licenses/Kushy-MIT.txt"))
    }
}

val copyStrainCatalog by tasks.registering(CopyStrainCatalog::class) {
    description = "Copies the offline strain catalog and its licence into the app's assets."
    val data = rootProject.layout.projectDirectory.dir("../core/crates/terpoir-catalog/data")
    catalog.set(data.file("strains-kushy.tsv"))
    licence.set(data.file("LICENSE-kushy.txt"))
    outputDir.set(layout.buildDirectory.dir("generated/catalog/assets"))
}

// --- Open-source licences -------------------------------------------------
//
// The "Open-source licences" screen (docs/design-decisions.md, "Open-source
// licences") lists every third-party component the app bundles with its
// licence texts, from assets generated here on every build from the
// dependency manifests, never fetched and never hand-kept:
//
// - notices/core.json (generateCoreNotices): the Rust core's crates, from
//   Cargo.lock, and what no manifest describes (core/notices.toml,
//   notices.toml: the strain catalog's data, fonts, the OCR engine), by the
//   core's own build tool, core/tools/notices.
// - notices/android.json (generate<Variant>LibraryNotices): the variant's
//   Android libraries, from their POMs. Apache-2.0 libraries get the
//   standard text; Google's proprietary ones a pointer to their terms; any
//   other licence needs its text in notices/ and an entry in
//   [libraryNoticeTexts], or the build fails.

/** Runs core/tools/notices for the Rust core and the bundled extras. */
abstract class CoreNotices : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val sources: ConfigurableFileCollection

    @get:Internal
    abstract val coreDir: DirectoryProperty

    /** Rust target triples of the app's ABIs. */
    @get:Input
    abstract val targets: ListProperty<String>

    /** The extras files, in display order. */
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val extras: ConfigurableFileCollection

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @get:Inject
    abstract val execOperations: ExecOperations

    @TaskAction
    fun generate() {
        val out = outputDir.get().asFile
        out.deleteRecursively()
        out.resolve("notices").mkdirs()
        val core = coreDir.get().asFile
        execOperations.exec {
            workingDir = core
            commandLine(UniffiBindgen.HOST_BUILD)
        }
        val exe = if (System.getProperty("os.name").startsWith("Windows")) ".exe" else ""
        execOperations.exec {
            workingDir = core
            commandLine(
                listOf(core.resolve("target/debug/terpoir-notices$exe").absolutePath) +
                    targets.get().flatMap { listOf("--target", it) } +
                    extras.files.flatMap { listOf("--extra", it.absolutePath) } +
                    listOf("--out", out.resolve("notices/core.json").absolutePath),
            )
        }
    }
}

/**
 * A library whose licence text isn't the standard Apache-2.0 one: [files]
 * in notices/ hold its notices; [license] replaces what its POM says (for
 * a choice of licences, or a POM that says nothing). With [version] set,
 * the texts are that version's and the build fails on any other, so a
 * dependency update can't ship stale notices.
 */
data class LibraryNoticeText(val files: List<String>, val license: String? = null, val version: String? = null)

/** One library's licence, as its POM (or its parent's) states it. */
data class PomLicence(val name: String, val url: String)

/** Builds notices/android.json from the variant's libraries and their POMs. */
abstract class LibraryNotices : DefaultTask() {
    /** `group:module:version` of every library in the variant, sorted. */
    @get:Input
    abstract val libraries: ListProperty<String>

    /** The libraries' POMs and their parents'. */
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val poms: ConfigurableFileCollection

    @get:InputFile
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val apacheText: RegularFileProperty

    /** The app's notices/ directory, with the texts [overrides] name. */
    @get:InputDirectory
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val textsDir: DirectoryProperty

    /** `group:module` to [LibraryNoticeText] fields: files (comma-separated), licence, version. */
    @get:Input
    abstract val overrides: MapProperty<String, List<String>>

    /** `group:module` of libraries listed in notices.toml instead. */
    @get:Input
    abstract val skipped: SetProperty<String>

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    companion object {
        const val SECTION = "Android libraries"

        /** Google's licences for its proprietary libraries, by the name POMs use. */
        val PROPRIETARY = setOf(
            "Android Software Development Kit License",
            "ML Kit Terms of Service",
            "Play Core Software Development Kit Terms of Service",
        )

        /** The SPDX identifier of a POM licence, or null if unknown. */
        fun spdx(licence: PomLicence): String? {
            val name = licence.name.lowercase()
            val url = licence.url.lowercase().removeSuffix("/").removeSuffix(".txt").removeSuffix(".html").removeSuffix(".php")
            return when {
                licence.name in PROPRIETARY -> licence.name
                "apache" in name || url.endsWith("apache.org/licenses/license-2.0") -> "Apache-2.0"
                name == "bsd-3-clause" || url.endsWith("licenses/bsd-3-clause") -> "BSD-3-Clause"
                name == "bsd-2-clause" || url.endsWith("licenses/bsd-2-clause") -> "BSD-2-Clause"
                name == "mit" || name == "the mit license" || url.endsWith("licenses/mit") -> "MIT"
                name == "lgpl-2.1-or-later" -> "LGPL-2.1-or-later"
                else -> null
            }
        }

        /** Child elements of [parent] named [tag]. */
        fun children(parent: org.w3c.dom.Element, tag: String): List<org.w3c.dom.Element> {
            val nodes = parent.childNodes
            return (0 until nodes.length).map { nodes.item(it) }
                .filterIsInstance<org.w3c.dom.Element>()
                .filter { it.tagName == tag }
        }

        fun child(parent: org.w3c.dom.Element, tag: String): String =
            children(parent, tag).firstOrNull()?.textContent?.trim().orEmpty()

        /** A POM's own coordinates, its parent's, its name, URL and licences. */
        fun readPom(file: File): Map<String, Any> {
            val factory = javax.xml.parsers.DocumentBuilderFactory.newInstance()
            // POMs are data: no DTDs, no external entities.
            factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true)
            factory.isExpandEntityReferences = false
            val project = factory.newDocumentBuilder().parse(file).documentElement
            val parent = children(project, "parent").firstOrNull()
            val parentId = parent?.let { "${child(it, "groupId")}:${child(it, "artifactId")}:${child(it, "version")}" }
            val group = child(project, "groupId").ifEmpty { parent?.let { child(it, "groupId") }.orEmpty() }
            val version = child(project, "version").ifEmpty { parent?.let { child(it, "version") }.orEmpty() }
            val licences = children(project, "licenses").flatMap { children(it, "license") }
                .map { PomLicence(child(it, "name"), child(it, "url")) }
            return mapOf(
                "id" to "$group:${child(project, "artifactId")}:$version",
                "parent" to parentId.orEmpty(),
                "name" to child(project, "name"),
                "url" to child(project, "url"),
                "licences" to licences,
                "packaging" to child(project, "packaging"),
            )
        }

        /** The parents' coordinates named by these POMs. */
        fun parents(files: Iterable<File>): List<String> =
            files.filter { it.name.endsWith(".pom") }.map { readPom(it)["parent"] as String }.filter { it.isNotEmpty() }.distinct().sorted()
    }

    @TaskAction
    fun generate() {
        val pomsById = poms.files.filter { it.name.endsWith(".pom") }.map(::readPom).associateBy { it["id"] as String }
        val apache = apacheText.get().asFile.readText()
        val texts = mutableListOf<String>()
        val components = mutableListOf<Map<String, Any>>()
        val problems = mutableListOf<String>()
        fun textIndex(text: String): Int {
            val normal = text.lines().joinToString("\n") { it.trimEnd() }.trim('\n')
            val at = texts.indexOf(normal)
            return if (at >= 0) at else texts.size.also { texts += normal }
        }
        for (coordinates in libraries.get()) {
            val (group, module, version) = coordinates.split(":")
            val key = "$group:$module"
            if (key in skipped.get()) continue
            val pom = pomsById[coordinates]
            if (pom == null) {
                problems += "$coordinates: no POM"
                continue
            }
            // A BOM or other POM-only module ships nothing.
            if (pom["packaging"] == "pom") continue
            // The licences, from the POM or the nearest parent that names one.
            var licences = pom["licences"] as List<*>
            var parent = pom["parent"] as String
            while (licences.isEmpty() && parent.isNotEmpty()) {
                val up = pomsById[parent] ?: break
                licences = up["licences"] as List<*>
                parent = up["parent"] as String
            }
            val override = overrides.get()[key]
            val ids = licences.map { it as PomLicence }.map { licence ->
                spdx(licence) ?: run {
                    problems += "$coordinates: unknown licence \"${licence.name}\" (${licence.url})"
                    licence.name
                }
            }.distinct()
            val own = mutableListOf<String>()
            if (override != null) {
                val (files, licence, pinned) = override
                if (pinned.isNotEmpty() && pinned != version) {
                    problems += "$coordinates: its notice in notices/ is from version $pinned; update the text and libraryNoticeTexts"
                }
                own += files.split(",").map { textsDir.get().asFile.resolve(it).readText() }
                components += component(pom, module, key, version, licence.ifEmpty { ids.joinToString(" AND ") }, own.map(::textIndex))
                continue
            }
            if (ids.isEmpty()) problems += "$coordinates: its POM names no licence"
            for (id in ids) {
                when (id) {
                    "Apache-2.0" -> own += apache
                    in PROPRIETARY -> {
                        val url = licences.map { it as PomLicence }.first { it.name == id }.url
                        own += "$id\n\n$url\n\nProprietary: Google distributes this library under these terms."
                    }
                    else -> problems += "$coordinates: $id needs its licence text in notices/ and an entry in libraryNoticeTexts"
                }
            }
            components += component(pom, module, key, version, ids.joinToString(" AND "), own.map(::textIndex))
        }
        if (problems.isNotEmpty()) {
            throw GradleException("Open-source licences:\n" + problems.joinToString("\n"))
        }
        val sorted = components.sortedWith(compareBy({ (it["name"] as String).lowercase() }, { it["note"] as String }))
        val json = groovy.json.JsonOutput.toJson(mapOf("format" to 1, "components" to sorted, "texts" to texts))
        val out = outputDir.get().asFile
        out.deleteRecursively()
        out.resolve("notices").mkdirs()
        out.resolve("notices/android.json").writeText(json + "\n")
    }

    private fun component(pom: Map<String, Any>, module: String, key: String, version: String, license: String, texts: List<Int>): Map<String, Any> =
        linkedMapOf(
            "section" to SECTION,
            "name" to (pom["name"] as String).ifEmpty { module },
            "version" to version,
            "license" to license,
            "url" to pom["url"] as String,
            "note" to key,
            "texts" to texts,
        )
}

/**
 * Libraries whose notices aren't the standard Apache-2.0 text, with the
 * texts in notices/ (where each one's source is noted).
 */
val libraryNoticeTexts = mapOf(
    // BSD-2-Clause, with the notices of the code MapLibre Native bundles.
    "org.maplibre.gl:android-sdk-opengl" to LibraryNoticeText(listOf("maplibre-native-android-v13.7.1.md"), version = "13.7.1"),
    "org.maplibre.gl:maplibre-android-gestures" to LibraryNoticeText(listOf("maplibre-gestures-android-0.0.4.md"), version = "0.0.4"),
    // CameraX's core includes libyuv (BSD-3-Clause).
    "androidx.camera:camera-core" to LibraryNoticeText(listOf("../src/main/assets/licenses/Apache-2.0.txt", "libyuv.txt")),
    // JNA is Apache-2.0 or LGPL-2.1-or-later; the app takes it under Apache-2.0.
    "net.java.dev.jna:jna" to LibraryNoticeText(listOf("../src/main/assets/licenses/Apache-2.0.txt"), license = "Apache-2.0 OR LGPL-2.1-or-later"),
)

val generateCoreNotices by tasks.registering(CoreNotices::class) {
    description = "Lists the Rust core's crates and the app's other bundled components with their licences."
    // The core's manifests and crates (not buildRustCore's, which would
    // make this wait for the Android build), the tool, and the texts the
    // extras name.
    sources.from(
        rustCoreDir.files("Cargo.toml", "Cargo.lock", "rust-toolchain.toml"),
        rustCoreDir.dir("crates"),
        rustCoreDir.dir("tools"),
        layout.projectDirectory.dir("src/main/assets/licenses"),
    )
    coreDir.set(rustCoreDir)
    val triples = mapOf("arm64-v8a" to "aarch64-linux-android", "x86_64" to "x86_64-linux-android")
    targets.set(android.defaultConfig.ndk.abiFilters.sorted().map { triples[it] ?: error("No Rust target for ABI $it") })
    extras.from(rustCoreDir.file("notices.toml"), layout.projectDirectory.file("notices.toml"))
    outputDir.set(layout.buildDirectory.dir("generated/notices/core"))
}

/**
 * The POMs of every variant's libraries ([noticePomLevels] = 0) and of their
 * parents, grandparents... (1, 2, 3), where licences are often declared.
 * Resolved only when a notices task runs, through the same repositories
 * and verification-metadata.xml as every other dependency; Gradle fetched
 * them all to resolve the libraries in the first place.
 */
val noticeClasspaths = mutableListOf<String>()
val noticePomLevels: List<Configuration> = run {
    val handler = dependencies
    val levels = mutableListOf<Configuration>()
    for (level in 0..3) {
        val previous = levels.lastOrNull()
        levels += configurations.create("noticePoms$level") {
            isCanBeConsumed = false
            isCanBeResolved = true
            isTransitive = false
            description = "POMs for the open-source licences screen (level $level)."
            dependencies.addAllLater(
                provider {
                    val ids = if (previous == null) {
                        noticeClasspaths.flatMap { name ->
                            configurations.getByName(name).incoming.resolutionResult.allComponents
                                .mapNotNull { it.id as? ModuleComponentIdentifier }
                                .map { "${it.group}:${it.module}:${it.version}" }
                        }.distinct().sorted()
                    } else {
                        LibraryNotices.parents(previous.incoming.files)
                    }
                    ids.map { handler.create("$it@pom") }
                },
            )
        }
    }
    levels
}

/**
 * Groups that must never reach the FOSS build: Play services, Firebase,
 * Google Data Transport (ML Kit's usage metrics), Play Billing, Play Core /
 * age signals, ML Kit and on-device Gemini.
 */
val proprietaryGroups = listOf(
    "com.google.android.gms",
    "com.google.firebase",
    "com.google.android.datatransport",
    "com.android.billingclient",
    "com.google.android.play",
    "com.google.mlkit",
    "com.google.ai.edge",
)

val verifyFossDependencies by tasks.registering {
    description = "Fails if the FOSS release build depends on proprietary Google libraries."
    group = "verification"
    val classpath = configurations.named("fossReleaseRuntimeClasspath")
    val forbidden = proprietaryGroups
    // Reads only the resolved graph (no outputs, so it always runs): the
    // classpath's files are ambiguous with project modules in it.
    doLast {
        val offenders = classpath.get().incoming.resolutionResult.allComponents
            .mapNotNull { (it.id as? ModuleComponentIdentifier) }
            .filter { id -> forbidden.any { id.group == it || id.group.startsWith("$it.") } }
            .map { "${it.group}:${it.module}:${it.version}" }
        if (offenders.isNotEmpty()) {
            throw GradleException("FOSS build pulls in proprietary libraries:\n" + offenders.joinToString("\n"))
        }
    }
}

tasks.named("check") { dependsOn(verifyFossDependencies) }

/**
 * Release builds log nothing (docs/design-decisions.md, "Logs and crash
 * reports"). App code may not log at all; R8 strips library logging from
 * release builds (proguard-rules.pro), and verify<Variant>NoLogging checks
 * the shipped bytecode.
 */
val loggingInSource = Regex(
    """\bandroid\.util\.Log\b|\bLog\.(v|d|i|w|e|wtf|println)\(|\bprintln\(|\bprint\(|""" +
        """printStackTrace\(|\bSystem\.(out|err)\b|\bjava\.util\.logging\b""",
)

val verifyNoLoggingInSource by tasks.registering {
    description = "Fails if app code calls a logging or console-printing API (comment lines are skipped)."
    group = "verification"
    val sources = fileTree("src") {
        include("main/**", "play/**", "foss/**")
        include("**/*.kt", "**/*.java")
    }
    inputs.files(sources)
    val pattern = loggingInSource
    doLast {
        val offenders = sources.files.sorted().flatMap { file ->
            file.readLines().mapIndexedNotNull { index, line ->
                val code = line.trim()
                val comment = code.startsWith("//") || code.startsWith("*") || code.startsWith("/*")
                if (!comment && pattern.containsMatchIn(code)) "${file.relativeTo(projectDir)}:${index + 1}: $code" else null
            }
        }
        if (offenders.isNotEmpty()) {
            throw GradleException("Logging in app code (release builds log nothing):\n" + offenders.joinToString("\n"))
        }
    }
}

tasks.named("check") { dependsOn(verifyNoLoggingInSource) }

/**
 * Logging calls that must not survive R8 in a release APK, as dexdump
 * prints method references. printStackTrace(PrintWriter) is allowed: the
 * UniFFI bindings use it (via stackTraceToString) to build an error string,
 * not to print. Log.getStackTraceString is allowed for the same reason
 * (CameraX builds a string with it); any call that would log the string is
 * caught on its own.
 */
val loggingInDex = Regex(
    """Landroid/util/Log;\.(?!getStackTraceString:)|Ljava/util/logging/Logger;\.(log|logp|logrb|severe|warning|info|config|fine|finer|finest|entering|exiting|throwing):|""" +
        """Ljava/lang/Throwable;\.printStackTrace:\((Ljava/io/PrintStream;)?\)V|""" +
        """Ljava/io/PrintStream;\.(print|println|printf|format):|Lkotlin/io/ConsoleKt;\.""",
)

/**
 * Every permission the app may request, with its reason. A library that
 * quietly adds one (INTERNET, location, ...) fails the build until it is
 * added here deliberately, behind its privacy toggle.
 */
val allowedPermissions = setOf(
    // System BiometricPrompt for the crypto-bound unlock (biometric or
    // device credential). Normal permission; no runtime prompt.
    "android.permission.USE_BIOMETRIC",
    // AndroidX core: a signature permission private to this app that
    // protects its own non-exported dynamic receivers.
    "app.terpoir.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION",
    // In-app camera for label, receipt and code scans. Runtime permission,
    // asked only when the user first opens a scanner.
    "android.permission.CAMERA",
    // Voice notes through the on-device speech recognizer. Runtime
    // permission, asked only when the user first speaks a note.
    "android.permission.RECORD_AUDIO",
    // Spot locations and "Show me", while the app is open: approximate by
    // default, precise only when the user asks. Runtime permissions, asked
    // on first use.
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.ACCESS_FINE_LOCATION",
    // "Notify me" and purchase reminders (off by default) need location "all
    // the time", asked only after the user turns one on, and right after
    // the in-app background-location disclosure. In every build since the
    // Play build brought them back (maintainer, 2026-10-16).
    "android.permission.ACCESS_BACKGROUND_LOCATION",
    // The "Notify me" alert (Android 13+). Runtime permission, asked with
    // the location permissions above.
    "android.permission.POST_NOTIFICATIONS",
    // The opt-in online map, in every build (OpenFreeMap needs no key).
    // Normal permission (Android grants it at install), so the map gateway
    // refuses every request while the map's toggle is off.
    "android.permission.INTERNET",
)

/**
 * Permissions only the play flavor may add, each from a Google Play library
 * and none with a prompt. The foss flavor gets none of them.
 */
/** Permissions only the foss build may request: none at present. */
val fossOnlyPermissions = emptySet<String>()

val playOnlyPermissions = setOf(
    // Play Asset Delivery: the Play Store has the app copy a downloaded
    // asset pack (the OCR model) into its own storage, shown as a
    // foreground service with a notification while it runs.
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.FOREGROUND_SERVICE_DATA_SYNC",
    // ML Kit's Google Data Transport schedules its metrics uploads as jobs
    // that wait for a network, which needs this to read connectivity. It
    // sends them only while "Google text recognition" is on.
    "android.permission.ACCESS_NETWORK_STATE",
)

/**
 * The logging calls ([forbidden]) that dexdump finds in the dex files of
 * [archive] (an APK or a bundle) whose paths match [dexPath], counted, one
 * per line; empty if none. Extracts into [workDir].
 */
fun loggingCalls(archive: File, dexPath: Regex, workDir: File, dexdump: File, forbidden: Regex): String {
    val dexDir = workDir.resolve("dex").apply { deleteRecursively(); mkdirs() }
    val dexFiles = ZipFile(archive).use { zip ->
        zip.entries().asSequence()
            .filter { it.name.matches(dexPath) }
            .map { entry ->
                val out = dexDir.resolve(entry.name.replace('/', '_'))
                zip.getInputStream(entry).use { input -> out.outputStream().use(input::copyTo) }
                out
            }
            .toList()
    }
    val calls = dexFiles.sorted().flatMap { dex ->
        val process = ProcessBuilder(dexdump.path, "-d", dex.path)
            .redirectError(ProcessBuilder.Redirect.DISCARD)
            .start()
        val found = process.inputStream.bufferedReader().useLines { lines ->
            lines.filter { "invoke-" in it }
                .mapNotNull { forbidden.find(it)?.value }
                .toList()
        }
        if (process.waitFor() != 0) throw GradleException("dexdump failed on ${dex.name}")
        found
    }
    return calls.groupingBy { it }.eachCount().entries.joinToString("\n") { "${it.value}x ${it.key}" }
}

androidComponents {
    onVariants { variant ->
        variant.sources.jniLibs?.addGeneratedSourceDirectory(buildRustCore, CargoNdkBuild::outputDir)
        variant.sources.kotlin?.addGeneratedSourceDirectory(generateCoreBindings, UniffiBindgen::outputDir)
        variant.sources.assets?.addGeneratedSourceDirectory(copyPrivacyPolicy, CopyPrivacyPolicy::outputDir)
        variant.sources.assets?.addGeneratedSourceDirectory(copyStrainCatalog, CopyStrainCatalog::outputDir)
        variant.sources.assets?.addGeneratedSourceDirectory(generateCoreNotices, CoreNotices::outputDir)
        noticeClasspaths += "${variant.name}RuntimeClasspath"
        val runtime = variant.runtimeConfiguration
        val libraryNotices = tasks.register<LibraryNotices>("generate${variant.name.replaceFirstChar { it.uppercase() }}LibraryNotices") {
            description = "Lists the ${variant.name} build's Android libraries with their licences."
            libraries.set(
                provider {
                    runtime.incoming.resolutionResult.allComponents
                        .mapNotNull { it.id as? ModuleComponentIdentifier }
                        .map { "${it.group}:${it.module}:${it.version}" }
                        .sorted()
                },
            )
            poms.from(noticePomLevels)
            apacheText.set(layout.projectDirectory.file("src/main/assets/licenses/Apache-2.0.txt"))
            textsDir.set(layout.projectDirectory.dir("notices"))
            overrides.set(libraryNoticeTexts.mapValues { (_, t) -> listOf(t.files.joinToString(","), t.license.orEmpty(), t.version.orEmpty()) })
            skipped.set(setOf("cz.adaptech.tesseract4android:tesseract4android"))
            outputDir.set(layout.buildDirectory.dir("generated/notices/${variant.name}"))
        }
        variant.sources.assets?.addGeneratedSourceDirectory(libraryNotices, LibraryNotices::outputDir)
        // The Play manifest's Google Maps key: this build type's own key.
        if (variant.flavorName == "play") {
            variant.manifestPlaceholders.put("googleMapsKey", googleMapsKeys[variant.buildType].orEmpty())
        }

        val name = variant.name.replaceFirstChar { it.uppercase() }
        val manifest = variant.artifacts.get(SingleArtifact.MERGED_MANIFEST)
        val allowed = allowedPermissions + if (variant.flavorName == "play") playOnlyPermissions else fossOnlyPermissions
        val task = tasks.register("verify${name}Permissions") {
            description = "Fails if the ${variant.name} manifest requests a permission not on the allowlist."
            group = "verification"
            inputs.file(manifest)
            doLast {
                val requested = Regex("<uses-permission(?:-sdk-23)?\\s+android:name=\"([^\"]+)\"")
                    .findAll(manifest.get().asFile.readText())
                    .map { it.groupValues[1] }
                    .toSet()
                val unexpected = requested - allowed
                if (unexpected.isNotEmpty()) {
                    throw GradleException("Unexpected permissions in ${variant.name}: $unexpected")
                }
            }
        }
        tasks.named("check") { dependsOn(task) }

        if (variant.flavorName == "foss") {
            // The foss app bundles the model the Play build gets as an
            // asset pack: one copy of the file, in :ocr-model.
            variant.sources.assets?.addStaticSourceDirectory(
                rootProject.layout.projectDirectory.dir("ocr-model/src/main/assets").asFile.path,
            )
        }

        if (variant.buildType == "release") {
            val apkDir = variant.artifacts.get(SingleArtifact.APK)
            val loader = variant.artifacts.getBuiltArtifactsLoader()
            val dexdump = androidComponents.sdkComponents.sdkDirectory.map {
                it.file("build-tools/${android.buildToolsVersion}/dexdump")
            }
            val forbidden = loggingInDex
            val noLogging = tasks.register("verify${name}NoLogging") {
                description = "Fails if the ${variant.name} APK still calls a logging API after R8."
                group = "verification"
                inputs.dir(apkDir)
                doLast {
                    val apk = loader.load(apkDir.get())?.elements?.single()?.outputFile
                        ?: throw GradleException("No APK for ${variant.name}")
                    val calls = loggingCalls(File(apk), Regex("classes\\d*\\.dex"), temporaryDir, dexdump.get().asFile, forbidden)
                    if (calls.isNotEmpty()) {
                        throw GradleException("Logging survives R8 in ${variant.name}:\n" + calls)
                    }
                }
            }
            tasks.named("check") { dependsOn(noLogging) }

            if (variant.flavorName == "play") {
                // The Play bundle is the only build with the on-demand text
                // recognition module and model, so check its layout and the
                // module's code too.
                val bundle = variant.artifacts.get(SingleArtifact.BUNDLE)
                val bundleCheck = tasks.register("verify${name}Bundle") {
                    description = "Checks the ${variant.name} bundle: Tesseract only in its on-demand module, no logging after R8."
                    group = "verification"
                    inputs.file(bundle)
                    doLast {
                        val file = bundle.get().asFile
                        val entries = ZipFile(file).use { zip -> zip.entries().asSequence().map { it.name }.toList() }
                        val problems = buildList {
                            for (abi in listOf("arm64-v8a", "x86_64")) {
                                if ("ocr/lib/$abi/libtesseract.so" !in entries) add("ocr module lacks libtesseract.so for $abi")
                            }
                            if ("ocr_model/assets/tessdata/eng.traineddata" !in entries) add("ocr_model asset pack lacks the model")
                            addAll(entries.filter { it.startsWith("base/") && ("tesseract" in it || it.endsWith(".traineddata")) }.map { "base module carries $it" })
                        }
                        if (problems.isNotEmpty()) throw GradleException("Bad ${variant.name} bundle:\n" + problems.joinToString("\n"))
                        val calls = loggingCalls(file, Regex("[^/]+/dex/classes\\d*\\.dex"), temporaryDir, dexdump.get().asFile, forbidden)
                        if (calls.isNotEmpty()) {
                            throw GradleException("Logging survives R8 in the ${variant.name} bundle:\n" + calls)
                        }
                    }
                }
                tasks.named("check") { dependsOn(bundleCheck) }
            }
        }
    }
}

// Store screenshots (fastlane/metadata/android/en-US/images/phoneScreenshots):
// `-Pterpoir.screenshots=<dir>` runs StoreScreenshots, which is left out
// otherwise, against the core built for this computer (the library
// generateCoreBindings builds), and writes the PNGs to <dir>.
// Robolectric runs offline on the Android framework jar Gradle fetched
// (and checked against verification-metadata.xml), never downloading its own.
val screenshotsDir = providers.gradleProperty("terpoir.screenshots")
val robolectricAndroid: Configuration by configurations.creating
dependencies { robolectricAndroid(libs.robolectric.android.all) { isTransitive = false } }
val robolectricJars by tasks.registering(Sync::class) {
    from(robolectricAndroid)
    into(layout.buildDirectory.dir("robolectric"))
}
tasks.withType<Test>().configureEach {
    if (screenshotsDir.isPresent) {
        dependsOn(generateCoreBindings, robolectricJars)
        systemProperty("robolectric.offline", "true")
        // Robolectric reaches into file descriptors on JDK 17+.
        jvmArgs("--add-exports=java.base/jdk.internal.access=ALL-UNNAMED", "--add-opens=java.base/java.io=ALL-UNNAMED")
        systemProperty("robolectric.dependency.dir", layout.buildDirectory.dir("robolectric").get().asFile.absolutePath)
        systemProperty("terpoir.screenshots", file(screenshotsDir.get()).absolutePath)
        systemProperty("jna.library.path", rustCoreDir.dir("target/debug").asFile.absolutePath)
        outputs.upToDateWhen { false }
    } else {
        // Robolectric starts the app before a test could skip itself.
        filter.excludeTestsMatching("app.terpoir.StoreScreenshots")
        filter.isFailOnNoMatchingTests = false
    }
}
