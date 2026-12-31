// swift-tools-version:5.10
// Tresse — groovebox macOS native, huit voix Plaits.
import PackageDescription

let package = Package(
    name: "Tresse",
    platforms: [.macOS("12.3")],
    targets: [
        // Les oscillateurs de Plaits, compilés tels quels (TEST : la variante hors microcontrôleur), et le moteur de la groovebox.
        .target(
            name: "CTresse", path: "Sources/CTresse",
            exclude: ["upstream/ORIGINE.txt", "upstream/stmlib/LICENSE", "upstream/stmlib/dsp/atan_approximations.py"],
            cxxSettings: [.define("TEST"), .headerSearchPath("upstream"), .unsafeFlags(["-O2", "-w", "-ffp-contract=off"])]),
        .executableTarget(name: "Tresse", dependencies: ["CTresse"], path: "Sources/Tresse"),
    ],
    cxxLanguageStandard: .cxx17
)
