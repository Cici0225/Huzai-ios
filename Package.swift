// swift-tools-version: 6.0
import PackageDescription
let package = Package(name:"Huzai", defaultLocalization:"zh-Hans", platforms:[.iOS("26.0")],
 products:[.library(name:"Huzai", targets:["Huzai"])],
 targets:[.target(name:"Huzai", path:"App", swiftSettings:[.swiftLanguageMode(.v5)])])
