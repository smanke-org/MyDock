import Foundation
import Testing
@testable import MyDockKit

@Test func everyServiceHasAWidget() {
    for s in ServiceKind.allCases { #expect(WidgetKind(rawValue: s.rawValue)?.service == s) }
    #expect(WidgetKind.revenue.service == nil)
}

@Test("Shopify store names", arguments: [
    ("my-store", "my-store.myshopify.com"),
    ("My-Store.myshopify.com", "my-store.myshopify.com"),
    ("https://my-store.myshopify.com/admin", "my-store.myshopify.com"),
    ("bad store!", nil),
] as [(String, String?)])
func shopHosts(_ input: String, expected: String?) {
    #expect(ServiceMath.shopHost(input) == expected)
}

@Test func revenueAddsPerCurrency() {
    #expect(ServiceMath.total([["USD": 10, "EUR": 1], ["USD": 5]]) == ["USD": 15, "EUR": 1])
}

@Test func compactNumbers() {
    #expect(ServiceMath.compact(950) == "950")
    #expect(ServiceMath.compact(1234) == "1.2K")
    #expect(ServiceMath.compact(45_000) == "45K")
    #expect(ServiceMath.compact(3_400_000) == "3.4M")
}

@Test func missingFields() {
    var c = ServiceConfig()
    #expect(c.missing(for: .plausible).map(\.id) == ["site"])
    c.values["site"] = "example.com"
    #expect(c.missing(for: .plausible).isEmpty)
    #expect(ServiceConfig().missing(for: .github).isEmpty)
}

@Test func servicesRoundTrip() throws {
    var l = DockLayout.starter(home: "/h")
    var c = ServiceConfig(); c.values["shop"] = "x"
    l.services[.shopify] = c
    #expect(try DockLayout.decode(l.encoded()).services[.shopify] == c)
}
