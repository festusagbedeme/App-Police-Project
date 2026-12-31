# AppPolice

A modern, lightweight macOS menu bar utility that lets you throttle the CPU
usage of any running application or background process — keeping your Mac
cool, quiet and responsive.

This is a ground-up modernization of [AppPolice v1.1](https://github.com/AppPolice/AppPolice/releases/tag/v1.1):
the interface is rebuilt with SwiftUI and AppKit, the classic AppPolice shield
icons are back, and the proven C CPU-limiter core is reused and updated.

## Screenshots

<p align="center">
  <img src="docs/dashboard.png" alt="AppPolice dashboard with Keep Awake active, per-app CPU limits, Police All and Police/Release buttons" width="396">
</p>

<p align="center"><sub><b>Dashboard</b> — live CPU usage, per-app limits, one-click Police/Release buttons and a Keep Awake banner with its one-click Turn Off.</sub></p>

<table>
  <tr>
    <td align="center" valign="top" width="50%">
      <img src="docs/settings-battery.png" alt="AppPolice Settings — Battery tab with battery health" width="380"><br>
      <sub><b>Battery</b> — battery health, cycle count, temperature, power draw, Low Power Mode, auto-on-battery rule, background throttling</sub>
    </td>
    <td align="center" valign="top" width="50%">
      <img src="docs/settings-keepawake.png" alt="AppPolice Settings — Keep Awake tab" width="380"><br>
      <sub><b>Keep Awake</b> — Screen or Mac mode, timed sessions, low-battery and heat auto-off safety</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" width="50%">
      <img src="docs/settings-general.png" alt="AppPolice Settings — General tab" width="380"><br>
      <sub><b>General</b> — system processes, restore, launch at login, light/dark appearance, sorting</sub>
    </td>
    <td align="center" valign="top" width="50%">
      <img src="docs/settings-limiter.png" alt="AppPolice Settings — CPU Limiter tab" width="380"><br>
      <sub><b>CPU Limiter</b> — quick limit, limiter interval, clear all limits</sub>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top" width="50%">
      <img src="docs/settings-battery-dark.png" alt="AppPolice Settings in dark appearance" width="380"><br>
      <sub><b>Dark appearance</b> — follow the system or force Light/Dark for AppPolice</sub>
    </td>
    <td align="center" valign="top" width="50%">
      <img src="docs/about.png" alt="About AppPolice window" width="300"><br>
      <sub><b>About</b> — version, update check and project links</sub>
    </td>
  </tr>
</table>

## Features

- **Per-process CPU limits** from 1% of one core up to every core in the
  system (e.g. 400% on a 4-core Mac), with live CPU usage for every process.
- **Modern popover dashboard** — search by name or PID, filter to limited
  processes, sort by name, PID or CPU usage and expand any row to adjust its
  limit with a slider or one-click presets.
- **One-click policing** — every application and process row has its own
  **Police** button (configurable quick limit, 25% by default), and the
  **Police All** button limits every listed process in one go. Once all listed
  processes are limited it becomes **Release All**.
- **Low Power Mode that works on every Mac** — a software battery-saver mode
  (bolt button in the dashboard header, from the menu bar's right-click menu or
  AppPolice Settings → Battery). It caps every open application at a configurable share
  of one core (5/10/25/50%), slows AppPolice's own refresh rate, and stretches
  the limiter interval to at least 50 ms to reduce wakeups. Unlike macOS Low
  Power Mode it needs no special hardware or administrator rights, so older
  Macs that macOS leaves out get a real low-power mode too.
- **Automatic Low Power Mode on battery** — optionally switches Low Power Mode
  on when unplugged at or below a chosen battery level (20/30/40/50/60/70/80/
  90/95%, so it can stay on for almost the whole time you are unplugged) and
  off again when power returns or the battery recovers. Turning Low Power Mode
  off by hand releases every policed app, stops background throttling and
  clears saved limits so nothing is left capped.
- **Background app throttling** — optionally caps every app that is not
  frontmost at a configurable background limit. Switching apps takes effect
  instantly in both directions; the frontmost app always runs unthrottled.
- **Battery health** — a dedicated Battery tab shows health percentage (full
  charge capacity vs. original design capacity), condition, cycle count,
  battery temperature, live power draw, adapter wattage and a gentle
  over-90% charging tip. Readings come straight from the battery controller in
  the I/O Registry and work on both Intel and Apple silicon Macs.
- **Keep Awake, modelled on Mac 4 Breakfast** — keep the **Screen** on
  (display + Mac stay awake) or keep the **Mac** awake while the display may
  sleep, from the mug button in the dashboard header, the `⋯` menu, the status
  item's right-click menu or Settings → Keep Awake. Includes timed sessions
  (30 m / 1 h / 2 h / 4 h / 8 h or until turned off) and a safety auto-off
  that ends the session when the battery drops to 10/15/20/25% or the battery
  stays at 40/45/50 °C for about a minute. The assertion is released the
  moment Keep Awake is turned off or AppPolice quits.
- **Appearance switch** — follow macOS or force Light or Dark for AppPolice
  alone, from Settings → General, the `⋯` menu or the right-click menu.
- **Battery percentage in the menu bar** — optionally show the live charge
  level next to the classic AppPolice shield. It reacts to powerd's battery
  notifications with a light one-minute fallback while the battery can change,
  and a fully charged battery reads 100% just like macOS's own indicator.
- **Pause / resume all limits** instantly, from the dashboard or the status
  item's right-click menu.
- **Saved limits** — limits are remembered per application/process and can be
  restored automatically whenever those apps launch.
- **System processes** — optionally list background processes and helper
  services owned by you alongside regular applications.
- **Launch at login** using the modern `SMAppService` API.
- **Adjustable limiter interval** (10–50 ms) to trade responsiveness for
  lower overhead.
- **Built-in update check** against GitHub Releases.
- **Native light and dark appearance** (system, light, or dark) that keeps the
  classic AppPolice shield app icon and menu bar icon, modernized with a
  native SwiftUI interface.

## Efficiency

- CPU usage is only sampled while the dashboard popover is open. When it is
  closed the app performs no polling at all; it only listens for app launch,
  termination and activation notifications.
- In Low Power Mode the dashboard refresh stretches from 1 s to 3 s and the
  limiter interval is never shorter than 50 ms, cutting wakeups while keeping
  UI updates responsive.
- Power source, battery percentage and macOS Low Power Mode are observed
  through event-driven IOKit / Darwin / Foundation notifications. A light
  one-minute fallback runs only while the battery can actually change (there is
  no timer when plugged in and full), and a fully charged battery reads 100%
  just like the system indicator. Battery health, temperature and power draw
  are re-read only when the Battery tab opens, on Keep Awake's 30-second tick,
  or on power-source events.
- The CPU limiter throttles active tasks at your chosen interval but samples
  idle tasks only once every 16 intervals, and the limiter loop itself backs
  off up to 16× when nothing needs throttling. Even with hundreds of restored
  limits, idle AppPolice CPU use is around 0.1% instead of several percent.
- Keep Awake uses a single IOPM assertion; its 30-second safety tick only runs
  while a session is active.
- Background throttling and automatic Low Power Mode are driven by workspace
  notifications, so they cost nothing until something actually changes.
- Process metadata (names, icons, start times) is cached per PID and CPU
  usage is computed from successive `PROC_PIDTASKINFO` readings.
- The limiter sleeps whenever there are no active limits; in measurements on
  an idle Mac the app uses 0% CPU with the dashboard closed.
- The limiter core now uses `os_unfair_lock` instead of the deprecated
  `OSAtomic` spinlock.

## Download & install

Get the latest build from [Releases](https://github.com/festusagbedeme/App-Police-Project/releases/latest)
(`AppPolice-2.3.0-macOS.zip`, universal for Apple silicon and Intel).

1. Unzip the download and move `AppPolice.app` to `/Applications`.
2. Because the build is ad-hoc signed (not notarized), the first launch needs
   **right-click → Open** (or allow it in System Settings → Privacy & Security).
3. Left-click the shield in the menu bar to open the dashboard; right-click it
   for quick actions.

## Usage

- **Left-click** the shield in the menu bar to open the dashboard.
- **Right-click** the shield for quick actions (Low Power Mode, Keep Awake
  modes and timers, appearance, pause/resume, preferences, about, quit).
- Click a process row to expand its inspector, then drag the slider or pick a
  preset. `No Limit` removes the limit.
- Click **Police** on any row to immediately apply the quick limit; click
  **Release** (or `No Limit`) to remove it. The quick limit can be changed in
  AppPolice Settings → CPU Limiter.
- **Police All** applies the quick limit to every process currently listed
  (respecting search, the "limited only" filter and the "show system
  processes" toggle). If more than a dozen processes would be affected (for
  example, when system processes are listed), AppPolice asks for confirmation
  first. When everything listed is limited, the button switches to
  **Release All**.
- Click the **bolt** button in the dashboard header (or use the status item's
  right-click menu, or the `⋯` menu) to turn Low Power Mode on or off. A
  banner shows when it is active, with a one-click **Turn Off** button.
- Click the **mug** button in the dashboard header to keep the screen and Mac
  awake (click again to turn off); use the `⋯` menu, the right-click menu or
  Settings → Keep Awake to pick **Mac** mode (display may sleep) or a timer.
  A banner shows the active mode and remaining time. Keep Awake never blocks
  closing the lid, and switches itself off at your chosen low-battery level or
  when the battery runs too hot.
- Open **AppPolice Settings → Battery** (from the dashboard's `⋯` menu or the
  status item's right-click menu) to see battery health, cycle count,
  temperature, capacity, live power draw and adapter wattage; choose the Low
  Power Mode application limit, enable automatic Low Power Mode on battery and
  pick its threshold, and turn on background app throttling with its own
  limit. The tab also shows live battery and power-source status.
- Settings → **Keep Awake** holds the Off / Screen / Mac mode, the session
  timer (until turned off, 30 minutes to 8 hours) and the safety auto-off
  thresholds. Settings → **General** has the appearance picker (System /
  Light / Dark), and Settings → **Battery** has the optional battery
  percentage next to the menu bar shield.
- Low Power Mode and background throttling never overwrite your saved limits.
  They temporarily cap applications (respecting a stricter manual limit); when
  the policy stops applying, each process gets its previous limit back. If you
  explicitly change an app's limit while a policy is active, your choice wins
  for that app until the policy is toggled again.
- The slider's first half covers 1%–100% of one core; the second half covers
  100%–N×100% (all cores) for fine control at both ends.

## Compatibility

AppPolice 2.3 keeps the same bundle identifier (`com.definemac.AppPolice`) and
preference keys as v1.1. Existing saved CPU limits, sorting, "show system
processes", "restore limits" and Low Power Mode settings carry over
automatically. Newer options (appearance, Keep Awake, battery in the menu bar,
auto Low Power suppression) use their own `AP…` keys and leave existing
settings untouched.

Requires macOS 13 Ventura or later.

## Build

Requires the Xcode Command Line Tools (Swift 5.9+); no full Xcode installation
is needed.

```sh
./build.sh              # builds build/AppPolice.app
./build.sh --install    # builds, backs up any installed copy, installs to /Applications and launches
ARCHS="arm64 x86_64" ./build.sh   # universal build (needs full Xcode)
```

`./build.sh --install` quits any running AppPolice instance gracefully before
replacing it, and stores the previous version under
`~/Library/Application Support/AppPolice/Backups/`.

The original Objective-C project is kept in `AppPolice/` and
`AppPolice.xcodeproj/` for reference.

## Credits

Originally created by Maksym Stefanchuk. Modern Swift/SwiftUI rewrite 2026.
See [LICENSE](LICENSE) for licensing details.
