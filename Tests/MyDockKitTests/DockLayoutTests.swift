import Foundation
import Testing
@testable import MyDockKit

private let finder = AppRef(bundleID: "com.apple.finder", path: "/Finder.app")
private let safari = AppRef(bundleID: "com.apple.Safari", path: "/Safari.app")
private let notes = AppRef(bundleID: "com.apple.Notes", path: "/Notes.app")

private func app(_ r: AppRef) -> DockItem { .app(bundleID: r.bundleID, path: r.path) }

@Test func layoutRoundTripsThroughJSON() throws {
    var layout = DockLayout.starter(home: "/Users/test")
    layout.profiles[0].style.position = .left
    layout.profiles[0].insert(.appFolder(id: UUID(), name: "Work", apps: [finder]))
    #expect(try DockLayout.decode(layout.encoded()) == layout)
}

@Test func addingAnAppTwiceMovesIt() {
    var p = DockProfile(name: "P", items: [app(finder), app(safari)])
    p.insert(app(finder), at: 2)
    #expect(p.items.map(\.bundleID) == ["com.apple.Safari", "com.apple.finder"])
}

@Test func moveAndRemove() {
    var p = DockProfile(name: "P", items: [app(finder), app(safari), app(notes)])
    p.move(p.items[2].id, to: 0)
    #expect(p.items.map(\.bundleID) == ["com.apple.Notes", "com.apple.finder", "com.apple.Safari"])
    p.remove(p.items[0].id)
    #expect(p.items.count == 2)
    p.move(p.items[0].id, to: 99)
    #expect(p.items.last?.bundleID == "com.apple.finder")
}

@Test func droppingAnAppOnAnAppMakesAFolder() {
    var p = DockProfile(name: "P", items: [app(finder), app(safari), app(notes)])
    let target = p.items[0].id
    do { let ok = p.group(safari, onto: target); #expect(ok) }
    #expect(p.items.count == 2)
    guard case .appFolder(let id, _, let apps) = p.items[0] else { Issue.record("no folder"); return }
    #expect(id == target)
    #expect(apps.map(\.bundleID) == ["com.apple.finder", "com.apple.Safari"])
    do { let ok = p.group(notes, onto: target); #expect(ok) }
    #expect(p.items.count == 1)
    do { let ok = p.group(notes, onto: target); #expect(!ok) }
    p.rename(target, to: "  My   Apps ")
    if case .appFolder(_, let name, _) = p.items[0] { #expect(name == "My Apps") }
}

@Test func droppingAnAppOnItselfDoesNothing() {
    var p = DockProfile(name: "P", items: [app(finder)])
    do { let ok = p.group(finder, onto: p.items[0].id); #expect(!ok) }
}

@Test func bottomBarSitsAboveTheMacDockCentered() {
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let visible = CGRect(x: 0, y: 70, width: 1000, height: 705)
    let f = DockGeometry.frame(for: DockStyle(), size: CGSize(width: 400, height: 64), screen: screen, visible: visible)
    #expect(f == CGRect(x: 300, y: 78, width: 400, height: 64))
}

@Test func floatingBarStaysOnScreen() {
    var s = DockStyle(); s.position = .floating; s.floatingX = 1; s.floatingY = 0
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let f = DockGeometry.frame(for: s, size: CGSize(width: 400, height: 64), screen: screen, visible: screen)
    #expect(f.maxX == 1000 && f.minY == 0)
}

@Test func iconSizeIsClamped() {
    #expect(DockStyle.clampedIconSize(10) == 32)
    #expect(DockStyle.clampedIconSize(200) == 96)
}

@Test func displaysFallBackToTheActiveProfileOnlyOnMain() {
    var l = DockLayout.starter(home: "/h")
    let main = l.activeProfile
    #expect(l.profile(forDisplay: "A", isMain: true) == main)
    #expect(l.profile(forDisplay: "B", isMain: false) == nil)
    let second = DockProfile(name: "Second")
    l.profiles.append(second)
    l.setProfile(second.id, forDisplay: "B")
    #expect(l.profile(forDisplay: "B", isMain: false) == second.id)
    l.setProfile(nil, forDisplay: "A")
    #expect(l.profile(forDisplay: "A", isMain: true) == nil)
    l.deleteProfile(second.id)
    #expect(l.profile(forDisplay: "B", isMain: false) == nil)
}

@Test func oldFilesWithoutNewKeysStillLoad() throws {
    let l = DockLayout.starter(home: "/h")
    var json = try JSONSerialization.jsonObject(with: l.encoded()) as! [String: Any]
    for k in ["displays", "hiddenDisplays", "bookmarks", "shelf"] { json[k] = nil }
    let back = try DockLayout.decode(JSONSerialization.data(withJSONObject: json))
    #expect(back.profiles == l.profiles && back.bookmarks.isEmpty)
}

@Test("Bookmark addresses", arguments: [
    ("example.com", "https://example.com"),
    ("http://a.b/c", "http://a.b/c"),
    ("not a url", nil),
    ("", nil),
    ("ftp://x.y", nil),
] as [(String, String?)])
func bookmarkAddresses(_ input: String, expected: String?) {
    #expect(Bookmark.normalized(input) == expected)
}

@Test func bookmarkTitles() {
    #expect(Bookmark.defaultTitle(for: "https://www.apple.com/mac") == "apple.com")
}

@Test func shelfKeepsEachFileOnce() {
    var l = DockLayout.starter(home: "/h")
    l.addToShelf(["/a", "/b"]); l.addToShelf(["/a", "/c"])
    #expect(l.shelf == ["/a", "/b", "/c"])
}
