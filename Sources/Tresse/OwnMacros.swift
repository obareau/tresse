import Foundation

/// Tes macros, gardées : un fichier .tresse par macro, sans notes ni sons. Elles visent toujours les mêmes pistes, aux mêmes arrivées.
enum Macros {
    static var folder: URL { Store.folder.appendingPathComponent("Macros", isDirectory: true) }
    private(set) static var mine: [Macro] = []
    private static func file(_ n: String) -> URL { folder.appendingPathComponent(Recorder.clean(n) + ".tresse") }
    static func load() {
        let f = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "tresse" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        mine = f.compactMap { u in
            guard let p = try? Project(data: Data(contentsOf: u)), !p.macro.aims.isEmpty else { return nil }         // illisible : laissé où il est
            var m = p.macro; m.name = u.deletingPathExtension().lastPathComponent; return m
        }
    }
    static func keep(_ name: String, _ m: Macro) throws {
        var p = Project(); p.name = name; p.macro = m; p.macro.name = name
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try p.encoded().write(to: file(name), options: .atomic); load()
    }
    static func drop(_ name: String) throws { try FileManager.default.removeItem(at: file(name)); load() }
}
