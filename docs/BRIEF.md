# MyDock

A second dock for the Mac: a floating bar next to the macOS Dock that holds live widgets, favorite apps, folders and quick actions. Built for one person who wants everything they glance at during the day in one place.

## Replaces
A paid "second dock" utility (one-time license), plus a scatter of single-purpose menu bar widgets (timer, water reminder, weather, system stats).

## Main jobs
1. Glance at live info: calendar, reminders, weather, now playing, system stats, clocks, timers.
2. Launch and switch: favorite apps, app folders, bookmarks, file shelf (drag files in and out), search, app switcher.
3. Act fast: quick toggles, audio output and volume, clipboard and screenshots (through PasteLens and SnagAnything), notes, color picker, converter.

## Data
- Profile: name, which display, position (bottom/left/right/floating), size, style (material, tint, corner radius, wallpaper), ordered items.
- DockItem: kind (app, folder, bookmark, widget), payload (bundle id, path, URL, or widget type + settings).
- WidgetState: per-widget values (notes text, todo list, water count, progress goals, Pomodoro state).
- ServiceAccount: service name, API key in the Keychain, display options.

## Shape
A borderless floating panel (not a window with a sidebar) per display, plus a Settings window to edit profiles, items and widgets, and a menu bar item (Show in Dock / Show in menu bar per house rules). macOS 27 or later (decided: latest macOS only). Local data, works offline; only online-service widgets and weather use the network. No accounts.

## System hooks
Global shortcut to show/hide the dock; menu bar item; CLI + MCP (agent-cli skill); mydock:// URLs; ToolHUD menu hub. Calls PasteLens, SnagAnything, BatteryLens and ToolHUD through their CLIs or URL schemes when installed and hides those widgets when not.

## Reference
A paid second-dock utility, known only from its public feature list (no copy available). Never named in the repo.

## Look
Native Liquid Glass panel with the system accent color; the user picks material, tint and wallpaper per profile. (Decided by the agent.)

## Not in version one
- iCloud sync of profiles (later: SettingsSync like the other apps).
- Third-party widget plug-ins.
- Replacing or editing the macOS Dock itself.

## Phases
1. Core dock: panel, apps, folders, bookmarks, file shelf, search, app switcher, profiles, styling, multi-display.
2. Local widgets: clocks, calendar, reminders, weather, now playing, system stats, quick toggles, audio, Pomodoro, drink water, progress, notes, emoji, color picker, converter, voice memo, photos, mail.
3. Own-app widgets: clipboard (PasteLens), screenshots (SnagAnything), battery (BatteryLens), ToolHUD.
4. Online widgets: GitHub, Linear, Supabase, Plausible, Shopify, Resend, Dub, Polar, Dodo Payments, DataFast, Dropbox; keys in the Keychain.
