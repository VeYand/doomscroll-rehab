# Doomscroll Rehab

Keep the videos you chose. Cut the feeds that keep choosing for you.

Doomscroll Rehab builds two Android apps locally from official APKs. Each installs alongside the original under a separate package name and needs its own sign-in. No root required.

| Build | Required input | What changes |
| --- | --- | --- |
| **Instaglam** | Instagram `458.0.0.58.163` (base + splits) | Reels can be left swipeable only in Friends. Pull-to-refresh is disabled in the Reel viewer. Individual Reels still open. |
| **YouTune** | YouTube `21.40.163` (single APK) | Hide Shorts, open individual Shorts links in the regular player, and apply Reseam's Fix playback patch. |

Tested on a Galaxy S25 Ultra running Android 17. These exact builds are outside Reseam 1.18.0's declared compatibility matrix. The script pins the versions and stops if a patch or validation fails.

## 1. Get the tools

Use Windows x64, PowerShell 7, Java 21, Python 3, and [Android SDK Platform-Tools](https://developer.android.com/tools/releases/platform-tools). Put `adb` and `python` on PATH. If needed, set `JAVA_HOME` to your Java 21 directory.

Download these release assets into `tools/`:

| Local file | Official release |
| --- | --- |
| `reseam.exe` | [Reseam CLI 1.6.0](https://github.com/Reseam/reseam/releases/tag/v1.6.0), rename the Windows x64 executable |
| `official.reseam` | [Reseam Patches 1.18.0](https://github.com/Reseam/patches/releases/tag/v1.18.0), rename `reseam-patches.reseam` |
| `uber-apk-signer.jar` | [uber-apk-signer 1.3.0](https://github.com/patrickfav/uber-apk-signer/releases/tag/v1.3.0), rename the JAR |

The build script verifies these three files against pinned SHA-256 digests, verifies the patch bundle signature, and checks the publisher certificates of the input APKs. It accepts the Google and Meta signing certificates from the tested APK variants on Android 13 and later.

For Instagram, run this from the repository root to download the smali tools and their dependencies from Maven Central:

```powershell
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force tools | Out-Null
$libraries = @(
  'org.smali:baksmali:2.5.2', 'org.smali:smali:2.5.2',
  'org.smali:dexlib2:2.5.2', 'org.smali:util:2.5.2',
  'org.antlr:antlr:3.5.2', 'org.antlr:antlr-runtime:3.5.2',
  'org.antlr:stringtemplate:3.2.1', 'antlr:antlr:2.7.7',
  'com.beust:jcommander:1.64', 'com.google.guava:guava:27.1-android',
  'com.google.guava:failureaccess:1.0.1', 'com.google.code.findbugs:jsr305:3.0.2'
)
foreach ($library in $libraries) {
  $group, $artifact, $version = $library.Split(':')
  $file = "$artifact-$version.jar"
  $url = "https://repo.maven.apache.org/maven2/$($group.Replace('.', '/'))/$artifact/$version/$file"
  Invoke-WebRequest $url -OutFile "tools/$file"
  $expected = (Invoke-RestMethod "$url.sha1").Trim()
  if ((Get-FileHash "tools/$file" -Algorithm SHA1).Hash -ne $expected) {
    throw "Checksum mismatch: $file"
  }
}
```

## 2. Get the original APKs and build

Use the versions in the table above. Place the single YouTube APK in `input/`. For Instagram, use `base.apk` and every `split_*.apk` from the same installation. If the matching Instagram version is already on a phone, enable USB debugging and copy the installer files:

```powershell
New-Item -ItemType Directory -Force input/instagram | Out-Null
adb shell pm path --user 0 com.instagram.android | ForEach-Object {
  if ($_ -match '^package:(.+\.apk)$') {
    adb pull $Matches[1] input/instagram
    if ($LASTEXITCODE -ne 0) { throw 'adb pull failed' }
  }
}
```

Build either app:

```powershell
.\build.ps1 -App YouTube -InputPath .\input\YouTube_21.40.163.apk
.\build.ps1 -App Instagram -InputPath .\input\instagram
```

Keep the signing files (`.pk8` and `.der`) inside each app's output directory private. Reusing the same output directory keeps the signing identity for subsequent updates. Android requires the same signing key to update an installed copy and retain its data. When upgrading from YouBube, keep YouBube.pk8 and YouBube.der in the YouTube output directory. The script reuses that pair to sign YouTune.apk. Intermediate `build/instagram-work-*` directories can be removed after a successful build.

## 3. Install and configure

For tap-to-install Instaglam, download `APKEditor-1.4.9.jar` from the official [APKEditor release](https://github.com/REAndroid/APKEditor/releases/tag/V1.4.9) and save it as `tools/APKEditor.jar`. Run:

```powershell
.\build.ps1 -App Instagram -InputPath .\input\instagram -Standalone
```

Copy `build/instagram-standalone/Instaglam.apk` to the phone, tap it in the Android file manager, and confirm **Install**. Android's built-in installer can install this single file.

We tested the standalone APK as an update over the split build on a Galaxy S25 Ultra running Android 17. Instaglam opened to the signed-in home screen, with the Reels tab still hidden. The merged APK carries the native libraries from your input splits, so use an input set that matches the target phone's CPU architecture.

### Install over USB

Connect your phone with USB debugging and confirm it appears in `adb devices`.

```powershell
adb install -r --user 0 .\build\youtube\YouTune.apk

$apkFiles = @(Get-ChildItem .\build\instagram -File -Filter '*.apk' | ForEach-Object FullName)
adb install-multiple -r --user 0 @apkFiles
```

**Instaglam.** In your profile, open **Reseam Settings**, enable **Disable Reels swiping**, and restart. The local patch makes an exception for Friends. To hide the bottom Reels button, set **Navigation bar → Second tab → None**. You can open Friends directly with:

```powershell
adb shell am start --user 0 -a android.intent.action.VIEW -d instagram://friend_lane -p app.reseam.android.instagram
```

**YouTune.** Open **Settings → Reseam Settings → Shorts → Disable Shorts**. If playback stalls, check that **Fix playback** is enabled in Reseam Settings. The modified app uses its own Google sign-in and token handling, so check that playback and account features work before switching to it. [Reseam sign-in source](https://git.reseam.app/reseam/patches/src/tag/v1.18.0/shared/gmscore)

## Verified and open

- In Instagram Friends, swiping moved forward and back. Pulling down from the first Reel did not replace it.
- A Reel opened from a profile stayed on the same video after swiping. The main Reels tab was hidden in settings, so it was not independently tested.
- Shorts disappeared from the YouTube feed in the test installation. After adding Fix playback, one test video played beyond one minute.
- Android can report a stale Instagram optimization profile after DEX changes. If ADB reports a finalization warning, use `adb shell pm path --user 0 app.reseam.android.instagram` and compare the SHA-256 of the installed base APK against the local output.

If you report an issue, include the app version, Android version, build command, and steps to reproduce. Remove account names, device serials, local paths and tokens from any logs you share.

## Source and credits

The repository distributes patch scripts and build instructions. Build your copy locally from the original APKs. See [LICENSE](LICENSE) and [NOTICE.md](NOTICE.md) for the license and upstream credits.
