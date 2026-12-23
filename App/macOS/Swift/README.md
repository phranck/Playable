# Swift in Playable for macOS

New Mac features belong here in Swift and SwiftUI. The Objective-C implementation lives in `../Objective-C`.

Both folders compile into the `PlayableMac` target, which builds Playable for the Mac.

## The boundary

The bridging header `Playable-Bridging-Header.h` exists only for the code shared with the iPhone app in `../../Shared` and `../../NotificationService`. Screens do not use what it declares. Pass data into them so they stay independent of the Objective-C managers, categories and singletons.

The Objective-C side reaches this one through the header the Swift compiler generates for the target, `PlayableMac-Swift.h`. A type that has to be reachable from there is `@objc` and carries the project's Objective-C prefix, so `AboutWindowController` arrives on that side as `LWAboutWindowController`. Everything else carries no prefix, because Swift already namespaces it by module.

Expose a Swift type only when the Objective-C code needs it.

## Where a shared value lives

Where both halves need the same value, it is declared here and read from there. `PlayableFont` holds the names of the app's typeface and `NSFont+Playable.m` answers its class methods from it, so the three font names exist once rather than once per language.

## Layout

`Design` holds what several screens share. Below that comes one folder per screen or feature, holding its views, its window controller and the data it puts on screen.
