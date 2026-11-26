// CCX Queue – drag-and-drop job queue for ccx (CalculiX + Apple Accelerate).
// Build: app/build_app.sh  ->  CCX Queue.app (bundles bin/, lib/, share/)
import SwiftUI
import Combine
import UniformTypeIdentifiers

enum Status: Equatable { case queued, running, done, failed(Int32), cancelled }

final class Job: ObservableObject, Identifiable {
    let id = UUID(); let url: URL; let estMB: Double
    @Published var status = Status.queued
    @Published var threads = 0
    @Published var start: Date?; @Published var end: Date?
    @Published var lastLine = ""
    var proc: Process?
    init(url: URL) {
        self.url = url
        let mb = Double((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) / 1e6
        estMB = max(300, mb * 40)   // rough estimate: memory ~ 40 x deck size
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
    var running: [Job] { jobs.filter { $0.status == .running } }

    func add(_ urls: [URL]) {
        for u in urls where u.pathExtension.lowercased() == "inp" && !jobs.contains(where: { $0.url == u && $0.status == .queued }) {
            jobs.append(Job(url: u))
        }
        schedule()
    }

    /// Large decks (estimate > half the RAM budget) run alone on all cores.
    /// Small decks run in parallel with 2 threads each while cores and RAM allow.
    func schedule() {
        let budget = Double(ramGB) * 1024
        for j in jobs where j.status == .queued {
            let run = running
            let big = j.estMB > budget / 2
            if run.contains(where: { $0.estMB > budget / 2 }) { return }           // a large job blocks
            if big {
                if !run.isEmpty { return }                                          // wait until idle
                launch(j, threads: cores); return
            }
            let usedCores = run.reduce(0) { $0 + $1.threads }
            let usedRAM = run.reduce(0.0) { $0 + $1.estMB }
            let t = min(2, cores)
            guard usedCores + t <= cores, usedRAM + j.estMB <= budget else { return }
            // only one job waiting -> give it all free cores
            let waiting = jobs.filter { $0.status == .queued }.count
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
                if j.status == .running { j.status = p.terminationStatus == 0 ? .done : .failed(p.terminationStatus) }
                self.schedule()
            }
        }
        j.threads = threads; j.start = Date(); j.status = .running; j.proc = p
        do { try p.run() } catch { j.status = .failed(-1); j.lastLine = error.localizedDescription }
    }

    func cancel(_ j: Job) {
        if j.status == .running { j.status = .cancelled; j.proc?.terminate() }
        else if j.status == .queued { jobs.removeAll { $0.id == j.id } }
    }
    func clearDone() { jobs.removeAll { [.done, .cancelled].contains($0.status) || { if case .failed = $0.status { return true }; return false }($0) } }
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
                case .queued: Image(systemName: "clock").foregroundStyle(.secondary)
                case .running: ProgressView().controlSize(.small)
                case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                case .cancelled: Image(systemName: "stop.circle").foregroundStyle(.secondary)
                }
            }.frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(job.name).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(elapsed).monospacedDigit().foregroundStyle(.secondary)
            if job.status == .queued || job.status == .running {
                Button { q.cancel(job) } label: { Image(systemName: "xmark") }.buttonStyle(.borderless).help("Cancel")
            } else {
                Button { NSWorkspace.shared.activateFileViewerSelecting([job.url]) } label: { Image(systemName: "folder") }
                    .buttonStyle(.borderless).help("Show in Finder")
            }
        }
        .padding(.vertical, 3)
        .onReceive(tick) { now = $0 }
    }
    var detail: String {
        switch job.status {
        case .queued: return "queued · est. \(Int(job.estMB)) MB"
        case .running: return "\(job.threads) cores · \(job.lastLine)"
        case .done: return "done · results next to the deck"
        case .failed(let c): return "failed (rc \(c)) · \(job.lastLine)"
        case .cancelled: return "cancelled"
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
                    Text("Drop .inp files here").font(.title3)
                    Text("Results (.frd, .dat) are written next to the deck").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(q.jobs) { JobRow(job: $0, q: q) }
                HStack {
                    Text("\(q.running.count) running · \(q.jobs.filter { $0.status == .queued }.count) queued · \(q.cores) cores, \(q.ramGB) GB")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear finished") { q.clearDone() }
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
            Button { pick() } label: { Image(systemName: "plus") }.help("Add decks")
            SettingsLink { Image(systemName: "gearshape") }.help("Settings")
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
            Stepper("CPU cores: \(q.cores) of \(maxCores)", value: $q.cores, in: 1...maxCores)
            Stepper("RAM budget: \(q.ramGB) GB of \(maxRAM)", value: $q.ramGB, in: 2...maxRAM)
            Text("Leave 2 cores and some RAM free if you keep working while jobs run.").font(.caption).foregroundStyle(.secondary)
            Picker("Solver", selection: $q.solver) {
                Text("Auto (Accelerate for linear static)").tag("auto")
                Text("Accelerate for everything").tag("accel")
                Text("SPOOLES only").tag("spooles")
                Text("As in deck (SOLVER=)").tag("deck")
            }
            TextField("ccx path (empty = bundled)", text: $q.ccxPath)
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

/// Dropping .inp on the Dock icon or "Open With" also works.
final class AppDelegate: NSObject, NSApplicationDelegate {
    var pending: [URL] = []
    var q: Queue? { didSet { q?.add(pending); pending = [] } }
    func application(_ app: NSApplication, open urls: [URL]) { if let q { q.add(urls) } else { pending += urls } }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool {
        !(q?.jobs.contains { $0.status == .running } ?? false)
    }
}
