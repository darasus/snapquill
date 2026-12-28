import AppKit
import SnipCore

@MainActor
final class CaptureHistory: ObservableObject {
    let store: HistoryStore
    private let defaults: UserDefaults
    private var expiration: Timer?
    private var pending: Task<Void, Never>?
    private var outstanding = 0

    @Published private(set) var items: [HistoryEntry] = []
    @Published var enabled: Bool {
        didSet {
            defaults.set(enabled, forKey: "remember")
            if !enabled { clear() }
        }
    }
    @Published var retention: HistoryRetention {
        didSet {
            defaults.set(retention.rawValue, forKey: "historyRetentionDays")
            prune()
        }
    }

    init(directory: URL = URL.applicationSupportDirectory
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "org.snapquill.Snapquill.dev")
            .appendingPathComponent("History"), defaults: UserDefaults = .standard) {
        self.defaults = defaults
        store = HistoryStore(directory: directory)
        enabled = defaults.object(forKey: "remember") as? Bool ?? true
        let days = defaults.object(forKey: "historyRetentionDays") as? Int
        retention = days.flatMap(HistoryRetention.init(rawValue:)) ?? .month
    }

    func start() {
        guard enabled else { clear(); return }
        enqueue {
            self.items = try await self.store.restore(retention: self.retention)
        }
    }

    func add(_ shot: Shot, onFailure: @escaping () -> Void) {
        guard enabled else { return }
        enqueue(onFailure: onFailure) {
            let entry = try await self.store.addScreenshot(shot.image, id: shot.id, date: shot.date)
            self.items.insert(entry, at: 0)
        }
    }

    func addRecording(_ url: URL) {
        guard enabled else { return }
        let date = Date()
        enqueue {
            let entry = try await self.store.addRecording(url, date: date)
            self.items.insert(entry, at: 0)
        }
    }

    func remove(_ entry: HistoryEntry) {
        enqueue {
            try await self.store.remove(entry.id)
            self.items.removeAll { $0.id == entry.id }
        }
    }

    func clear() {
        enqueue {
            try await self.store.clear()
            self.items.removeAll()
        }
    }

    private func prune() {
        enqueue {
            self.items = try await self.store.prune(self.items, retention: self.retention)
        }
    }

    private func scheduleExpiration() {
        expiration?.invalidate()
        guard let oldest = items.last, let duration = retention.duration else { return }
        let deadline = oldest.date.addingTimeInterval(duration)
        let timer = Timer(fire: max(deadline, Date().addingTimeInterval(1)), interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.prune() }
        }
        RunLoop.main.add(timer, forMode: .common)
        expiration = timer
    }

    var isWriting: Bool { pending != nil }

    func finish() async {
        while let task = pending { await task.value }
    }

    // Serialize whole operations, including the await for a movie frame. A clear or
    // remove requested during a write must run after the capture is published.
    private func enqueue(onFailure: (() -> Void)? = nil, _ operation: @escaping () async throws -> Void) {
        let previous = pending
        outstanding += 1
        pending = Task {
            await previous?.value
            defer {
                outstanding -= 1
                if outstanding == 0 { pending = nil }
            }
            do {
                try await operation()
                scheduleExpiration()
            } catch {
                if let remaining = try? await store.load() { items = remaining }
                let alert = NSAlert()
                alert.messageText = "Couldn’t update capture history"
                alert.informativeText = error.localizedDescription
                NSApp.activate()
                alert.runModal()
                onFailure?()
            }
        }
    }
}
