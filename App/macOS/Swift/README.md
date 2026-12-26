# Swift in Playable for macOS

The interface, the shelf, is written in Objective-C with AppKit and lives in `../Objective-C/Shelf`. This folder holds the parts of the Mac app that are written in Swift.

Both folders compile into the `PlayableMac` target, which builds Playable for the Mac.

## The boundary

The bridging header `Playable-Bridging-Header.h` exists only for the code shared with the iPhone app in `../../Shared` and `../../NotificationService`.

The Objective-C side reaches this one through the header the Swift compiler generates for the target, `PlayableMac-Swift.h`. A type that has to be reachable from there is `@objc` and carries the project's Objective-C prefix, so `AboutTexts` arrives on that side as `LWAboutTexts`. Everything else carries no prefix, because Swift already namespaces it by module.

Expose a Swift type only when the Objective-C code needs it.

## Layout

- `About` reads the texts about Playable from their Markdown files, one file per language.
- `Announcements` keeps the history of announcements shared with the notification extension.
- `Covers` finds the cover of a podcast in its feed.
- `Design` holds the names of the typeface of the menu bar panel. `NSFont+Playable.m` answers from it.
