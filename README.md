<p align="center">
  <img src="docs/images/banner.webp" alt="Orbynx for Mac: your Android phone, on your Mac" width="100%">
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-9A7842?style=flat-square" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/macOS-26.7.3%2B-1A1C22?style=flat-square&logo=apple&logoColor=white" alt="macOS 26.7.3 or later">
  <img src="https://img.shields.io/badge/Swift-SwiftUI-1A1C22?style=flat-square&logo=swift&logoColor=white" alt="Swift and SwiftUI">
  <img src="https://img.shields.io/badge/encryption-Noise%20XK-C2A06E?style=flat-square" alt="Encrypted with Noise XK">
  <img src="https://img.shields.io/badge/cloud-none-3B3E47?style=flat-square" alt="No cloud">
</p>

<p align="center">
  <b>Mac app</b> ·
  <a href="https://github.com/Orbynx/orbynx-android">Android app</a> ·
  <a href="https://github.com/Orbynx/orbynx-shared">Shared protocol</a>
</p>

Orbynx links your Android phone with your Mac. You scan a QR code once. After that, the two find each
other on your local network and talk directly, through an encrypted connection. There is no account
and no server in between.

It also brings an AirDrop-like way to send files between them, from Mac to Android and from Android to Mac.

This repository has the macOS app. You also need the
[Android app](https://github.com/Orbynx/orbynx-android) on your phone.

<p align="center">
  <img src="docs/images/hero.webp" alt="A MacBook that shows a phone's screen live in Orbynx, next to the phone" width="92%">
</p>

## Watch the video

<p align="center">
  <a href="docs/video/orbynx.mp4"><img src="docs/images/video.webp" alt="Play the video: Orbynx, one private link between your Android phone and your Mac" width="92%"></a>
</p>

It takes a bit more than two minutes, with sound, and shows how to link the devices and what you can do afterwards.
The screens, people, and files in it are made up.

## Send files, like AirDrop

Send files between your Mac and your Android phone, in both directions.

<p align="center">
  <img src="docs/images/send-both-ways.webp" alt="The send box on the Mac and the send sheet on the phone, with arrows in both directions" width="100%">
</p>

| Direction | How to send | Where the files arrive |
| --- | --- | --- |
| **Mac to Android** | Drop them on the Orbynx icon in the menu bar, or use the Share menu of another app. Pick a phone, and click **Send**. | `Download/Orbynx` on the phone |
| **Android to Mac** | Drag them to the panel at the edge of the screen, or use Android's Share sheet. Pick a Mac, and tap **Send**. | `~/orbynx/downloads` on the Mac, or the folder that you chose |

Both directions work the same way:

- Only devices that you linked can send. Files are saved without a question, and a notification shows them.
- Files go directly from one device to the other, encrypted, without a cloud and without a copy in between.
- If the connection drops, sending goes on where it stopped once the devices see each other again.
- Several files and whole folders can go at once from the Mac, and several files from the phone.

Orbynx uses its own connection for this, so it can't send to devices that have only Apple's AirDrop.

## What you can do

| Feature | On your Mac |
| --- | --- |
| **Send files** | Send files to your phone and get files from it, [like AirDrop](#send-files-like-airdrop). |
| **Dashboard** | See the phone's battery, its details, and its screen time for the last 7 days. |
| **Files** | Browse the phone's storage. Download files and whole folders, and pause and resume them. |
| **Photos** | Look through the phone's albums, open photos in full size, and download them. |
| **Mirroring** | See the phone's screen live, and use it with your mouse and keyboard. It can have a window of its own. |
| **Notifications** | Read, answer, snooze, and clear the phone's notifications, also as macOS banners. |
| **Messages** | Read, search, and send SMS. |
| **Calls** | See the history, and answer, decline, end, and make calls. You talk through the phone or its headset. |
| **Clipboard** | Paste on your Mac what you copied on the phone. |
| **Your Mac on the phone** | Let the phone show how this Mac is doing, and open the folders that you picked. |

Each feature that needs a permission works only after you allow it on the phone.

## Screenshots

The people, numbers, and files in these pictures are made up.

<table>
  <tr>
    <td width="50%"><img src="docs/images/dashboard.webp" alt="Dashboard with battery and screen time"><p align="center"><b>Dashboard</b></p></td>
    <td width="50%"><img src="docs/images/files.webp" alt="Files of the phone"><p align="center"><b>Files</b></p></td>
  </tr>
  <tr>
    <td><img src="docs/images/photos.webp" alt="Photos of the phone"><p align="center"><b>Photos</b></p></td>
    <td><img src="docs/images/notifications.webp" alt="Notifications of the phone"><p align="center"><b>Notifications</b></p></td>
  </tr>
  <tr>
    <td><img src="docs/images/messages.webp" alt="Conversations and an open one"><p align="center"><b>Messages</b></p></td>
    <td><img src="docs/images/calls.webp" alt="Call history and contacts"><p align="center"><b>Calls</b></p></td>
  </tr>
</table>

## Get started

> [!NOTE]
> **For now, you build the Mac app yourself, from source.** There is no download yet: macOS blocks downloaded
> apps unless they're signed with a paid Apple Developer ID and checked by Apple. A ready-made DMG is planned
> for later, and will be in the [releases](https://github.com/Orbynx/orbynx-mac/releases).

The Android app is available as an APK in its
[latest release](https://github.com/Orbynx/orbynx-android/releases/latest). The following steps build both
apps.

### What you need

- A Mac with macOS 26.7.3 or later, and Xcode. The project was last built with Xcode 27.3.
- An Android phone with Android 13 or later, on the same local network.
- Rust, the Protocol Buffers tools, and, for the Android app, Android Studio with the NDK.
  [Install the tools](https://github.com/Orbynx/orbynx-shared#install-the-tools) lists the commands.

### Build and install

1. Clone the three repositories into the same folder. The apps find the shared packages by their
   relative path.

   ```bash
   git clone https://github.com/Orbynx/orbynx-shared.git
   git clone https://github.com/Orbynx/orbynx-mac.git
   git clone https://github.com/Orbynx/orbynx-android.git
   ```

2. Generate the shared packages. Git ignores them, so do this again whenever `orbynx-shared` changes.

   ```bash
   cd orbynx-shared
   cargo apple
   cargo android
   cargo proto
   ```

3. Open `orbynx-mac/orbynx-mac.xcodeproj` in Xcode, and select your own team under
   **Signing & Capabilities** for the app and the Share extension. The app keeps its key in the
   Keychain, which works only in a signed app. A free Apple account is enough, but its apps open for only
   about a week. After that, build Orbynx again.

   Change the **Bundle Identifier** of both there too, because an identifier belongs to one team. The one
   of the Share extension must start with that of the app, such as `com.example.orbynx` and
   `com.example.orbynx.share`.
4. Turn on USB debugging on the phone, connect it, and install both apps:

   ```bash
   cd ../orbynx-mac
   scripts/install.sh
   ```

To build and open only the Mac app, run `scripts/run.sh`.

### Link your phone

1. On the Mac, click **Link New Device**. A QR code appears, which is valid for two minutes.
2. On the phone, tap **Link to Mac** and scan it.
3. Compare the six digits on both screens. If they are the same, click **Codes Match** on both.
4. On the phone, open the settings and allow what you want to use on your Mac. The
   [permissions guide](https://github.com/Orbynx/orbynx-android/blob/main/docs/permissions.md)
   explains each one.

From then on, the Mac connects by itself whenever the phone is on the same network. It stays connected
without a window, with an icon in the menu bar, until you quit Orbynx.

### Set up sending

- Click the menu bar icon, drop files into the box, and pick a phone. A right-click opens the menu.
- To send from other apps, turn on Orbynx in **System Settings > General > Login Items & Extensions >
  Sharing**. It's then in their Share menu.

Files from a phone go to `~/orbynx/downloads`, unless you pick another folder in the settings.

### Keyboard shortcuts

| Shortcut | What it does |
| --- | --- |
| <kbd>⌘</kbd> <kbd>0</kbd> | Show all devices |
| <kbd>⌘</kbd> <kbd>1</kbd> to <kbd>⌘</kbd> <kbd>8</kbd> | Open a page: Dashboard, Files, Clipboard, Mirroring, Notifications, Photos, Messages, Calls |
| <kbd>⌘</kbd> <kbd>,</kbd> | Open the settings |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>S</kbd> | Send files |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>J</kbd> | Show the downloads, on the pages that have them |
| <kbd>⌘</kbd> <kbd>F</kbd> | Search in notifications, messages, and calls |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>P</kbd> | Move the mirrored phone to a window of its own, and back |
| <kbd>⌘</kbd> <kbd>.</kbd> | Stop mirroring |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>T</kbd> | Choose a theme |
| <kbd>⌃</kbd> <kbd>⌘</kbd> <kbd>S</kbd> | Open or close the sidebar |

## How it works

```mermaid
sequenceDiagram
    participant P as Android phone
    participant M as Mac
    Note over P,M: Once, to link them
    M-->>P: QR code with the Mac's address and public key
    P->>M: Noise XK handshake over TCP
    Note over P,M: Both people compare six digits and confirm
    Note over P,M: Afterwards, by itself
    P-->>M: Announces itself with Bonjour
    M->>P: Connects, and both prove their stored keys
    Note over P,M: Encrypted messages in both directions
```

- **Identity:** each device has its own X25519 key pair. The private key stays in the Keychain of this
  Mac, and is never synced.
- **Trust:** a device is stored only after both people confirmed the code. If it later shows another
  key, Orbynx refuses it.
- **Encryption:** every session uses `Noise_XK_25519_ChaChaPoly_BLAKE2s`.
- **Privacy:** notifications, messages, calls, and the clipboard stay in memory. macOS keeps the text
  of a banner only while the banner is there.

For more detail, read [the architecture](docs/architecture.md),
[the protocol](https://github.com/Orbynx/orbynx-shared/blob/main/docs/protocol.md), and
[the security policy](SECURITY.md).

## Good to know

Orbynx is under active development. These limits are known:

- Both devices must be on the same local network. Guest and campus networks often keep devices apart. A
  phone hotspot works as well.
- Messages are SMS only, without MMS, RCS, or group chats. Photos don't include videos.
- The sound of calls and of the mirrored screen stays on the phone.
- Muting a call and choosing its microphone need `scripts/install.sh --call-audio`, and some phones
  refuse it.
- The clipboard goes only from the phone to the Mac.
- Some phones pause apps while the screen is off, which ends the connection. The Android app's settings
  show how to prevent it.
- Many details have been tried with one phone model only. [AGENTS.md](AGENTS.md) says what has been
  tested and what hasn't.

## Documentation

| Document | What's in it |
| --- | --- |
| [Architecture](docs/architecture.md) | The parts of the app, how they fit together, and where to add a feature. |
| [Contributing](CONTRIBUTING.md) | How to set up, test, and propose a change. |
| [Security policy](SECURITY.md) | What Orbynx protects against, and how to report a problem. |
| [AGENTS.md](AGENTS.md) | The detailed reference: contracts with the phone, rules for each module, and every decision. |
| [Protocol](https://github.com/Orbynx/orbynx-shared/blob/main/docs/protocol.md) | How the devices find each other, link, and talk. |

## License

Orbynx is available under the [MIT License](LICENSE).

AirDrop, Mac, and macOS are trademarks of Apple Inc., and Android is a trademark of Google LLC. Orbynx is an
independent project and isn't connected with either company.
