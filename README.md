[![Mastodon: @phranck](https://img.shields.io/badge/Mastodon-@phranck-blue.svg?style=flat)](https://chaos.social/@phranck)
[![Mastodon: @Podlive](https://img.shields.io/badge/Mastodon-@Podlive-ca94d4.svg?style=flat)](https://chaos.social/@Podlive)
[![License](https://img.shields.io/badge/license-MIT-c9d840.svg?style=flat)](http://cocoanaut.mit-license.org)
[![Release](https://img.shields.io/github/release/phranck/podlive-macos.svg)]()

# Podlive for macOS

Podlive is a client for iOS, macOS and tvOS to listen to live streaming podcasts. We currently support all livestreams broadcasting via [Ultraschall](http://ultraschall.fm) with [Studio Link On Air](https://studio-link.de).

Our backend is a [Parse-Server](http://parseplatform.org) which is used to collect and control podcast meta data, manage push notifications and all marked favorites for each registered user.

![](screenshot1.png)

## Support the Developer

You can download and use Podlive for macOS free of charge from the [Mac App Store](https://itunes.apple.com/at/app/podlive/id1210411572?l=en&mt=12). If you like it please be a kind person and support me on Patreon. I really, really appreciate it. It will keep me motivated to provide you with updates and even more features in the future... 😍

<div align="center""><a href="https://www.paypal.me/phranck"><img src="https://www.paypalobjects.com/webstatic/de_DE/i/de-pp-logo-150px.png" border="0" alt="PayPal Logo" style="max-width:100%;margin: 64px;" /></a></div>

## How to contribute?
The goal to develop this software was a lag of a personal need, at the beginning. It was just a fun and hobby project, and it still is being developed under the same premise.

We really would like to see passionate developers with tons of ideas to improve and push forward this Mac client.

The Xcode project builds Podlive for macOS and Playable for iPhone. `App/macOS/Objective-C` and `App/macOS/Swift` compile into Podlive. The [Swift README](App/macOS/Swift/README.md) explains how the two languages work together. `App/iOS` contains the Objective-C UIKit app. Both targets use `App/Shared/AppIcon.icon` and compile the Objective-C catalog, session, subscription and LiveQuery code in `App/Shared/Catalog`. Both test targets run the same fixtures in `App/Tests/Shared`. Mac tests also cover the interface in `App/Tests/macOS`.

Podlive was born with the idea in mind to keep ObjC a living language, and that half is still written that way. For all you Swift fans, the code style of the Objective-C looks very familiar. 😉

To contribute, just clone this project and start to develop. *Please avoid to spam us with tons of issues.* It really doesn’t help us. The best way is to fork this project, make your (changes|fixes|additions) and open a pull request. Thanks for understanding.

Running Podlive against the test backend requires access keys. The repository excludes these keys.

> **NOTE: To use these keys please send a request to our [email address](mailto:mail@podlive.io?Subject=Parse-Server-Key-Request)**.

## Developer Notes
Podlive uses `main` as its default branch and `develop` as its integration branch. Create a working branch from `develop` and open a pull request against it.

For more detailed code guidelines please have look at the [Developer Notes](Developer-Notes.md) document.

## Work on Podlive

First you have to fork this repository into your own account. Then you follow these steps (replace `YOURACCOUNT` with your account):

```
git clone https://github.com/YOURACCOUNT/podlive-macos.git
open podlive-macos/App/Podlive.xcodeproj
```

Choose the `Podlive` scheme for macOS 15 or later. Podlive uses Swift Package Manager for the Parse SDK and [PlayableAirplay](https://github.com/phranck/AirplayKit) 0.1.0. Place the local backend configuration in `App/macOS/Supporting Files/Parse.plist`. Git ignores this file. Use Debug for the test backend. `Scripts/run-tests.sh` runs the Mac unit tests in a separate sandbox and excludes `Parse.plist`.

Choose the `Playable` scheme for iOS 18 or later. Simulator previews and automated tests stay offline. The `PlayableTests` bundle uses isolated fixtures and runs without launching the app.

On iPhone, Search matches podcast names and creators across the whole catalog, ignoring case and accents. Each tab keeps its filter and scroll position. Tap the thumb in podcast details to follow or unfollow as a guest. If a save fails, the thumb still shows your choice. Tap Try Again to save it. Once the guest has a server ID, Playable can also resume pending changes after a restart.

Tap the gear in any tab to open **Settings**. Under **Appearance**, choose a light or dark theme or follow iOS with **Auto**. Set **Player Color** to **Dynamic** for a soft glow across the full player that fades from one cover color to the next. Covers keep their colors in the iPhone App Switcher. Under **Audio**, use one volume for all podcasts or remember a level for each. Under **Language**, choose German, English, Spanish, French, Turkish or the system language. The language choice takes effect the next time the app launches.

Open **About Playable** to see the installed version and build, read the story of Podlive and browse the project links. **Acknowledgments** opens from Settings or About Playable and includes the full licenses for Parse SDK, Bolts and libextobjc offline.

Tap **Listen Live** in podcast details to start a broadcast. The mini player above the tabs and the full player control the same stream. Pause keeps the podcast selected. Play rejoins the live broadcast. If the connection drops, tap **Try Again** to reconnect. Stop closes the player.

Playable uses the iOS playback audio session and background audio mode. It publishes the podcast title, creator and cover to Now Playing. You can pause and resume from the Lock Screen. After a call, Playable rejoins the same live broadcast only if it was playing before the call and iOS recommends resuming. If you disconnect your headphones, tap **Play** to resume.

On CarPlay, **Live** lists playable broadcasts and **Favorites** shows the ones you follow. Select a podcast to listen. Now Playing opens when audio starts. The iPhone and CarPlay share one player and one set of favorites.

CarPlay requires [Apple’s CarPlay Audio entitlement](https://developer.apple.com/documentation/carplay/preparing-your-ios-app-for-carplay-development) for the app ID you sign. For a CarPlay build, select the matching provisioning profile manually and enable CarPlay Audio. Ordinary iPhone previews use automatic signing and do not request this entitlement.

The standard iPhone app uses production and keeps its anonymous guest between launches. Both Debug and Release require a local `App/iOS/Parse.plist` with exactly one entry in the `Backends` array. The entry must contain `ParseApplicationId`, `ParseClientKey` and the exact `ParseServerUrl` value `https://parse-server.podlive.eu/parse`. Git ignores the file. Playable builds without it and leaves the backend inactive if the configuration is missing or invalid.

**Playable Test** uses staging in both Debug and Release. Its bundle ID is `work.layered.playable-ios.staging`. It keeps its own guest and has a black S on a yellow circle on its icon. You can install it alongside Playable.

Pass a private file with one entry for `https://parse-server-staging.podlive.eu/parse` and the build number to the script. It builds the tracked working files in a private directory and prints the signed app path. The script defaults to Debug. Pass `Release` for an optimized build.

```bash
Scripts/build-iphone-staging.sh /path/to/staging/Parse.plist 12 Release
```

In the player, choose one or more AirPlay receivers to form a group. Each destination has a native macOS checkbox, and the whole row remains clickable. A spinner replaces a receiver's checkbox while it connects; the checkbox changes only after the connection succeeds. Selecting another receiver adds it while the current members keep playing; deselecting one removes it. Choosing This Mac dissolves the group and returns playback to the local output. This Mac stays fixed above the scrolling speaker list and shows macOS's image of the actual Mac model. The list has room for eight compact speaker rows. A receiver's model subtitle starts with its published AirPlay label. PlayableAirplay then reads a standard UPnP device description when available and updates the subtitle with the receiver's full model name; AirPlay `/info` and the published label are fallbacks. Each connected receiver has its own volume slider and percentage. Speaker volume controls fade in and out while their rows expand and collapse. When a group forms, its average-volume slider slides into the fixed This Mac area; it fades and slides away when the group dissolves. Without a group, that control takes no space. The popover uses AppKit's native opening and closing animation. Group volume preserves differences between receiver levels where possible. The player volume sets all selected receivers to the same level. Speaker and group sliders send intermediate levels while dragged; if a request is still in flight, the latest level is sent when it completes. Levels changed on the receivers or elsewhere on the network appear in the player as they are reported by PlayableAirplay. Podlive retains This Mac's volume independently while AirPlay is selected, so changing a receiver does not change the local playback level when switching back.

Each podcast shows the cover it names in its own feed, because podcasters keep it current there. To find it, Podlive reads the beginning of the feed from the podcaster's server, up to the first episode. Where a podcast has no feed, the feed names no cover, or the feed takes longer than two seconds to answer, Podlive shows the cover StudioLink holds. Podlive remembers each feed's cover between launches, so covers are there at once when it starts, and checks every feed again in the background, so a new cover shows the next time it is drawn. A cover with transparent areas gets a white or black background, whichever its motif stands out against.

Audio Preferences offers **Remember AirPlay speaker volumes**. When enabled, PlayableAirplay restores each receiver's last confirmed level when it reconnects or joins the group. The preference starts off; turning it off leaves saved levels on disk. Receiver rows use neutral device symbols beside the native checkboxes.

## Contact

* :envelope: [Write us an email](mailto:mail@podlive.io)
* :bird: [Ping us on Twitter](https://twitter.com/PodliveApp)
* :memo: [Read our blog](https://podlive.io/blog)

## License
This software is published under the [MIT License](http://woodbytes.mit-license.org).

Podlive ships other people's code as well, and [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) names every piece of it with its holder and its licence. The app ships that same file and reads it for the Acknowledgements page of its About panel, so the two cannot disagree.

## Documentations

* [Parse macOS Guide](http://parseplatform.github.io/docs/macos/guide/)
* [Parse macOS SDK releases](https://github.com/parse-community/Parse-SDK-iOS-OSX/releases)
* [Parse API Reference](https://parseplatform.github.io/Parse-SDK-iOS-OSX/api/)
* [Introducing Parse Push for macOS](http://blog.parse.com/announcements/introducing-parse-push-for-os-x/)
* [List of Radio-Stream URLs](http://www.chip.de/artikel/Webradio-Live-Stream-Alle-Sender-im-ueberblick_56137550.html)
* [APNS Payload Key Reference](https://developer.apple.com/library/content/documentation/NetworkingInternet/Conceptual/RemoteNotificationsPG/PayloadKeyReference.html#//apple_ref/doc/uid/TP40008194-CH17-SW1)
