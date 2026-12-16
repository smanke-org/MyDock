import AppKit
import Security
import SwiftUI
import MyDockKit

/// API keys in the login Keychain. Test copies (APP_STORE) use their own Keychain service,
/// so a test never reads or overwrites a real key.
enum Keychain {
    static var service: String { Store.isOverridden ? "com.smanke.MyDock.test" : "com.smanke.MyDock" }

    static func read(_ account: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func write(_ value: String, for account: String) -> Bool {
        delete(account)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecValueData as String: Data(value.utf8),
                                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}

enum ServiceError: Error, LocalizedError {
    case noKey, missing(String), http(Int, String), unexpected

    var errorDescription: String? {
        switch self {
        case .noKey: "Add a key in Settings › Accounts."
        case .missing(let f): "Fill in \(f) in Settings › Accounts."
        case .http(401, _), .http(403, _): "The service turned the key down. Check it in Settings › Accounts."
        case .http(let code, let body): "The service answered \(code). \(body.prefix(120))"
        case .unexpected: "The service sent something MyDock didn't expect."
        }
    }
}

/// Fetches one report per service. Every call goes straight to the service; nothing passes through other servers.
enum ServiceClient {
    static func report(_ kind: ServiceKind, config: ServiceConfig) async throws -> ServiceReport {
        guard let key = Keychain.read(kind.rawValue), !key.isEmpty else { throw ServiceError.noKey }
        if let f = config.missing(for: kind).first { throw ServiceError.missing(f.label) }
        let v = config.values
        switch kind {
        case .github: return try await github(key)
        case .linear: return try await linear(key)
        case .supabase: return try await supabase(key)
        case .plausible: return try await plausible(key, site: v["site"]!)
        case .shopify: return try await shopify(key, shop: v["shop"]!)
        case .resend: return try await resend(key)
        case .dub: return try await dub(key)
        case .polar: return try await polar(key)
        case .dodo: return try await dodo(key, mode: v["mode"]!)
        case .datafast: return try await datafast(key, site: v["site"]!)
        case .dropbox: return try await dropbox(key)
        }
    }

    // MARK: HTTP

    private static func json(_ url: String, method: String = "GET", headers: [String: String], body: Any? = nil) async throws -> Any {
        guard let u = URL(string: url) else { throw ServiceError.unexpected }
        var req = URLRequest(url: u, timeoutInterval: 20)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("MyDock", forHTTPHeaderField: "User-Agent")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw ServiceError.http(code, String(data: data, encoding: .utf8) ?? "") }
        return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    private static func bearer(_ key: String) -> [String: String] { ["Authorization": "Bearer \(key)"] }

    private static func money(_ amount: Double, _ currency: String) -> String {
        amount.formatted(.currency(code: currency.uppercased()))
    }

    // MARK: Services

    static func github(_ key: String) async throws -> ServiceReport {
        let h = bearer(key).merging(["X-GitHub-Api-Version": "2022-11-28"]) { a, _ in a }
        let notes = try await json("https://api.github.com/notifications?per_page=50", headers: h) as? [[String: Any]] ?? []
        let q = "is:open is:pr review-requested:@me archived:false".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)!
        let reviews = try await json("https://api.github.com/search/issues?q=\(q)&per_page=10", headers: h) as? [String: Any]
        let items = reviews?["items"] as? [[String: Any]] ?? []
        var rows = items.map { ServiceReport.Row(title: $0["title"] as? String ?? "", detail: "Review requested", url: $0["html_url"] as? String) }
        rows += notes.prefix(10).map {
            let subject = $0["subject"] as? [String: Any]
            let repo = ($0["repository"] as? [String: Any])?["full_name"] as? String
            return ServiceReport.Row(title: subject?["title"] as? String ?? "", detail: repo, url: "https://github.com/notifications")
        }
        return ServiceReport(headline: "\(notes.count)", caption: "\(notes.count == 1 ? "notification" : "notifications") · \(items.count) to review", rows: rows)
    }

    static func linear(_ key: String) async throws -> ServiceReport {
        let query = """
        { viewer { assignedIssues(first: 15, filter: { state: { type: { nin: ["completed", "canceled"] } } }, orderBy: updatedAt) {
            nodes { identifier title url state { name } } } } }
        """
        let r = try await json("https://api.linear.app/graphql", method: "POST", headers: ["Authorization": key], body: ["query": query]) as? [String: Any]
        let nodes = (((r?["data"] as? [String: Any])?["viewer"] as? [String: Any])?["assignedIssues"] as? [String: Any])?["nodes"] as? [[String: Any]]
        guard let nodes else { throw ServiceError.unexpected }
        let rows = nodes.map {
            ServiceReport.Row(title: "\($0["identifier"] as? String ?? "") \($0["title"] as? String ?? "")",
                              detail: ($0["state"] as? [String: Any])?["name"] as? String, url: $0["url"] as? String)
        }
        return ServiceReport(headline: "\(nodes.count)", caption: "open issues assigned to you", rows: rows)
    }

    static func supabase(_ key: String) async throws -> ServiceReport {
        let projects = try await json("https://api.supabase.com/v1/projects", headers: bearer(key)) as? [[String: Any]] ?? []
        let healthy = projects.filter { ($0["status"] as? String) == "ACTIVE_HEALTHY" }.count
        let rows = projects.map {
            ServiceReport.Row(title: $0["name"] as? String ?? "", detail: ($0["status"] as? String)?.replacingOccurrences(of: "_", with: " ").capitalized,
                              url: ($0["id"] as? String).map { "https://supabase.com/dashboard/project/\($0)" })
        }
        return ServiceReport(headline: "\(healthy)/\(projects.count)", caption: "projects healthy", rows: rows)
    }

    static func plausible(_ key: String, site: String) async throws -> ServiceReport {
        let body: [String: Any] = ["site_id": site, "metrics": ["visitors", "pageviews"], "date_range": "day"]
        let r = try await json("https://plausible.io/api/v2/query", method: "POST", headers: bearer(key), body: body) as? [String: Any]
        let first = (r?["results"] as? [[String: Any]])?.first?["metrics"] as? [Double] ?? []
        let live = try? await json("https://plausible.io/api/v1/stats/realtime/visitors?site_id=\(site)", headers: bearer(key)) as? Int
        let visitors = first.first ?? 0
        let views = first.count > 1 ? first[1] : 0
        let pages = try? await json("https://plausible.io/api/v2/query", method: "POST", headers: bearer(key),
                                    body: ["site_id": site, "metrics": ["visitors"], "date_range": "day", "dimensions": ["event:page"]]) as? [String: Any]
        let rows = ((pages?["results"] as? [[String: Any]]) ?? []).prefix(8).map {
            ServiceReport.Row(title: ($0["dimensions"] as? [String])?.first ?? "", detail: "\(Int((($0["metrics"] as? [Double])?.first) ?? 0)) visitors")
        }
        return ServiceReport(headline: ServiceMath.compact(visitors),
                             caption: "visitors today · \(ServiceMath.compact(views)) pageviews\(live.map { " · \($0) now" } ?? "")", rows: Array(rows))
    }

    static func shopify(_ key: String, shop: String) async throws -> ServiceReport {
        guard let host = ServiceMath.shopHost(shop) else { throw ServiceError.missing("Store") }
        let since = ServiceMath.startOfToday().addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        let r = try await json("https://\(host)/admin/api/2025-01/orders.json?status=any&created_at_min=\(since)&limit=250",
                               headers: ["X-Shopify-Access-Token": key]) as? [String: Any]
        let orders = r?["orders"] as? [[String: Any]] ?? []
        var revenue: [String: Double] = [:]
        for o in orders {
            revenue[o["currency"] as? String ?? "USD", default: 0] += Double(o["total_price"] as? String ?? "") ?? 0
        }
        let rows = orders.prefix(10).map {
            ServiceReport.Row(title: $0["name"] as? String ?? "Order",
                              detail: money(Double($0["total_price"] as? String ?? "") ?? 0, $0["currency"] as? String ?? "USD"))
        }
        let main = revenue.max { $0.value < $1.value }
        return ServiceReport(headline: main.map { money($0.value, $0.key) } ?? money(0, "USD"),
                             caption: "\(orders.count) \(orders.count == 1 ? "order" : "orders") today", rows: Array(rows), revenueToday: revenue)
    }

    static func resend(_ key: String) async throws -> ServiceReport {
        let r = try await json("https://api.resend.com/emails?limit=20", headers: bearer(key)) as? [String: Any]
        let emails = r?["data"] as? [[String: Any]] ?? []
        let today = Calendar.current.startOfDay(for: Date())
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func date(_ s: String?) -> Date? {
            guard let s else { return nil }
            return iso.date(from: s) ?? ISO8601DateFormatter().date(from: s)
                ?? { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSxxx"; return f.date(from: s) }()
        }
        let sentToday = emails.filter { (date($0["created_at"] as? String) ?? .distantPast) >= today }.count
        let rows = emails.prefix(10).map {
            ServiceReport.Row(title: $0["subject"] as? String ?? "", detail: ($0["last_event"] as? String)?.capitalized)
        }
        return ServiceReport(headline: "\(sentToday)", caption: "emails sent today", rows: Array(rows))
    }

    static func dub(_ key: String) async throws -> ServiceReport {
        let clicks = try await json("https://api.dub.co/analytics?event=clicks&interval=24h", headers: bearer(key)) as? [String: Any]
        let top = try await json("https://api.dub.co/analytics?event=clicks&interval=24h&groupBy=top_links", headers: bearer(key)) as? [[String: Any]] ?? []
        let rows = top.prefix(8).map {
            ServiceReport.Row(title: ($0["shortLink"] as? String) ?? ($0["url"] as? String) ?? "", detail: "\($0["clicks"] as? Int ?? 0) clicks",
                              url: $0["shortLink"] as? String)
        }
        let n = clicks?["clicks"] as? Double ?? Double(clicks?["clicks"] as? Int ?? 0)
        return ServiceReport(headline: ServiceMath.compact(n), caption: "link clicks in 24 hours", rows: Array(rows))
    }

    static func polar(_ key: String) async throws -> ServiceReport {
        let r = try await json("https://api.polar.sh/v1/orders/?limit=50&sorting=-created_at", headers: bearer(key)) as? [String: Any]
        let orders = r?["items"] as? [[String: Any]] ?? []
        let today = Calendar.current.startOfDay(for: Date())
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var revenue: [String: Double] = [:]
        var count = 0
        for o in orders {
            let s = o["created_at"] as? String ?? ""
            guard let d = iso.date(from: s) ?? ISO8601DateFormatter().date(from: s), d >= today else { continue }
            let cents = (o["net_amount"] as? Double) ?? (o["amount"] as? Double) ?? 0
            revenue[(o["currency"] as? String ?? "usd").uppercased(), default: 0] += cents / 100
            count += 1
        }
        let rows = orders.prefix(10).map {
            ServiceReport.Row(title: (($0["product"] as? [String: Any])?["name"] as? String) ?? "Order",
                              detail: money(((($0["amount"] as? Double) ?? 0) / 100), $0["currency"] as? String ?? "usd"))
        }
        let main = revenue.max { $0.value < $1.value }
        return ServiceReport(headline: main.map { money($0.value, $0.key) } ?? money(0, "USD"),
                             caption: "\(count) \(count == 1 ? "order" : "orders") today", rows: Array(rows), revenueToday: revenue)
    }

    static func dodo(_ key: String, mode: String) async throws -> ServiceReport {
        let host = mode.lowercased().hasPrefix("test") ? "test.dodopayments.com" : "live.dodopayments.com"
        let since = ServiceMath.startOfToday().addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        let r = try await json("https://\(host)/payments?page_size=100&created_at_gte=\(since)", headers: bearer(key)) as? [String: Any]
        let payments = (r?["items"] as? [[String: Any]] ?? []).filter { ($0["status"] as? String ?? "succeeded") == "succeeded" }
        var revenue: [String: Double] = [:]
        for p in payments {
            revenue[(p["currency"] as? String ?? "USD").uppercased(), default: 0] += ((p["total_amount"] as? Double) ?? 0) / 100
        }
        let rows = payments.prefix(10).map {
            ServiceReport.Row(title: (($0["customer"] as? [String: Any])?["email"] as? String) ?? "Payment",
                              detail: money(((($0["total_amount"] as? Double) ?? 0) / 100), $0["currency"] as? String ?? "USD"))
        }
        let main = revenue.max { $0.value < $1.value }
        return ServiceReport(headline: main.map { money($0.value, $0.key) } ?? money(0, "USD"),
                             caption: "\(payments.count) \(payments.count == 1 ? "payment" : "payments") today", rows: Array(rows), revenueToday: revenue)
    }

    static func datafast(_ key: String, site: String) async throws -> ServiceReport {
        let r = try await json("https://datafa.st/api/v1/analytics/overview?websiteId=\(site)&period=today", headers: bearer(key)) as? [String: Any]
        let data = (r?["data"] as? [String: Any]) ?? r ?? [:]
        let visitors = (data["visitors"] as? Double) ?? Double(data["visitors"] as? Int ?? 0)
        let revenue = (data["revenue"] as? Double) ?? 0
        var rows: [ServiceReport.Row] = []
        for (k, label) in [("pageviews", "Pageviews"), ("bounceRate", "Bounce rate"), ("revenue", "Revenue")] {
            if let v = data[k] { rows.append(.init(title: label, detail: "\(v)")) }
        }
        return ServiceReport(headline: ServiceMath.compact(visitors), caption: "visitors today", rows: rows,
                             revenueToday: revenue > 0 ? ["USD": revenue] : [:])
    }

    static func dropbox(_ key: String) async throws -> ServiceReport {
        let r = try await json("https://api.dropboxapi.com/2/files/list_folder", method: "POST", headers: bearer(key),
                               body: ["path": "", "recursive": false, "limit": 200]) as? [String: Any]
        let entries = (r?["entries"] as? [[String: Any]] ?? []).filter { ($0[".tag"] as? String) == "file" }
        let sorted = entries.sorted { ($0["server_modified"] as? String ?? "") > ($1["server_modified"] as? String ?? "") }
        let space = try? await json("https://api.dropboxapi.com/2/users/get_space_usage", method: "POST", headers: bearer(key)) as? [String: Any]
        let used = space?["used"] as? Double ?? 0
        let total = (space?["allocation"] as? [String: Any])?["allocated"] as? Double ?? 0
        let rows = sorted.prefix(10).map {
            ServiceReport.Row(title: $0["name"] as? String ?? "", detail: ($0["path_display"] as? String),
                              url: "https://www.dropbox.com/home\(($0["path_display"] as? String).map { URL(fileURLWithPath: $0).deletingLastPathComponent().path } ?? "")")
        }
        let caption = total > 0 ? "of \(SystemStats.bytes(total)) used" : "recent files"
        return ServiceReport(headline: total > 0 ? SystemStats.bytes(used) : "\(entries.count)", caption: caption, rows: Array(rows))
    }
}

/// Latest report per service, refreshed on each service's schedule.
@Observable
@MainActor
final class ServiceReports {
    static let shared = ServiceReports()
    var reports: [ServiceKind: ServiceReport] = [:]
    var errors: [ServiceKind: String] = [:]
    var loading: Set<ServiceKind> = []
    private var loadedAt: [ServiceKind: Date] = [:]

    func refresh(_ kind: ServiceKind, model: AppModel, force: Bool = false) async {
        let config = model.layout.services[kind] ?? ServiceConfig()
        if !force, let at = loadedAt[kind], Date().timeIntervalSince(at) < Double(config.refreshMinutes * 60) { return }
        loading.insert(kind)
        defer { loading.remove(kind) }
        do {
            reports[kind] = try await ServiceClient.report(kind, config: config)
            errors[kind] = nil
        } catch {
            errors[kind] = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        loadedAt[kind] = Date()
    }

    func refreshRevenue(model: AppModel) async {
        for k in ServiceKind.allCases where k.reportsRevenue && Keychain.read(k.rawValue) != nil {
            await refresh(k, model: model)
        }
    }

    var revenueToday: [String: Double] {
        ServiceMath.total(ServiceKind.allCases.filter(\.reportsRevenue).compactMap { reports[$0]?.revenueToday })
    }
}

// MARK: Widgets

struct ServiceFace: View {
    let model: AppModel
    let kind: ServiceKind
    let size: CGFloat
    private var r: ServiceReports { .shared }

    var body: some View {
        VStack(spacing: 2) {
            Text(kind.title).font(.system(size: size * 0.15, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
            if let report = r.reports[kind] {
                Text(report.headline).font(.system(size: size * 0.24, weight: .semibold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.5).monospacedDigit()
            } else {
                Image(systemName: r.errors[kind] != nil ? "exclamationmark.triangle" : "ellipsis")
                    .font(.system(size: size * 0.24)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size * 1.2, height: size)
        .task {
            while !Task.isCancelled {
                await r.refresh(kind, model: model)
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}

struct ServicePanel: View {
    let model: AppModel
    let kind: ServiceKind
    private var r: ServiceReports { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Text(kind.title).font(.headline)
                Spacer()
                if r.loading.contains(kind) { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await r.refresh(kind, model: model, force: true) } }.buttonStyle(.borderless)
            }
            if let report = r.reports[kind] {
                VStack(alignment: .leading, spacing: 0) {
                    Text(report.headline).font(.system(size: 32, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text(report.caption).foregroundStyle(.secondary)
                }
                if !report.rows.isEmpty {
                    Divider()
                    ScrollView {
                        VStack(alignment: .leading, spacing: Space.sm) {
                            ForEach(report.rows) { row in
                                Button { if let u = row.url.flatMap(URL.init(string:)) { NSWorkspace.shared.open(u) } } label: {
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(row.title).lineLimit(1)
                                        if let d = row.detail { Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(row.url == nil)
                            }
                        }
                    }
                    .frame(maxHeight: 260)
                }
            }
            if let e = r.errors[kind] {
                Text(e).font(.callout).foregroundStyle(r.reports[kind] == nil ? .primary : .secondary)
                Button("Open Accounts Settings") {
                    model.settingsTab = .accounts
                    SettingsWindow.shared.show()
                }
            }
        }
        .padding(Space.lg)
        .frame(width: 320)
        .task { await r.refresh(kind, model: model) }
    }
}

struct RevenueFace: View {
    let model: AppModel
    let size: CGFloat
    private var r: ServiceReports { .shared }

    var body: some View {
        let total = r.revenueToday.max { $0.value < $1.value }
        VStack(spacing: 2) {
            Text("Revenue").font(.system(size: size * 0.15, weight: .semibold)).foregroundStyle(.secondary)
            Text(total.map { ServiceMath.compact($0.value) } ?? "—")
                .font(.system(size: size * 0.26, weight: .semibold, design: .rounded)).foregroundStyle(.green).monospacedDigit()
        }
        .frame(width: size * 1.2, height: size)
        .task {
            while !Task.isCancelled {
                await r.refreshRevenue(model: model)
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}

struct RevenuePanel: View {
    let model: AppModel
    private var r: ServiceReports { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Revenue Today").font(.headline)
            let totals = r.revenueToday.sorted { $0.value > $1.value }
            if totals.isEmpty {
                Text("Add a Shopify, Polar or Dodo Payments key in Settings › Accounts to see today's sales here.")
                    .foregroundStyle(.secondary)
            }
            ForEach(totals, id: \.key) { cur, amount in
                Text(amount.formatted(.currency(code: cur))).font(.system(size: 28, weight: .semibold, design: .rounded))
            }
            ForEach(ServiceKind.allCases.filter(\.reportsRevenue), id: \.self) { k in
                if let rep = r.reports[k] {
                    LabeledContent(k.title, value: "\(rep.headline) · \(rep.caption)")
                }
            }
        }
        .padding(Space.lg)
        .frame(width: 320)
        .task { await r.refreshRevenue(model: model) }
    }
}

// MARK: Settings › Accounts

struct AccountsSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Text("Keys are saved in your Keychain, and MyDock sends each one only to its own service.")
                .font(.callout).foregroundStyle(.secondary)
        }
        ForEach(ServiceKind.allCases, id: \.self) { kind in
            AccountSection(kind: kind)
        }
    }
}

struct AccountSection: View {
    @Environment(AppModel.self) private var model
    let kind: ServiceKind
    @State private var key = ""
    @State private var saved = false
    @State private var status: String?

    var body: some View {
        Section {
            if saved {
                LabeledContent(kind.keyName) {
                    HStack {
                        Text("Saved in Keychain").foregroundStyle(.secondary)
                        Button("Remove") {
                            Keychain.delete(kind.rawValue)
                            saved = false
                            status = nil
                            ServiceReports.shared.reports[kind] = nil
                        }
                    }
                }
            } else {
                LabeledContent(kind.keyName) {
                    HStack {
                        SecureField("Paste the key", text: $key).textFieldStyle(.roundedBorder).frame(width: 220)
                        Button("Save") {
                            Keychain.write(key.trimmingCharacters(in: .whitespacesAndNewlines), for: kind.rawValue)
                            key = ""
                            saved = true
                            test()
                        }
                        .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            ForEach(kind.fields, id: \.id) { f in
                TextField(f.label, text: Binding(
                    get: { model.layout.services[kind]?.values[f.id] ?? "" },
                    set: { var c = model.layout.services[kind] ?? ServiceConfig(); c.values[f.id] = $0; model.layout.services[kind] = c }),
                          prompt: Text(f.placeholder))
            }
            if saved {
                Picker("Refresh", selection: Binding(
                    get: { model.layout.services[kind]?.refreshMinutes ?? 15 },
                    set: { var c = model.layout.services[kind] ?? ServiceConfig(); c.refreshMinutes = $0; model.layout.services[kind] = c })) {
                    Text("Every 5 minutes").tag(5)
                    Text("Every 15 minutes").tag(15)
                    Text("Every hour").tag(60)
                }
                HStack {
                    Button("Test Connection", action: test)
                    if let status { Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                }
            }
        } header: {
            HStack {
                Text(kind.title)
                Spacer()
                Link("Get a key", destination: URL(string: kind.keyPage)!).font(.caption)
            }
        }
        .onAppear { saved = Keychain.read(kind.rawValue) != nil }
    }

    private func test() {
        status = "Checking…"
        Task {
            await ServiceReports.shared.refresh(kind, model: model, force: true)
            if let e = ServiceReports.shared.errors[kind] { status = e }
            else if let r = ServiceReports.shared.reports[kind] { status = "Connected: \(r.headline) \(r.caption)" }
        }
    }
}
