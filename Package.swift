// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "USBMobile",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "USBMobileCore"),
        .executableTarget(name: "USBMobile", dependencies: ["USBMobileCore"]),
        .executableTarget(name: "PhoneCheck", dependencies: ["USBMobileCore"]),
        .testTarget(name: "USBMobileCoreTests", dependencies: ["USBMobileCore"]),
    ],
    swiftLanguageModes: [.v5]
)
