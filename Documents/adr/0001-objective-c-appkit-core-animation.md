# The Mac interface is Objective-C, AppKit and Core Animation

The new Mac interface consists of controls that no system offers: spines that glide, books that turn out of a shelf. We build it with AppKit views for input and accessibility and Core Animation layers for everything that moves, in Objective-C, for macOS 26 and later. Swift is used only where Apple offers a function there alone: speech, voices, Apple Intelligence, translation, Siri and StoreKit.

## Considered options

- SwiftUI for the shelf: rejected, because it recomputes layouts during a transition, and the project needs exact control over which layer moves when.
- Reusing NSCollectionView: rejected, because all spines change width and place together in one motion.
