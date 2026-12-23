# Changelog

## 1.0.5

* Human chapter narration uses a two-item `just_audio` playlist (the current chapter and the next readable chapter) so playback can continue across chapter and book boundaries. Device voice still starts the next chapter at verse 1. If a recording fails to play, listening falls back to the device voice. Restarting a chapter after autoplay no longer jumps because of a stale playlist index.
* Playback stops cleanly after the last readable chapter of the active text. It does not step into an empty book or a missing chapter such as Revelation 23.
* World English Bible Classic (`eng-web`) streams Winfred W. Henson’s public-domain WEBW recording from PublicDomainAudioBibles.com (2017). Cached files use a separate `webw_` prefix. If a chapter cannot be streamed or cached, or the chapter is deuterocanonical, the device voice reads the `eng-web` text. The other WEB editions that write “the LORD” stay on the eBible.org British Edition recording. Berean Standard Bible stays on the openbible.com recordings.

## 1.0.4

* Listen to a chapter from the reader. Berean Standard Bible uses the public-domain recordings by Bob Souer, Barry Hays, and Jordan Gilbert. World English Bible uses the public-domain eBible.org recording. Other English translations use the device voice. Chapter MP3 files are cached for offline replay, and listening falls back to the device voice when a recording is not available.

## 1.0.3

* Phone reading: the version controls are chips that stay on the screen. Tapping a chip opens a bottom sheet with favourites, a filter, and the texts grouped as English, Hebrew OT, Greek NT, Greek OT, Aramaic/Syriac, Latin, and other. A tick marks the current text. Swipe left or right on the passage to move through the favourite texts. Compare shows two or more texts side by side, or stacked on each verse on a phone.
* Added texts, after checking each licence: Literal Standard Version (CC BY-SA 4.0), Greek Textus Receptus (public domain), Syriac Peshitta New Testament, BFBS 1905 (public domain), Targum Jonathan on the Prophets (Sefaria, public domain), Targums on the Writings (Sefaria, public domain), Targum Onkelos, Yemenite Taj (Sefaria, CC BY-SA), Orthodox Jewish Bible (CC BY 4.0, Hebrew verse numbers), Tischendorf Greek New Testament, 1904 Patriarchal Greek New Testament, Clementine Vulgate, and the Delitzsch Hebrew New Testament. See `SOURCES_AND_LICENCES.md` for what was left out and why.

## 1.0.2

* New search screen: tap the magnifying glass in the top bar. It searches the chosen translation, or every text, fully offline, highlights the matches, and opens the verse you tap. Hebrew and Greek can be typed with or without vowel points and accents.
* Android: the APKs are now signed with the project's own release key instead of the Flutter debug key. Anyone with 1.0.0 or 1.0.1 installed must uninstall it once before installing 1.0.2 (this deletes notes kept in the app). New version code scheme so later updates install over any of the APK files.
* Windows: the program's file details now name Matthew Folson as the company and copyright holder, and the Microsoft Visual C++ runtime files it needs are included in the folder.
* Android and Windows builds now run on GitHub Actions (`release-builds.yml`). iPhone builds still go through TestFlight.


## 1.0.1

The user facing name is now Zagros Bible Study. On an iPhone home screen the label is Zagros Bible, because the full name is too long to show in full. The App Store listing name is Zagros Bible Study App. The bundle id and Android application id are unchanged (`com.mfolson.biblestudy`). The program file on Windows is still `bible_study.exe`.

Android builds in this release show the new name. The Windows download was rebuilt on a Windows PC, so the window title, ProductName, and FileDescription say Zagros Bible Study, and the version is 1.0.1.

## 1.0.0

First public release, with ready to run apps for Windows and Android. iPhone was not yet available.
