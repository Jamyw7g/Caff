# Caff

[简体中文](README.md) · **English**

Caff is a macOS menu bar app that keeps your Mac awake while a process is running. For example, you can keep your Mac awake during an `rsync` backup and still let the display turn off. When the backup process exits, Caff ends its keep-awake session automatically.

## Quick start

1. Launch Caff and click the coffee cup in the menu bar. Caff runs without a Dock icon.
2. In **Processes**, select an app or process. For the backup example, search for `rsync`.
3. Select **Prevent idle system sleep**, choose **Until process exits**, and click **Start session**. You can also choose 15 minutes, 1 hour, or enter a positive whole number of minutes. If the process exits before the timer expires, its session ends early.
4. The menu bar icon changes to a lightning bolt while a session is active. Click it to open **Sessions**. To end a session early, select it and click **Stop session**. When the last session ends, the coffee cup returns and the menu bar icon opens **Processes** again.

## Finding a process

- **Running applications** appears first, with the localized app names and icons supplied by macOS. Below it, the process tree includes processes from all users. Click the arrow beside a process to reveal its children.
- Search by app name, executable name, PID, or username. Search is case-insensitive and shows your matching apps first. Other matches appear with their parent processes so you can tell similarly named helpers apart.
- Your processes show just the PID. Processes owned by other users show both the username and PID.

## Keep-awake options

You can combine options for one process and run sessions for several processes at once. Caff uses IOKit power assertions. Each option corresponds to a flag in the macOS `caffeinate` command.

| Flag | Effect |
| --- | --- |
| `-i` | Prevent idle system sleep while allowing the display to turn off according to system settings. |
| `-d` | Prevent the display from turning off due to inactivity. |
| `-m` | Prevent disks from sleeping when idle. |
| `-s` | Prevent system sleep while the Mac is on AC power. |
| `-u` | Declare user activity. With no time limit, this option lasts 5 seconds. |

## Build from source

Caff runs on macOS 14 or later and uses Liquid Glass on macOS 26 and later. The project has been built with Xcode 27.2.

From the repository root, run the following commands to build and open a locally signed copy. You can also open `Caff.xcodeproj` in Xcode, select the `Caff` scheme and **My Mac**, and click Run.

```sh
xcodebuild -project Caff.xcodeproj -scheme Caff -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build
open build/Build/Products/Release/Caff.app
```
