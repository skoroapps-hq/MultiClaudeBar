// MultiClaudeBar — menu bar icon showing Claude 5h / 7d limit usage for every
// local Claude Code account (each ~/.claude* config dir).
import SwiftUI
import ServiceManagement
import CryptoKit

// MARK: - Model

struct Window: Equatable {
    var percent: Double
    var resetsAt: Date?
}

struct Account: Identifiable {
    let id: String          // config dir path
    let label: String       // "main", "PR", ...
    var email: String = ""
    var plan: String = ""
    var fiveHour: Window?
    var sevenDay: Window?
    var error: String?
    var updated: Date?
    var retryAfter: Date?   // set after HTTP 429; no requests before this time
    var failures = 0        // consecutive 429s, for exponential backoff
}

// MARK: - Data access

enum Source {
    static let home = FileManager.default.homeDirectoryForCurrentUser.path

    /// Every ~/.claude* dir that holds a signed-in Claude Code account.
    static func discover() -> [(dir: String, label: String)] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: home)) ?? []
        return names
            .filter { $0 == ".claude" || $0.hasPrefix(".claude-") }
            .sorted { ($0 == ".claude" ? "" : $0) < ($1 == ".claude" ? "" : $1) }
            .compactMap { name in
                let dir = "\(home)/\(name)"
                guard let j = json(atPath: "\(dir)/.claude.json"), j["oauthAccount"] != nil else { return nil }
                let label = name == ".claude" ? "main" : String(name.dropFirst(".claude-".count))
                return (dir, label)
            }
    }

    static func json(atPath p: String) -> [String: Any]? {
        guard let d = FileManager.default.contents(atPath: p) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    static func email(dir: String) -> String {
        let a = json(atPath: "\(dir)/.claude.json")?["oauthAccount"] as? [String: Any]
        return a?["emailAddress"] as? String ?? ""
    }

    /// Claude Code names the keychain item "Claude Code-credentials-<sha256(dir)[0..8]>".
    static func keychainService(dir: String) -> String {
        let h = SHA256.hash(data: Data(dir.utf8)).map { String(format: "%02x", $0) }.joined()
        return "Claude Code-credentials-\(h.prefix(8))"
    }

    /// Read through /usr/bin/security — Claude Code already granted it access, so no prompts.
    static func credentials(dir: String) -> [String: Any]? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", keychainService(dir: dir), "-w"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0,
              let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return j["claudeAiOauth"] as? [String: Any]
    }

    static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static let iso = ISO8601DateFormatter()

    /// The API has sent `resets_at` both with and without fractional seconds.
    static func parseDate(_ s: String) -> Date? { isoFrac.date(from: s) ?? iso.date(from: s) }

    static func window(_ any: Any?) -> Window? {
        guard let w = any as? [String: Any] else { return nil }
        let pct = (w["utilization_precise"] as? Double) ?? (w["utilization"] as? Double) ?? 0
        let reset = (w["resets_at"] as? String).flatMap(parseDate)
        return Window(percent: pct, resetsAt: reset)
    }

    static func fetch(_ acc: Account) async -> Account {
        var a = acc
        a.email = email(dir: acc.id)
        guard let cred = credentials(dir: acc.id), let token = cred["accessToken"] as? String else {
            a.error = "No credentials in Keychain"
            return a
        }
        a.plan = (cred["subscriptionType"] as? String)?.capitalized ?? ""
        if let exp = cred["expiresAt"] as? Double, exp / 1000 < Date().timeIntervalSince1970 {
            a.error = "Token expired. Run Claude with this account to refresh it."
            return a
        }
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        req.timeoutInterval = 15
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 429 {
                // Honor Retry-After if present, else back off 2, 4, 8… minutes, capped at 15.
                let header = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
                let wait = header ?? min(120 * pow(2, Double(a.failures)), 900)
                a.failures += 1
                a.retryAfter = Date().addingTimeInterval(max(wait, 60))
                a.error = "Rate limited by Anthropic. Retrying at \(a.retryAfter!.formatted(date: .omitted, time: .shortened))."
                return a
            }
            guard code == 200 else {
                a.error = code == 401 ? "Token rejected. Run Claude with this account to refresh it." : "HTTP \(code)"
                return a
            }
            let j = (try JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            a.fiveHour = window(j["five_hour"])
            a.sevenDay = window(j["seven_day"])
            a.error = nil
            a.updated = Date()
            a.failures = 0
            a.retryAfter = nil
        } catch {
            a.error = error.localizedDescription
        }
        return a
    }
}

// MARK: - Store

@MainActor
final class Store: ObservableObject {
    @Published var accounts: [Account] = []
    @Published var loading = false
    private var timer: Timer?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    /// Average 5h / 7d usage across accounts that have data, drawn in the menu bar icon.
    var avg5h: Double { average(accounts.compactMap { $0.fiveHour?.percent }) }
    var avg7d: Double { average(accounts.compactMap { $0.sevenDay?.percent }) }
    private func average(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }

    /// Fetches accounts whose data is older than `minAge` seconds and that aren't
    /// backing off after a 429. The usage endpoint is rate limited, so stay polite.
    func refresh(minAge: TimeInterval = 0) {
        guard !loading else { return }
        loading = true
        let found = Source.discover()
        let current = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        let base = found.map { current[$0.dir] ?? Account(id: $0.dir, label: $0.label) }
        Task {
            var results: [Account] = []
            await withTaskGroup(of: Account.self) { g in
                let now = Date()
                for a in base {
                    if let r = a.retryAfter, r > now { continue }
                    if let u = a.updated, now.timeIntervalSince(u) < minAge { continue }
                    g.addTask { await Source.fetch(a) }
                }
                for await r in g { results.append(r) }
            }
            // Keep last good numbers if a refresh fails.
            self.accounts = base.map { b in
                var r = results.first { $0.id == b.id } ?? b
                if r.error != nil, r.fiveHour == nil { r.fiveHour = b.fiveHour; r.sevenDay = b.sevenDay; r.updated = b.updated }
                return r
            }
            self.loading = false
        }
    }
}

// MARK: - UI

func color(_ p: Double) -> Color { p >= 80 ? .red : p >= 50 ? .orange : .green }

func countdown(_ d: Date?) -> String {
    guard let d else { return "" }
    let s = max(0, Int(d.timeIntervalSinceNow))
    let days = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
    if days > 0 { return "resets in \(days)d \(h)h" }
    if h > 0 { return "resets in \(h)h \(m)m" }
    return "resets in \(m)m"
}

struct Bar: View {
    let title: String
    let w: Window?
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary).frame(width: 22, alignment: .leading)
                ProgressView(value: min(w?.percent ?? 0, 100), total: 100)
                    .tint(color(w?.percent ?? 0))
                Text(w.map { "\(Int($0.percent.rounded()))%" } ?? "–")
                    .font(.callout.monospacedDigit().weight(.semibold))
                    .frame(width: 42, alignment: .trailing)
            }
            Text(countdown(w?.resetsAt))
                .font(.caption2).foregroundStyle(.tertiary)
                .padding(.leading, 30)
        }
    }
}

struct AccountView: View {
    let a: Account
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(a.label).font(.headline)
                if !a.plan.isEmpty {
                    Text(a.plan).font(.caption2.weight(.medium))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                }
                Spacer()
                Text(a.email).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Bar(title: "5h", w: a.fiveHour)
            Bar(title: "7d", w: a.sevenDay)
            if let e = a.error {
                Label(e, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }
}

struct Popup: View {
    @ObservedObject var store: Store
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.accounts.isEmpty {
                Text(store.loading ? "Loading…" : "No Claude Code accounts found in ~/.claude*")
                    .foregroundStyle(.secondary)
            }
            ForEach(store.accounts) { a in
                AccountView(a: a)
                if a.id != store.accounts.last?.id { Divider() }
            }
            Divider()
            HStack {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .toggleStyle(.checkbox).font(.caption)
                    .onChange(of: launchAtLogin) { _, on in
                        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
                        catch { launchAtLogin = SMAppService.mainApp.status == .enabled }
                    }
                Spacer()
                if let t = store.accounts.compactMap(\.updated).max() {
                    Text(t, style: .time).font(.caption).foregroundStyle(.tertiary)
                }
                Button { store.refresh() } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless).disabled(store.loading).help("Refresh")
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                    .buttonStyle(.borderless).help("Quit")
            }
        }
        .padding(14)
        .frame(width: 320)
        .onAppear { store.refresh(minAge: 120) }
    }
}

/// Menu bar icon: a small Claude-style spark plus two thin bars filled to the
/// average 5h and 7d usage across accounts. Template image (follows light/dark
/// menu bar) unless an average is at 80%+, then the whole icon turns red.
func usageIcon(fiveHour: Double, sevenDay: Double) -> NSImage {
    let h: CGFloat = 18, w: CGFloat = 27
    let alert = max(fiveHour, sevenDay) >= 80
    let img = NSImage(size: NSSize(width: w, height: h), flipped: false) { _ in
        (alert ? NSColor.systemRed : NSColor.black).set()

        // Spark
        let c = CGPoint(x: 7.5, y: h / 2)
        let lengths: [CGFloat] = [7.0, 5.4, 6.5, 4.9, 6.8, 5.7, 6.1, 5.0, 7.1, 5.2, 6.3, 5.6]
        for (i, len) in lengths.enumerated() {
            let a = CGFloat(i) / CGFloat(lengths.count) * 2 * .pi + 0.13
            let dir = CGPoint(x: cos(a), y: sin(a))
            let perp = CGPoint(x: -dir.y, y: dir.x)
            let baseW: CGFloat = 0.95, tipW: CGFloat = 0.42, r0: CGFloat = 1.0
            let p = NSBezierPath()
            p.move(to: CGPoint(x: c.x + dir.x * r0 + perp.x * baseW, y: c.y + dir.y * r0 + perp.y * baseW))
            p.line(to: CGPoint(x: c.x + dir.x * len + perp.x * tipW, y: c.y + dir.y * len + perp.y * tipW))
            p.appendArc(withCenter: CGPoint(x: c.x + dir.x * len, y: c.y + dir.y * len), radius: tipW,
                        startAngle: (a + .pi / 2) * 180 / .pi, endAngle: (a - .pi / 2) * 180 / .pi, clockwise: true)
            p.line(to: CGPoint(x: c.x + dir.x * r0 - perp.x * baseW, y: c.y + dir.y * r0 - perp.y * baseW))
            p.close()
            p.fill()
        }
        NSBezierPath(ovalIn: NSRect(x: c.x - 1.5, y: c.y - 1.5, width: 3, height: 3)).fill()

        // Usage bars: 5h, then 7d
        for (i, pct) in [fiveHour, sevenDay].enumerated() {
            let r = NSRect(x: 17 + CGFloat(i) * 5.5, y: 2.5, width: 3.5, height: 13)
            let outline = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 1.2, yRadius: 1.2)
            outline.lineWidth = 1
            outline.stroke()
            let inner = r.insetBy(dx: 1.2, dy: 1.2)
            let fillH = inner.height * CGFloat(min(max(pct, 0), 100) / 100)
            if fillH > 0 {
                NSBezierPath(roundedRect: NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: fillH),
                             xRadius: 0.6, yRadius: 0.6).fill()
            }
        }
        return true
    }
    img.isTemplate = !alert
    return img
}

@main
struct MultiClaudeBarApp: App {
    @StateObject private var store = Store()
    var body: some Scene {
        MenuBarExtra {
            Popup(store: store)
        } label: {
            Image(nsImage: usageIcon(fiveHour: store.avg5h, sevenDay: store.avg7d))
        }
        .menuBarExtraStyle(.window)
    }
}
