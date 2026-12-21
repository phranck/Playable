# Third-party notices

Podlive ships other people's code, and this file says whose. Every entry names the holder and the licence as that project states them, and links to the project itself rather than to a copy of it.

The app reads this file for the Acknowledgements page of its About panel, so what a listener sees and what the repository says are one thing. `App/macOS/Swift/About/AboutContent.swift` parses it, and the Resources build phase copies it into the bundle.

An entry set a step in arrives inside the one above it. Those entries answer to PlayableAirplay's own `NOTICE`, which is where a change to them happens. `Scripts/check-notices.sh` binds the reviewed copy of that notice to the exact PlayableAirplay version and revision in `Package.resolved` on every test run. A package update stops the run until its notice and these credits have been reviewed again.

## Software

[libextobjc](https://github.com/jspahrsummers/libextobjc)
Justin Spahr-Summers · MIT

[Bolts](https://github.com/parse-community/Bolts-ObjC)
Facebook, Inc. · BSD

[Parse SDK for iOS and macOS](https://github.com/parse-community/Parse-SDK-iOS-OSX)
Parse, LLC. · BSD

[PlayableAirplay](https://github.com/phranck/PlayableAirplay)
phranck · MIT

  [swift-crypto](https://github.com/apple/swift-crypto)
  The SwiftCrypto Project · Apache-2.0

  [BigInt](https://github.com/attaswift/BigInt)
  Károly Lőrentey · MIT

## Typeface

[Proxima Nova and Proxima Nova Soft](https://www.marksimonson.com)
Mark Simonson · Commercial font licence

## What is pinned and does not ship

`Package.resolved` pins more than the app contains, because resolving a package fetches it whether or not a product links it. Starscream, Bolts-Swift and swift-asn1 are pinned and reach no build of Podlive: the first two belong to the Parse LiveQuery product, which this app does not link, and the third to parts of swift-crypto that the Apple platforms replace with CryptoKit. The built application carries `Bolts.o`, `ParseCore.o`, `CPlayableAirplay.o`, `PlayableAirplaySender.o`, `PlayableAirplayDevices.o`, `Crypto.o` and `BigInt.o`, which is the list above.
