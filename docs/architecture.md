# Architecture of Orbynx for Mac

This document gives an overview of the app for people who are new to the code. The rules for each module
are in [AGENTS.md](../AGENTS.md), and
[the protocol](https://github.com/Orbynx/orbynx-shared/blob/main/docs/protocol.md) is described in
`orbynx-shared`.

## The three repositories

| Repository | What's in it |
| --- | --- |
| `orbynx-mac` | This app, in Swift with SwiftUI. |
| [`orbynx-android`](https://github.com/Orbynx/orbynx-android) | The app for the phone, in Kotlin with Jetpack Compose. |
| [`orbynx-shared`](https://github.com/Orbynx/orbynx-shared) | The Noise library in Rust, and the messages as Protocol Buffers. Both apps import packages that it generates. |

## Layers

Dependencies go only downward, as the following diagram shows:

```mermaid
flowchart TD
    App["<b>App</b><br/>window, menu bar, navigation, services"]
    Features["<b>Features</b><br/>one folder for each: Files, Photos, Calls, …"]
    Communication["<b>Communication</b><br/>encrypted channel, messages, TCP, Bonjour names"]
    Security["<b>Security</b><br/>identity and Keychain"]
    Shared["<b>Shared</b><br/>theme, common views, small utilities"]
    Noise(["OrbynxNoise and OrbynxProtocol<br/>from orbynx-shared"])

    App --> Features --> Communication --> Security
    App -.-> Shared
    Features -.-> Shared
    Communication -.-> Shared
    Security -.-> Shared
    Communication --> Noise
    Security --> Noise
```

The source folders have the same names:

```
orbynx-mac/
  App/             the window, the menu bar icon, navigation, and AppServices
  Features/        one folder for each feature
  Communication/   SecureChannel, Messages/, and Transport/
  Security/        this Mac's identity, and the Keychain
  Shared/          the theme and common views
ShareExtension/    "Orbynx" in the Share menu of other apps
orbynx-macTests/   tests, in the same folders as the source
scripts/           build, install, and test
```

## The services

`AppServices` creates every long-lived object once and keeps it until the app quits, also while no
window is open. These are the most important ones:

| Object | What it does |
| --- | --- |
| `PairingService` | Decides about each step of linking a phone. It's the only one that adds a device. |
| `TrustedDeviceStore` | Keeps the linked devices and their keys, with SwiftData. |
| `DeviceDiscovery` | Finds the addresses of linked phones with Bonjour. |
| `DeviceConnections` | Keeps one session open with each linked phone nearby. Every feature talks to phones through it. |
| `DownloadManager` | Loads files from all phones, and can pause and resume them. |
| `SendBox` and `ReceivedFiles` | Send files to phones, and take the ones that phones send. |
| `ScreenMirrors` | Shows the screens of phones, one for each device. |
| `BannerCenter` | Turns new notifications into macOS banners. |
| `ClipboardSync` | Puts what was copied on a phone on this Mac's clipboard. |
| `SharedFolders` | Remembers which folders of this Mac phones can open. |

## The way of a message

This is what happens when a phone sends something, such as a notification:

1. `TCPConnection` reads one whole frame, with a limit for its size and time.
2. `SecureChannel` decrypts it and decodes a `PeerMessage`. An error in either ends the connection.
3. `DeviceSession` checks the values, because Protocol Buffers check only the types. It then answers the
   request that waits for it, or passes it on as a report.
4. `DeviceConnections` hands it to the feature on the main actor.
5. The feature's model changes, and SwiftUI draws the page again.

Files and the frames of a mirrored screen stay off the main actor. While one part is written or decoded,
the app reads nothing more, so a slow Mac slows the phone down instead of filling its memory.

## Add a feature

1. Add its messages in `orbynx-shared`, and update both apps.
2. Put the checks for them in `Communication/Messages`.
3. Add what the feature needs to `DeviceSession` and `DeviceConnections`.
4. Create `Features/<Name>/` with a model and its views. The model asks for a small protocol, such as
   `PhotoSource`, so that tests can replace the phone.
5. Add a case to `DevicePage`, and show it in `HomeView`.
6. Add tests under `orbynx-macTests`, in the same folder.
7. Describe the feature and its rules in `AGENTS.md`.

A phone sends nothing before the Mac subscribes to its topic, and ignores topics that it doesn't know. So
a new feature gets a topic of its own, and older versions of the apps keep working together.

## Plans

These documents record how larger parts were built, and why:

- [Finding phones](device-discovery-plan.md)
- [Reconnecting](reconnect-plan.md)
- [Notifications](notifications-plan.md)
- [Protocol Buffers](protobuf-plan.md)
