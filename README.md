# DockMate 0.2.2

A menu bar utility for an open MacBook with external monitors.
Copyright © 2026 Elephruit LLC. All rights reserved.

## Build and review

Use an Apple silicon Mac with macOS 13 or later and the Xcode command line tools.
The Swift package has no third-party dependencies. From the source folder, run

```sh
swift test
./scripts/build-app.sh
codesign --verify --strict build/DockMate.app
build/DockMate.app/Contents/MacOS/DockMate --diagnose
```

Quit any previous copy normally. Copy build/DockMate.app to Applications and
launch it there. Click the monitor icon to select Launch at login. Approve in
Login Items if requested. Verify the installed copy with

```sh
/Applications/DockMate.app/Contents/MacOS/DockMate --login-status
```

The installed executable also accepts --enable-login and --disable-login.
Registration uses SMAppService for this app. There is no separate daemon.
Local builds are ad hoc signed and unnotarized. For a managed Mac, send the
source to IT for review and their usual signing and distribution process.
The build script accepts DOCKMATE_SIGN_IDENTITY. It does not notarize builds.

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
