// CCX Queue – Drag-and-Drop-Warteschlange fuer ccx (CalculiX + Apple Accelerate).
// Bau: app/build_app.sh  ->  CCX Queue.app (enthaelt bin/, lib/, share/ des Pakets)
import SwiftUI
import Combine
import UniformTypeIdentifiers

enum Status: Equatable { case wartet, laeuft, fertig, fehler(Int32), abgebrochen }

final class Job: ObservableObject, Identifiable {
    let id = UUID(); let url: URL; let estMB: Double
    @Published var status = Status.wartet
    @Published var threads = 0
    @Published var start: Date?; @Published var end: Date?
    @Published var lastLine = ""
    var proc: Process?
    init(url: URL) {
        self.url = url
        let mb = Double((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) / 1e6
        estMB = max(300, mb * 40)   // grobe Schaetzung: Arbeitsspeicher ~ 40 x Deckgroesse
    }
    var name: String { url.lastPathComponent }
}

final class Queue: ObservableObject {
    @Published var jobs: [Job] = []
    @AppStorage("cores") var cores = max(2, ProcessInfo.processInfo.activeProcessorCount - 2)
    @AppStorage("ramGB") var ramGB = max(4, Int(ProcessInfo.processInfo.physicalMemory >> 30) / 2)
    @AppStorage("solver") var solver = "auto"
    @AppStorage("ccx") var ccxPath = ""

    var ccx: String {
        if !ccxPath.isEmpty { return ccxPath }
        return Bundle.main.resourceURL!.appendingPathComponent("ccx/bin/ccx").path
    }
    var running: [Job] { jobs.filter { $0.status == .laeuft } }

    func add(_ urls: [URL]) {
        for u in urls where u.pathExtension.lowercased() == "inp" && !jobs.contains(where: { $0.url == u && $0.status == .wartet }) {
            jobs.append(Job(url: u))
        }
        schedule()
    }

    /// Grosse Decks (Schaetzung > halbes RAM-Budget) laufen allein mit allen Kernen.
    /// Kleine laufen parallel mit je 2 Threads, solange Kerne und RAM-Budget reichen.
    func schedule() {
        let budget = Double(ramGB) * 1024
        for j in jobs where j.status == .wartet {
            let run = running
            let big = j.estMB > budget / 2
            if run.contains(where: { $0.estMB > budget / 2 }) { return }           // grosser Lauf blockiert
            if big {
                if !run.isEmpty { return }                                          // warten, bis frei
                launch(j, threads: cores); return
            }
            let usedCores = run.reduce(0) { $0 + $1.threads }
            let usedRAM = run.reduce(0.0) { $0 + $1.estMB }
            let t = min(2, cores)
            guard usedCores + t <= cores, usedRAM + j.estMB <= budget else { return }
            // nur ein kleiner Job wartet -> er bekommt alle freien Kerne
            let waiting = jobs.filter { $0.status == .wartet }.count
            launch(j, threads: waiting == 1 ? cores - usedCores : t)
        }
    }

    func launch(_ j: Job, threads: Int) {
        let p = Process(); let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: ccx)
        p.arguments = ["--solver", solver, "-t", String(threads), j.url.path]
        p.currentDirectoryURL = j.url.deletingLastPathComponent()
        p.standardOutput = pipe; p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { h in
            guard let s = String(data: h.availableData, encoding: .utf8),
                  let l = s.split(whereSeparator: \.isNewline).last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return }
            DispatchQueue.main.async { j.lastLine = String(l).trimmingCharacters(in: .whitespaces) }
        }
        p.terminationHandler = { p in
            pipe.fileHandleForReading.readabilityHandler = nil
            DispatchQueue.main.async {
                j.end = Date()
                if j.status == .laeuft { j.status = p.terminationStatus == 0 ? .fertig : .fehler(p.terminationStatus) }
                self.schedule()
            }
        }
        j.threads = threads; j.start = Date(); j.status = .laeuft; j.proc = p
        do { try p.run() } catch { j.status = .fehler(-1); j.lastLine = error.localizedDescription }
    }

    func cancel(_ j: Job) {
        if j.status == .laeuft { j.status = .abgebrochen; j.proc?.terminate() }
        else if j.status == .wartet { jobs.removeAll { $0.id == j.id } }
    }
    func clearDone() { jobs.removeAll { [.fertig, .abgebrochen].contains($0.status) || { if case .fehler = $0.status { return true }; return false }($0) } }
}

struct JobRow: View {
    @ObservedObject var job: Job; let q: Queue
    @State private var now = Date()
    let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    var elapsed: String {
        guard let s = job.start else { return "" }
        let t = Int((job.end ?? now).timeIntervalSince(s)); return String(format: "%d:%02d", t / 60, t % 60)
    }
    var body: some View {
        HStack {
            Group {
                switch job.status {
                case .wartet: Image(systemName: "clock").foregroundStyle(.secondary)
                case .laeuft: ProgressView().controlSize(.small)
                case .fertig: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                case .fehler: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                case .abgebrochen: Image(systemName: "stop.circle").foregroundStyle(.secondary)
                }
            }.frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(job.name).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(elapsed).monospacedDigit().foregroundStyle(.secondary)
            if job.status == .wartet || job.status == .laeuft {
                Button { q.cancel(job) } label: { Image(systemName: "xmark") }.buttonStyle(.borderless).help("Abbrechen")
            } else {
                Button { NSWorkspace.shared.activateFileViewerSelecting([job.url]) } label: { Image(systemName: "folder") }
                    .buttonStyle(.borderless).help("Im Finder zeigen")
            }
        }
        .padding(.vertical, 3)
        .onReceive(tick) { now = $0 }
    }
    var detail: String {
        switch job.status {
        case .wartet: return "wartet · geschätzt \(Int(job.estMB)) MB"
        case .laeuft: return "\(job.threads) Kerne · \(job.lastLine)"
        case .fertig: return "fertig · Ergebnisse neben dem Deck"
        case .fehler(let c): return "Fehler (rc \(c)) · \(job.lastLine)"
        case .abgebrochen: return "abgebrochen"
        }
    }
}

struct MainView: View {
    @EnvironmentObject var q: Queue
    @State private var hover = false
    var body: some View {
        VStack(spacing: 0) {
            if q.jobs.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "square.and.arrow.down.on.square").font(.system(size: 48)).foregroundStyle(.secondary)
                    Text(".inp-Dateien hierher ziehen").font(.title3)
                    Text("Ergebnisse (.frd, .dat) landen neben dem Deck").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(q.jobs) { JobRow(job: $0, q: q) }
                HStack {
                    Text("\(q.running.count) laufen · \(q.jobs.filter { $0.status == .wartet }.count) warten · \(q.cores) Kerne, \(q.ramGB) GB")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Erledigte entfernen") { q.clearDone() }
                }.padding(8)
            }
        }
        .frame(minWidth: 460, minHeight: 300)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.accentColor, lineWidth: hover ? 3 : 0).padding(4))
        .onDrop(of: [.fileURL], isTargeted: $hover) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { u, _ in
                    if let u { DispatchQueue.main.async { q.add([u]) } }
                }
            }
            return true
        }
        .toolbar {
            Button { pick() } label: { Image(systemName: "plus") }.help("Decks auswählen")
            SettingsLink { Image(systemName: "gearshape") }.help("Einstellungen")
        }
    }
    func pick() {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true
        p.allowedContentTypes = [UTType(filenameExtension: "inp") ?? .data]
        if p.runModal() == .OK { q.add(p.urls) }
    }
}

struct SettingsView: View {
    @EnvironmentObject var q: Queue
    let maxCores = ProcessInfo.processInfo.activeProcessorCount
    let maxRAM = Int(ProcessInfo.processInfo.physicalMemory >> 30)
    var body: some View {
        Form {
            Stepper("Kerne: \(q.cores) von \(maxCores)", value: $q.cores, in: 1...maxCores)
            Stepper("Arbeitsspeicher: \(q.ramGB) GB von \(maxRAM)", value: $q.ramGB, in: 2...maxRAM)
            Text("Lass 2 Kerne und etwas RAM frei, wenn du nebenher arbeitest.").font(.caption).foregroundStyle(.secondary)
            Picker("Löser", selection: $q.solver) {
                Text("Auto (Accelerate für linear-statisch)").tag("auto")
                Text("Accelerate für alles").tag("accel")
                Text("Nur SPOOLES").tag("spooles")
                Text("Wie im Deck (SOLVER=)").tag("deck")
            }
            TextField("ccx-Pfad (leer = mitgeliefert)", text: $q.ccxPath)
        }
        .padding(20).frame(width: 440)
        .onChange(of: q.cores) { q.schedule() }.onChange(of: q.ramGB) { q.schedule() }
    }
}

@main struct CCXQueueApp: App {
    @StateObject var q = Queue()
    @NSApplicationDelegateAdaptor var delegate: AppDelegate
    var body: some Scene {
        WindowGroup("CCX Queue") { MainView().environmentObject(q).onAppear { delegate.q = q } }
        Settings { SettingsView().environmentObject(q) }
    }
}

/// .inp aufs Dock-Symbol ziehen oder "Öffnen mit" funktioniert auch.
final class AppDelegate: NSObject, NSApplicationDelegate {
    var pending: [URL] = []
    var q: Queue? { didSet { q?.add(pending); pending = [] } }
    func application(_ app: NSApplication, open urls: [URL]) { if let q { q.add(urls) } else { pending += urls } }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool {
        !(q?.jobs.contains { $0.status == .laeuft } ?? false)
    }
}
