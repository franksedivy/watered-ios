// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LiquidO",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "LiquidO", targets: ["LiquidO"])],
    targets: [
        .target(
            name: "CLiquidO",
            path: ".",
            exclude: ["Vendor/LiquidFun/Box2D/Particle/b2ParticleAssembly.neon.s"],
            sources: [
                "Sources/CLiquidO/WaveBridge.cpp",
                "Vendor/LiquidFun/Box2D/Collision",
                "Vendor/LiquidFun/Box2D/Common",
                "Vendor/LiquidFun/Box2D/Dynamics",
                "Vendor/LiquidFun/Box2D/Particle",
                "Vendor/LiquidFun/Box2D/Rope"
            ],
            publicHeadersPath: "Sources/CLiquidO/include",
            cxxSettings: [
                .headerSearchPath("Vendor/LiquidFun"),
                // Match the workshop's optimized solver when profiling Debug builds.
                .unsafeFlags(["-O2"], .when(configuration: .debug))
            ]
        ),
        .target(
            name: "LiquidO",
            dependencies: ["CLiquidO"],
            path: "Sources/LiquidO",
            sources: ["LiquidOView.swift", "WaveRenderer.swift", "SpringSurface.swift", "LiquidODiagnostics.swift"],
            resources: [.copy("Wave.metal.txt")]
        )
    ],
    cxxLanguageStandard: .cxx11
)
