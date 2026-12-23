# Zagros Bible Study reader (Windows, Android, iPhone)

A Flutter reader for `bible.sqlite`, the database built by `../pipeline`. Bible texts stay on the device. Optional chapter audio can stream public-domain BSB recordings, Winfred W. Henson’s Yahweh recording for World English Bible Classic (`eng-web`), and the British Edition WEB recording for the other WEB editions, and cache those MP3 files for later offline listening; every other English translation is read with the device voice. Windows, Android and iPhone are the targets; the Linux build exists only so Hebrew and Greek rendering can be checked on the build box.

**Android and iPhone:** see `../MOBILE.md`. In short: install the Android APK from the GitHub release by opening it on the phone and allowing installs from that source; the first launch takes about a minute while the database is unpacked; an iPhone build needs a Mac and an Apple Developer account, which are parked.

The Flutter project is this `app/` folder (the root of a checkout of [MEFolson/bible-study-app](https://github.com/MEFolson/bible-study-app) is one level above it).

## The Bible database (needed for tests and Android / iPhone builds)

`bible.sqlite` is not in git (it is 445 MB). Desktop builds look for it on disk; Android and iPhone builds pack it into the app with `tool/pack_db.py`.

The easiest source is the GitHub release (same file the pipeline produces):

```
# from the repository root
mkdir -p data/build
curl -L -o data/build/bible.sqlite.gz \
  https://github.com/MEFolson/bible-study-app/releases/download/v1.0.0/bible.sqlite.gz
gzip -dc data/build/bible.sqlite.gz > data/build/bible.sqlite
cd app
python3 tool/pack_db.py
```

`pack_db.py` writes compressed parts into `app/assets/db/` (gitignored). After that, `flutter test` and `flutter build apk` have what they need. You can also build `data/build/bible.sqlite` yourself with `python3 pipeline/build.py` from the repository root (see the root `README.md`).

## Run it on Windows

1. Install Flutter for Windows desktop by following https://docs.flutter.dev/platform-integration/windows/setup . You need Git for Windows and Visual Studio 2022 (not VS Code) with the "Desktop development with C++" workload. Then run `flutter doctor` in a terminal and fix anything it reports for Windows. Tested here with Flutter 3.47.9.
2. Clone or copy the repository so that `data\build\bible.sqlite` sits next to the `app` folder (see above). The Flutter project is `app/`, not `app/app`.
3. In a terminal (PowerShell or Command Prompt):

   ```
   cd app
   flutter pub get
   flutter run -d windows
   ```

   If Flutter asks you to turn on Developer Mode (needed for plugins), open Settings, then System, then For developers, switch Developer Mode on, and run the command again.

4. For a version you can start without Flutter: `flutter build windows`. The program is then `build\windows\x64\runner\Release\bible_study.exe`. Keep the whole `Release` folder together.

The first build needs internet access once: `flutter pub get` fetches packages and the `sqlite3` package fetches its prebuilt SQLite library (with full text search) during the build. Reading the Bible texts never uses the network. Streaming chapter audio does, until that chapter is cached.

## Where to put bible.sqlite

The app looks in this order and uses the first file it finds:

1. `--db=PATH` on the command line, for example `flutter run -d windows --dart-entrypoint-args=--db=D:\bible\bible.sqlite`, or `bible_study.exe --db=D:\bible\bible.sqlite`
2. The `BIBLE_DB` environment variable
3. `data\bible.sqlite` next to `bible_study.exe` (the Windows build copies `..\data\build\bible.sqlite` there for you)
4. `bible.sqlite` next to `bible_study.exe`
5. `%APPDATA%\BibleStudy\bible.sqlite`
6. `data\build\bible.sqlite` in the current folder or any folder above it

If none exists, the app shows every path it checked. It opens the file read only.

## Your notes

Notes are written to a separate `user.sqlite` in the app's support folder, under `%APPDATA%` on Windows. The exact path is shown under the notes box and in Sources and licences. `bible.sqlite` is never written to.

## What works

* Whole canon navigation: a book list (Old Testament, New Testament, deuterocanonical books), a chapter grid, previous and next chapter, and verse scrolling.
* One passage screen. The original language column is on the left and an English version beside it.
  * Old Testament: Hebrew (STEP TAHOT) right to left, with vowel points and accents exactly as stored. An optional Septuagint column (Brenton Greek, Swete, or Swete Old Greek) can be switched on.
  * New Testament: TAGNT words that are in NA28 (default), SBLGNT, Robinson Pierpont Byzantine 2018, or Nestle 1904.
  * Deuterocanonical books: Brenton Greek.
* English: any of the 36 English texts in the database. Berean Standard Bible is the default.
* Rows follow KJV verse numbers. Hebrew verses with different numbering (for example Malachi 3:19 to 24, which is Malachi 4:1 to 6 in English, and Psalm titles) are placed in the matching English row, using TAHOT's own alternative reference data, and labelled with their Hebrew number. Septuagint columns keep their own numbering and say so in the column header.
* Tap a Hebrew or Greek word (TAHOT, TAGNT, Byzantine, Nestle 1904) to see its transliteration, word gloss, lemma, morphology and Strong's numbers, with the entry from STEP TBESH or TBESG and from Open Scriptures Strong's. If an extended Strong's id is missing from the STEP lexicon, the panel says so and shows the base number entry. The panel also shows the word exactly as published, with its / and \ morpheme dividers.
* Cross references: each verse shows how many it has. Tap the count or the verse number to list them (OpenBible.info, ordered by votes, with a preview in your English version). Tap one to jump there.
* Notes stub: two separate tabs, "What the text says" and "Interpretation", saved per verse in user.sqlite. Notes never appear inside the Bible text.
* Search (the magnifying glass in the top bar, since 1.0.2): searches the chosen translation, or every text, through the offline `verse_fts` index. Words must all appear; put a phrase in "quotes"; end a word with * to match its beginning. Accents, Hebrew vowel points and capitals are ignored for matching only, using the same fold as `pipeline/build.py`. Typing Hebrew searches the Hebrew Old Testament and typing Greek searches the Greek texts. Matches are highlighted; tap a result to open that verse in the reader, in the text it was found in.
* Larger and smaller text, settings remembered between runs, and a Sources and licences screen read from the database.
* Listen: the play button in the top bar reads the current chapter. BSB can use Bob Souer, Barry Hays, or Jordan Gilbert. World English Bible Classic (`eng-web`) uses Winfred W. Henson’s public-domain WEBW recording. The other WEB editions use the public-domain eBible.org British Edition recording. Other English texts use the device voice. Long-press a verse number to start from that verse. Cached audio size and a clear-cache control are in the audio settings sheet.

## Signing a release APK

Since 1.0.2 the published APKs are signed with the project's own release key (certificate `CN=Matthew Folson, O=Zagros Bible Study, C=GB`), not the Flutter debug key. The keystore and its passwords are never committed. GitHub Actions gets them from repository secrets (see `.github/workflows/release-builds.yml`).

To sign locally, put this in `android/key.properties` (gitignored):

```
storePassword=...
keyPassword=...
keyAlias=...
storeFile=/absolute/path/to/release.jks
```

`flutter build apk --release` then signs with that key. Without `key.properties` a release build now stops with an error, so a debug signed file cannot be published by mistake. For a private test build only, set `ZAGROS_ALLOW_DEBUG_RELEASE=1`.

Android version codes: `versionCode = pubspec build number * 10 + ABI digit` (1 armeabi-v7a, 2 arm64-v8a, 4 x86_64, 9 universal). A newer build always has a higher code than any APK of an older build, so upgrades install whichever file a phone had. See `android/app/build.gradle.kts`.

`key.properties`, `*.jks` and `*.keystore` are in `.gitignore`.

## Fonts

Bundled in `assets/fonts`: Ezra SIL 2.51 for Hebrew and Gentium 7.000 (the new name for Gentium Plus) for Greek and English, both under the SIL Open Font License, with their licence files. SBL fonts are not used. Details and checksums: `../LICENSES/fonts/README.md`.

## Checks on the build box (Linux)

* `flutter test` also unpacks the bundled phone database exactly as the phone does and checks it is byte identical to `bible.sqlite`. It runs checks against the real database: Hebrew text kept in its published order (byte check on Genesis 1:1), vowel points present, the Malachi mapping, Strong's lookups, cross references, the database being read only, and notes kept apart. All 8 pass.
* `tool/screenshots.sh` renders the Linux build on a virtual screen and saves the pictures in `../docs/screenshots`. `tool/click_test.sh` clicks a Hebrew word and a cross reference with real mouse input and captures the screen.

The Windows build has not been run yet, because this box is Linux. Rendering on Windows still needs to be confirmed on Matthew's PC.
