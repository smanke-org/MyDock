# MyDock stories

Snapshot pages: `dock` (panel), `settings-profiles`, `settings-items`, `settings-widgets`, `settings-accounts`, `widget-<type>` (each widget's expanded popover).

## M1 Core dock

### S-001 See the dock at launch
As the user, I launch MyDock and a glass bar appears just above the macOS Dock on the main display.
Screens: dock
Acceptance:
- [snap] The bar shows seed items: Finder, Safari, a Documents folder, a clock and a weather widget.
- [manual] It floats above normal windows, never takes focus from the front app, and follows Spaces and full-screen apps.
- [unit] Profile and items survive a restart.
UX: The panel never steals focus; clicking an item acts on it without activating MyDock.
Status: done

### S-002 Launch a favorite app
As the user, I click an app icon in the dock to open or bring it forward. A dot shows under running apps.
Screens: dock
Depends: S-001
Acceptance:
- [self] Clicking a stored bundle id opens that app.
- [snap] Running apps show a dot.
Status: done

### S-003 Add an app by dragging it in
As the user, I drag an app from Finder onto the dock to add it; I drag an item out (or right-click › Remove) to remove it.
Screens: dock
Depends: S-001
Acceptance:
- [self] A dropped .app adds an item at the drop position.
- [unit] Reordering by drag persists.
UX: Right-click menu: Open, Show in Finder, Remove from Dock, Settings….
Status: done

### S-004 Open a folder stack
As the user, I click a folder item and a popover lists its contents as a grid; clicking one opens it.
Screens: dock, widget-folder
Depends: S-001
Acceptance:
- [snap] The popover shows icons and names, sorted by name or date added.
- [self] Dropping files on the folder item moves them in (Option copies).
Status: done

### S-005 Group apps into an app folder
As the user, I drop an app onto another app to make a named app folder; clicking it shows the apps inside.
Screens: dock, widget-folder
Depends: S-003
Acceptance:
- [unit] An app folder holds an ordered list of bundle ids and a name I can rename.
Status: done

### S-006 Change where the dock sits and how it looks
As the user, in Settings › Profiles I choose position (bottom, left, right, floating), size, material, tint, corner radius and a wallpaper image.
Screens: settings-profiles, dock
Depends: S-001
Acceptance:
- [snap] Each position and style draws as chosen.
- [manual] Floating mode lets me drag the bar anywhere; the spot is remembered per display.
Status: done

### S-007 Show and hide with a shortcut
As the user, I press a global shortcut (default ⌃⌥D) to show or hide the dock; auto-hide shows it when the pointer reaches its edge.
Screens: dock
Acceptance:
- [self] The shortcut toggles visibility.
- [manual] Auto-hide reveals the bar at the edge and hides it after leaving.
Status: done

## M2 Organize

### S-010 Switch profiles
As the user, I keep several profiles (Work, Home) and switch from the dock's right-click menu or the menu bar.
Screens: settings-profiles
Acceptance:
- [unit] Each profile has its own items and style.
Status: done

### S-011 A dock on each display
As the user, I assign a profile to each display; every display gets its own bar.
Screens: settings-profiles
Acceptance:
- [manual] Plugging in an external display shows its bar; unplugging removes it.
Status: done

### S-012 Bookmarks
As the user, I add web bookmarks (URL + title, favicon fetched) and open them from the dock.
Screens: widget-bookmarks
Status: done

### S-013 File Shelf
As the user, I drop files on the shelf to hold them, then drag them out somewhere else.
Screens: widget-shelf
Acceptance:
- [self] Dropped files are kept by reference and can be dragged out to Finder.
Status: done

### S-014 Recent downloads and files
As the user, a widget lists the newest items in Downloads (and recent files) to open or drag.
Screens: widget-downloads
Status: done

### S-015 Search
As the user, I click the search widget and type to find apps and files (Spotlight query) and open the result with Return.
Screens: widget-search
Status: done

### S-016 App switcher
As the user, a widget shows running apps; click to switch, ⌥-click to hide, right-click to quit.
Screens: widget-switcher
Status: done

## M3 Local widgets

### S-020 Clocks — world clocks with city names; S-021 Calendar & meetings — next events, join button for video links (EventKit); S-022 Reminders & todos — check off Reminders, plus a local todo list; S-023 Weather — current + hourly (WeatherKit); S-024 Now playing — art, play/pause/skip (MediaRemote via `nowplaying` fallback); S-025 System stats — CPU, memory, disk, network, battery; S-026 Quick toggles — Dark Mode, Do Not Disturb, Wi‑Fi, Bluetooth, Caffeinate, hide desktop icons; S-027 Audio — output device and volume; S-028 Pomodoro — work/break timer with notification; S-029 Drink water — daily goal, +1 button, reminders; S-030 Progress — day/week/month/year and custom goals; S-031 Notes — quick note text; S-032 Emoji — searchable picker that copies; S-033 Color picker — screen sampler, hex/RGB copy, history; S-034 Converter — units and currencies (cached rates); S-035 Voice memo — record, list, play; S-036 Photos — rotating recent photo (PhotoKit); S-037 Mail — unread count, open Mail.
Each widget: [snap] widget-<type> shows its compact and expanded states; [self] its data loads or shows a clear "needs permission" state.
Notes: weather and currency use Open-Meteo and open.er-api.com (free, no key); Now Playing reads Music and Spotify by AppleScript; Focus and Bluetooth open their settings (no public API to switch them).
Status: done

## M4 Own apps

### S-040 Clipboard (PasteLens), S-041 Screenshots (SnagAnything), S-042 Battery devices (BatteryLens), S-043 ToolHUD ring launch
Each uses the app's CLI or URL scheme, shows "Install <app>" when missing.
Status: done

## M5 Online services

### S-050 Add an account
As the user, in Settings › Accounts I paste an API key for a service; it is stored in the Keychain and tested.
Screens: settings-accounts
Status: done

### S-051…S-061 GitHub (notifications, PRs), Linear (my issues), Supabase (project health), Plausible (visitors today), Shopify (orders/revenue today), Resend (emails sent), Dub (link clicks), Polar (revenue), Dodo Payments (revenue), DataFast (visitors), Dropbox (recent files).
Each: [self] shows a value from the API or a clear error; refresh interval in Settings.
Status: done

## M6 System and polish
- S-070 Menu bar item + Dock-menu preferences + Settings General tab first, resizable. (done)
- S-071 CLI + MCP (`mydock`), mydock:// URLs, ToolHUD menu hub. (done, except the ToolHUD menu hub)
- S-072 Help, About window, appearance switch, updater, icon. (done)

## Dropped
- License keys, trials, upgrade prompts.
- Partner wallpaper store (any local image works instead).
- Social follower counts (no stable free APIs).
