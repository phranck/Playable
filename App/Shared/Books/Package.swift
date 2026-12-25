// swift-tools-version: 6.0
import PackageDescription

/// Rules for our own C and Objective-C. Both builds of the renderer have to compute the same values, so nothing is contracted.
let strict: [CSetting] = [
    .unsafeFlags([
        "-O2", "-ffp-contract=off", "-Wall", "-Wextra", "-Werror", "-Wshadow", "-Wconversion", "-Wsign-conversion", "-Wdocumentation",
    ]),
    .define("PLUTOVG_BUILD_STATIC"),
]

let package = Package(
    name: "Books",
    platforms: [.macOS("26.0"), .iOS("26.0")],
    products: [.library(name: "LWBooks", targets: ["LWBooks"])],
    targets: [
        .target(
            name: "PlutoVG",
            exclude: ["LICENSE", "source/FTL.TXT"],
            cSettings: [
                .define("PLUTOVG_BUILD_STATIC"),
                // With its usual 8 KB of working memory PlutoVG paints fine patterns in dozens of passes
                .define("PVG_FT_MINIMUM_POOL_SIZE", to: "65536"),
                .unsafeFlags(["-O2", "-ffp-contract=off", "-w"]),
            ]
        ),
        .target(name: "Books", dependencies: ["PlutoVG"], cSettings: strict),
        .target(name: "LWBooks", dependencies: ["Books"], resources: [.copy("Resources")], cSettings: strict),
        .testTarget(name: "LWBooksTests", dependencies: ["LWBooks"], cSettings: [.unsafeFlags(["-Wall", "-Wextra", "-Werror"])]),
    ],
    cLanguageStandard: .c17
)
