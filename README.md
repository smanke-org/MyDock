# MyDock

MyDock adds a second dock to your Mac: a bar above the macOS Dock (or on a side, or floating anywhere) that holds your favorite apps, folders and app folders next to live widgets — clock, weather, calendar, system stats, now playing, Pomodoro and dozens more. It never takes focus from the app you're in, so one click on the bar acts right away. Every feature is free.

<p align="center"><img src="docs/images/dock-dark.jpg" width="760" alt="The MyDock bar with Finder, Safari, two folders, search, the file shelf, the time and date, weather, calendar, Music and CPU use"></p>

## Download

### [⬇ Download MyDock for Mac](https://github.com/smanke-org/MyDock/releases/latest/download/MyDock.dmg)

1. Open `MyDock.dmg`.
2. Drag MyDock to Applications.
3. Open MyDock. The bar appears above your Dock; ⌃⌥D shows or hides it.
4. Widgets that read your calendar, reminders, photos or microphone ask for permission the first time you open them.

Requires macOS 27 or later. Free.

## Features

- **Apps, folders and app folders.** Drag apps and folders onto the bar. Drop one app on another to make an app folder. Click a folder to browse it; drop files on it to move them in (⌥ copies).
- **Live widgets.** Clock, Date, World Clocks, Weather, Calendar & Meetings, Reminders & Todos, Notes, Mail, System Stats, GPU, Time Machine, Quick Toggles, Sound, Now Playing, Photos, Pomodoro, Drink Water, Progress, Voice Memos, Emoji, Color Picker, Converter, Bookmarks, File Shelf, Downloads, Search and App Switcher.

<p align="center"><img src="docs/images/widget-weather-light.jpg" width="420" alt="The Weather widget's panel with today's conditions and the coming days"></p>

- **Online services.** GitHub, Linear, Supabase, Plausible, Shopify, Resend, Dub, Polar, Dodo Payments, DataFast and Dropbox widgets, plus a Revenue widget that adds up today's sales. Keys stay in your Keychain.
- **Works with my other apps.** Clipboard (PasteLens), Screenshots (SnagAnything), Batteries (BatteryLens), Mouse Mileage (M3 Tracker) and ToolHUD widgets.
- **Profiles and displays.** Several docks with their own items and look; a different one on each display, or none.
- **Your look.** Bottom, left, right or floating; icon size, glass, clear or solid, tint, corner radius, a wallpaper, auto-hide.

<p align="center"><img src="docs/images/settings-dock-light.jpg" width="520" alt="Settings › Dock with position, size, material and wallpaper choices"></p>

- **Works with AI.** The `mydock` command line and MCP server let Claude and scripts list, add and move items, switch profiles and update notes and todos.
- **Help built in.** ⌘? opens Help; updates can install themselves.

## Build from source

```bash
./build.sh --open
```

Builds, signs and installs `~/Applications/MyDock.app`. Tests: `swift test`, `tools/selftest.sh`.

## License

© 2026 Steve Manke. All rights reserved.
