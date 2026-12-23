# Playable for macOS
### Developer Notes

These notes cover the Mac target, which is still called `Podlive`, and its Objective-C code in `App/macOS/Objective-C`. The Swift and SwiftUI code follows the rules in [its own README](App/macOS/Swift/README.md).

#### 0. A build you try out comes from the staging script

**Anything put into `~/Applications` to try out is built by `Scripts/install-staging-build.sh`.**

```bash
Scripts/install-staging-build.sh
```

The script builds the Release configuration, so the app behaves as it ships. The result is "Playable Test" with the identifier `work.layered.playable-mac.staging`, the staging server and a badge on its icon. It runs next to Playable and shares no data with it.

The bundle identifier decides which backend a build talks to, in Debug and Release alike. `LWBackendSwitch` accepts only production for `work.layered.Playable` and only staging for Playable Test. Any other combination of identifier and `Parse.plist` stays offline.

A build run from Xcode therefore talks to the live backend, a Debug build included. Started on a development machine, it registers a push installation, saves the current user and subscribes to the realtime channel, all against the podcasts and accounts that people actually use.

This project uses parts of [libextobjc](https://github.com/jspahrsummers/libextobjc) by Justin Spahr-Summers to handle `weak` and `strong` references in blocks. Additional, there is nothing special, but a few and simple rules based on Swift syntax:

#### 1. Type Inference

*When it’s possible*, we make use of two tiny but elegant macros:

```Objective-C
#define var __auto_type
#define let const __auto_type
```

Instead of using:

```Objective-C
NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
```

you should use:

```Objective-C
let defaults = [NSUserDefaults standardUserDefaults];
```

#### 2. Allways use dot notation

Keeping the example above in mind, instead of:

```Objective-C
let defaults = [NSUserDefaults standardUserDefaults];
```

you should use:

```Objective-C
let defaults = NSUserDefaults.standardUserDefaults;
```

#### 3. Indentation

The project uses `4 spaces`.

#### 4. One build setting that is not about Playable

The project defines `PF_OSX_UNAVAILABLE_WARNING` as an empty macro in Debug and Release only for the macOS SDK. The `sdk=macosx*` condition on `GCC_PREPROCESSOR_DEFINITIONS` keeps it out of iPhone and iPhone simulator builds.

The Parse SDK builds its whole source tree on every platform, so the three files it marks as iOS-only are compiled on macOS as well, and each of them says so through a `GCC warning` pragma on every build. That macro is the SDK's own and is declared with `#ifndef`, so defining it empty is what the SDK offers to anybody who already knows. Nothing else reads the name, which is why this is not `-Wno-deprecated-declarations`: that one would silence Playable's own deprecations too.

`PF_OSX_UNAVAILABLE`, the availability attribute on those classes, is untouched, so using one of them on macOS still fails to compile.

#### 5. No Interface-Builder

This project uses absolutely no (ok, nearly) XIB’s and no Storyboards. The entire UI is prototyped in code. This gives you clarity on what is happening behind the scenes, you avoid mind boggling merge conflicts and last but not least it results in a better sleep at night. It’s that simple! 😉
