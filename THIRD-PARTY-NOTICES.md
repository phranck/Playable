# Third-party notices

Playable ships other people's code, and this file says whose. Every entry names the holder and the licence as that project states them, and links to the project itself rather than to a copy of it.

The app reads this file for the Acknowledgements page of its About panel, so what a listener sees and what the repository says are one thing. `App/macOS/Swift/About/AboutContent.swift` parses it, and the Resources build phase copies it into the bundle.

An entry set a step in arrives inside the one above it. Those entries answer to AirplayKit's own `NOTICE`, which is where a change to them happens. `Scripts/check-notices.sh` binds the reviewed copy of that notice to the exact AirplayKit version and revision in `Package.resolved` on every test run. A package update stops the run until its notice and these credits have been reviewed again.

## Software

[libextobjc](https://github.com/jspahrsummers/libextobjc)
Justin Spahr-Summers · MIT

[Bolts](https://github.com/parse-community/Bolts-ObjC)
Facebook, Inc. · BSD

[Parse SDK for iOS and macOS](https://github.com/parse-community/Parse-SDK-iOS-OSX)
Parse, LLC. · BSD

[AirplayKit](https://github.com/phranck/AirplayKit)
phranck · MIT

  [swift-crypto](https://github.com/apple/swift-crypto)
  The SwiftCrypto Project · Apache-2.0

  [BigInt](https://github.com/attaswift/BigInt)
  Károly Lőrentey · MIT

[PlutoVG](https://github.com/sammycage/plutovg)
Samuel Ugochukwu · MIT

[FreeType](https://freetype.org)
David Turner, Robert Wilhelm, Werner Lemberg · FreeType License

[stb](https://github.com/nothings/stb)
Sean Barrett · MIT

## Typeface

[Proxima Nova Soft](https://www.marksimonson.com)
Mark Simonson · Commercial font licence

## Fonts of the player

The player is lettered in these two. Both licence texts lie beside the fonts in `App/macOS/Supporting Files/Fonts` and ship inside the app.

[JetBrains Mono](https://github.com/JetBrains/JetBrainsMono)
The JetBrains Mono Project Authors · SIL Open Font License 1.1

[Barlow Condensed](https://github.com/jpt/barlow)
The Barlow Project Authors · SIL Open Font License 1.1

## Fonts of the books

The books of the shelf are set in these fonts. Each file in `App/Shared/Books/Sources/LWBooks/Resources` is one weight with fewer characters and a name of its own, because some of these licences reserve the original name. Copyright and licence stay inside every file. `App/Shared/Books/Fonts/build.py` makes them from the originals.

[Source Serif 4](https://github.com/adobe-fonts/source-serif)
Adobe · SIL Open Font License 1.1

[Gelasio](https://github.com/SorkinType/Gelasio)
The Gelasio Project Authors · SIL Open Font License 1.1

[Baskervville](https://github.com/anrt-type/ANRT-Baskervville)
The Baskervville Project Authors · SIL Open Font License 1.1

[Vollkorn](https://github.com/FAlthausen/Vollkorn-Typeface)
The Vollkorn Project Authors · SIL Open Font License 1.1

[EB Garamond](https://github.com/octaviopardo/EBGaramond12)
The EB Garamond Project Authors · SIL Open Font License 1.1

[Lora](https://github.com/cyrealtype/Lora-Cyrillic)
The Lora Project Authors · SIL Open Font License 1.1

[Playfair Display](https://github.com/clauseggers/Playfair-Display)
The Playfair Display Project Authors · SIL Open Font License 1.1

[Inter](https://github.com/rsms/inter)
The Inter Project Authors · SIL Open Font License 1.1

[Figtree](https://github.com/erikdkennedy/figtree)
The Figtree Project Authors · SIL Open Font License 1.1

[Jost](https://github.com/indestructible-type/Jost)
The Jost Project Authors · SIL Open Font License 1.1

[Cabin](https://github.com/impallari/Cabin)
The Cabin Project Authors · SIL Open Font License 1.1

[Ysabeau](https://github.com/CatharsisFonts/Ysabeau)
The Ysabeau Project Authors · SIL Open Font License 1.1

[Arimo](https://github.com/googlefonts/arimo)
The Arimo Project Authors · SIL Open Font License 1.1

[Nunito](https://github.com/googlefonts/nunito)
The Nunito Project Authors · SIL Open Font License 1.1

[M PLUS Rounded 1c](https://fonts.google.com/specimen/M+PLUS+Rounded+1c)
The Rounded M+ Project Authors · SIL Open Font License 1.1

[JetBrains Mono](https://github.com/JetBrains/JetBrainsMono)
The JetBrains Mono Project Authors · SIL Open Font License 1.1

[Bitter](https://github.com/solmatas/BitterPro)
The Bitter Project Authors · SIL Open Font License 1.1

[Courier Prime](https://github.com/quoteunquoteapps/CourierPrime)
The Courier Prime Project Authors · SIL Open Font License 1.1

[Noto Sans SC and Noto Sans KR](https://github.com/notofonts/noto-cjk)
Adobe · SIL Open Font License 1.1

## Full licence texts of the books

The complete texts lie in [`App/Shared/Books/Sources/LWBooks/Resources/Licenses`](App/Shared/Books/Sources/LWBooks/Resources/Licenses) and ship inside the app, in `Resources/Licenses` of `Books_LWBooks.bundle`:

- [`OFL.txt`](App/Shared/Books/Sources/LWBooks/Resources/Licenses/OFL.txt): the SIL Open Font License with the copyright line of every font of the books
- [`PlutoVG.txt`](App/Shared/Books/Sources/LWBooks/Resources/Licenses/PlutoVG.txt): the MIT License of PlutoVG
- [`FreeType.txt`](App/Shared/Books/Sources/LWBooks/Resources/Licenses/FreeType.txt): the FreeType Project License
- [`stb.txt`](App/Shared/Books/Sources/LWBooks/Resources/Licenses/stb.txt): the licence of stb

The textures of the books, which are the marbled paper, the worn edges and the rubbed color, are our own work. `App/Shared/Books/Textures/build.py` draws them with fixed seeds.

## What is pinned and does not ship

`Package.resolved` pins more than the app contains, because resolving a package fetches it whether or not a product links it. Starscream, Bolts-Swift and swift-asn1 are pinned and reach no build of Playable for the Mac: the first two belong to the Parse LiveQuery product, which this app does not link, and the third to parts of swift-crypto that the Apple platforms replace with CryptoKit. The built application carries `Bolts.o`, `ParseCore.o`, `CAirplayKit.o`, `AirplayKitSender.o`, `AirplayKitDevices.o`, `Crypto.o` and `BigInt.o`, which is the list above. The package `App/Shared/Books` in this repository adds `LWBooks.o`, `Books.o` and `PlutoVG.o`. PlutoVG brings the parts of FreeType and stb it is built from. Portions of this software are copyright © 2006 The FreeType Project (https://freetype.org). All rights reserved.
