# shlumapp

A native SwiftUI iPhone app that holds four small tools behind a folder-style home screen:

- **Remote**: a local-network remote for Vizio SmartCast TVs.
- **Checklist**: a daily checklist with repeats and reminders.
- **Math**: a mental-multiplication trainer.
- **Bot**: a read-only web view of a dashboard at an address you enter.

All four share one dark design system ("Blend", see `DESIGN.md`) and differ only by accent color. There is no server component and no account; everything except the Bot page stays on the phone.

This is a personal hobby project, shared as-is. It is not affiliated with or endorsed by Vizio.

## Tools

### Remote

Talks directly to a Vizio SmartCast TV over the SmartCast HTTPS API (port 7345) on your home network.

- Finds TVs with Bonjour (`_viziocast._tcp`, `_googlecast._tcp`, `_airplay._tcp`), or takes a manual address on a private network.
- PIN pairing; the pairing token is stored in the Keychain. The TV's TLS certificate fingerprint is pinned after pairing.
- Power with a protected standby (checks the TV's Quick Start power mode first) and Wake-on-LAN, keys and D-pad, volume, mute, input, text entry, app launch, and saved macros (sequences of keys, volume, app launches and waits).
- Data: `Application Support/shlumapp/remote/`; token in the Keychain service `com.example.shlumapp.remote`.

### Checklist

Tasks with an optional due date and time, a time of day (Morning, Midday, Whenever, Night), priority, notes, and repeats (daily, weekly on chosen days, every N days).

- Nothing is ever overdue: a repeating task not done by midnight starts fresh on its next day, and an unfinished one-off stays in Today.
- Local notifications with Done, Snooze 10 min and Snooze 1 h actions. Repeating tasks are scheduled 3 days ahead so reminders arrive even if the app is not opened. Reminders can be turned off for the whole tool or per task.
- Home shows Today; "All tasks" has Today, Upcoming, No date and search. Completed tasks are hidden unless "Show completed tasks" is on.
- Data: `Application Support/shlumapp/checklist/checklist.json`. An unreadable file is set aside as `checklist.unreadable-<timestamp>.json` instead of being overwritten.

### Math

A phone port of Mentalmather, a desktop mental-multiplication trainer.

- 20 levels, a daily set (10 to 40 questions), adaptive Endless mode, drills, techniques with worked steps, progress charts, and a daily reminder.
- A level is mastered after 10 answers at it within a 15-answer window, at 90% correct and under the level's time target; adaptive Endless then moves on to the next level.
- Progress import and export as JSON (Settings > Import / Export). The database is backed up before an import.
- Data: `Application Support/shlumapp/math/mentalmather.db` (SQLite) plus `backups/`.

### Bot

Shows a web page you choose in a `WKWebView`, meant for a read-only trading-bot dashboard you host yourself. The app ships with no address: tap the gear, paste your dashboard URL, and it opens in the tool.

- The address is kept in the Keychain (`com.example.shlumapp.bot`), since a private dashboard URL can work like a password.
- `https://` is required, except for hosts on your local network (`localhost`, `*.local`, and private IPv4 ranges), where plain `http://` is allowed.
- The tool only displays the page. It never sends orders, keys or credentials anywhere.

## Layout

| Path | What |
|---|---|
| `App/Shell/` | Folder home, the tool contract (`ShlumModule`), notification routing |
| `App/Design/` | Blend tokens, button styles and shared components |
| `App/Modules/<Tool>/` | Each tool's screens and app-side services |
| `Packages/ShlumCore/` | Platform-neutral logic (`ChecklistCore`, `MathCore`) and its tests; Foundation only |
| `AppTests/`, `AppUITests/` | App unit tests and UI tests (folder smoke test, screen tour, macro builder) |
| `project.yml` | XcodeGen spec that generates `ShlumApp.xcodeproj` |

## Requirements

- macOS with Xcode 26 (Swift 6, complete concurrency checking).
- [XcodeGen](https://github.com/yonaskolb/XcodeGen).
- An iPhone on iOS 17 or later. No third-party Swift packages.

## Build and run

```sh
brew install xcodegen
xcodegen generate
open ShlumApp.xcodeproj
```

Before running on a device, set your signing details in `project.yml` and generate again (a team picked in Xcode's Signing & Capabilities is lost on the next `xcodegen generate`):

1. `DEVELOPMENT_TEAM` under the top-level `settings: base:` to your Apple Developer team ID.
2. The bundle identifiers (`bundleIdPrefix` and `PRODUCT_BUNDLE_IDENTIFIER`, currently `com.example.shlumapp`) to an identifier you own.
3. Broadcast Wake-on-LAN uses the restricted `com.apple.developer.networking.multicast` entitlement, which Apple must approve for your team. If you don't have it, remove that entitlement from `project.yml`; only Wake-on-LAN stops working.

Turn on Developer Mode on the iPhone and run the `ShlumApp` scheme. The Remote asks for Local Network access the first time it searches for a TV. With a free Apple account, installed builds expire after 7 days.

## Tests

```sh
# Platform-neutral logic
swift test --package-path Packages/ShlumCore

# App unit and UI tests on a simulator
xcodebuild test -project ShlumApp.xcodeproj -scheme ShlumApp \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' CODE_SIGNING_ALLOWED=NO
```

- **CI:** `.github/workflows/ci.yml` runs both on GitHub Actions (`macos-26`) for every push to `main`, and uploads UI-test screenshots (`ui-screenshots`) and the build log (`xcodebuild-log`) as artifacts.
- **Windows:** `scripts/swift-test-windows.sh` runs the ShlumCore tests with the Windows Swift toolchain from Git Bash (needs Visual Studio Build Tools with the C++ workload). `SHLUMCORE_ONLY=ChecklistCore` or `SHLUMCORE_ONLY=MathCore` builds just one library.
- **UI-test hooks:** the `--ui-testing` launch argument gives every tool throwaway storage with synthetic sample data and no permission prompts; `--ui-testing-reset` clears the Remote's test storage; the `VIZIO_UI_TEST_ID` environment variable separates Remote test runs.

## Limits

- Remote supports Vizio SmartCast TVs only, on the same local network as the phone.
- Checklist uses at most 60 of iOS's 64 pending local notifications, and Math at most 3.
- Bot is a plain web view; the dashboard itself is not part of this repository.

## License

MIT, see `LICENSE`.
