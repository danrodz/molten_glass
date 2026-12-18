// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "molten_glass",
    platforms: [
        .iOS("13.0")
    ],
    products: [
        .library(name: "native-glass", targets: ["molten_glass"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "molten_glass",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ],
            resources: [
                .process("PrivacyInfo.xcprivacy")
            ]
        )
    ]
)
