// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Mermark",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Mermark", targets: ["Mermark"])
    ],
    targets: [
        .executableTarget(
            name: "Mermark",
            path: "Sources/Mermark",
            resources: [
                .copy("Resources")
            ]
        )
    ]
)
