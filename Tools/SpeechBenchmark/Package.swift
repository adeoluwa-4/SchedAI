// swift-tools-version: 5.9
import PackageDescription
import Foundation

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let package = Package(
    name: "SpeechBenchmark",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/argmaxinc/argmax-oss-swift.git", exact: "0.18.0")
    ],
    targets: [.executableTarget(
        name: "SpeechBench",
        dependencies: [.product(name: "WhisperKit", package: "argmax-oss-swift")],
        linkerSettings: [.unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                                      "-Xlinker", "__info_plist", "-Xlinker", root + "/Info.plist"])]
    )]
)
