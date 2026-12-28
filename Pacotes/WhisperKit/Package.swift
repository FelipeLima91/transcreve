// swift-tools-version: 5.10
// Cópia do WhisperKit 1.2.0 (https://github.com/argmaxinc/argmax-oss-swift),
// só com as partes que o app usa, para compilar sem baixar pacotes.
// O código em Sources não foi alterado. Licença em LICENSE e NOTICES.

import PackageDescription

let settings: [SwiftSetting] = [
    .enableExperimentalFeature("StrictConcurrency"),
]

let package = Package(
    name: "WhisperKit",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "WhisperKit", targets: ["WhisperKit"]),
    ],
    targets: [
        .target(name: "ArgmaxCore", swiftSettings: settings),
        .target(name: "WhisperKit", dependencies: ["ArgmaxCore"], swiftSettings: settings),
    ],
    swiftLanguageVersions: [.v5]
)
