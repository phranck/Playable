# libextobjc, the two macros Playable uses

`@weakify` and `@strongify`, taken from [libextobjc](https://github.com/jspahrsummers/libextobjc) by Justin Spahr-Summers, at `bdec770` (0.4.1 plus 52 commits, February 2020). The project is archived, so this is the state it ended at.

Two files are enough for those macros: `EXTScope.h` declares them, `metamacros.h` carries the argument counting they are built on. Nothing else from the library was used, so nothing else is here. `@onExit`, which `EXTScope.m` implements, is not used either, which is why that file is not here.

The licence is MIT and sits beside this file as `LICENSE.md`.

Podlive carried this as a git submodule until September 2026. A submodule means a fresh clone without `--recursive` leaves an empty folder and a build that fails for no visible reason, which is a poor trade for two macros.
