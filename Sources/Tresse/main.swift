import AppKit
let args = CommandLine.arguments
// la seconde Tresse de REFONDRE : elle calcule et s'en va, sans rien montrer
if let i = args.firstIndex(of: "--fondre") { exit(Melt.cook(Array(args[(i + 1)...]))) }
let app = NSApplication.shared
func after(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
if args.contains("--selftest") { exit(SelfTest.run()) }
if args.contains("--selftest-gestes") { exit(SelfTest.gestures()) }
if let f = after("--graver") { exit(SelfTest.engrave(f)) }
if let f = after("--calibrer") { exit(SelfTest.calibrate(f)) }
if args.contains("--selftest-presets") { exit(SelfTest.presets()) }
if args.contains("--selftest-midi") { exit(SelfTest.midi()) }
if args.contains("--selftest-arpege") { exit(SelfTest.arps()) }
if args.contains("--selftest-motifs") { exit(SelfTest.motifs()) }
if args.contains("--selftest-sorties") { exit(SelfTest.outputs()) }
if args.contains("--prises-exemple") { SelfTest.someTakes(); exit(0) }
if let f = after("--demo") { SelfTest.demo(to: f); exit(0) }
if let f = after("--film") { exit(SelfTest.film(f)) }
if let f = after("--snapshot") { exit(SelfTest.snapshot(f, args.contains("--sons"), args.contains("--motifs"), shelf: args.contains("--etagere"))) }
// une vérification inconnue ne doit jamais ouvrir l'app sur la vraie musique
if let a = args.dropFirst().first(where: { $0.hasPrefix("--") }) { print("option inconnue : \(a)"); exit(2) }
let delegate = AppDelegate()
app.setActivationPolicy(.regular)
app.mainMenu = AppDelegate.menu(delegate)
app.delegate = delegate
app.run()
