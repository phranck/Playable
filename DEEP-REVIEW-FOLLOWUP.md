# Podlive macOS: Deep Review Follow-Up and Execution Plan

This document hands the deep code review over to a fresh Claude Code session running in a terminal (not inside Xcode). It captures the current repository state, the hard constraints, the full findings with `file:line` references, and a batch-by-batch execution plan. Work through the batches in order, build green after each, and commit each batch separately.

## How to use this document

1. Read the "Current state" and "Hard constraints" sections first.
2. Execute the batches under "Execution plan" in order (Batch 1 to Batch 4).
3. Before changing any file, read it completely and confirm the finding against the actual code. The findings below come from a review pass and are accurate, but verify each one at the line before editing, because line numbers drift as you edit.
4. After each batch: build, confirm zero new warnings, run the app if possible, then commit that batch with a clear message.

## Current state

- Repository root: `/Users/phranck/Developer/Projects/Podlive/podlive-macos`. The Xcode project lives in `App/Podlive.xcodeproj`, sources in `App/Podlive/`.
- Remote `origin` is GitHub: `git@github.com:phranck/Podlive-MacOS.git`. There is also a Codeberg mirror. `main` and `develop` are both at the same commit (the macOS 15 build fix is merged into both).
- A branch for this work already exists and is checked out: `refactor/deep-review-cleanup` (based on `develop`). Do your batch commits here, then open a PR into `develop`.
- The app builds green on macOS 15 with zero compiler warnings, launches, and shows no duplicate-class runtime messages. That state is the baseline you must keep green.

## Build setup you must know

Parse and Bolts are consumed as prebuilt macOS frameworks, because Parse's Carthage graph no longer resolves (it pulls `facebook-ios-sdk`, which forms a dependency cycle). `Carthage/Build` is git-ignored, so the frameworks are not in the repository. Before the first build on a fresh checkout, generate them:

```bash
cd App
./Scripts/build-parse-framework.sh
```

That script builds `Parse.framework` and `Bolts.framework` for macOS from the sources committed under `Carthage/Checkouts`, and installs them into `Carthage/Build/Mac`. Both frameworks are embedded by the "Copy Carthage Frameworks" build phase (Parse links Bolts dynamically, so both must ship).

To build from the terminal:

```bash
cd App
xcodebuild -project Podlive.xcodeproj -scheme Podlive -configuration Debug build
```

The deployment target is macOS 15.0. Toolchain during the review was Xcode 27 with the macOS 27 SDK.

## Hard constraints

These shaped the plan. Respect them.

1. **Do not edit `project.pbxproj` by hand.** In a terminal Claude Code session you technically can, but adding or removing files from the target still risks corrupting the project. Prefer solutions that need no project-file change.
2. **Avoid new files.** Adding a new source file requires adding it to the Xcode target, which is a project-file change. Where the plan needs shared code, put it in an existing file that is already a target member, or in `App/Podlive/Macros/Macros.h` (already in the target). If a new file is genuinely unavoidable, stop and ask the user to add it in Xcode, then continue.
3. **Deleting a whole file** also needs a project-file change. For dead code, delete the method bodies and declarations inside existing files rather than removing files, unless the user removes the file in Xcode.
4. **If Xcode is open on this project**, editing tracked files can raise Xcode's "file modified by another application" dialog. Ask the user to close Xcode for the duration, or to reload from disk when prompted.
5. **Keep it green and commit per batch.** The user's standing rule: commit each fixed-and-green milestone immediately, do not batch commits to the end.

## Ground rules for the changes

- Scope is groups A to D below. Do them in batches.
- **Leave the Search feature untouched.** `CCNSearchView`, `CCNSearchViewController`, and their stubs stay as they are; the user will implement Search properly later. Do not remove them and do not "fix" the `isVisible` stub.
- **Do not touch group E** (behaviour-changing items). They need a product decision from the user and are listed only so you know to leave them alone for now.
- Every fix is verified against the live code first. No speculative edits.
- The project uses libextobjc macros: `@weakify(self)` / `@strongify(self)`, and `let` / `var` (both `__auto_type`), defined in `App/Podlive/Macros/Macros.h`. Match that style.

## Findings

Paths are relative to the repository root. Severity is `[HIGH]` / `[MED]` / `[LOW]`.

### A. Memory leaks and retain cycles (Batch 1)

- `[HIGH]` `App/Podlive/Channel Grid/CCNChannelGridItemControlView.m:66` registers five notification observers, and the class has no `dealloc`. These control views are created and destroyed on every mouse enter and exit, so hovering the grid leaks observer registrations continuously. Add `- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }`.
- `[HIGH]` `App/Podlive/Channel Grid/CCNChannelGridItem.m:78` adds seven observers; `dealloc` at `:61` does not remove them. Add `removeObserver:self` in `dealloc`.
- `[HIGH]` `App/Podlive/Channel Grid/CCNChannelGridViewController.m:84` adds two observers; no `dealloc`. Add one that removes observers.
- `[HIGH]` `App/Podlive/Authentication/CCNAuthViewController.m:35` registers an `NSTextDidChangeNotification` block observer with `object:nil` and never removes it. Store the returned token and remove it in `dealloc` or `viewWillDisappear`.
- `[HIGH]` `App/Podlive/Application/CCNApplicationViewController.m:95` adds seven observers with no `dealloc`. This controller can be recreated by `App/Podlive/Application/CCNApplicationDelegate.m:167`, so add `removeObserver:self` in `dealloc`.
- `[HIGH]` `App/Podlive/Player/CCNPlayerViewController.m:126` creates two `addObserverForName:usingBlock:` observers and discards the tokens; `dealloc` at `:32` only calls `removeObserver:self`, which does not unregister block observers. Store both tokens and remove them in `dealloc`.
- `[HIGH]` `App/Podlive/Player/CCNPlayerVolumeControl.m:66` registers a block observer, discards the token, and has no `dealloc`. Store the token and remove it in a new `dealloc`.
- `[HIGH]` `App/Podlive/Player/CCNPlayerViewController.m:55-83` has three action-handler blocks (`playPauseButton`, `stopButton`, `volumeControl.slider`) that capture `self` strongly. The buttons and slider are subviews the controller owns, and the buttons copy their handler, so this is a retain cycle. Wrap each with `@weakify(self)` before the block and `@strongify(self)` as the first line inside, matching the notification handler at `:90`.
- `[HIGH]` `App/Podlive/Authentication/CCNAuthViewController.m:59-61`, `:95-97`, `:111-114`: action-handler blocks reference `self` directly. `@weakify(self)` is present at `:51` but these blocks lack `@strongify(self)`, so they capture `self` strongly through a view the controller owns. Add `@strongify(self)` inside each block.
- `[HIGH]` `App/Podlive/Manager Area/CCNUserManager.m:57` stores a block observer token in `self.notificationObserver` but never removes it (singleton, so no cycle, yet the registration is leaked and the block fires forever). Add a `dealloc` that removes it, or drop the storage and remove on teardown.
- `[MED]` `App/Podlive/Classes/CCNNavigationController/CCNNavigationController.m:383` associates the navigation controller onto each child view controller with `OBJC_ASSOCIATION_RETAIN_NONATOMIC`, while the nav controller retains its children in `_viewControllers`. That is a retain cycle. Also `:117` declares the push parameter `__weak` then stores it strongly at `:119`. Use `OBJC_ASSOCIATION_ASSIGN` for the back-reference.
- `[MED]` `App/Podlive/Classes/CCNImageCache/CCNImageCache.m:32` creates a fresh `NSURLSession` per image and never invalidates it. Use `NSURLSession.sharedSession` (as `:56` already does) or one shared configured session.
- `[MED]` `App/Podlive/Player/CCNPlayer.m:52-58` registers four `AVPlayerItem` notification observers with `object:nil`, so they fire for every item in the process; they are also never removed. Register against the current player item and re-register when the item is replaced; add a `dealloc` that removes them.
- `[MED]` `App/Podlive/Channel Grid/CCNChannelGridViewController.m:382` binds the detail view to the layout with `NSContinuouslyUpdatesValueBindingOption`, but `App/Podlive/Channel Grid/CCNChannelGridItemDetailView.m` `prepareForReuse` (`:67`) never calls `unbind:`. Add `[self unbind:CCNSelectedItemFrameKeyPath]` in `prepareForReuse` and in `dealloc`.
- `[MED]` `App/Podlive/Application/CCNApplicationViewController.m:453-486` build `dispatch_async` blocks that call `[self ...]` with no `@weakify`/`@strongify`, holding `self` across a Parse round-trip. Add weakify/strongify for consistency.

### B. Logical bugs and inconsistencies (Batch 2)

- `[HIGH]` `App/Podlive/Player/CCNPlayer.m:221` calls `removeTimeObserver:` with `self.playingTimeObserver` unconditionally; if nil, this raises `NSInvalidArgumentException`. Guard with `if (self.playingTimeObserver) { ... }`, as `startPlayingTimeObserver` at `:154` already does.
- `[HIGH]` `App/Podlive/Player/CCNPlayer.m:236` casts `AVPlayerTimeControlStatus` straight to `CCNPlayerStatus`. The values line up only by coincidence for Paused, Waiting, Playing; `CCNPlayerStatusEnded` is never produced, so the resume-after-end branch at `App/Podlive/Player/CCNPlayerViewController.m:56` is dead. Replace the cast with an explicit `switch` over `timeControlStatus`, and derive `Ended` from the end-time notification.
- `[HIGH]` `App/Podlive/Channel Grid/CCNChannelGridFlowLayout.m:91` compares `NSIndexPath` with `==` instead of `isEqual:`, so the selected item frame is often not updated. Use `[layoutAttributes.indexPath isEqual:self.selectedIndexPath]`.
- `[HIGH]` `App/Podlive/Channel Grid/CCNChannelGridFlowLayout.m:225` calls `makeObjectsPerformSelector:@selector(alphaValue) withObject:@(alphaValue)`. `alphaValue` is the getter, so this is a no-op. Remove the line (the container alpha at `:224` already cascades), or drive each subview with a real setter.
- `[HIGH]` `App/Podlive/Model/CCNChannel+Convenience.m:13` `channelStates` array is misaligned with the `CCNChannelState` enum in `App/Podlive/Model/CCNChannel.h:8`. The array has `"invalid"` at index 6 and `"test"` at index 7, so `CCNChannelStateTest` (6) maps to `"invalid"`. Remove `"invalid"` so the array lines up. Also `App/Podlive/Model/CCNChannel+Convenience.m:44` `streamingBackends` is `@[ @"studiolink" ]` while the enum has `Xenim=0, StudioLink=1`; add the missing `"xenim"` entry (or correct the mapping). Guard the string lookups against `CCNChannelStateUndefined` (-1), which currently indexes out of bounds.
- `[HIGH]` `App/Podlive/Model/CCNChannel.h:19` declares `CCNStreamingBackendUndefined = -1` on `NS_ENUM(NSUInteger, ...)`, so `-1` becomes `NSUIntegerMax`. Change the enum base to `NSInteger` (matches `CCNChannelState`).
- `[HIGH]` `App/Podlive/Manager Area/CCNUserManager.m:193` `deleteAccountWithCompletion:` calls `PFUser.currentUser.delete`, the synchronous deleter, on the main thread (the caller dispatches to main). Use `deleteInBackgroundWithBlock:` and drive `completion` from that block. Confirm `completion` is called exactly once.
- `[HIGH]` `App/Podlive/Classes/CCNPreferencesWindowController/CCNPreferencesWindowController.m:189` `setKeepWindowAlwaysOnTop:` never stores its argument and never restores `NSNormalWindowLevel`. `:199` `setTitleVisibility:` compares `_titleVisibility == titleVisibility`, never assigns the ivar, and only ever hides the title. Fix both setters to assign the ivar and honour the argument.
- `[HIGH]` `App/Podlive/Player/CCNPlayerView.m:190` does `[NSString stringWithFormat:[self listenerCountTextForCount:listenerCount], listenerCount]`, double-formatting an already-finished string. Call `[self listenerCountTextForCount:listenerCount]` directly, as `:241` does.
- `[HIGH]` `App/Podlive/Player/CCNPlayerImageView.m:18` `initWithSize:` does `return [[[self class] alloc] initWithSize:... imageType:...]`, allocating a second object and discarding the already-allocated `self`. Call `[self initWithSize:viewSize imageType:CCNPlayerImageTypeUndefined]` on the existing `self`.
- `[MED]` `App/Podlive/Categories/Appkit/NSAppearance+Podlive.m:68` assertion is always true (`!eqA || !eqB` can never be false). Change to `(eqA || eqB)`.
- `[MED]` `App/Podlive/Categories/Appkit/NSWindow+Podlive.m:32` compares `stringWithSavedFrame` (geometry string) against `windowFrameAutosaveName` (a name), so the frame-restore branch never runs and the window re-centres every launch. Use the autosave-name mechanism correctly (set `setFrameAutosaveName:` and let AppKit restore, or read the saved-frame default for the name).
- `[MED]` `App/Podlive/Player/CCNPlayer.m:107`, `:119` create `AVPlayerItem` with `self.currentChannel.streamURL` with no nil check. Guard for nil and report through the failure delegate.
- `[MED]` `App/Podlive/Application/CCNApplicationDelegate.m:52` `applicationShouldTerminate:` can hang in `NSTerminateLater` forever if a Parse save never returns, and ignores the unsubscribe `error`. Add a reply-on-failure path.
- `[MED]` `App/Podlive/Player/CCNPlayerVolumeControl.m:104` `drawRect:` re-tints the stored icon images on every draw pass, compounding the tint. Keep the untinted source images and tint from those.
- `[LOW]` `App/Podlive/Application/CCNConstants.h:26` declares `CCNRealtimeNotifications`, which is never defined (only `CCNParseRealtimeNotifications` exists in the `.m`). Remove the stale declaration.
- `[LOW]` `App/Podlive/Authentication/CCNAuthViewController.m:202` `performSignup:` failure path never re-enables the button nor stops the spinner, unlike `performLogin:`. Mirror the login failure handling.

### C. Redundancy and shared code (Batch 3)

Prefer existing files. Concrete placements are suggested so no new file is needed.

- `[HIGH]` Singleton boilerplate is duplicated verbatim in `App/Podlive/Manager Area/CCNUserManager.m:17-58` and `App/Podlive/Manager Area/CCNChannelManager.m:27-58` (`sharedManager`, `initSingleton`, throwing `init`/`initWithCoder`, `initException`). Extract a `CCN_SINGLETON` macro into `App/Podlive/Macros/Macros.h` (already a target member) and use it in both, or introduce a base class if the user agrees to a new file.
- `[HIGH]` `App/Podlive/Categories/Appkit/NSColor+Podlive.m` repeats the same six-line appearance `switch` in roughly 24 accessors (`:21` to `:212`). Add one private helper in the same file, for example `+ (NSColor *)ccn_colorForAqua:(NSColor *)aqua dark:(NSColor *)dark`, and reduce each accessor to one line. This removes around 180 lines and one place where light/dark pairs can silently diverge.
- `[HIGH]` Avatar and Gravatar construction is repeated in `App/Podlive/Application/CCNApplicationViewController.m:230`, `:287`, and `App/Podlive/Authentication/CCNUserInfoView.m:36`. The `NSMakeSize(25.0, 25.0)` placeholder appears four times in `CCNApplicationViewController.m` (`:230`, `:287`, `:300`). Add one helper (for example on `CCNUserManager` or an existing category) that builds the button avatar, and name the size a constant.
- `[MED]` `App/Podlive/Model/CCNChannel.m:146-155` (`websiteURL`) and `:157-166` (`chatURL`) are identical except for the field key; also the three coverart getters at `:93-115`. Extract private helpers `- (NSURL *)urlForField:(NSString *)field` and `- (NSURL *)fileURLForField:(NSString *)field` in the same file.
- `[MED]` `App/Podlive/Categories/Appkit/NSTextField+Tools.m:10-47` and `:49-87` duplicate the whole overlay-clone block, and the two copies have already drifted. Extract a private `- (NSTextField *)ccn_overlayClone`.
- `[MED]` `kFPS 60` is defined three times: `App/Podlive/Categories/Core Animation/NSBKeyframeAnimation.m:8` and `App/Podlive/Categories/Core Animation/NSBKeyframeAnimation+Animations.m:8`. The stepping loop is duplicated between `NSBKeyframeAnimation.m:49-73` and `NSBKeyframeAnimation+Animations.m:12-36`. Define `kFPS` once in a shared header and have one implementation call the other.
- `[MED]` The corner radius `5.0` is redeclared in `App/Podlive/Channel Grid/CCNChannelGridItemView.m:23`, `App/Podlive/Channel Grid/CCNChannelGridItemDetailView.m:109` (literal), and `App/Podlive/Channel Grid/CCNChannelGridNoStreamItemView.m:12`. Use one shared constant.
- `[MED]` The grid label and image-view configuration boilerplate is copied across `CCNChannelGridItemView.m`, `CCNChannelGridNoStreamItemView.m`, and `CCNChannelGridItemDetailView.m`. Extract factory helpers, ideally on the existing `NSTextField+Tools` and `NSImageView+Podlive` categories.
- `[MED]` The animated image-load-with-crossfade block is duplicated between `App/Podlive/Channel Grid/CCNChannelGridViewController.m:404-430` and `App/Podlive/Channel Grid/CCNChannelGridItemDetailView.m:115-124`. Add `-setImageFromURL:placeholder:animated:` to the existing `NSImageView+Podlive` category.
- `[MED]` The segment-reset three-liner is duplicated in `App/Podlive/Application/CCNApplicationViewController.m:281-284` and `:304-307`. Extract `- (void)resetSegmentedControlToAvailable`.
- `[MED]` `App/Podlive/Application/CCNConstants.m:21-43` has three near-identical `#if TESTSERVER` methods; collapse into one private helper.
- `[LOW]` `App/Podlive/Categories/Appkit/NSColor+Podlive.m` note: the appearance helper also fixes the divergence risk. `App/Podlive/Categories/Foundation/NSString+Tools.m:100-105` `HEXStringOfCArray` builds strings with O(n squared) appends; unify on the `NSMutableString appendFormat` pattern already used by `SHA1String` at `:126`.

### D. Simplifications and dead code (Batch 4)

- `[HIGH]` `App/Podlive/Classes/CCNImageCache/CCNImageCache.m:141-171` has no memory tier and no eviction; it reads and decodes from disk on every access, on the main thread in the prefetch path (`:20-24`), and writes uncompressed TIFF that grows without bound. Add an `NSCache<NSString *, NSImage *>` in front of the disk store, store the original downloaded `NSData` instead of re-encoded TIFF, and add a size or age cap. This is the largest single simplification and performance win.
- `[MED]` `App/Podlive/Channel Grid/CCNChannelGridFlowLayout.m:170-238` drives a per-frame tween that calls `invalidateLayout` over the whole layout every frame (`:220`). At minimum scope the invalidation to the detail element with an invalidation context; ideally replace the manual display link with an animated layout invalidation.
- `[MED]` `App/Podlive/Application/CCNConstants.m:45-53` `valueForBackendType:withKey:` indexes the parsed plist with no bounds or type checks; a malformed `Parse.plist` crashes at launch. Add guards.
- `[MED]` Dead or empty methods to remove: `App/Podlive/Channel Grid/CCNChannelGridItemView.m:102-104` empty `setupNotifications` (still called from `init`), `:108-123` empty escape-key branch; `App/Podlive/Channel Grid/CCNChannelGridItemDetailView.m:43-48` empty `initWithFrame:`; `App/Podlive/Application/CCNApplicationViewController.m:317-324` dead `channelGridFlowLayout` accessor (builds a second, unused layout); `App/Podlive/Application/CCNApplicationViewController.m:350-374` `handleSearchViewShouldAppearNotification:` is dead because its observer is commented out at `:104` (but do not touch Search view code itself). `App/Podlive/Application/CCNApplicationViewController.m:110-113` empty `if (player.status == CCNPlayerStatusPlaying) {}`.
- `[MED]` `App/Podlive/Categories/Foundation/NSString+Tools.m:95-97` `-stringByTrimmingCharacters` is buggy and has no callers; remove it. `App/Podlive/Categories/Appkit/NSImage+Tools.m:10-23` `+tintedImage:withColor:` has no callers and duplicates `-imageTintedWithColor:`; remove it. Confirm zero callers project-wide before removing each.
- `[MED]` `App/Podlive/Application/CCNApplicationViewController.m:172-201` uses three `dispatch_once` blocks to build tiny constant arrays; plain module-level constants are simpler.
- `[MED]` `App/Podlive/Categories/Foundation/NSString+Tools.m:58-69` `-removeTabsAndReturns` hand-rolls a scanner loop; replace with `componentsSeparatedByCharactersInSet:` joined by empty string.
- `[LOW]` `App/Podlive/Channel Grid/CCNChannelGridSectionHeaderView.m:52-55` hard-codes English strings (`"Stream"`, `"Streams"`, `"Live"`, `"Offline"`) with no `NSLocalizedString`, unlike the rest of the grid. Wrap them.
- `[LOW]` Typos to rename with a symbol-aware rename: `channelDesription` and `containerEgeInset` in `App/Podlive/Channel Grid/CCNChannelGridItemDetailView.m`. Remove the unused forward declaration `@class CCNChannelGridItemDetailContainerView;` in the same header.
- `[LOW]` `App/Podlive/Categories/Appkit/NSApplication+Tools.m:15-24` wraps already-`NSString` values in `stringWithFormat:@"%@"`; return them directly.

### E. Behaviour-changing items, left for the user's decision (do not touch now)

- `isLive` at `App/Podlive/Model/CCNChannel.m:197` reports Preshow, Postshow, Break, and Test as live. The commit `63c9bd3` was about "defining what is a Live stream", so this may be intentional. Needs the user's confirmation.
- `App/Podlive/Categories/Appkit/NSView+Podlive.m:11-52` swizzles `-init` and `-initWithFrame:` on `NSView` in `+load`, forcing `wantsLayer = YES` on every view in the process. Removing this changes rendering behaviour app-wide.
- Category overrides of system methods: `App/Podlive/Categories/Foundation/NSString+Tools.m:23` overrides `-containsString:`; `App/Podlive/Categories/Appkit/NSSlider+Podlive.m:20` overrides `+defaultAnimationForKey:`. These should become subclasses or renamed methods, which is behaviour-sensitive.
- The Search feature (`App/Podlive/Search/`) is a stub. The user will implement it later. Leave it entirely alone.
- Business logic on categories: `App/Podlive/Categories/Foundation/NSUserDefaults+Podlive.m:28-74` getters write defaults as a side effect; `App/Podlive/Categories/Parse/PFUser+Podlive.m:27` performs a network save inside a model toggle. Moving these into a service layer is an architecture decision.

## Execution plan

Do these as four separate commits on `refactor/deep-review-cleanup`. Keep every commit green.

### Batch 1: memory and observers (group A)

Add `dealloc` with `removeObserver:self` where observers are registered; store and remove block-observer tokens; add `@weakify`/`@strongify` to the capturing action blocks; fix the navigation-controller association to `ASSIGN`; share one `NSURLSession`; scope the player's item notifications; unbind the detail view on reuse. Build, run, confirm no duplicate-class or over-release logs. Commit as `Fix: Remove observer and retain-cycle leaks across controllers and views`.

### Batch 2: logical bugs (group B, excluding E)

Guard the nil time observer, replace the status cast with an explicit switch, fix the `NSIndexPath` comparison, remove the alpha no-op, align the channel-state and streaming-backend enums and arrays and change the backend enum to `NSInteger`, move account deletion to the background API, fix the two preferences setters, fix the double-format listener count, fix `CCNPlayerImageView initWithSize:`, fix the always-true assertion and the window-frame comparison, add the stream-URL nil guard, remove the stale `CCNRealtimeNotifications` declaration. Build, run, commit as `Fix: Correct player status mapping, preferences setters, and channel-state enum alignment`.

### Batch 3: shared code (group C)

Introduce the `CCN_SINGLETON` macro in `Macros.h`; add the `NSColor` appearance helper; add the avatar helper and a size constant; add the `CCNChannel` field-URL helpers; add the `NSTextField` overlay-clone helper; consolidate `kFPS` and the keyframe loop; add one corner-radius constant; add grid label and image-view factories and the `NSImageView` animated-load helper; extract the segment-reset method; collapse the `CCNConstants` triplet. Update all call sites. Build, run, commit as `Refactor: Extract shared helpers and remove duplicated boilerplate`.

### Batch 4: simplifications and dead code (group D)

Give `CCNImageCache` an `NSCache` memory tier and bounded disk storage; scope the flow-layout invalidation; guard the `Parse.plist` reads; remove the dead and empty methods; remove the two unused category methods after confirming no callers; simplify the `dispatch_once` constant arrays; localise the section-header strings; rename the typos; drop the redundant `stringWithFormat` wraps. Build, run, commit as `Refactor: Simplify image cache and layout, remove dead code`.

### After the batches

Open a pull request from `refactor/deep-review-cleanup` into `develop`. Then raise the group E items with the user as separate decisions.

## Verification after each batch

```bash
cd App
xcodebuild -project Podlive.xcodeproj -scheme Podlive -configuration Debug build 2>&1 | tail -40
```

Confirm the build succeeds and no new warnings appear. Where possible, run the app and watch the console for `Class ... is implemented in both`, over-release, or `NSInvalidArgumentException` messages. Then commit that batch.

## Note on this file

This document is untracked scaffolding for the handover. Delete it once the batches are done, or keep it as a working log. It is not meant to ship.
