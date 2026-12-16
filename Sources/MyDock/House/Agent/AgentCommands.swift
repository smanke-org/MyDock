import AppKit
import MyDockKit

/// Everything an agent can do in MyDock. Add a command here and the CLI, `help`, and the MCP
/// tools all get it. Each `run` is on the main actor and changes the same layout the dock shows.
enum AgentCommands {
    @MainActor private static var model: AppModel {
        guard let m = SettingsWindow.shared.model else { fatalError("MyDock is still starting") }
        return m
    }

    static let all: [AgentCommand] = [
        AgentCommand(name: "status", summary: "Show the version, the profile being edited, how many profiles and bars there are, whether the dock is hidden, and how many items the edited profile holds.",
                     example: "mydock status --json", readOnly: true) { _ in
            let m = model
            return ["app": AppInfo.name, "version": AppInfo.version, "profile": m.profile.name, "profiles": m.layout.profiles.count,
                    "bars": DockController.shared.bars.count, "hidden": m.isHidden, "items": m.profile.items.count]
        },

        // MARK: Items

        AgentCommand(name: "items list", summary: "List the items on a profile's dock, in order: id, kind (app, folder, appFolder, widget, spacer), name and, for widgets, `widget`.",
                     params: [.init(name: "profile", help: "a profile's name or id; default: the one being edited")],
                     example: "mydock items list --json", readOnly: true) { args in
            let p = try profile(args.string("profile"))
            return ["profile": p.name, "items": p.items.enumerated().map { i, item in itemJSON(item, position: i) }]
        },
        AgentCommand(name: "items add", summary: "Add an app or folder (--path) or a widget (--widget) to the dock, at the end or at --position (0 is first). Adding an app that is already there moves it.",
                     params: [.init(name: "path", kind: .path, help: "an .app or a folder"),
                              .init(name: "widget", help: "a widget kind; `mydock widgets list` shows them"),
                              .init(name: "position", kind: .integer, help: "where it goes, 0 is first"),
                              .init(name: "profile", help: "a profile's name or id")],
                     example: "mydock items add --widget weather --json") { args in
            let p = try profile(args.string("profile"))
            let position = args.string("position") == nil ? nil : try args.int("position", default: 0)
            let item: DockItem
            if let path = args.string("path") {
                guard let made = AppModel.item(for: URL(fileURLWithPath: path)) else { throw AgentError.invalid("\(path) is not an app or a folder") }
                item = made
            } else if let w = args.string("widget") {
                guard let kind = WidgetKind(rawValue: w) else { throw AgentError.notFound("no widget \"\(w)\". Widgets: \(WidgetKind.allCases.map(\.rawValue).joined(separator: ", "))") }
                item = .widget(kind)
            } else {
                throw AgentError.usage("give --path or --widget")
            }
            model[profile: p.id].insert(item, at: position)
            let added = model[profile: p.id].items.first { $0 == item || ($0.bundleID != nil && $0.bundleID == item.bundleID) } ?? item
            return itemJSON(added, position: model[profile: p.id].items.firstIndex { $0.id == added.id } ?? 0)
        },
        AgentCommand(name: "items move", summary: "Move an item to a new place on its dock (0 is first).",
                     params: [.init(name: "id", required: true, positional: true, help: "the item's id (any unique start of it)"),
                              .init(name: "position", kind: .integer, required: true, help: "where it goes"),
                              .init(name: "profile", help: "a profile's name or id")],
                     example: "mydock items move 3f2a --position 0 --json") { args in
            let p = try profile(args.string("profile"))
            let item = try find(args.required("id"), in: p)
            model[profile: p.id].move(item.id, to: try args.int("position", default: 0))
            return ["moved": item.id.uuidString, "position": model[profile: p.id].items.firstIndex { $0.id == item.id } ?? 0]
        },
        AgentCommand(name: "items remove", summary: "Remove an item from the dock. Without --yes it only shows what it would remove.",
                     params: [.init(name: "id", required: true, positional: true, help: "the item's id"),
                              .init(name: "profile", help: "a profile's name or id"),
                              .init(name: "yes", kind: .boolean, help: "really remove it")],
                     example: "mydock items remove 3f2a --yes --json", destructive: true) { args in
            let p = try profile(args.string("profile"))
            let item = try find(args.required("id"), in: p)
            guard try args.bool("yes") == true else { return ["wouldRemove": itemJSON(item, position: 0), "removed": false] }
            model[profile: p.id].remove(item.id)
            return ["removed": true, "id": item.id.uuidString]
        },
        AgentCommand(name: "widgets list", summary: "List every widget kind with its name and whether it needs an online account.",
                     example: "mydock widgets list --json", readOnly: true) { _ in
            ["widgets": WidgetKind.allCases.map { ["kind": $0.rawValue, "name": $0.title, "online": $0.service != nil] as JSONObject }]
        },

        // MARK: Profiles and the dock

        AgentCommand(name: "profiles list", summary: "List the profiles: id, name, how many items, position, and which one is being edited.",
                     example: "mydock profiles list --json", readOnly: true) { _ in
            ["profiles": model.layout.profiles.map {
                ["id": $0.id.uuidString, "name": $0.name, "items": $0.items.count, "position": $0.style.position.rawValue,
                 "editing": $0.id == model.layout.activeProfile] as JSONObject
            }]
        },
        AgentCommand(name: "profiles use", summary: "Make a profile the one being edited and show it on the main display, as the menu bar's Profile menu does.",
                     params: [.init(name: "profile", required: true, positional: true, help: "a profile's name or id")],
                     example: "mydock profiles use Work --json") { args in
            let p = try profile(args.required("profile"))
            model.switchTo(p.id)
            return ["profile": p.name]
        },
        AgentCommand(name: "dock show", summary: "Show the dock bars.", example: "mydock dock show --json") { _ in
            DockController.shared.setHidden(false)
            return ["hidden": false]
        },
        AgentCommand(name: "dock hide", summary: "Hide the dock bars until `mydock dock show` or ⌃⌥D.", example: "mydock dock hide --json") { _ in
            DockController.shared.setHidden(true)
            return ["hidden": true]
        },
        AgentCommand(name: "style set", summary: "Change how a profile's dock looks, as Settings › Dock does. Only the options you give change.",
                     params: [.init(name: "position", help: "bottom, left, right or floating"),
                              .init(name: "size", kind: .integer, help: "icon size, 32–96"),
                              .init(name: "material", help: "glass, clear or solid"),
                              .init(name: "autohide", kind: .boolean, help: "hide until the pointer reaches the edge"),
                              .init(name: "profile", help: "a profile's name or id")],
                     example: "mydock style set --position left --size 56 --json") { args in
            let p = try profile(args.string("profile"))
            var style = p.style
            if let v = args.string("position") {
                guard let pos = DockPosition(rawValue: v) else { throw AgentError.usage("--position is bottom, left, right or floating") }
                style.position = pos
            }
            if args.string("size") != nil { style.iconSize = DockStyle.clampedIconSize(Double(try args.int("size", default: 48))) }
            if let v = args.string("material") {
                guard let m = DockMaterial(rawValue: v) else { throw AgentError.usage("--material is glass, clear or solid") }
                style.material = m
            }
            if let v = try args.bool("autohide") { style.autoHide = v }
            model[profile: p.id].style = style
            return ["position": style.position.rawValue, "size": Int(style.iconSize), "material": style.material.rawValue, "autohide": style.autoHide]
        },

        // MARK: Widget data

        AgentCommand(name: "bookmarks list", summary: "List the bookmarks in the Bookmarks widget.",
                     example: "mydock bookmarks list --json", readOnly: true) { _ in
            ["bookmarks": model.layout.bookmarks.map { ["id": $0.id.uuidString, "title": $0.title, "url": $0.url] as JSONObject }]
        },
        AgentCommand(name: "bookmarks add", summary: "Add a web address to the Bookmarks widget. \"example.com\" becomes https://example.com.",
                     params: [.init(name: "url", required: true, positional: true, help: "the address"),
                              .init(name: "title", help: "a name; default: the site's host")],
                     example: "mydock bookmarks add apple.com --json") { args in
            guard let url = Bookmark.normalized(try args.required("url")) else { throw AgentError.invalid("that isn't a web address") }
            let b = Bookmark(title: args.string("title") ?? Bookmark.defaultTitle(for: url), url: url)
            model.layout.bookmarks.append(b)
            return ["id": b.id.uuidString, "title": b.title, "url": b.url]
        },
        AgentCommand(name: "shelf list", summary: "List the files held on the File Shelf.",
                     example: "mydock shelf list --json", readOnly: true) { _ in
            ["files": model.layout.shelf]
        },
        AgentCommand(name: "shelf add", summary: "Put a file on the File Shelf. The shelf only points to it; the file stays where it is.",
                     params: [.init(name: "path", kind: .path, required: true, positional: true, help: "the file")],
                     example: "mydock shelf add ~/Desktop/report.pdf --json") { args in
            let path = try args.required("path")
            guard FileManager.default.fileExists(atPath: path) else { throw AgentError.notFound("no file at \(path)") }
            model.layout.addToShelf([path])
            return ["files": model.layout.shelf]
        },
        AgentCommand(name: "notes show", summary: "Show the Notes widget's text.", example: "mydock notes show --json", readOnly: true) { _ in
            ["text": model.layout.widgets.notes]
        },
        AgentCommand(name: "notes set", summary: "Replace the Notes widget's text, or add to it with --append.",
                     params: [.init(name: "text", required: true, positional: true, help: "the text"),
                              .init(name: "append", kind: .boolean, help: "add a line instead of replacing")],
                     example: "mydock notes set \"Call the bank\" --append --json") { args in
            let text = try args.required("text")
            if try args.bool("append") == true {
                let old = model.layout.widgets.notes
                model.layout.widgets.notes = old.isEmpty ? text : old + "\n" + text
            } else {
                model.layout.widgets.notes = text
            }
            return ["text": model.layout.widgets.notes]
        },
        AgentCommand(name: "todos list", summary: "List the quick todos in the Reminders & Todos widget.",
                     example: "mydock todos list --json", readOnly: true) { _ in
            ["todos": model.layout.widgets.todos.map { ["id": $0.id.uuidString, "title": $0.title, "done": $0.done] as JSONObject }]
        },
        AgentCommand(name: "todos add", summary: "Add a quick todo.",
                     params: [.init(name: "title", required: true, positional: true, help: "what to do")],
                     example: "mydock todos add \"Send the invoice\" --json") { args in
            let t = Todo(title: try args.required("title"))
            model.layout.widgets.todos.append(t)
            return ["id": t.id.uuidString, "title": t.title]
        },
        AgentCommand(name: "water add", summary: "Count glasses of water today, as the Drink Water widget's button does.",
                     params: [.init(name: "glasses", kind: .integer, help: "how many; default 1")],
                     example: "mydock water add --json") { args in
            model.layout.widgets.water.add(try args.int("glasses", default: 1))
            return ["today": model.layout.widgets.water.today(), "goal": model.layout.widgets.water.goal]
        },

        AgentCommand(name: "open", summary: "Show a window for the person: settings (with --tab general, dock, items, accounts, appearance) or help (with --topic).",
                     params: [.init(name: "page", required: true, positional: true, help: "settings or help"),
                              .init(name: "tab", help: "a Settings tab"), .init(name: "topic", help: "a Help topic")],
                     example: "mydock open settings --tab dock --json") { args in
            let page = try args.required("page")
            if page == "help" {
                let topic = args.string("topic")
                if let topic, !Help.topics.contains(where: { $0.id == topic }) {
                    throw AgentError.notFound("no Help topic \"\(topic)\". Topics: \(Help.topicIDs)")
                }
                HelpWindow.shared.show(topic: topic)
                return ["open": "help"]
            }
            guard page == "settings" else { throw AgentError.notFound("no page \"\(page)\". Pages: settings, help") }
            if let t = args.string("tab") {
                guard let tab = SettingsTab(rawValue: t) else { throw AgentError.notFound("no tab \"\(t)\"") }
                model.settingsTab = tab
            }
            SettingsWindow.shared.show()
            return ["open": "settings", "tab": model.settingsTab.rawValue]
        },
    ]

    @MainActor
    private static func profile(_ ref: String?) throws -> DockProfile {
        guard let ref, !ref.isEmpty else { return model.profile }
        if let p = model.layout.profiles.first(where: { $0.id.uuidString.lowercased().hasPrefix(ref.lowercased()) || $0.name.lowercased() == ref.lowercased() }) {
            return p
        }
        throw AgentError.notFound("no profile \"\(ref)\". Profiles: \(model.layout.profiles.map(\.name).joined(separator: ", "))")
    }

    @MainActor
    private static func find(_ id: String, in p: DockProfile) throws -> DockItem {
        let matches = p.items.filter { $0.id.uuidString.lowercased().hasPrefix(id.lowercased()) }
        guard matches.count == 1 else {
            throw matches.isEmpty ? AgentError.notFound("no item \(id); `mydock items list` shows the ids") : AgentError.usage("\(id) matches more than one item")
        }
        return matches[0]
    }

    @MainActor
    private static func itemJSON(_ item: DockItem, position: Int) -> JSONObject {
        var o: JSONObject = ["id": item.id.uuidString, "position": position, "name": item.displayName]
        switch item {
        case .app(_, let b, let path): o["kind"] = "app"; o["bundleID"] = b; o["path"] = path
        case .folder(_, let path): o["kind"] = "folder"; o["path"] = path
        case .appFolder(_, _, let apps): o["kind"] = "appFolder"; o["apps"] = apps.map(\.bundleID)
        case .widget(_, let k): o["kind"] = "widget"; o["widget"] = k.rawValue
        case .spacer: o["kind"] = "spacer"
        }
        return o
    }
}
