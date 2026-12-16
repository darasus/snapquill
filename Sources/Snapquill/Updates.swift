import AppKit
import SnipCore

@MainActor
final class Updates: ObservableObject {
    let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    private let preview = Bundle.main.object(forInfoDictionaryKey: "SnapquillPreview") as? Bool ?? false
    var versionLabel: String {
        guard let installed else { return "Development build" }
        return "Version \(installed)" + (preview ? " Preview" : "")
    }
    @Published private(set) var checking = false
    @Published private(set) var latest: PublishedRelease?
    @Published private(set) var failure: String?
    @Published private(set) var lastCheck = UserDefaults.standard.object(forKey: "lastCheck") as? Date
    @Published var automatic = UserDefaults.standard.bool(forKey: "checkAutomatically") {
        didSet {
            UserDefaults.standard.set(automatic, forKey: "checkAutomatically")
            schedule()
        }
    }
    private var scheduleTask: Task<Void, Never>?

    init() {
        // Keep the last result across launches, including the sidebar badge.
        if let data = UserDefaults.standard.data(forKey: "lastRelease") {
            latest = try? PublishedRelease(data: data, status: 200, appleSilicon: Self.appleSilicon)
        }
    }

    var available: PublishedRelease? {
        guard let latest, latest.isUpdate(for: installed, preview: preview) else { return nil }
        return latest
    }

    var status: String {
        if checking { return "Checking for updates…" }
        if failure != nil { return "Couldn’t check for updates" }
        if let available { return "Snapquill \(available.version) is available" }
        if let latest {
            if let installed, let current = ReleaseVersion(installed), current >= latest.version {
                return preview ? "No newer release available" : "You’re up to date"
            }
            return "Latest release is \(latest.version)"
        }
        return "Check for a newer version"
    }

    private static var appleSilicon: Bool {
        #if arch(arm64)
        return true
        #else
        // An Intel build can also run under Rosetta.
        var translated: Int32 = 0
        var size = MemoryLayout.size(ofValue: translated)
        return sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0) == 0 && translated == 1
        #endif
    }

    func check() {
        guard !checking else { return }
        checking = true
        failure = nil
        Task {
            defer { checking = false }
            var request = URLRequest(url: PublishedRelease.endpoint, cachePolicy: .reloadIgnoringLocalCacheData,
                                     timeoutInterval: 15)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("Snapquill", forHTTPHeaderField: "User-Agent")
            let session = URLSession(configuration: .ephemeral)
            defer { session.finishTasksAndInvalidate() }
            do {
                let (data, response) = try await session.data(for: request)
                latest = try PublishedRelease(data: data, status: (response as? HTTPURLResponse)?.statusCode ?? 0,
                                              appleSilicon: Self.appleSilicon)
                if data.count <= 64 * 1024 {
                    UserDefaults.standard.set(data, forKey: "lastRelease")
                } else {
                    UserDefaults.standard.removeObject(forKey: "lastRelease")
                }
                lastCheck = Date()
                UserDefaults.standard.set(lastCheck, forKey: "lastCheck")
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    func schedule() {
        scheduleTask?.cancel()
        guard automatic else { return }
        scheduleTask = Task { [weak self] in
            while !Task.isCancelled {
                guard self != nil else { return }
                let lastCheck = self?.lastCheck ?? .distantPast
                if self?.latest == nil || Date().timeIntervalSince(lastCheck) >= 86400 {
                    self?.check()
                }
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }
}
