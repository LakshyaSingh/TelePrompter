import AppKit
import Combine

/// Asks GitHub once a day whether there's a newer release. It only looks; downloading is up to the user.
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()
    enum State: Equatable { case unknown, checking, current, available(String), failed }

    @Published private(set) var state: State = .unknown
    private static let latest = URL(string: "https://api.github.com/repos/LakshyaSingh/TelePrompter/releases/latest")!
    private static let page = URL(string: "https://github.com/LakshyaSingh/TelePrompter/releases/latest")!
    private static let lastCheckKey = "updates.lastCheck"
    private var timer: Timer?

    static var installedVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    var newVersion: String? { if case .available(let v) = state { v } else { nil } }

    func start() {
        checkIfDue()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.checkIfDue() }
        timer?.tolerance = 600
    }

    private func checkIfDue() {
        let last = UserDefaults.standard.double(forKey: Self.lastCheckKey)
        guard PrefsStore.shared.prefs.checkForUpdates, Date().timeIntervalSince1970 - last > 86_400 else { return }
        check()
    }

    func check() {
        guard state != .checking else { return }
        let before = state
        state = .checking
        var request = URLRequest(url: Self.latest, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("TelePrompter", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession(configuration: .ephemeral).dataTask(with: request) { [weak self] data, response, _ in
            struct Release: Decodable { let tag_name: String }
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let tag = ok ? data.flatMap { try? JSONDecoder().decode(Release.self, from: $0) }?.tag_name : nil
            DispatchQueue.main.async {
                guard let self else { return }
                guard let tag, let found = AppVersion(tag), let mine = AppVersion(Self.installedVersion) else {
                    if case .available = before { self.state = before } else { self.state = .failed }
                    return
                }
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)
                self.state = found > mine ? .available(tag.hasPrefix("v") ? String(tag.dropFirst()) : tag) : .current
            }
        }.resume()
    }

    func openDownloadPage() { NSWorkspace.shared.open(Self.page) }
}
