import AppKit

/// Lightweight update check against GitHub Releases. Unsigned apps can't self-install
/// updates, so we just tell people and send them to the download.
enum Updater {
    static let repo = "maxxdwh/snitch"
    private static let lastCheckKey = "lastUpdateCheck"

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static func checkInBackgroundIfDue() {
        let last = UserDefaults.standard.double(forKey: lastCheckKey)
        guard Date().timeIntervalSince1970 - last > 24 * 3600 else { return }
        Task { await check(manual: false) }
    }

    @MainActor static func check(manual: Bool) async {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastCheckKey)
        do {
            // Ask github.com, not api.github.com: the API rate-limits unauthenticated callers
            // per IP (shared office/café networks hit it fast). `/releases/latest` redirects to
            // `/releases/tag/vX.Y.Z`, which is all we need.
            var req = URLRequest(url: URL(string: "https://github.com/\(repo)/releases/latest")!)
            req.httpMethod = "HEAD"
            req.timeoutInterval = 10
            let (_, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let page = http.url, page.pathComponents.dropLast().last == "tag" else {
                throw URLError(.badServerResponse)
            }
            let latest = page.lastPathComponent.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))

            if isNewer(latest, than: currentVersion) {
                let alert = NSAlert()
                alert.messageText = "Snitch \(latest) is available"
                alert.informativeText = "You're on \(currentVersion). Download the new version and drag it into Applications to replace this one."
                alert.addButton(withTitle: "Download")
                alert.addButton(withTitle: "Later")
                NSApp.activate(ignoringOtherApps: true)
                if alert.runModal() == .alertFirstButtonReturn {
                    NSWorkspace.shared.open(page)
                }
            } else if manual {
                let alert = NSAlert()
                alert.messageText = "Snitch is up to date"
                alert.informativeText = "You have version \(currentVersion), the latest."
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            }
        } catch {
            guard manual else { return }
            let alert = NSAlert()
            alert.messageText = "Couldn't check for updates"
            alert.informativeText = "GitHub didn't answer. Check your internet connection, or try again in a little while."
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}
