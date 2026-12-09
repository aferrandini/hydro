// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Hydro",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "Hydro",
            targets: ["Hydro"]
        ),
    ],
    targets: [
        .target(
            name: "Hydro",
            path: "Hydro",
            exclude: ["Info.plist", "Assets.xcassets", "Hydro.entitlements", "en.lproj", "es.lproj"],
            resources: [
                .process("Localizable.xcstrings")
            ]
        ),
        .testTarget(
            name: "HydroTests",
            dependencies: ["Hydro"],
            path: "HydroTests",
            exclude: ["Info.plist"]
        ),
    ]
)
