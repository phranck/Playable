# Books are drawn and moved by one renderer in C

A book has to look and move the same in the Mac app, the browser and later on iPad and iPhone. The rules of all bindings, the painting of pixels and the path of the pull-out motion therefore exist once, in C17 on top of PlutoVG and stb_truetype. The app compiles it natively, the website gets the same source as WebAssembly. A host only decodes covers, shows finished pictures, moves them and places the buttons where the renderer says.

## Considered options

- JavaScript inside the app: rejected, because the app must not depend on a script engine for its main view.
- One implementation per platform: rejected, because 42 bindings would drift apart.
- Pictures made by the app for the website: rejected, because a shared shelf must also draw podcasts nobody opened on a Mac.
- Skia: rejected for its size.

## Consequences

- The C code is compiled with `-ffp-contract=off`, so that both builds compute the same values.
- Fonts on books are bundled and freely licensed. Fonts that exist only on Apple devices never appear on a book.
- Reference checksums for all 42 bindings guard both builds.
- Picture and lettering never enter the fold, which is 34 points wide on a cover 400 points wide. Material, patterns and a paper band may cross it. The one exception is a cover printed over the whole front: it may run through the fold to the hinge, under its light and shade, or begin beside it.
