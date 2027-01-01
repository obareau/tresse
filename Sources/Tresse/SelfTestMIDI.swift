import CoreMIDI
import CTresse
import Foundation

/// La sortie MIDI, l'horloge dans les deux sens, et Link tout seul.
extension SelfTest {
    static func midi() -> Int32 {
        struct Out { let t: Double, s: Int, a: Int, b: Int }
        var now = 0.0                       // l'heure du Mac simulée, en échantillons ; le son part `lead` plus tard
        let lead = 700.0
        var l = [Float](repeating: 0, count: 256), r = l, pending: [(Double, Int32, Int32)] = []
        func drain() -> [Out] { var m = tr_midi(), o: [Out] = []; while tr_midi_next(&m) { o.append(Out(t: m.host, s: Int(m.data.0), a: Int(m.data.1), b: Int(m.data.2))) }; return o.enumerated().sorted { ($0.1.t, $0.0) < ($1.1.t, $1.0) }.map(\.1) }
        func run(_ seconds: Double) -> [Out] {
            var o: [Out] = []
            for _ in 0..<Int(seconds * 48_000 / 256) {
                while let p = pending.first, p.0 <= now { _ = tr_midi_realtime(p.1, p.2, p.0); pending.removeFirst() }
                tr_render_at(&l, &r, 256, now + lead, 1); now += 256; o += drain()
            }
            return o.enumerated().sorted { ($0.1.t, $0.0) < ($1.1.t, $1.0) }.map(\.1)
        }
        func fresh(_ notes: Bool = true, _ clock: Bool = false, _ follow: Bool = false) { tr_boot(); now = 1e6; pending = []; _ = tr_midi_mode(notes, clock, follow); _ = run(0.05) }
        func step(_ t: Int32, _ i: Int32, _ n: Int, _ f: (inout Step) -> Void = { _ in }) { var s = Step(on: true, note: n); f(&s); _ = tr_set_step(0, t, i, s.c) }
        func ons(_ o: [Out]) -> [Out] { o.filter { $0.s >> 4 == 9 } }

        // les notes
        fresh(); step(0, 0, 36) { $0.vel = 100 }; step(2, 4, 60) { $0.vel = 64; $0.len = 16 }; _ = tr_play(true)
        var o = run(1.9)
        check(o.map(\.s) == [0x90, 0x80, 0x92, 0x82] && o.map(\.a) == [36, 36, 60, 60] && o[0].b == 100 && o[2].b == 64, "piste 1 au canal 1, piste 3 au canal 3, chaque note relâchée")
        check(abs(o[2].t - o[0].t - 24_000) < 13 && abs(o[3].t - o[2].t - 12_000) < 200, "à leur place, et un pas de deux dure deux pas")
        fresh(); step(0, 0, 48) { $0.len = 8 }; step(0, 1, 55) { $0.slide = true }; _ = tr_play(true); o = run(1)
        check(o.map(\.s) == [0x90, 0x90, 0x80, 0x80] && o.map(\.a) == [48, 55, 48, 55], "note liée : la suivante part avant que la première finisse")
        fresh(); step(0, 0, 48); _ = tr_set(0, Int32(P.mute), 1); _ = tr_play(true); check(run(1).isEmpty, "piste muette : rien")
        fresh(); _ = tr_note(4, 60, 90); o = run(0.5); check(o.count == 1 && o[0].s == 0x94, "une touche tenue part aussi"); _ = tr_note(4, 60, 0); o = run(0.2); check(o.count == 1 && o[0].s == 0x84, "et se relâche")
        fresh(); step(0, 0, 48) { $0.len = 128 }; _ = tr_play(true); _ = run(0.3); _ = tr_play(false); o = run(0.2); check(o.map(\.s) == [0x80], "l'arrêt relâche ce qui sonne")
        fresh(false); step(0, 0, 48); _ = tr_play(true); check(run(1).isEmpty, "sortie coupée : rien")

        fresh(); _ = tr_scale(Int32(Scale(on: true, root: 9, mode: 1).pitches), 0); _ = tr_set(1, Int32(P.engine), 8); _ = tr_set(0, Int32(P.engine), 21); step(0, 0, 61); step(1, 0, 61); _ = tr_play(true); o = ons(run(0.5)); check(o.first { $0.s == 0x91 }?.a == 60 && o.first { $0.s == 0x90 }?.a == 61, "dans la gamme, la note sort accordée ; la percussion, telle quelle")

        // l'horloge envoyée
        fresh(false, true); o = run(1); check(abs(o.count - 48) <= 1 && o.allSatisfy { $0.s == 0xF8 }, "à l'arrêt, l'horloge bat déjà : \(o.count) impulsions par seconde à 120")
        _ = tr_set_global(Int32(G.swing), 0.6); _ = tr_play(true); o = run(4)
        let at = o.firstIndex { $0.s == 0xFA } ?? 0, beats = o[(at + 1)...].map(\.t)
        check(o.filter { $0.s == 0xFA }.count == 1 && abs(beats[0] - o[at].t - 48) < 2, "le départ, une milliseconde avant sa première impulsion")
        check(zip(beats, beats.dropFirst()).allSatisfy { abs($1 - $0 - 1000) < 2 }, "24 par noire, régulières à deux échantillons près, sans le swing")
        _ = tr_play(false); o = run(0.5); check(o.filter { $0.s == 0xFC }.count == 1, "et l'arrêt")

        // l'horloge suivie, qui tremble d'une milliseconde
        var seed: UInt32 = 7
        func jitter() -> Double { seed = seed &* 1_664_525 &+ 1_013_904_223; return (Double(seed >> 8) / Double(1 << 24) - 0.5) * 96 }
        /// Les impulsions, et l'heure exacte de chacune.
        func beat(_ bpm: Double, _ count: Int, from: Double, shake: Bool = true) -> [Double] {
            let t = (0..<count).map { from + Double($0) * 2.5 * 48_000 / bpm }
            pending += t.map { ($0 + (shake ? jitter() : 0), 0xF8, 0) }; pending.sort { $0.0 < $1.0 }
            return t
        }
        fresh(true, true, true); for i in 0..<16 { step(0, Int32(i), 48) }
        check(tr_state().sync == 1, "sans horloge : il attend")
        let warm = beat(133, 48, from: now + 500)
        _ = run((warm.last! - now) / 48_000)
        check(!tr_state().playing && abs(tr_state().tempo - 133) < 0.7, "l'horloge bat : tempo lu \(tr_state().tempo)")
        let first = warm.last! + 2.5 * 48_000 / 133
        pending.append((first - 400, 0xFA, 0)); let exact = beat(133, 96 * 6, from: first)
        o = run(9)
        func wrong(_ o: [Out], _ exact: [Double], _ skip: Int) -> Double { ons(o).dropFirst(skip).map { n in stride(from: 0, to: exact.count, by: 6).map { abs(exact[$0] - n.t) }.min()! }.max() ?? 1e9 }
        check(tr_state().playing && abs(ons(o)[0].t - first) < 1400, "départ reçu : premier pas \(Int((ons(o)[0].t - first) / 48)) ms après l'impulsion")
        check(wrong(o, exact, 16) < 110, String(format: "ensuite calé à %.1f ms près", wrong(o, exact, 16) / 48))
        check(!o.contains { $0.s == 0xF8 }, "et l'horloge suivie n'est pas renvoyée")
        let n0 = ons(o).count; check(abs(Double(n0) - 9 * 133 / 15) <= 2, "aucun pas sauté ni doublé (\(n0))")
        // on change de tempo en route
        let left = pending.last!.0; pending.removeAll { $0.0 > now + 2000 }; _ = left
        let t2 = beat(150, 400, from: (pending.last?.0 ?? now) + 2.5 * 48_000 / 150); _ = run(2); o = run(3)
        check(wrong(o, t2, 0) < 200 && abs(tr_state().tempo - 150) < 0.8, String(format: "il passe à 150 et s'y cale à %.1f ms", wrong(o, t2, 0) / 48))
        pending = []; _ = run(1); o = run(1); check(tr_state().playing && tr_state().sync == 1 && abs(ons(o).count - 10) <= 1, "horloge perdue : il continue au dernier tempo")
        pending = [(now + 10, 0xFC, 0)]; _ = run(0.2); check(!tr_state().playing, "arrêt reçu")
        for i in 0..<16 { _ = tr_set_step(0, 0, Int32(i), Step(on: true, note: 40 + i).c) }
        pending = [(now + 10, 0xF2, 20), (now + 20, 0xFB, 0)]; _ = beat(150, 200, from: now + 500, shake: false); o = ons(run(1))
        check(o.first?.a == 44 && o.dropFirst().first?.a == 45, "reprise au pas 21 du morceau : le 5e du motif")
        _ = tr_midi_mode(true, false, false); _ = run(0.1); check(tr_state().sync == 0 && abs(tr_state().tempo - 120) < 0.01, "retour à l'horloge interne")

        // par CoreMIDI, à l'heure vraie
        setenv("TRESSE_SUPPORT", NSTemporaryDirectory(), 0)
        tr_boot(); let m = MIDI(); m.start()
        var client = MIDIClientRef(), hear = MIDIPortRef(), talk = MIDIPortRef(), got: [(UInt64, UInt32)] = []; let guardian = NSLock()
        MIDIClientCreateWithBlock("Essai" as CFString, &client, nil)
        MIDIInputPortCreateWithProtocol(client, "e" as CFString, ._1_0, &hear) { list, _ in
            guardian.lock(); for p in list.unsafeSequence() { got.append((p.pointee.timeStamp, p.pointee.words.0)) }; guardian.unlock()
        }
        MIDIOutputPortCreate(client, "s" as CFString, &talk)
        let source = m.outlet, sink = m.inlet
        if source != 0, sink != 0 {
            check(!m.sources().contains { $0.ref == source } && !m.destinations().contains { $0.ref == sink }, "Tresse ne s'écoute pas elle-même")
            MIDIPortConnectSource(hear, source, nil); usleep(100_000)
            func real(_ seconds: Double) {
                let t0 = Double(mach_absolute_time()); var k = 0.0
                while k < seconds * 48_000 { let due = t0 + k / 48_000 * Audio.second; while Double(mach_absolute_time()) < due { usleep(300) }
                    tr_render_at(&l, &r, 256, due + 0.01 * Audio.second, Audio.second / 48_000); k += 256 }
            }
            for i in 0..<16 { step(0, Int32(i), 48) }; _ = tr_play(true); real(2); _ = tr_play(false); real(0.2); usleep(30_000)
            guardian.lock(); let on = got.filter { $0.1 >> 20 == 0x209 }.map { Double($0.0) / Audio.second }, off = got.filter { $0.1 >> 20 == 0x208 }.count; guardian.unlock()
            let worst = zip(on, on.dropFirst()).map { abs($1 - $0 - 0.125) }.max() ?? 1
            check((16...17).contains(on.count) && off == on.count && worst < 0.001, String(format: "le port « Tresse » : %d notes, intervalles justes à %.2f ms", on.count, worst * 1000))
            var heard: [[Int]] = []; m.onControl = { heard.append([$0, $1, $2]) }
            m.sync = .midi; real(0.1)
            func say(_ w: UInt32) { var list = MIDIEventList(), w = w; let p = MIDIEventListInit(&list, ._1_0); _ = MIDIEventListAdd(&list, MemoryLayout<MIDIEventList>.size, p, mach_absolute_time(), 1, &w); MIDISendEventList(talk, sink, &list) }
            say(0x20B2_4A40); say(0x20BF_0701); say(0x20B0_7B00); RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
            check(heard == [[2, 74, 64], [15, 7, 1]], "les boutons d'un contrôleur arrivent, avec leur canal ; les ordres de service, non : \(heard)")
            say(0x10FA_0000); let began = mach_absolute_time(); for _ in 0..<48 { say(0x10F8_0000); real(0.020) }
            let bpm = 48 * 2.5 / (Double(mach_absolute_time() - began) / Audio.second)
            check(tr_state().playing && tr_state().sync == 2 && abs(Double(tr_state().tempo) - bpm) < bpm * 0.03, "l'horloge reçue par le port « Tresse » le fait partir (\(tr_state().tempo) BPM lus, \(bpm) envoyés)")
            say(0x10FC_0000); usleep(20_000); real(0.05); check(!tr_state().playing, "et l'arrête")
            m.sync = .own
        } else { print("– CoreMIDI absent : aller-retour non essayé") }

        // Link sans personne
        m.tempo = { 97 }; m.sync = .link
        func live(_ seconds: Double) { let t0 = Double(mach_absolute_time()); var k = 0.0
            while k < seconds * 48_000 { let due = t0 + k / 48_000 * Audio.second; while Double(mach_absolute_time()) < due { usleep(300) }; tr_render_at(&l, &r, 256, due + 0.01 * Audio.second, Audio.second / 48_000); k += 256 } }
        live(0.3)
        if tr_link_peers() == 0 {
            check(tr_state().sync == 3 && abs(tr_state().tempo - 97) < 0.01, "Link, seul : il garde son tempo")
            _ = tr_play(true); live(0.2); check(tr_state().playing && tr_state().pos > 0.5, "et part tout de suite")
            _ = tr_set_global(Int32(G.tempo), 140); live(0.2); check(abs(tr_state().tempo - 140) < 0.01, "changer le tempo change la session")
        } else { print("– une session Link tourne sur le réseau : essai seul non fait") }
        m.sync = .own; live(0.1); check(tr_state().sync == 0, "Link coupé"); m.stop(); MIDIClientDispose(client)
        print(bad == 0 ? "\nTOUT EST BON" : "\n\(bad) ÉCHEC(S)")
        return bad == 0 ? 0 : 1
    }
}
