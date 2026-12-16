import Foundation

/// The online services MyDock can show. Each needs a key the person makes on the service's site.
public enum ServiceKind: String, Codable, CaseIterable, Sendable {
    case github, linear, supabase, plausible, shopify, resend, dub, polar, dodo, datafast, dropbox

    public var title: String {
        switch self {
        case .github: "GitHub"
        case .linear: "Linear"
        case .supabase: "Supabase"
        case .plausible: "Plausible"
        case .shopify: "Shopify"
        case .resend: "Resend"
        case .dub: "Dub"
        case .polar: "Polar"
        case .dodo: "Dodo Payments"
        case .datafast: "DataFast"
        case .dropbox: "Dropbox"
        }
    }

    /// What the key is called on the service's site.
    public var keyName: String {
        switch self {
        case .github: "Personal access token"
        case .linear: "Personal API key"
        case .supabase: "Access token"
        case .plausible: "Stats API key"
        case .shopify: "Admin API access token"
        case .resend: "API key"
        case .dub: "API key"
        case .polar: "Organization access token"
        case .dodo: "API key"
        case .datafast: "API key"
        case .dropbox: "Access token"
        }
    }

    /// Where to make the key.
    public var keyPage: String {
        switch self {
        case .github: "https://github.com/settings/tokens"
        case .linear: "https://linear.app/settings/account/security"
        case .supabase: "https://supabase.com/dashboard/account/tokens"
        case .plausible: "https://plausible.io/settings/api-keys"
        case .shopify: "https://help.shopify.com/en/manual/apps/app-types/custom-apps"
        case .resend: "https://resend.com/api-keys"
        case .dub: "https://app.dub.co/settings/tokens"
        case .polar: "https://polar.sh/dashboard"
        case .dodo: "https://app.dodopayments.com/developer/api-keys"
        case .datafast: "https://datafa.st/dashboard"
        case .dropbox: "https://www.dropbox.com/developers/apps"
        }
    }

    /// Other settings the service needs besides its key.
    public var fields: [ServiceField] {
        switch self {
        case .plausible: [ServiceField(id: "site", label: "Site domain", placeholder: "example.com")]
        case .shopify: [ServiceField(id: "shop", label: "Store", placeholder: "my-store.myshopify.com")]
        case .datafast: [ServiceField(id: "site", label: "Website ID", placeholder: "from the site's settings")]
        case .dodo: [ServiceField(id: "mode", label: "Mode", placeholder: "live or test")]
        default: []
        }
    }

    /// Services that report money, summed by the Revenue widget.
    public var reportsRevenue: Bool { [.shopify, .polar, .dodo].contains(self) }
}

public struct ServiceField: Equatable, Sendable {
    public let id: String
    public let label: String
    public let placeholder: String
}

/// A service's saved settings. The key itself lives in the Keychain, never here.
public struct ServiceConfig: Codable, Equatable, Sendable {
    public var values: [String: String] = [:]
    public var refreshMinutes = 15
    public init() {}

    /// The fields the service needs that are still empty.
    public func missing(for kind: ServiceKind) -> [ServiceField] {
        kind.fields.filter { (values[$0.id] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
    }
}

/// What a service widget shows: a headline number and a few rows.
public struct ServiceReport: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public var id: String { title + (detail ?? "") + (url ?? "") }
        public var title: String
        public var detail: String?
        public var url: String?
        public init(title: String, detail: String? = nil, url: String? = nil) { self.title = title; self.detail = detail; self.url = url }
    }
    public var headline: String
    public var caption: String
    public var rows: [Row]
    /// Money taken today in minor units per currency, for the Revenue widget.
    public var revenueToday: [String: Double]
    public init(headline: String, caption: String, rows: [Row] = [], revenueToday: [String: Double] = [:]) {
        self.headline = headline; self.caption = caption; self.rows = rows; self.revenueToday = revenueToday
    }
}

public enum ServiceMath {
    /// Shopify store names: accepts "my-store", "my-store.myshopify.com" or a full URL.
    public static func shopHost(_ text: String) -> String? {
        var t = text.trimmingCharacters(in: .whitespaces).lowercased()
        if let u = URL(string: t), let h = u.host { t = h }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !t.isEmpty, t.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "." }) else { return nil }
        return t.contains(".") ? t : t + ".myshopify.com"
    }

    /// Adds amounts per currency.
    public static func total(_ reports: [[String: Double]]) -> [String: Double] {
        reports.reduce(into: [:]) { acc, r in for (k, v) in r { acc[k, default: 0] += v } }
    }

    /// Short numbers for a tile: 950, 1.2K, 3.4M.
    public static func compact(_ n: Double) -> String {
        switch abs(n) {
        case 1_000_000...: String(format: "%.1fM", n / 1_000_000)
        case 10_000...: String(format: "%.0fK", n / 1_000)
        case 1_000...: String(format: "%.1fK", n / 1_000)
        default: n == n.rounded() ? String(Int(n)) : String(format: "%.1f", n)
        }
    }

    /// The start of today in UTC as an ISO 8601 string, for APIs that filter by creation time.
    public static func startOfToday(_ now: Date = Date(), calendar: Calendar = .current) -> String {
        let f = ISO8601DateFormatter()
        return f.string(from: calendar.startOfDay(for: now))
    }
}
