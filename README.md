# Infinitary Mobile

A native Android starting point built with Kotlin and Gradle. The app currently displays a placeholder and has no network service or release configuration.

## Pinned build toolchain

Use this Linux x86-64 build tuple; CI checks the package revisions and fails instead of selecting a different revision.

| Component | Pin | Source and integrity | License | Update owner |
| --- | --- | --- | --- | --- |
| Temurin JDK | 17.0.21.1+2 | [Eclipse Adoptium release](https://github.com/adoptium/temurin17-binaries/releases/tag/jdk-17.0.21.1%2B2), Linux x64 archive SHA-256 `0b0ac5eab6db6abaec68c9913bcddb31321e5da411c45073d520d9c125e6f7b4` | GPL-2.0 with the OpenJDK Classpath Exception | Android build maintainers |
| Gradle wrapper and distribution | 8.13 | [Gradle binary distribution SHA-256](https://services.gradle.org/distributions/gradle-8.13-bin.zip.sha256): `20f1b1176237254a6fc204d8434196fa11a4cfb387567519c61556e8710aed78`; wrapper JAR SHA-256 `81a82aaea5abcc8ff68b3dfcb58b3c3c429378efd98e7433460610fecd7ae45f` | Apache-2.0 | Android build maintainers |
| Android Gradle Plugin | 8.13.2 | [Android release notes](https://developer.android.com/build/releases/past-releases/agp-8-13-0-release-notes) | Apache-2.0 | Android build maintainers |
| Kotlin Gradle Plugin | 2.3.21 | [JetBrains compatibility guidance](https://kotlinlang.org/docs/gradle-configure-project.html) | Apache-2.0 | Android build maintainers |
| Kotlin standard library | 2.3.21 | [Kotlin standard library source](https://github.com/JetBrains/kotlin/tree/v2.3.21/libraries/stdlib) | Apache-2.0 | Android build maintainers |
| AndroidX Test runner | 1.6.2 | [Google Maven artifact](https://dl.google.com/dl/android/maven2/androidx/test/runner/1.6.2/runner-1.6.2.pom) | Apache-2.0 | Android test maintainers |
| AndroidX Test JUnit extension | 1.2.1 | [Google Maven artifact](https://dl.google.com/dl/android/maven2/androidx/test/ext/junit/1.2.1/junit-1.2.1.pom) | Apache-2.0 | Android test maintainers |
| Android SDK platform | 36, revision 2 | [Google SDK package catalog](https://dl.google.com/android/repository/repository2-3.xml) | Android SDK License | Android platform maintainers |
| Android SDK tools | Build Tools 35.0.0; command-line tools 19.0; platform-tools 37.0.3; emulator 37.3.10 | Exact package revisions are checked by `scripts/verify-android-sdk.sh` against installed `source.properties` files | Android SDK License | Android platform maintainers |
| Emulator images | API 29 default x86_64 revision 8 and API 36 default x86_64 revision 2 | Exact package revisions are checked before emulator tests | Android SDK License | Android platform maintainers |
| GitHub checkout action | Immutable commit `3d3c42e5aac5ba805825da76410c181273ba90b1` | [Upstream action source](https://github.com/actions/checkout/tree/3d3c42e5aac5ba805825da76410c181273ba90b1) | MIT | Android build maintainers |

The app runtime uses the Kotlin standard library at 2.3.21. The instrumentation test uses AndroidX Test runner 1.6.2 and its JUnit extension 1.2.1; the generation command below records these test-only dependencies and their transitives. Strict dependency locking covers every app configuration, so resolving a configuration without lock state fails. CI requires both the tracked `app/gradle.lockfile` and `gradle/verification-metadata.xml` before building; after the clean build and offline APK rebuild, it records the `:app:dependencies` report in the workflow logs. Gradle verifies resolved artifacts against the checked-in SHA-256 metadata. AAPT2 is platform-specific, so keep verified Linux and macOS artifact entries when regenerating metadata on either host. To regenerate the files after an intentional dependency change, use an isolated machine with the pinned JDK and public repositories, then run:

```sh
./gradlew --no-daemon --console=plain --write-locks --write-verification-metadata sha256 \
  :app:assembleDebug \
  :app:lintDebug \
  :app:testDebugUnitTest \
  :app:assembleDebugAndroidTest \
  :app:dependencies
```

This resolves the application build, lint, unit-test and instrumentation APK inputs, and produces the app dependency report without launching an emulator. Review and commit both generated files together; CI fails before its first build if either is missing or untracked. Keep proposed libraries out of the project until their owner chooses and verifies their exact versions. Toolchain updates should change explicit pins and integrity values together, regenerate and review the lock/verification files, then pass the clean/offline build and both emulator checks.

## Local build and checks

1. Install the pinned JDK and Android SDK packages using Android Studio's SDK Manager or your approved package setup. The CI installer does not accept Android SDK license terms; it requires any needed terms to have been accepted already.
2. Set `JAVA_HOME`, `ANDROID_SDK_ROOT` (or `ANDROID_HOME`), and add the SDK platform-tools to `PATH`. The verifier, installer and smoke launcher parse `local.properties` with Java Properties; if `sdk.dir` is set, it and any set Android SDK environment paths must resolve to the same directory Gradle uses.
3. Verify the JDK, wrapper and installed SDK packages:

   ```sh
   scripts/verify-jdk.sh
   scripts/verify-gradle-wrapper.sh
   scripts/verify-android-sdk.sh
   ```

4. Build from clean outputs, then rebuild offline using the populated Gradle cache:

   ```sh
   ./gradlew --no-daemon clean :app:assembleDebug
   ./gradlew --offline --no-daemon --rerun-tasks clean :app:assembleDebug
   ```

5. Run lint and the JVM unit-test task:

   ```sh
   ./gradlew --no-daemon :app:lintDebug :app:testDebugUnitTest
   ```

   The starter contains no JVM unit-test sources yet, so Gradle reports that task as `NO-SOURCE`; the instrumented launch check below exercises the existing screen.

The Android smoke launcher is intended for an isolated Ubuntu CI runner with KVM acceleration. Each invocation creates a fresh `ANDROID_USER_HOME` and `ANDROID_AVD_HOME` below a unique runner-temp directory, so it does not reuse or overwrite an inherited or saved AVD. It refuses to start when ADB already reports targets, creates the AVD without force-overwrite, binds the test task to its serial, verifies the actual API level, checks the launcher-visible greeting and permissions, and runs the test three times. Cleanup stops only the emulator process it started and removes only that fresh directory. Public Android test artifacts may resolve during the first instrumentation run. The API 29 run also confirms that the assertion rejects a changed placeholder before restoring the source file.

```sh
scripts/run-emulator-smoke.sh 29
scripts/run-emulator-smoke.sh 36
```

## Credential-free CI

`.github/workflows/android-checks.yml` runs on branch pushes with only `contents: read`. Checkout uses GitHub's ephemeral read-only token and does not persist it in Git configuration. The job has no repository secrets or app/service credentials: it downloads a public JDK archive, verifies its SHA-256 before use, verifies the wrapper and Android SDK package revisions, builds clean and offline, runs lint and unit tasks, and tests the existing app on stock API 29 and API 36 images. It does not contact Firebase, GCP, a relay, a production endpoint or signing services.

The platform-level smoke test launches the installed package through its launcher intent, verifies the visible greeting, checks that the app does not request `INTERNET`, and asserts that the emulator is at the API level selected by the launcher. Before each smoke-test invocation, CI records the runner identity, KVM device identity, numeric ACL and available udev tags. If the character device exists but the runner lacks read/write access, CI grants read/write only to that workflow user without writing the ACL mask. It stops if the existing mask—or owning-group permissions when no mask exists—cannot provide read/write, and verifies the mask after the grant. Each preflight verifies emulator acceleration, never creates a missing device or disables acceleration, and leaves the smoke launcher’s own KVM guard active. Before the emulator checks, CI runs a disposable ACL-tool fixture that narrows the mask between the read and write and verifies that the preflight leaves it unchanged and fails closed; it also checks the grant when no mask existed. Lint and instrumentation resolve public build artifacts online; the separate APK rebuild remains offline.
