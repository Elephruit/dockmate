# DockMate

A menu bar utility for an open MacBook with external monitors.
Copyright © 2026 Moo Cow Games LLC. All rights reserved.

## Install DockMate

**[Download the latest DockMate for Apple silicon](https://github.com/Elephruit/dockmate/releases/latest)** · macOS 13 or later

Choose the **DockMate macOS arm64 ZIP** under Assets. The ZIP contains the compiled app. No Terminal commands or Xcode required.

1. Double-click the ZIP to extract **DockMate.app**.
2. Quit any running copy of DockMate, then drag the app into **Applications**.
3. Double-click **DockMate** in Applications. Click the monitor icon in the menu bar to open its controls.

Choose **Auto-off when docked** to switch off the built-in display when an
external monitor is ready. Choose **Launch at login** to start DockMate
automatically. Approve it in Login Items if macOS asks.

Apple notarized this download. macOS identifies the developer as **Moo Cow Games LLC**.
On a managed Mac, your IT department may still need to approve the app.

## Behavior and system access

- Reverse when docked defaults on. It saves the existing Natural Scrolling
  direction and changes it for both mouse and trackpad. Disconnecting the last
  monitor, switching the feature off or quitting restores the saved direction.
  The app uses the private PreferencePanesSupport functions swipeScrollDirection
  and setSwipeScrollDirection and the global com.apple.swipescrolldirection key.
  No Accessibility, Input Monitoring, event capture or network access is used.
- Auto-off when docked defaults off on new installs. It waits for a stable,
  awake external display. A manual off request has a 15-second confirmation
  period. Turning the panel on manually disables automatic shutoff.
- DisplayHardware uses private SkyLight functions SLSGetDisplayList and
  SLSConfigureDisplayEnabled. Changes apply to the login session. OS updates
  can break these interfaces. Test the actual Mac and dock before relying on them.
  macOS's headless placeholder is ignored. Other virtual screens may count.
- macOS controls idle sleep, display sleep and locking. DockMate never declares
  user activity or requests a wake. On last unplug it retries direct panel
  restoration until the display is online. If the Mac is asleep, recovery
  resumes on normal wake. DockMate temporarily re-enables its disabled panel
  for sleep and login, then waits at least five seconds after wake or unlock
  before reapplying shutoff. A locked Mac stays locked.
- DockMate stores preferences and pending recovery in local.elephruit.DockMate.
  A one-second check covers missed display notifications. No scroll events or
  monitor history are recorded.

## Verification and recovery

Test the mouse and trackpad before and after docking. Attach two screens, remove
one, then unplug the last. Only the last removal should restore both settings.
Repeat across sleep, wake, and login. Check manual off with and without confirming,
then test automatic off and manual restore. While docked, verify that DockMate
holds no idle sleep assertions with `pmset -g assertions`. Let the display sleep,
unplug, then wake the Mac normally and check the panel. Quit while docked and
verify the panel and scrolling return.

If the app quits unexpectedly, reopen it to reconcile the saved settings.
For a blank panel, close and reopen the lid or reconnect the display. To disable
automatic shutoff and request restoration directly, run

```sh
/Applications/DockMate.app/Contents/MacOS/DockMate --restore-display
```

To remove DockMate, turn off Launch at login, quit normally, and remove the app.
Check Natural Scrolling in System Settings if the app could not restore it.

## For developers and IT

<details>
<summary>Build from source and verify the app (optional)</summary>

Install the Xcode command line tools. The Swift package has no third-party
dependencies. Run these commands from the source folder.

```sh
swift test
./scripts/build-app.sh
build/DockMate.app/Contents/MacOS/DockMate --diagnose
```

The build script signs the app and checks its signature with
`codesign --verify --strict`. It accepts `DOCKMATE_SIGN_IDENTITY` for signing
and does not notarize builds.

Login registration uses SMAppService for this app. There is no separate daemon.
The installed executable accepts `--login-status`, `--enable-login` and
`--disable-login`.

</details>

## Releasing from the signing Mac

Update both version fields in Resources/Info.plist, commit and push to main.
Run `./scripts/release.sh --publish` from that clean checkout. Use
`./scripts/release.sh --package` to produce a verified ZIP locally without publishing.
Creating a release manually on GitHub bypasses this process.

The Apple silicon Mac needs Xcode, the Moo Cow Games LLC Developer ID Application
identity in Keychain, a validated `notarytool` profile named `DockMate`, and
GitHub CLI access to publish releases. Keep all credentials in Keychain.

The script tests a clean copy of the commit, signs with the hardened runtime
and a secure timestamp, waits for Apple, attaches the ticket and checks the
extracted ZIP with Gatekeeper. Publication requires an unused version tag.
The script downloads the published ZIP and compares it with the verified copy.
