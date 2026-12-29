import SwiftUI
import Security
import SnipCore

private enum Service {
    static func base(_ value: String) throws -> URL {
        guard let url = URL(string: value), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/" else { throw AppIssue("Enter an HTTPS server address without a path.") }
        return url
    }

    private static func query(_ url: URL) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "org.snapquill") + ".upload",
         kSecAttrAccount as String: url.absoluteString]
    }

    static func configure(_ url: URL, token: String) throws {
        guard token.count >= 32 else { throw AppIssue("Enter a server token of at least 32 characters.") }
        var values = query(url)
        let data = Data(token.utf8)
        let result = SecItemUpdate(values as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if result == errSecItemNotFound {
            values[kSecValueData as String] = data
            values[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(values as CFDictionary, nil) == errSecSuccess else { throw AppIssue("Couldn’t save the token in Keychain.") }
        } else if result != errSecSuccess { throw AppIssue("Couldn’t update the Keychain token.") }
    }

    static func remove(_ url: URL) throws {
        let status = SecItemDelete(query(url) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw AppIssue("Couldn’t remove the token.") }
    }

    static func upload(_ file: URL, to url: URL) async throws -> URL {
        var attributes = query(url)
        attributes[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(attributes as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, let token = String(data: data, encoding: .utf8) else {
            throw AppIssue("Save your server token in Sharing settings.")
        }
        let ext = file.pathExtension.lowercased()
        guard let type = ["png":"image/png", "mp4":"video/mp4", "gif":"image/gif"][ext] else { throw AppIssue("Unsupported upload format.") }
        var request = URLRequest(url: url.appendingPathComponent("upload"))
        request.httpMethod = "POST"
        request.setValue(type, forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (body, response) = try await session.upload(for: request, fromFile: file)
        guard let http = response as? HTTPURLResponse, http.statusCode == 201,
              let id = String(data: body, encoding: .utf8), id.range(of: #"^[a-f0-9]{48}\.(png|mp4|gif)$"#, options: .regularExpression) != nil,
              id.hasSuffix("." + ext) else { throw AppIssue("Upload failed. Check the server address, upload limit and token.") }
        return url.appendingPathComponent("s").appendingPathComponent(id)
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}

struct SharingSettings: View {
    @AppStorage("shareServer") private var server = ""
    @State private var address = ""
    @State private var token = ""
    @State private var notice = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Copy Share Link").font(.headline)
            Text("Connect your Snapquill sharing server. Only captures you choose to upload leave this Mac. Anyone with the link can view the file until it expires.")
            TextField("https://share.example.com", text: $address)
            SecureField("Server upload token", text: $token)
            HStack {
                Button("Save Connection") {
                    do {
                        let url = try Service.base(address)
                        try Service.configure(url, token: token)
                        server = url.absoluteString
                        token = ""
                        notice = "Saved to Keychain."
                    } catch { notice = error.localizedDescription }
                }.disabled(token.isEmpty)
                Button("Disconnect") {
                    do {
                        try Service.remove(Service.base(server))
                        server = ""; token = ""; address = ""; notice = "Disconnected."
                    } catch { notice = error.localizedDescription }
                }.disabled(server.isEmpty)
            }
            Text(notice).foregroundStyle(.secondary)
        }.onAppear { address = server }
    }
}

extension Controller {
    func share(_ shot: Shot) {
        upload { directory in
            guard let png = shot.png else { throw CaptureFailure.export }
            let url = directory.appendingPathComponent("image.png")
            try png.write(to: url)
            return url
        }
    }

    func share(_ file: URL) { upload { _ in file } }

    private func upload(_ source: @escaping (URL) throws -> URL) {
        guard let server = try? Service.base(UserDefaults.standard.string(forKey: "shareServer") ?? "") else {
            preferencesPage = .sharing
            openSettings()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Upload to \(server.host ?? "your server")?"
        alert.informativeText = "Anyone with the copied link can view this capture."
        alert.addButton(withTitle: "Upload & Copy Link")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                defer { try? FileManager.default.removeItem(at: folder) }
                let link = try await Service.upload(source(folder), to: server)
                NSPasteboard.general.clearContents()
                guard NSPasteboard.general.setString(link.absoluteString, forType: .string) else { throw CaptureFailure.clipboard }
                toast("Link copied")
            } catch { report(error) }
        }
    }
}
