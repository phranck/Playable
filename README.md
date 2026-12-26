<div align="center">

[![Podlive on the Mac App Store](https://img.shields.io/itunes/v/1210411572?style=flat&color=b266e6&label=Podlive)](https://apps.apple.com/app/podlive/id1210411572)
[![AirplayKit release](https://img.shields.io/github/v/release/phranck/AirplayKit?style=flat&color=6986ff&label=AirplayKit)](https://github.com/phranck/AirplayKit/releases)
[![Podlive on Mastodon](https://img.shields.io/mastodon/follow/108197576822020658?domain=chaos.social&style=flat&color=15c0ea&label=Mastodon)](https://chaos.social/@Podlive)

<img src="Screenshots/hero.png" alt="The shelf of Playable on a Mac with live podcasts, next to a live podcast in Playable on an iPhone" width="860">

</div>

# Playable

Playable plays podcasts while they are being recorded. It shows which shows are live right now and starts them with one tap.

This repository contains Playable for iPhone and CarPlay and Playable for the Mac in one Xcode project. Both apps use the same catalog, accounts and AirPlay code. The Mac app was called Podlive before. Podlive stays in the Mac App Store as an app of its own, and Playable does not take over its data.

## Features

- **Live podcasts.** Podcasts that you can hear now come first. You can sort the catalog by latest activity, by name or by followers.
- **Favorites.** You can follow podcasts as a guest or with an account.
- **Search.** It covers the names and creators of the whole catalog.
- **AirPlay groups.** One broadcast can play on several speakers. Each speaker has its own volume, and a group slider moves them together.
- **Announcements.** The app can tell you when a podcast you follow starts its preshow or goes live, even while it is closed.
- **Volume.** The app can use one level for all podcasts or remember a level for each.

Playable for the Mac is a shelf in a single window:

- Every podcast you subscribe to is a book with its own binding. Click its spine to take it out and read about it. A live podcast stands slightly forward and has a red play button.
- Podcasts without live broadcasts can stand on the shelf too. The Mac reads their feeds itself and keeps the episodes in a database of its own. A broken feed never removes an episode, and a feed that moves never becomes another podcast. If the database is damaged, your subscriptions come back from a list beside it. These subscriptions stay on the Mac on which you made them, all others belong to your account.
- An open book lists its episodes, with filters and a jump to every year. Click one to read its description, links and chapters on a second sheet and to play it. It continues where you stopped, also after a restart. A spine shows the newest episode and how many are new, and Today lists what you started and what is new.
- You can import your subscriptions from another podcast app as an OPML file, at the first start or in the settings of the account, and export all of them there. A podcast in the file is taken for one with live broadcasts only if both have the same feed.
- The pages Today, My Podcasts, Browse, Search and Settings open in the shelf itself.
- The player is a device with displays and real keys at the right end of the shelf. Click it to make it large, and choose amber, blue or white for its displays. AIRPLAY extends it with this Mac, your speakers and their volumes. CHAPTERS shows the chapters of an episode, and CHAT opens the chat of a live podcast.
- SEPARATE takes the player out of the shelf into a window of its own. It keeps playing there when you close the shelf, remembers its place and can stay in front of other windows.
- You can do everything with the keyboard. Hold ⌘ to see every shortcut at the place it belongs to.
- The menu bar item shows which live podcast plays and which of your podcasts are live. Closing the window does not stop the sound.
- The interface is available in English and German. A new language appears at once.

Playable for iPhone also has these features:

- The podcasts that are not live are grouped by their latest activity. Podcasts that have been silent for over a year wait behind a heading that you can open. Every group follows the chosen order.
- Audio continues on the Lock Screen and in the background.
- The iOS player on the Lock Screen and in Control Center shows the creator and the number of listeners. Its Next and Previous buttons, headphones and the car switch between your live favorites.
- A Live Activity appears on the Lock Screen and in the Dynamic Island when a favorite starts its preshow while Playable is open. It follows the broadcast and has a button to listen live.
- CarPlay shows live podcasts and your favorites. A CarPlay build needs [Apple's CarPlay Audio entitlement](https://developer.apple.com/documentation/carplay/preparing-your-ios-app-for-carplay-development).
- The player and the podcast details can take their colors from the cover.
- You can choose between eight app icons in the settings.
- The interface is available in English, German, Spanish, French and Turkish.

## Requirements

| App | Scheme | System |
| --- | --- | --- |
| Playable for iPhone | `Playable` | iOS 18 or later |
| Playable for the Mac | `PlayableMac` | macOS 26 or later |

Swift Package Manager loads the [Parse SDK](https://github.com/parse-community/Parse-SDK-iOS-OSX) and [AirplayKit](https://github.com/phranck/AirplayKit).

## Get started

The iPhone mockups are stored with [Git LFS](https://git-lfs.com). Install it before you clone the repository.

```bash
brew install git-lfs
git clone git@github.com:phranck/Playable.git
cd Playable
git lfs install --local
git lfs pull
open App/Playable.xcodeproj
```

Both apps read the server address and keys from `App/iOS/Parse.plist`. Git ignores the file, so you add it yourself. Its list `Backends` holds one entry for production with `ParseServerUrl`, `ParseApplicationId` and `ParseClientKey`.

The iPhone app also builds without the file. For the Mac app, add `EXCLUDED_SOURCE_FILE_NAMES=Parse.plist` to the `xcodebuild` command. An app without the file has no server connection. Playable never connects in the iOS Simulator.

## Build a test version

Test versions talk only to the staging server, so they never touch real accounts. They are called **Playable Test**, have a badge on their icon and keep their data apart from Playable.

This command builds Playable Test for an iPhone. It takes the staging configuration, a build number and the build configuration. The last line of its output is the path of the signed app. You can install it next to Playable.

```bash
Scripts/build-iphone-staging.sh Config/Staging/Parse.plist 47 Release
```

This command builds Playable Test for the Mac with `Config/Staging/Parse.plist` and installs it in `~/Applications`. You can pass the path of another staging configuration.

```bash
Scripts/install-staging-build.sh
```

The first build with a new identifier needs `ALLOW_PROVISIONING_UPDATES=1` before the command, so that Xcode can register it in the developer account.

**Every build from Xcode talks to the production server, Debug builds too.** Use the scripts to try something out.

### Sign with another developer account

Playable needs three identifiers in the developer account. The Mac app uses the first one, with Associated Domains added:

| Identifier | Capabilities |
| --- | --- |
| `<bundle identifier>` | App Groups, Push Notifications, iCloud with CloudKit |
| `<bundle identifier>.LiveActivity` | App Groups |
| `<bundle identifier>.NotificationService` | App Groups |

The App Group is `group.<bundle identifier>`. Through it, the Live Activity gets the cover, and the notifications get the language and the sound chosen in the app. Announcements come from iCloud: a running Playable on iPhone or Mac, or a running Podlive, reports the start and the end of a broadcast to the shared database of the container `iCloud.work.layered.playable`, and every iPhone and Mac subscribes to its favorites there. The same push updates the catalog of a suspended app. On iPhone, a second, silent subscription covers every podcast. It wakes the app to ask the Podlive server how many podcasts are on air, for the number on the app icon. iOS limits silent pushes and sends none to an app that was swiped away, so the number can be late until the next announcement, background refresh or launch. Playable uses the production data, and test builds use the development data. A change to the reported fields has to be deployed to production in the CloudKit Console first.

The subscriptions belong to the iCloud account, not to one device. All devices with the same account share them, and each device registered for pushes gets all of them. A device that has nothing left to announce, because notifications are off or no podcast is followed, only ends its own registration and leaves the subscriptions to the others. An iPhone that still shows the number on its icon stays registered, so it removes the subscriptions it no longer wants. Changed favorites replace the earlier subscriptions of a device. If another device needed one of the removed subscriptions, it creates it again when Playable is next opened there.

A running Playable for the Mac announces a start at once, because it hears of it from the Podlive server. The push from iCloud follows. The app and the notification extension keep a common list of announced starts in the App Group, so the later one stays quiet. macOS plays its own alert sound for a push. The tone chosen in the settings is heard only while Playable runs.

To sign with a developer account that has neither the group nor push notifications, set `PLAYABLE_ENTITLEMENTS` in `App/Playable.xcconfig` to an empty value. The Live Activity then shows a placeholder instead of the cover. Podcasts you follow are announced only while the app is open, because iCloud cannot reach it.

## Run the tests

The Mac tests run in their own sandbox and without server keys. You can pass a class name to run only that class. Without one, the tests of the package `App/Shared/Books` run first. A name starting with `LWBook` runs only those.

```bash
Scripts/run-tests.sh
Scripts/run-tests.sh LWAudioStreamTapTests
```

`SHELF_MEASURES` adds the measures of the shelf and of large feeds. They need a quiet Mac and write their figures to the temporary folder of the test host.

```bash
TEST_RUNNER_SHELF_MEASURES=1 Scripts/run-tests.sh LWEpisodeLoadTests
```

The iPhone tests run without server keys as well and need an iOS Simulator. `SIMULATOR` selects another device than the iPhone 17e.

```bash
Scripts/run-iphone-tests.sh
SIMULATOR='name=iPhone Air' Scripts/run-iphone-tests.sh LWCatalogViewTests
```

Both scripts need the Xcode release named in `.xcode-version` and stop with another one.

A pull request is tested the way it would be on `main`. This script merges it with the current `main` in a fresh checkout, runs only the tests that the changed files need, and reports the result to GitHub as the commit status **Local tests**:

```bash
Scripts/check-pull-request.sh 123
```

Code of one app starts only the tests of that app, and shared code starts both. Documents start none. If the Mac cannot give the tests a fair run, for example because its screen is locked, its Xcode is another one or the packages are missing, the script says so and ends with status 75. The same happens if a suite takes longer than 45 minutes. It then has to run again later. Building one of the apps once brings the packages.

The tests of the Mac app can run on another Mac over SSH, so that this one stays free. It needs the same Xcode release and a user who is logged in at the screen. The iPhone tests always run on this Mac. `--here` runs all of them here:

```bash
git config playable.testHost <host>
Scripts/check-pull-request.sh --here 123
```

GitHub itself runs no app tests. For a pull request it only checks the scripts and workflows, on Linux.

## Where things are

| Path | Content |
| --- | --- |
| `App/Shared` | Code that both apps use |
| `App/Shared/Episodes` | Reads feeds, keeps podcasts and episodes in SQLite, and imports and exports OPML. `LWPodcastLibrary` is the way in |
| `App/Shared/Books` | Package that paints the podcast books of the shelf, with its fonts and tests |
| `App/iOS` | Playable for iPhone and CarPlay |
| `App/iOS/AppIcons` | The app icons of Playable. The Mac app uses `LiveLight.icon`. Run `Scripts/render-app-icons.sh` after changing one, so the app shows the new light pictures for iOS 18, 26 and 27 |
| `App/LiveActivity` | Live Activity of Playable and the types it shares with the app |
| `App/NotificationService` | Notification extension of both apps. Adds the cover to push notifications, on iPhone also the number for the app icon, and applies the language and sound chosen in the app |
| `App/macOS` | Playable for the Mac |
| `App/Tests` | Tests for iPhone, Mac and shared code |
| `Catalog/bindings` | Chooses a book binding for every podcast by its subject. `select_podcasts.py` picks the podcasts of a language from the Podcast Index database, `assign.py` asks a local language model |
| `Scripts` | Build, test and check scripts |
| `Ressources` | Sources of the app icons |
| `ReleaseNotes` | Release notes of Podlive, the former Mac app |
| `.claude`, `.pi`, `.serena` | Settings of the coding agents. The skill links point to `~/.agents` on the development Mac |

The Swift code of the Mac app has [a README of its own](App/macOS/Swift/README.md).

The Git history starts with Podlive for macOS. The issues have moved here and kept their numbers. A number without an issue here belongs to a pull request in the [Podlive-MacOS repository](https://github.com/phranck/Podlive-MacOS/pulls?q=is%3Apr).

## License

Podlive for macOS has been published under the [MIT](https://layered.mit-license.org) license. No license is granted for Playable.

[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) names the other software in both apps with its holders and licenses.
