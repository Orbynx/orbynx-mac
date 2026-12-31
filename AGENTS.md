# Project Context — Cross-Device Connectivity Platform (Orbynx)

This repository (`orbynx-mac`) is the macOS app of the platform. An Android app is its counterpart.

## 1. Project Overview

We are building a cross-device connectivity platform that lets users securely connect their personal devices and communicate between them.

The main goal is a trusted relationship between devices, so they can exchange information and provide integrated experiences across operating systems.

The first focus is connecting an Android device with a macOS device.

Users should be able to pair their devices securely, keep that trust over time, and communicate over a local network. Device-to-device communication must not depend on third-party cloud infrastructure.

This is not just a file-transfer app. It is meant to be a foundation for cross-device interaction, where device capabilities are exposed and accessed through a secure communication channel.

## 2. Project Vision

Long term, a user's devices should work together as one connected environment. Possible features:

- Receive Android notifications on macOS.
- Access and transfer files between devices.
- Synchronize clipboard content.
- Share photos and media.
- Receive and manage phone-call notifications.
- Exchange messages between devices.
- Access selected device capabilities remotely.
- Support more device types and operating systems later.

These are potential product features. The initial implementation focuses on reliable, secure device connectivity, not on all of these at once.

## 3. Primary Objective

Establish secure communication between two devices:

1. A macOS computer.
2. An Android smartphone.

The devices must discover each other, connect, authenticate their identities, establish mutual trust, and exchange encrypted messages.

After a successful pairing, the relationship persists, so devices can reconnect without repeating the full pairing flow.

## 4. Device Identity and Trust

Every device must have a unique, long-term cryptographic identity.

The identity must:

- Be generated securely.
- Persist across application restarts.
- Be tied to the individual device installation.
- Have a public component that can be shared.
- Keep private key material confidential.
- Have a fingerprint used to identify and verify the device.

A device must never be trusted just because it can open a network connection. Trust requires an explicit pairing and authentication process.

Once a device is trusted, store its identity so future connections can be authenticated against it.

Users must be able to revoke trusted devices.

## 5. Device Pairing Experience

Pairing should be simple and intuitive:

1. The user opens the app on macOS.
2. The user starts pairing.
3. The macOS app creates a temporary pairing session.
4. The app shows a QR code with the pairing information.
5. The user scans the QR code with the Android app.
6. The Android app connects to the macOS device.
7. Both devices perform a cryptographic handshake.
8. Each device establishes the other's identity.
9. The user verifies and approves the pairing.
10. The devices become trusted.
11. A secure communication session is established.

Pairing sessions are temporary and cannot be reused after they are consumed or expire.

Pairing must protect against unauthorized access, replay attempts, and accidental trust establishment.

## 6. Secure Communication

Communication between trusted devices must be encrypted and authenticated. Requirements:

- Secure initial key establishment.
- Authentication of device identities.
- Protection against message tampering.
- Protection against replay attacks.
- Forward secrecy where the chosen protocol supports it.
- Separate encryption and decryption states for each direction.
- Secure session termination.
- Safe handling of interrupted connections.

Use established cryptographic protocols and well-reviewed libraries. Do not invent custom cryptographic algorithms or handshake protocols.

The Noise Protocol Framework is the preferred candidate for secure device-to-device sessions.

The protocol and its configuration must be the same on macOS and Android.

## 7. Network Connectivity

The main environment is a local network: devices communicate while on the same Wi-Fi network.

Eventually the system should support:

- Automatic local device discovery.
- Direct device-to-device connections.
- Connection lifecycle management.
- Reconnection after temporary network interruptions.
- Changing IP addresses.
- Connection timeouts and failure recovery.

Communication itself must not need a central cloud server. Communication across different networks may come later but is not required for the initial implementation.

## 8. Trusted Devices

The app keeps a list of previously paired devices. Each trusted device should record:

- Device identifier.
- Device name.
- Operating system and device type.
- Public cryptographic identity.
- Identity fingerprint.
- Pairing timestamp.
- Last successful connection timestamp.
- Current connection status.

Users should be able to:

- View trusted devices.
- Identify a device.
- Connect to a previously trusted device.
- Remove or revoke a trusted device.
- Re-establish trust when a device identity changes.

A changed device identity must never be silently accepted as a normal reconnection.

## 9. Cross-Platform Compatibility

macOS is the first development target, but the security protocol and communication format must work across platforms. The macOS and Android apps must agree on:

- Cryptographic protocol configuration.
- Key formats.
- Handshake message formats.
- Pairing payload format.
- Message framing.
- Session lifecycle.
- Error handling.
- Device identity representation.

Keep platform-specific functionality separate from the shared communication and security protocol.

Do not rely on Apple-only cryptography for any operation that Android must also perform.

## 10. Initial Scope (Milestone 1: Security Foundation)

The first working version should demonstrate:

1. Generate and persist a unique device identity.
2. Create a temporary pairing session.
3. Generate a QR-code pairing payload.
4. Establish a local network connection.
5. Complete a secure cryptographic handshake.
6. Authenticate the remote device.
7. Obtain user approval.
8. Persist the trusted device.
9. Establish an encrypted communication session.
10. Exchange encrypted test messages.
11. Reconnect using the previously established device identity.
12. Revoke an existing trusted device.

Out of scope for this milestone: file transfers, notifications, clipboard sync, calls, and other user-facing features.

## 11. Security and Engineering Principles

- Design security in from the start; do not add it afterward.
- Never expose or transmit long-term private keys.
- Never store private keys in ordinary app files (use secure storage such as Keychain or Android Keystore).
- Do not implement custom cryptographic primitives.
- Prefer established, interoperable cryptographic standards.
- Validate all incoming network data.
- Treat every remote device as untrusted until authentication succeeds.
- Use temporary credentials for initial pairing.
- Prevent pairing-session reuse.
- Handle cryptographic failures explicitly.
- Keep cryptographic operations separate from application features.
- Avoid platform-specific assumptions in shared protocol logic.
- Write automated tests for security-critical functionality.

## 12. Development Philosophy

Develop incrementally. Do not build the whole application at once.

Each feature needs a clearly defined responsibility, implementation, and test coverage.

Before adding a dependency or choosing a cryptographic implementation:

1. Understand the actual requirement.
2. Research existing standards and libraries.
3. Verify cross-platform compatibility.
4. Evaluate security and maintenance.
5. Understand the library's APIs before integrating it.
6. Document important implementation decisions.

Do not add unnecessary abstractions or complexity without a concrete requirement.

The goal is a maintainable, secure, extensible platform, not a prototype that only works in one demo.

## 13. Role of the AI Coding Agent

Before implementing any feature:

- Understand the overall product vision.
- Identify the current development milestone.
- Inspect the existing repository and implementation.
- Avoid duplicating existing functionality.
- Identify dependencies and integration requirements.
- Explain important technical decisions.
- Implement only the requested scope.
- Make sure new changes do not weaken existing security properties.
- Include appropriate tests.

No architecture, language, library, or implementation strategy is mandatory unless it has been explicitly decided (see "Decisions Log" below). Research and recommend suitable approaches when a technical decision is needed.

**Primary goal: build a secure, reliable, cross-platform foundation for connecting and communicating between a user's personal devices.**

## 14. Current Implementation

Read this section before you change a module. Update it in the same change whenever a module gains, loses or changes a responsibility or a cross-platform contract.

**Status (2026-12-29):** a phone can be linked with this Mac end to end: QR code, Noise handshake, six digits confirmed on both, stored on both. The user confirmed it with a real phone. The Mac finds linked phones with Bonjour, connects to them by itself and keeps an encrypted session open while Orbynx runs on both. The window opens on the list of devices. Each device has a dashboard with its details, battery and screen time, and a page for each feature in the sidebar. The phone publishes both through the session. The Files page browses the phone's folders, selects files and folders, and downloads them. Its download manager can pause, resume, cancel and open them. The Photos page shows the albums of the phone, such as Recents, Camera, Favorites, Screenshots and one for each other folder, and the photos in them by month. It opens a photo and downloads them. The user says that photos work with a real phone. The albums were added after that, on the same day, and have not run on one yet. The Notifications page shows the phone's notifications live, and can reply, press their buttons, snooze and clear them: steps 1 to 7 of `docs/notifications-plan.md` are done, and step 8, a day with a real phone, was logged but is not finished: the plan lists what is open. New ones also come as macOS banners, with Reply and Clear. The Messages page shows the SMS of the phone by conversation, searches them, and can answer and write new ones to contacts or numbers. It was built on 2026-12-25. A screenshot from the user, with a real phone, shows the conversations with names, an open one, and a sent text. The rest has only unit tests. The Mirroring page shows the phone's screen live in a drawn phone, and starts and stops it. It was built on 2026-12-27. The user says that it works with a real phone. The phone can also be taken out of the page into a window of its own, which was added after that. The user says that this works too, without single results. Several displays and floating over full-screen apps were not checked. Since later that day, the Mac also controls the phone while it shows its screen: touch, scrolling, typing, Back, Home, Recents, notifications, and the volume and power buttons of the drawn phone. This ran on an emulator with both apps. The user says that it works with a real phone, also moving the phone's window only by its top, without single results. Speed, delay and single cases were only checked with an emulator, or not at all: §8 of the Android guide lists them. The Calls page shows the phone's calls that go on, its history and its contacts, and can answer, decline (also with a text), end and make calls. While it isn't open, a panel in the corner of the screen shows a call. People talk through the phone or its headset. It was built on 2026-12-27. The user has both apps on a real phone and has allowed calls there, but has not reported on single features, so rely only on the unit tests. Muting and choosing the microphone and speaker are built but don't work on that phone yet, and the user postponed them: `scripts/install.sh --call-audio` is refused by its ColorOS, as the Android guide says in §5. The Clipboard page shows whether text that is copied on the phone arrives on this Mac's clipboard, turns that on and off, and shows the last 20 texts, which can be copied again. It works only from the phone to the Mac. It was built on 2026-12-27. The user says that it works with a real phone, without single results. The history was added after that, and has only unit tests. Since 2026-12-28, it also works the other way round: a linked phone shows how this Mac is doing (battery, storage, memory, processor), and browses and downloads files from the folders that this Mac's user shares. The user chooses both on the Settings page (⌘,), which also has the download folder, the themes and what macOS allows. This ran with this app's code in a test and the phone app on an emulator, not yet with a real phone or in the running app. Since 2026-12-29, this Mac can also send files that the phone didn't ask for, like AirDrop: a click on the icon in the menu bar opens a box for them, and Orbynx is in the Share menu of other apps. The Android app receives them since the same day, and the user says that it works with a real phone, without single results. An older one gets "Needs a newer Orbynx" in the box. It ran in tests with a made-up phone over the real Noise library, and a copy of the app opened its box under the icon. The user found on the same day that sharing from Finder failed, because Orbynx didn't declare that it takes files. That is fixed, and the user says that it works. Not reported or tested one by one: dragging files, and the clicks on the icon. Since the same day, phones can send files to this Mac too. It takes them without a question, saves them in the download folder, shows the progress in the box and next to the icon, and a banner when they arrived. The user says that it works with a real phone, without single results. The messages between the devices are Protocol Buffers since 2026-12-25. A real phone connected with them on 2026-12-26, and the user has not reported on the features since then. Orbynx goes on without its window, with an icon in the menu bar, until the user quits it. Steps 1 to 4 of `docs/reconnect-plan.md` are done. Step 5, trying it with a real phone, has started: the plan lists what works and what is left.

`docs/orbynx-android-AGENTS.md` is a copy of `../orbynx-android/AGENTS.md`, which is the one to edit. Copy it here again after changing it.

### Layout and conventions

```
orbynx-mac/
  App/                 app shell: root view, routing, launch animation
  Security/            crypto + key storage (no feature logic)
  Communication/       how devices talk, without UI: SecureChannel
    Messages/          what they say, one file per type of content
    Transport/         TCP, frames, addresses and the Bonjour names
  Features/<Name>/     one folder per feature (Pairing, Devices, Dashboard, Files, Clipboard, Photos, Mirroring, Notifications, Messages, Calls, Sharing, Sending, Receiving, Settings, Appearance)
  Shared/              utilities that know nothing about devices (incl. UI theme)
ShareExtension/        "Orbynx" in the Share menu of other apps: a target of its own, with ShareExtension-Info.plist and ShareExtension.entitlements
Free.xcconfig          the settings of the free build, with Free.entitlements (see scripts/free-build.sh)
Info.plist             only the Bonjour service and which files Orbynx takes; Xcode generates the rest from the build settings
orbynx-macTests/       mirrors the source folders
scripts/test.sh        test runner (see below)
scripts/run.sh         builds and launches the Debug app, then follows its log (`--help`)
../orbynx-shared       what both apps share: Noise, and the messages as Protocol Buffers. Run `cargo apple` and `cargo proto` there before building
scripts/free-build.sh  makes a DMG for other Macs without a paid Apple account, and checks its signature (`--help`)
scripts/install.sh     installs and opens both apps, or only one: the phone first, by cable or over wireless debugging, then this Mac (`--help`). `--call-audio` lets Orbynx handle the sound of calls
```

- Dependencies go one way: App → Features → Communication → Security. Everything may use Shared, which uses none of them. Pairing, Dashboard, Files, Clipboard, Photos, Mirroring, Notifications, Messages and Calls may use Devices, but Devices uses none of them. Photos may use Files too, for downloads, and Calls may use Messages, for its lists, avatars and the dialog for a new text. Sharing (what phones get from this Mac) may use Devices too. Receiving (what phones send to this Mac) may use Devices and Files. Sending (what this Mac sends to phones) may use Devices, Sharing, Files and Receiving, which its box shows too. Settings may use Sharing, Files and Appearance, and no feature uses Settings.
- What a phone sends is a message, so its type is defined in `../orbynx-shared/proto`, and its checks go in `Communication/Messages`, not in the feature that shows it.
- Generated types print everything in them. Never log one.
- "Text" is an SMS in code, because "message" already means a `PeerMessage`.
- The default actor isolation is MainActor. Domain and crypto types are marked `nonisolated` and `Sendable`.
- Errors use typed `throws(...)`, with one error enum per layer. Every error enum conforms to `LocalizedError`.
- Shared mutable state lives in `Synchronization.Mutex`, not in actors or locks.
- Tests use Swift Testing (`@Test`). Run them with `scripts/test.sh`, which runs everything, or narrow it: `scripts/test.sh Security`, `scripts/test.sh PairingServiceTests`, `scripts/test.sh PairingServiceTests/<test>`, `scripts/test.sh --list`.

### Setup

1. Clone `orbynx-shared`, `orbynx-mac` and `orbynx-android` into the same folder.
2. Install the tools, then run `cargo apple`, `cargo android` and `cargo proto` in `orbynx-shared`. Its `README.md` explains both. This Mac app needs only `cargo apple` and `cargo proto`.
3. Run `scripts/run.sh` for this app, or `scripts/install.sh` for both.

Git ignores the generated code. So run the commands again after pulling a change of `orbynx-shared`, or the apps are built with old messages. `cargo proto` takes a few seconds.

Orbynx is in the Share menu only after its user turned it on, in the System Settings under General > Login Items & Extensions > Sharing. macOS remembers the copy of the app that was built last.

To add or change a message, follow "Test the messages" in the same `README.md`. Then update the table in "Communication" below.

### Security (`orbynx-mac/Security/`)

| File | Responsibility |
|---|---|
| `DeviceIdentity.swift` | Long-term identity: an X25519 key pair (CryptoKit `Curve25519.KeyAgreement`) and its fingerprint. `isValidPublicKey` checks a remote key. |
| `DeviceIdentityManager.swift` | Loads the identity from the Keychain, or creates and stores it on first use. Caches it in memory. |
| `DeviceIdentityManager+Noise.swift` | `noiseIdentity()`: this Mac's identity as the Noise library's `DeviceIdentity`. The only caller of `getPrivateKeyBytes()`. |
| `KeychainStore.swift` | Minimal generic-password Keychain wrapper with save, load, update and delete. `Keychain.ofThisBuild` is the data-protection keychain, and the login keychain only in the free build. |
| `SecurityErrors.swift` | `KeychainError`, `DeviceIdentityError`. |

Contracts Android must match:
- Identity key: X25519, exchanged as its **32-byte raw public key**. X25519 was chosen because it is the Noise `_25519_` static key type.
- Fingerprint: the **lowercase hex SHA-256 of the 32-byte raw public key**.

Invariants:
- The private key is stored as 32 raw bytes in the data-protection keychain. Service is `com.orbynx.identity`, account is `device-identity.x25519.private`, and access is `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, so the key is never synced or migrated.
- If the stored key is corrupted, loading throws `invalidKeyData`. It is **never** silently regenerated. On a `duplicateItem` race, the manager uses the key that was stored first.
- `DeviceIdentity.isValidPublicKey` refuses keys that are not 32 bytes and low-order points (RFC 7748 §6.1). Anyone can pass a Noise handshake with a low-order key, and the Noise library does not refuse them, so check every remote key before pinning it.
- `getPrivateKeyBytes()` returns the raw private key, for the Noise library only. Never log, store or send it. `noiseIdentity()` fails unless the library derives the same public key as CryptoKit.
- The data-protection keychain needs the `keychain-access-groups` entitlement (`orbynx-mac.entitlements`). Without it, `SecItem*` calls fail with -34018.
- The free build (`FREE_BUILD`, `scripts/free-build.sh`) uses the login keychain, because macOS kills an ad hoc signed app that has this entitlement. Never fall back to it while the app runs: that would weaken the storage unseen, and give this Mac another identity. A change in `orbynx-mac.entitlements` may need the same one in `Free.entitlements`.
- After an update of the free build, macOS asks the user before the new version may read the key. If they refuse, loading must fail and never make a new key.

Sessions after pairing are in Devices (`DeviceSession`). The trusted-device store, revocation and changed-identity detection are in Devices (`TrustedDeviceStore`).

### Communication (`orbynx-mac/Communication/`)

| File | Responsibility |
|---|---|
| `SecureChannel.swift` | An authenticated, encrypted connection: the Noise handshake and session on a `TCPConnection`. `respond` (Mac) or `initiate`, then `send` and `receive` a `PeerMessage`. Also `SecureChannelError`. |
| `Messages/PeerMessage.swift` | Encodes and decodes the messages inside a `SecureChannel` (shared contract below). The types come from `OrbynxProtocol`. The other files here only extend them. |
| `Messages/DeviceMessages.swift` | What a device says about itself, and the pairing request. |
| `Messages/Subscribe.swift` | What a Mac can subscribe to. |
| `Messages/BatteryStatus.swift` | A phone's battery, and its validation. |
| `Messages/ScreenTime.swift` | A phone's screen time, and its validation. |
| `Messages/Page.swift` | `PageRequest` and `Page<Item>`: how a long list is asked for and sent in parts. For every feature that lists something. |
| `Messages/FileMessages.swift` | The request for a folder, its two answers, and `FileEntry` with its validation. Also the request for a file and the parts of its answer. |
| `Messages/PhotoMessages.swift` | The requests for albums and for the photos in one, their answers, `PhotoAlbum` and `Photo` with their validation, and thumbnails. |
| `Messages/NotificationMessages.swift` | A phone's notifications, the commands for them, their results and pictures, with validation. |
| `Messages/TextMessages.swift` | The requests for conversations, texts and contacts, their answers with validation, and sending a text. `SendTextRequest.number(from:)` is the rule for a phone number. |
| `Messages/CallMessages.swift` | The calls that a phone has, their sound, the history, and the commands for them, with validation. |
| `Messages/ClipboardMessages.swift` | The limits of a text that was copied on a phone, and its validation. |
| `Messages/ComputerMessages.swift` | The state of this Mac: what of it is news for a phone that doesn't show it now. |
| `Messages/OfferMessages.swift` | The limits of an offer of files, its random id, and the messages for it. |
| `Messages/MirrorMessages.swift` | The limits of the video of a phone's screen, and its validation. |
| `Messages/ControlMessages.swift` | `ControlInput`: a touch, key or text for the phone, and the messages for it, which are always valid. |
| `Transport/TCPConnection.swift` | One `NWConnection` carrying frames: `start`, `send`, `receive(timeout:)`, `close`. Inbound from `TCPListener`, or outbound with `init(host:port:)` or `init(to:)` for a Bonjour service. |
| `Transport/TCPListener.swift` | One `NWListener`: `start()` returns the bound port, accepted connections arrive on `connections`, `stop()`. Local-link peers only by default. |
| `Transport/MessageFrame.swift` | The 2-byte length-prefixed frame format on TCP (shared contract below). |
| `Transport/NetworkError.swift` | Transport errors, plus mapping from `NWError`. |
| `Transport/OrbynxService.swift` | The Bonjour service type and names (shared contract below). |
| `Transport/LocalNetworkAddress.swift` | This Mac's primary non-loopback, non-link-local IPv4 address. |

Contract Android must match (TCP framing):

```
frame = length (2 bytes, unsigned big-endian) || payload (length bytes)
1 <= length <= 65535; a zero length is invalid
```

- Golden vector: payload `"hello"` is `00 05 68 65 6c 6c 6f` (`MessageFrameTests.golden`).
- The transport is plain TCP, with no TLS. Encryption and authentication come from the secure session on top of it.

Contract Android must match (secure channel):

- Protocol: `Noise_XK_25519_ChaChaPoly_BLAKE2s`, from `../orbynx-shared` on both platforms. The phone is the initiator and knows the Mac's long-term key in advance. Each Noise message is one TCP frame.
- After the three handshake messages, each frame is one encrypted `PeerMessage`, a Protocol Buffers message with exactly one of the fields below.
- `../orbynx-shared/proto/orbynx/v1` defines every message, with its limits. Change it there, run `cargo proto`, and update both apps together. The rules here say how the messages are used. The names are those of the Swift code. Never reuse a field number.

| Field | Name | Direction | Type |
|---|---|---|---|
| `01` | `pairRequest` | phone → Mac | `PairRequest` |
| `02` | `pairDetails` | Mac → phone | `DeviceDescription` |
| `03` | `pairConfirm` | phone → Mac | none |
| `04` | `pairAccept` | Mac → phone | none |
| `05` | `pairStored` | phone → Mac | none |
| `06` | `pairReject` | either way | `PairReject` |
| `10` | `hello` | both, once | `DeviceDescription` |
| `11` | `ping` | Mac → phone | none |
| `12` | `pong` | phone → Mac | none |
| `13` | `notLinked` | either way | none |
| `14` | `subscribe` | Mac → phone | `Subscribe` |
| `15` | `battery` | phone → Mac | `BatteryStatus` |
| `16` | `screenTime` | phone → Mac | `ScreenTime` |
| `17` | `listFiles` | both | `FileListRequest` |
| `18` | `files` | both | `FileList` |
| `19` | `filesFailed` | both | `FileListFailure` |
| `1A` | `downloadFile` | both | `FileDownloadRequest` |
| `1B` | `fileStart` | both | `FileStart` |
| `1C` | `fileData` | both | `FileData` |
| `1D` | `fileEnd` | both | `FileEnd` |
| `1E` | `downloadFailed` | both | `FileDownloadFailure` |
| `1F` | `cancelDownload` | both | `CancelDownload` |
| `20` | `notificationSync` | phone → Mac | `NotificationSync` |
| `21` | `notificationPosted` | phone → Mac | `PhoneNotification` |
| `22` | `notificationsRemoved` | phone → Mac | `NotificationsRemoved` |
| `23` | `dismissNotifications` | Mac → phone | `DismissNotifications` |
| `24` | `pressNotification` | Mac → phone | `PressNotification` |
| `25` | `snoozeNotification` | Mac → phone | `SnoozeNotification` |
| `26` | `notificationResult` | phone → Mac | `NotificationResult` |
| `27` | `loadImage` | Mac → phone | `ImageRequest` |
| `28` | `image` | phone → Mac | `NotificationImage` |
| `29` | `listPhotos` | Mac → phone | `PhotoListRequest` |
| `2A` | `photos` | phone → Mac | `PhotoList` |
| `2B` | `loadThumbnail` | Mac → phone | `ThumbnailRequest` |
| `2C` | `thumbnail` | phone → Mac | `Thumbnail` |
| `2D` | `listAlbums` | Mac → phone | `AlbumListRequest` |
| `2E` | `albums` | phone → Mac | `AlbumList` |
| `2F` | `listConversations` | Mac → phone | `ConversationListRequest` |
| `30` | `conversations` | phone → Mac | `ConversationList` |
| `31` | `listTexts` | Mac → phone | `TextListRequest` |
| `32` | `texts` | phone → Mac | `TextList` |
| `33` | `listContacts` | Mac → phone | `ContactListRequest` |
| `34` | `contacts` | phone → Mac | `ContactList` |
| `35` | `sendText` | Mac → phone | `SendTextRequest` |
| `36` | `textResult` | phone → Mac | `SendTextResult` |
| `37` | `textsChanged` | phone → Mac | `TextsChange` |
| `38` | `markRead` | Mac → phone | `MarkReadRequest` |
| `39` | `mirrorReady` | phone → Mac | nothing |
| `3A` | `startMirror` | Mac → phone | `StartMirror` |
| `3B` | `stopMirror` | Mac → phone | `StopMirror` |
| `3C` | `mirrorVideo` | phone → Mac | `MirrorVideo` |
| `3D` | `mirrorFrame` | phone → Mac | `MirrorFrame` |
| `3E` | `mirrorFrameReceived` | Mac → phone | `MirrorFrameReceived` |
| `3F` | `mirrorEnded` | phone → Mac | `MirrorEnded` |
| `40` | `controlState` | phone → Mac | `ControlState` |
| `41` | `touchScreen` | Mac → phone | `TouchScreen` |
| `42` | `pressKey` | Mac → phone | `PressKey` |
| `43` | `typeText` | Mac → phone | `TypeText` |
| `44` | `callState` | phone → Mac | `CallState` |
| `45` | `listCalls` | Mac → phone | `CallListRequest` |
| `46` | `calls` | phone → Mac | `CallList` |
| `47` | `placeCall` | Mac → phone | `PlaceCall` |
| `48` | `controlCall` | Mac → phone | `ControlCall` |
| `49` | `changeCallAudio` | Mac → phone | `ChangeCallAudio` |
| `4A` | `callResult` | phone → Mac | `CallResult` |
| `4B` | `clipboardState` | phone → Mac | `ClipboardState` |
| `4C` | `clipboardText` | phone → Mac | `ClipboardText` |
| `4D` | `watchComputer` | phone → Mac | `WatchComputer` |
| `4E` | `computerState` | Mac → phone | `ComputerState` |
| `4F` | `offerReady` | phone → Mac | nothing |
| `50` | `offerFiles` | both | `FileOffer` |
| `51` | `offerEnded` | both | `OfferEnded` |
| `52` | `withdrawOffer` | both | `WithdrawOffer` |

- A missing field reads as 0, `""`, `false` or unspecified, never as an error. So every `isValid` refuses those that have no meaning, such as a device without its kind, and the phone refuses a request for a page without `page`.
- `subscribe`: the phone sends the current value of each topic at once, and again whenever it changes. A new `subscribe` replaces the last one, so sending it again refreshes. Unknown topics are ignored. The phone publishes nothing before it.
- `battery`: `level` is 0 to 100. `state` is `charging`, `discharging`, `full`, `notCharging` or `unknown`. `source` is `ac`, `usb`, `wireless` or `dock`, and missing when nothing is plugged in. The Mac reads an unknown state as `unknown` and an unknown source as none.
- `screenTime`: without the phone user's permission, `access` is false and `days` is empty. Otherwise at most 7 days, oldest first, the last one today. `date` is `YYYY-MM-DD` in the phone's time zone, `hours` has 24 values of 0 to 7200 seconds, `seconds` is at most 25 hours. At most 12 apps, longest first; `id` is the package name (1 to 255 bytes), and `name` has 1 to 40 characters and no control characters.
- Files: the phone answers each `listFiles` with one `files` or `filesFailed` that has the same `id`.
  - `path` is relative to the top of the phone's shared storage, with `/` between the exact names. Empty for the top. The phone refuses `.`, `..` and empty parts as `notFound`.
  - `limit` is 1 to 200. `cursor` is missing for the first page, and otherwise the `next` of the page before, unchanged. Only the phone knows what it means. A page can have fewer items than `limit` and still have a `next`. `next` is missing on the last page. `total` counts the whole folder.
  - In a `FileEntry`, `kind` is `folder` or `file`, and `modified` is in Unix seconds. Files have `size` in bytes, and `type` (MIME) if it is known. Folders have `items`, how many entries they have, if they can be read. Folders come first, then files, both by name. Hidden files are left out.
  - `reason` is `noAccess` (the phone's user has not allowed it), `notFound` or `unreadable`. The Mac reads an unknown reason as `unreadable`.
- Downloads: the phone answers each `downloadFile` with `fileStart`, `fileData` until the file is complete, and `fileEnd`. At any point, `downloadFailed` can come instead of the rest.
  - `path` follows the rules of `listFiles`, but names a file. `offset` is how many bytes the Mac has already, and 0 for a new download. `fileStart` always has the size of the whole file, and `modified` in Unix seconds. The bytes from `offset` to `size` follow, without gaps.
  - The phone sends one file after the other, in the order they were asked for. Those with `urgent` (optional, `true` if someone waits to see it) have a line of their own, next to the others. An older phone ignores it. The Mac may have 16 open requests. More, or an id that is open already, ends the session. Other messages can come between the parts.
  - The Mac continues a file only if `size` and `modified` are the same as before. Otherwise it cancels and starts over from 0.
  - `cancelDownload` has no answer. Parts that were on their way still arrive, and the Mac ignores them. The phone ignores a cancel for a file that is over.
  - `reason` is `noAccess`, `notFound`, `unreadable`, or `changed`: the file changed while it was sent, or is shorter than `offset`. The Mac reads an unknown reason as `unreadable`.
  - One `fileData` has 1 to 65,500 bytes. The envelope takes the rest of the frame.
- Albums: the phone answers each `listAlbums` with one `albums` or `filesFailed` that has the same `id`. `listFiles`, `listPhotos` and `listAlbums` count their ids together. Pages work as for files.
  - In a `PhotoAlbum`, `id` has 1 to 4096 bytes, and only the phone knows what it means. `name` follows the rules of a file name. `kind` is `recents` (all photos), `camera`, `favorites`, `screenshots` or `folder`. The Mac reads an unknown kind as `folder`. `cover` is the newest `Photo`, and missing if there is none.
  - The phone decides which albums there are, what is in them and their order. A photo can be in several.
  - A phone app that doesn't know `listAlbums` ends the session when it is asked, so update the phone first.
- Photos: the phone answers each `listPhotos` with one `photos` or `filesFailed` that has the same `id`.
  - `album` is the `id` of an album, or missing for all photos. An album that is gone has no photos, which is not a failure. The newest photo comes first. Pages work as for files.
  - In a `Photo`, `id` has 1 to 64 bytes, and only the phone knows what it means. `path` follows the rules of `listFiles`, has at most 4096 bytes, and names a file: the whole photo is a normal `downloadFile`. `taken` is in Unix seconds, from 0 to 253402300799. `width` and `height` are 1 to 100,000 pixels, as the photo is shown. `type`, `width` and `height` can be missing.
  - The phone answers each `loadThumbnail` with one `thumbnail`, in any order. It is about 480 pixels long, at most 1024, at most 65,500 bytes, and empty if there is none.
  - The Mac may have 16 open requests for thumbnails. One more ends the session.
- Notifications: `docs/notifications-plan.md` §4 has the limits of a `PhoneNotification` and the reasons.
  - They come with the topic `notifications`. The Mac sends `23` to `25` and `27` only after a `notificationSync`: a phone app that doesn't know them would end the session.
  - `notificationSync` replaces the list, and is followed by a `notificationPosted` for each id. After that, the phone sends only differences, and each notification at most once per second.
  - The notification `id` is 32 hex characters of a hash of Android's key. `revision` is 16 hex characters of a hash of everything else except `alerts`, which the phone makes from the fields and not from the encoded message. `actions[].id` is the action's position in the notification. The Mac doesn't show an action of an unknown `kind`.
  - Images are PNG, at most 128 × 128 and 40,000 bytes. Their id is a hash of the content. `png` is missing if the phone has it no more.
  - The phone answers each command once. `failure` is `noAccess`, `gone`, `changed`, `locked` or `failed`, and missing if it worked. An unknown one reads as `failed`. "Worked" means that the app on the phone has it, not that a message was delivered.
  - A changed notification gives `changed`, so that nobody presses a button they did not see. A reply still goes through if the conversation is the same.
  - The Mac may have 16 open requests, commands and images together. One more ends the session, and so does a command outside the contract.
- Texts are SMS only: no MMS, no RCS and no group chats.
  - They come with the topic `texts`. The phone sends `textsChanged` at once, and again after each change, at most every 500 ms. The Mac sends `2F`, `31`, `33`, `35` and `38` only after it: a phone app that doesn't know them would end the session.
  - The phone answers each `listConversations`, `listTexts` and `listContacts` with its list or `filesFailed`, with the same `id`. The ids are counted together with those of files, photos and albums. Pages work as for files. The newest conversation and text come first, contacts come by name. A conversation that is gone has no texts, which is not a failure.
  - `query` (optional, 1 to 100 characters) finds names, numbers and, for conversations, texts.
  - A `Conversation` has 1 to 20 recipients. `text` is the newest one, in a search the newest that was found. `canReply` is false for several recipients and for senders without a number.
  - In a `TextMessage`, `time` is in Unix seconds, from 0 to 253402300799. `state` is `sending` or `failed`, and missing if it arrived or was sent. An unknown one reads as missing.
  - Ids have 1 to 64 bytes, and only the phone knows what they mean. Names, numbers and types have 1 to 100 characters, a text at most 4,000. All counts are Unicode scalars.
  - `to` is 3 to 20 digits, which can start with `+`. A text to send has 1 to 1,600 characters and is not blank.
  - The phone sends one text after the other. `failure` is `noAccess`, `noService`, `failed` or `unconfirmed`, and missing if the mobile network took it, which doesn't mean that it arrived. An unknown one reads as `failed`. `conversation` is missing if the phone doesn't know it.
  - `unconfirmed` means that it may have been sent. The phone gives up after 40 s and the Mac after 60 s, and neither sends it again by itself.
  - `markRead` means that the Mac's user has seen a conversation up to `text`, which is the `id` of a text. It has no answer, but `textsChanged` follows if it changed something. The phone remembers it, also after a restart, and leaves those texts out of `unread`. It never goes back to an older text. An id of 0 or more than 64 bytes ends the session.
  - `markRead` came after the other messages for texts. A phone app that doesn't know it ends the session when an unread conversation is opened, so update the phone first.
  - The Mac may have 16 open `sendText`. One more, or one outside the contract, ends the session.
- Mirroring: the Mac shows the phone's screen. There is no sound.
  - It comes with the topic `mirroring`. The phone sends `mirrorReady` once. The Mac sends `3A`, `3B` and `3E` only after it: a phone app that doesn't know them would end the session.
  - `startMirror` has an `id` that the Mac counts up. The phone asks its user each time, which can take a minute. A new `startMirror` replaces the last one. `stopMirror` has no answer.
  - `mirrorVideo` comes before the first frame, and again whenever the video starts over, for example after the phone was turned. The frame after it is a key frame. `width` and `height` are even, 16 to 8192. `parameters` are the H.264 parameter sets with start codes, at most 4,096 bytes. `corner_radius` and at most 4 `cutouts` (cameras) are in pixels of the video.
  - A `mirrorFrame` is one H.264 frame with start codes, or a part of it with `more`: 1 to 65,000 bytes for each part, at most 8,000,000 for the frame. `number` counts whole frames from 1 without gaps, also after the video started over.
  - The Mac answers each whole frame with `mirrorFrameReceived`. The phone has at most 8 without an answer. With `needs_key`, this Mac couldn't show the frame, and the phone starts the video over.
  - `mirrorEnded` has a reason: `declined`, `noAnswer`, `cannotAsk`, `busy` (another Mac shows it), `stopped` or `failed`. An unknown one reads as `failed`.
  - Messages about an older `id` are ignored. For the current one, anything outside these rules ends the session.
- Control: the Mac's user uses the phone on the screen that the Mac shows.
  - It comes with the topic `control`. The phone sends `controlState` at once and after each change. Without the phone user's permission, `access` is false. The Mac sends `41` to `43` only after `access` was true: a phone app that doesn't know them would end the session.
  - None of the three has an answer. `id` is that of the `startMirror`. The phone ignores them for any other screen, and for one that it doesn't show now.
  - `touchScreen` is one finger: `PHASE_DOWN`, any number of `PHASE_MOVE`, then `PHASE_UP`. `x` and `y` are pixels of the video, and inside it. `width` and `height` are the size of the video that the Mac's user saw: if the phone was turned meanwhile, it lifts the finger. `time` is in milliseconds from any start, not negative.
  - `pressKey`: an unknown key is ignored. `KEY_POWER` turns the screen off or on, and `KEY_POWER_MENU` opens Android's own menu, where the phone can be switched off: no app can do that by itself.
  - `typeText` has 1 to 1,000 UTF-16 units, and no control characters but new lines and tabs. It goes to the text field with the cursor.
  - A touch or text outside these rules ends the session, and so do more than 1,024 that wait on the phone.
- Calls: the sound of a call stays on the phone and its headset, because Android gives it to no app.
  - They come with the topic `calls`. The phone sends `callState` at once and after each change. Without the phone user's permission, `access` is false and the rest is empty. The Mac sends `45` and `47` to `49` only after it: a phone app that doesn't know them would end the session. It may also send `33` then, without `textsChanged`.
  - `calls` has at most 8, the oldest first. `number` and `name` have 1 to 100 characters, and `number` is missing if the caller hides it. An unknown `state` reads as active.
  - `seconds` is how long ago a call was answered, because the clocks of both devices differ. It is missing if the phone can't tell, which is normal for outgoing calls without `audio_access`.
  - `actions` is what the phone can do with the call now. The Mac shows only those.
  - `history` is another number after each change of the history or the contacts. The Mac then asks again for what it shows.
  - `audio_access` says whether the phone lets Orbynx mute calls and choose their microphone. `audio` is missing without it, and without a call. It has at most 16 devices.
  - The phone answers each `listCalls` with one `calls` or `filesFailed`. The ids are counted together with those of the other lists, and pages work as for files. `query` finds names and numbers. An unknown `kind` reads as incoming.
  - The phone answers `placeCall`, `controlCall` and `changeCallAudio` with one `callResult` each. `failure` is `noAccess`, `gone` or `failed`, and missing if the phone accepted it. What came of it follows in a `callState`. `to` follows the rule of `sendText`.
  - Declining with a text has no message of its own: it is `controlCall` and then `sendText`.
  - The Mac may have 16 open commands. One more, or one outside the contract, ends the session.
- Clipboard: the text that is copied on the phone. Nothing goes from the Mac to the phone's clipboard.
  - It comes with the topic `clipboard`. The phone sends `clipboardState` at once and after each change. Without the phone user's permission, `access` is false and no text comes.
  - A Mac whose user turned it off subscribes without the topic. Then the phone doesn't read its clipboard at all.
  - `clipboardText` is the last copied text, sent at once, and then each new one. `id` is the same for the same copy, also after a lost connection, and differs for a new copy of the same text. So the Mac ignores an `id` that it has already.
  - `seconds` is how long ago it was copied, because the clocks of both devices differ.
  - `text` has 1 to 65,000 bytes and is not blank. A longer one comes empty with `too_long`.
  - The phone leaves out blank text, everything that isn't text or a web link, and what an app marked as sensitive.
- Computer: the phone's user sees how this Mac is doing, and gets files from it.
  - It comes with the topic `computer`. The phone sends `watchComputer` at once, and again when its user opens or leaves a page that shows this Mac (`live`). A new one replaces the last one. An older phone app ignores the topic, and then this Mac sends nothing.
  - The Mac answers with `computerState`, and sends another when it changed: at most every 3 seconds while `live`, and otherwise only if the battery or what is shared changed.
  - If the Mac's user doesn't share it, `access` is false, and everything but `shares_files` is missing. `shares_files` says whether any folder is shared.
  - `storage_free` and `memory_used` are at most the size. All sizes are bytes, and 0 if they are unknown. `processor_load` is 0 to 100, and missing if it's unknown. `battery` follows its own rules, and is missing for a Mac without one. `processor` and `product` have at most 100 characters and no control characters.
  - After the first `computerState`, the phone may send `listFiles`, `downloadFile` and `cancelDownload`. The rules under "Files" and "Downloads" then hold with the roles changed, with these differences: the top has the shared folders, each with a name of its own. `noAccess` means that no folder is shared, and `notFound` also that this one no longer is. The Mac ignores `urgent`.
  - Each device counts the ids of its own requests, so the same id can be open in both directions.
- Offers: the Mac sends files that the phone didn't ask for. It offers them, and the phone collects them with the messages for downloads.
  - They come with the topic `offers`. The phone sends `offerReady` once. The Mac sends `50` and `52` only after it: a phone app that doesn't know them would end the session.
  - `offerFiles`: `id` is random and greater than 0. `files` is 1 to 100,000, without folders, and `size` is the sum of their bytes. `title` has 1 to 255 bytes, such as the name of the first file. The Mac has one open offer at most.
  - The phone then sends `downloadFile` with `offered`: the `id` of the offer, and `number` from 1 to `files`. `path` is empty then. It may ask in any order, and for any of them again. The rules under "Downloads" hold, also for `offset`, `cancelDownload` and 16 open requests. These have a line of their own, next to the shared files.
  - `fileStart` then also has `path`, and `type` (MIME) if it is known. `path` has 1 to 4096 bytes, with `/` after each folder, such as `Trip/IMG_1.jpg`. It is untrusted: the phone must make a safe name of each part, and never leave its folder. No two files of an offer have the same one, but they can differ only in case.
  - The size of a file can differ from what was offered: `fileStart` counts. A file that can't be read gives `downloadFailed`. The phone leaves it out and counts it in `skipped`. After `changed`, it asks again from 0.
  - `offerEnded` ends the offer once the phone saved everything: `complete`, `declined` (its user doesn't want them), `stopped` (its user stopped it later), `noSpace` or `failed`. An unknown reason reads as `failed`. The Mac takes only this as the end, never that the last byte was sent.
  - After a lost connection, the Mac sends the same offer with the same `id`. The phone goes on where it was and doesn't ask its user again. If the offer is over already, it repeats `offerEnded`. So it must remember the last one.
  - `withdrawOffer` has no answer. The phone keeps the files that are complete, and deletes the rest. A request that was on its way gives `downloadFailed` with `notFound`.
  - A `number` outside the offer, a negative `offset` or a negative `skipped` ends the session.
  - The phone takes the files without a question, because this Mac is linked. Its user can turn on a question there.
  - The other way round, the phone offers and this Mac collects, with the same messages and rules. The topic `phoneOffers` is for that: nothing answers it, it only says that this Mac takes files. The phone sends no `offerFiles` without it, because an older Mac would end the session. Offers in both directions don't affect each other.
- `01` to `06` are for pairing, `10` to `52` for a session with a linked device. Each group is refused in the other place. This Mac opens the session and the phone answers: `docs/reconnect-plan.md` shows the order.
- Unknown fields inside a message are ignored, and an unknown reason of `pairReject` reads as `refused`. A malformed `PeerMessage`, or one without a field that the receiver knows, closes the connection.
- `protoc` makes the vectors (`../orbynx-shared/vectors`), so that neither app checks itself. Both have a copy: `PeerMessageVectors`.

Secure channel invariants:
- A finished handshake proves which key the peer holds. It does not make that key trusted: the caller checks `remotePublicKey`.
- Any error closes the connection: a failed handshake, an altered or replayed message, an unexpected message, a timeout.
- One task sends and one task receives at a time. Noise numbers its messages, so they must leave in the order they were encrypted.
- `DeviceDescription` is untrusted. Decoding checks only its shape.

Contract Android must match (discovery). The phone announces itself and the Mac searches, never the other way round:

- Bonjour (mDNS) service type `_orbynx._tcp`, in the `local` domain, with no TXT record. It is also in `Info.plist`.
- The instance name is the first 16 characters of the identity fingerprint. Vector: 32 zero bytes give `66687aadf862bd77` (`DeviceDiscoveryTests.namesFollowTheContract`).
- Bonjour adds ` (2)` to a name that is taken. Compare only the first 16 characters; the rest must be empty or start with ` (`.
- The advertised port must accept TCP connections. One that sends nothing is only a check: close it quietly.

Networking invariants:
- Everything received is untrusted. The header is checked before the payload is read, so a peer can never make us buffer more than 65535 bytes. A bad header closes the connection, because the stream cannot be resynchronised.
- `receive(timeout:)` applies the deadline to the whole frame, so a peer cannot hold a connection open by trickling bytes. A timeout closes the connection.
- Cancelling the task that waits in `start`, `send` or `receive` closes the connection. A closed connection or stopped listener is never reused: make a new one.
- Only one task calls `receive` at a time. Each `send` is one write, so concurrent sends never interleave frames.
- `TCPListener` uses `acceptLocalOnly` by default: peers outside the local link (through a router or VPN) are refused. Tests turn it off to use loopback.
- The app needs `com.apple.security.network.server` (listening) and `com.apple.security.network.client` (outbound connections; tests connect over loopback) in `orbynx-mac.entitlements`, and `NSLocalNetworkUsageDescription` (`INFOPLIST_KEY_` in the project). Without the entitlements, sandboxed `NWListener`/`NWConnection` calls fail with `EPERM`.
- Tests use `TCPListener(port: 0, localLinkOnly: false)` and `PairingListener(port: 0, localLinkOnly: false, ...)`.

### Pairing (`orbynx-mac/Features/Pairing/`)

| File | Responsibility |
|---|---|
| `PairingState.swift` | The state machine and its legal transitions. |
| `PairingSession.swift` | A single-use session (id, created/expires, endpoint, this Mac's public key, remote fields, verification code). It holds no secret. Also and `PairingEndpoint`, which validates host and port. |
| `PairingSessionManager.swift` | The session validator: creates and tracks sessions, enforces id, time, single use and transitions, and validates remote input. |
| `PairingService.swift` | The flow coordinator (`@Observable`, MainActor). It is the **only** entry point for the UI and the network layer. Stores the device in `TrustedDeviceStore` once both users approved. |
| `PairingError.swift` | Pairing errors. |
| `PairingPayload.swift` | The QR payload of a session: encodes it as an `orbynx://pair` URI, and decodes/validates one (pins the format in tests). |
| `PairingExchange.swift` | The Mac's side of pairing on one connection: Noise handshake, `PeerMessage`s, and `PairingService` for every decision. |
| `PairingListener.swift` | The TCP listener for pairing (`@Observable`, MainActor), on `TCPListener`. Runs only while Link New Device is open. Accepts one device at a time and hands the connection to `handle` (`PairingExchange.run`). |
| `LinkDeviceView.swift` | "Link New Device" screen: starts `PairingListener`, then a session through `PairingService` whose QR code carries the listener's port. Shows the QR code and countdown, then the phone's name and six digits with Codes Match and They Don't Match, then the linked, expired or error state. Cancels the session and stops the listener when it leaves the screen. |

State machine:

```
waitingForDevice → exchangingKeys → verifying → approved → paired
any non-completed state → expired | failed
paired, expired, failed = completed (terminal; never reusable)
```

Service API:
- `startPairing(endpoint:)` puts the session in `waitingForDevice`, ready for the QR code.
- `PairingService(deviceStore:localPublicKey:)`: the service needs the trusted-device store and this Mac's identity key. `AppServices` loads both first, and offers no pairing if either fails.
- `handleIncomingPairing(sessionId:remoteDeviceId:remotePublicKey:remoteDetails:verificationCode:)` validates the input, checks the device against the store (`checkCanTrust`) and moves the session to `verifying`. The key must be the one proven by the handshake, never one read from a message.
- `approvePairing(sessionId:)` records that this Mac's user approved: `approved`. Nothing is stored yet. `confirmFromPhone(sessionId:)` records that the phone's user did, in any order.
- `completePairing(sessionId:)` is for when the phone has stored this Mac. It needs both approvals, checks the time, adds the device to the store, then moves the session to `paired`.
- `failPairing(sessionId:reason:)` ends the session when the connection does. `rejectReason(for:)` is what to tell the phone.
- `rejectPairing(sessionId:)` moves it to `failed(.rejectedByUser)`.
- `cancelPairing()` returns to idle.

Contract Android must match (QR payload, version 2):

```
orbynx://pair?v=2&sid=<uuid>&host=<host>&port=<port>&pk=<key>&exp=<unix>
```

- `sid`: lowercase canonical UUID. `port`: decimal 1–65535, no leading zeros. `exp`: whole Unix seconds, rounded down.
- `host`: UTF-8 bytes outside `[A-Za-z0-9-._~]` percent-encoded as uppercase `%XX`. Decoders reject other escapes.
- `pk`: this Mac's 32-byte raw X25519 **long-term identity** key, base64url without padding (43 chars). Noise XK needs it before connecting. Version 1 carried a temporary key and is refused.
- Written in that order. Decoders accept any order, reject a missing or repeated parameter, and ignore unknown ones. A meaning change needs a new `v`.
- Golden vector: `PairingPayloadTests.golden`. Android must encode and decode it identically.
- The QR code uses error correction Q (`QRCodeMatrix`).

Invariants:
- A session is valid only while `expiresAt - now > 0`, by this Mac's clock. The time is checked when a phone names the session, when the user approves, and in `complete` before anything is stored. An expired session throws `sessionExpired` and stores nothing.
- When a phone arrives in time, `expiresAt` moves to at least 60 s from then (`approvalTime`), once, so users can compare the codes. The expiry timer must be scheduled again.
- One session at a time: `startPairing` cancels the previous one. Requests and approvals for any session other than the current one throw `sessionNotFound`.
- Finished sessions are removed from the manager, so a replayed message gets `sessionNotFound`.
- The default TTL is 120 s. Expiry is applied whenever a session is read, and a timer also moves the UI to `expired` on time. Tests inject a fake clock through `waitUntil` and `now`.
- Sessions hold no secret. Noise keeps the keys of the encrypted connection.
- Remote input is untrusted. The device id must be ASCII `[A-Za-z0-9-_.]` and at most 128 characters (`DeviceIdentifier`). The public key must pass `DeviceIdentity.isValidPublicKey` and must not be our own. Invalid input fails the session for good.
- Don't call `PairingSessionManager` from views or networking. Go through `PairingService`.
- `remotePublicKey` is the remote device's **long-term X25519 identity key**, proven by the Noise handshake and pinned in the store.
- A session is never `paired` without a stored device. The device is stored first; if the store refuses or fails, the session fails with `trustedDeviceStore(...)`. The time is not checked again after storing.
- A device linked with another key, or whose key is linked under another id, fails in `handleIncomingPairing`, before the user is asked. Pairing it again needs a revoke first. A linked device with an unchanged id and key may link again.
- `remoteDetails` (`DeviceDetails`) is untrusted. Invalid details fail the session with `invalidRemoteDeviceDetails`.

Listener invariants:
- The QR code is shown only after `PairingListener.start()` returns, so its endpoint already accepts connections. The port in the QR code is the bound port; `PairingListener.defaultPort` (47000) is fixed for now so a test client can hard-code it.
- The listener runs only while Link New Device is on screen. Leaving it, or Back, calls `stop()`, which also closes the open connection.
- One connection at a time: others are closed as soon as they arrive. The connection closes when `handle` returns or throws.
- `start()` is idempotent while starting or listening. `stop()` during a start abandons it (`connectionClosed`). If the listener dies, `status` becomes `failed` and the Link screen offers Try Again, which starts a new one.
- Never log message contents. `connectedPeer` is a display address, not an identity.

Exchange invariants:
- Order: handshake, `pairRequest`, `pairDetails`, then `pairConfirm` and this Mac's approval in any order, `pairAccept`, `pairStored`. The phone stores first. If `pairStored` is lost, only the phone trusts, and scanning a new code repairs it.
- `pairAccept` is sent only while the session is `isApprovedByBoth`. After it, the phone stores this Mac, so never send it for an expired session.
- The exchange follows `PairingService.currentSession` and ends when that session does, for any reason. So a phone never keeps the only connection after New Code, a decline or expiry.
- If the phone declines, disconnects or breaks the protocol, the session fails at once (`declinedOnPhone`, `connectionLost`).
- The pinned key is `SecureChannel.remotePublicKey`. No message carries a key.
- Each handshake message and the request must arrive within 10 s.

Not implemented yet:
- The QR host is the Mac's first active IPv4 address (`LocalNetworkAddress`). Pairing does not use discovery.

### Devices (`orbynx-mac/Features/Devices/`)

| File | Responsibility |
|---|---|
| `Storage/TrustedDevice.swift` | SwiftData `@Model` of a trusted device: id, name, model, OS, kind, 32-byte public key, fingerprint, paired and last-connected times. |
| `Storage/DeviceDetails.swift` | Name, model, OS and kind a device reports about itself, and their validation. |
| `Storage/TrustedDeviceStore.swift` | The trusted-device store (`@Observable`, MainActor): check for conflicts, add, look up, authenticate a reconnection against the pinned key, record a connection, revoke. The **only** code that touches `TrustedDevice`. Only `PairingService` adds devices. |
| `Storage/TrustedDeviceStoreError.swift` | Store errors. |
| `ThisMac.swift` | `DeviceDescription.thisMac()`: what phones are told about this Mac. The id is random, kept in user defaults under `orbynx.installation-id`. |
| `LinkedDevice.swift` | Read-only UI snapshot of a trusted device, plus its live status, when it was last seen, and its last battery status and screen time. |
| `Session/DeviceDiscovery.swift` | Finds where linked phones are with Bonjour (`@Observable`, MainActor): `endpoints(of:)`. |
| `Session/DeviceSession.swift` | One open, encrypted session with a linked phone: `open`, `run`, `subscribe`, `files`, `albums`, `photos`, `thumbnail`, `conversations`, `texts`, `contacts`, `markRead`, `send`, `download`, `perform`, `picture`, `mirror`, `control`, `calls`, `placeCall`, `control(call:)`, `setCallMuted`, `useCallDevice`, `unlink`. Hands every validated `Report` to `run`'s `onReport`. |
| `Session/FileListError.swift` | Why a folder could not be listed. |
| `Session/Outbox.swift` | What waits to be sent in one session, in its order. |
| `Session/PhoneRequests.swift` | Answers what a phone asks this Mac for in one session: its state, folders and files. `MacSharing` is what it may have, which `AppServices` fills from Sharing. |
| `Session/FileLine.swift` | Sends one file after the other for a phone that asked. For the shared files and for an offer, each with a line of its own. |
| `Session/FileOffers.swift` | The offer that is open in one session: answers the requests for its files, and says how it ended. `OfferedFiles` is what is offered. |
| `Session/OfferEnd.swift` | Why an offer is over. |
| `Session/FileTransfers.swift` | The files on their way in one session, and `FileReceiver`, which takes their content. Checks that each gets exactly the announced bytes. |
| `Session/FileTransferError.swift` | Why a file could not be downloaded. |
| `Session/ScreenStream.swift` | The screen that a phone shows in one session, and `ScreenReceiver`, which takes its frames. Puts large frames together, checks their order and answers each. |
| `Session/MirrorEnd.swift` | Why a phone doesn't show its screen, or no longer. |
| `Session/TextSendError.swift` | Why a text was not sent, and whether that is certain. |
| `Session/CallError.swift` | Why a command for a call did not work. |
| `Session/PhoneLine.swift` | The calls that one phone has now (`@Observable`, MainActor), and what the user does with them: `place`, `perform`, `decline(saying:)`, `setMuted`, `use`. Also what is on its way, and a notice if something failed. |
| `Session/NotificationInbox.swift` | The notifications of one phone (`@Observable`, MainActor): the list, pictures, drafts, what is happening to each, and `clear`, `undoClear`, `press`, `reply`, `snooze`. |
| `Session/NotificationPicture.swift` | Decodes a picture from a phone safely, and finds the main color of an icon. |
| `Session/NotificationActionError.swift` | Why a command did not work. |
| `Session/DeviceConnections.swift` | Keeps a session open with every linked phone that is on the network (`@Observable`, MainActor). The **only** source of a device's status and reports. `unlink` is how the UI removes a device, `refresh` asks for new reports, `files` for one page of a folder, `albums`, `photos` and `thumbnail` for the photos, `download` for a file, `textsState`, `conversations`, `texts`, `contacts`, `markRead` and `send` for the texts, `canMirror` and `mirror` for the screen, `allowsControl` and `control` for using it, `inbox(of:)` for the notifications, `line(of:)` and `calls` for the calls, `canOffer` and `offer` for files that this Mac sends, and `sharesClipboard`, `wantsClipboard`, `onCopy` and `onDisconnect` for the clipboard. |
| `DevicesView.swift` | The first screen: a card for each linked device, and Link New Device. Also `DeviceTile`, and `NoDevicesView`, shown while no device is linked. |
| `StatusDot.swift` | The title and color of a status, and its dot. |
| `BatteryGlyph.swift` | The words and color for a `BatteryStatus`, and its small icon for the list and the sidebar. |

`AppServices` opens the store with `TrustedDeviceStore.openDefault()`, and builds `PairingService`, `DeviceDiscovery` and `DeviceConnections` on it. `RootView` passes `connections.devices` to `HomeView`.

Store invariants:
- Views get `LinkedDevice` value snapshots, never `TrustedDevice` objects, so UI code cannot change a pinned identity. `devices` (most recently paired first) is reloaded after every write.
- A device id stored with one public key and presented with another throws `identityChanged`, both in `addTrustedDevice` and in `authenticate`. A key already stored under another id throws `identityInUse`. To re-establish trust, revoke and pair again. The same id with the same key may link again, which updates only its name, model and OS.
- Uniqueness is checked by the store, not with `@Attribute(.unique)`, because SwiftData resolves a unique conflict by overwriting the row, which would silently replace the pinned key.
- Input is validated before any write: `DeviceIdentifier` for the id, exactly 32 bytes for the key, and name, model and OS trimmed to 1–100 characters with no control characters. The fingerprint is computed from the key, never taken from the caller.
- The store holds public data only. It is local: `cloudKitDatabase: .none`, file `Application Support/TrustedDevices.store`. Writes use a context with autosave off and roll back on a failed save.
- `LinkedDevice.Kind` raw values are stored, so never rename one. An unknown stored value reads as `.phone`.
- Tests use `makeContainer(inMemory: true)` or a temporary `url`, and inject `now`.

Discovery invariants:
- Being listed is a hint, never trust. Anyone can advertise a linked device's name; the handshake proves who answers.
- Names of devices that are not linked are ignored and never contacted. At most 4 services with one name are.
- `run()` follows the store and does nothing while no device is linked, so macOS does not ask for network access before it is needed.
- This Mac never announces itself. Phones do not look for Macs.
- Unit tests use `servicesChanged(to:)`, never real Bonjour.

Connection invariants:
- `connected` means that a session is open: the phone proved the pinned key, and its id and kind match the stored ones. `connecting` is shown only for the first attempt after a phone appeared. `removed` means that the phone sent `notLinked`.
- `hello` goes to one channel only, the first with a finished handshake. The phone keeps one session for each Mac, so a second greeting would end the first.
- An open session outlives its Bonjour entry. It ends when the phone closes it, after 25 s of silence, or when `run()` is cancelled.
- After a failure the next try is 20 s later, after a session that worked 1 s later, and at once when the endpoints change. After `notLinked` there is no next try until the endpoints change or `linked(_:)` is called, which `RootView` does after pairing.
- Always remove a device with `DeviceConnections.unlink`, not `TrustedDeviceStore.revoke`: it tells the phone. It never cancels a running attempt, so that one can tell the phone too.
- Only `recordConnection` changes a stored name, model or system, and it validates them. It never changes the kind or the key.
- Tests use `FakePhone`, which answers with the real Noise library over loopback.

Report invariants:
- `DeviceConnections` subscribes to `Subscribe.allTopics` when a session opens, without the clipboard if the user turned that off. The phone then publishes by itself.
- Reports are validated (`isValid`) before they reach the UI. An invalid one ends the session.
- Reports stay in memory only, also after the phone left, and `unlink` forgets them. Never save or log them: screen time is private.

File request invariants:
- Each request ends: with its answer, after 15 s, or with the session. An answer that nobody waits for is ignored.
- An answer outside the contract ends the session, like a report.

Phone request invariants:
- They are answered off the main actor, one folder and one file at a time, so that a slow disk never holds up the heartbeat.
- At most 4 parts of a file wait to be sent, whatever the speed of the network. Otherwise a slow one would fill the memory.
- A phone with 16 open files that asks for one more, or uses an id twice, ends the session. A cancelled file stops between two parts.
- This Mac's state is only read while a phone wants it.

Offer invariants:
- `offer` returns only when the offer is over, and cancelling it withdraws the offer. A lost connection is `disconnected`: the caller offers the same files again.
- Only files of the open offer can be read, by their number. After the end of an offer, a file on its way stops between two parts.
- A phone that never sent `offerReady` in this session is never asked.
- `FileOffers` is only about what this Mac offers. A phone's offer is a report (`onOffer`), and `collect` loads its files through `FileTransfers`, like any download. A file without a valid `path` ends the session.

Thumbnail invariants:
- At most 8 are open at the phone, the others wait here. One that is cancelled while it waits is never asked for, so fast scrolling costs nothing. One that was asked for counts until the phone answers.

File transfer invariants:
- Messages are received and files are written off the main actor. While a part is written, nothing more is read, so TCP slows the phone down to the speed of the disk.
- `FileTransfers` never calls a receiver under its lock: a slow disk must not hold up a cancel on the main actor. So a receiver can get one last part after its transfer is over.
- A phone that sends more or fewer bytes than announced ends the session. A disk that fails ends only that download, and the phone is told to stop.

Screen invariants:
- Frames are received and decoded off the main actor, one after the other. A frame is answered after it was decoded, so a slow Mac slows the phone down, and nothing piles up.
- `ScreenStream` never calls a receiver under its lock, for the same reason as `FileTransfers`. So a receiver can get one last frame after its video is over.
- A frame that can't be shown never ends the session. A phone that breaks the contract does.

Notification invariants:
- An inbox is not part of `LinkedDevice`. Otherwise every notification would draw the dashboard and its charts again.
- Notifications, pictures and drafts stay in memory only, are never logged, and are forgotten with the device. After a lost connection, the last list stays, without actions.
- Clearing hides at once. The phone is told 4 seconds later, unless the user takes it back: Android can't undo it. What was not cleared after all comes back.
- `perform` and `picture` together never have more than 16 open requests, the others wait. A request that nobody waits for any more still counts until the phone answers, because the phone counts it too.

Text invariants:
- `textsState` is `nil` until the phone sent `textsChanged` in this session. Nothing about texts is asked before that. Its `revision` differs after each change.
- It is not part of `LinkedDevice`, for the same reason as the notifications.
- A text without an answer is `unconfirmed`, never "not sent": otherwise the user would send it twice. It still counts as open at the phone.

Call invariants:
- A line is not part of `LinkedDevice`, for the same reason as the notifications. It is always the same one, until the device is removed.
- After a lost connection, its calls are gone from this Mac: nobody knows whether they go on.
- A call that the user makes is shown at once, until the phone reports one, or for 10 seconds. Android can ask on the phone which SIM card to use.
- A text goes to the caller only after the phone declined, or if the caller gave up meanwhile. Never while it still rings.
- The start of a call is kept if the phone's next message differs by less than 3 seconds. Otherwise the timer would jump.
- Names and numbers stay in memory only, and are never logged.

Not implemented yet:
- Renaming a device.

### Dashboard (`orbynx-mac/Features/Dashboard/`)

| File | Responsibility |
|---|---|
| `DashboardView.swift` | The Dashboard page of one device: notices, hero, screen time, and the question before removing it. |
| `DeviceHero.swift` | The device's details, its battery, Refresh and Remove Device. |
| `BatteryOrbit.swift` | The battery in the hero. |
| `ScreenTimeSection.swift` | The day picker, the most used apps, and why there is no screen time. |
| `ScreenTimeCharts.swift` | The week and the hours of one day, with Swift Charts. `DurationScale` picks round marks. |

### Files (`orbynx-mac/Features/Files/`)

| File | Responsibility |
|---|---|
| `FilesView.swift` | The Files page of one device: header with the downloads button, breadcrumbs, the folder, the selection bar. |
| `FileBrowser.swift` | The model (`@Observable`, MainActor): where the user is (`path`), the folder being shown (`listing`), its pages, the folders above it, and the selection. |
| `FileGrid.swift` | The cards of a folder, or why there are none. Loads the next page when its end comes into view. |
| `FileCard.swift` | One file or folder: open, select, info. |
| `FileInfoView.swift`, `FileText.swift` | The details of an entry, and their words. |
| `FileIcon.swift`, `FileCategory.swift` | The drawn icons, and which type a file has. |
| `SelectionBar.swift` | The number and size of the selection, Download, and the menu for the download folder. |
| `DownloadLocation.swift` | Where downloads are saved: `~/orbynx/downloads`, or a folder the user picked, kept as a bookmark in user defaults (`orbynx.download-location`). |
| `Downloads/DownloadManager.swift` | Every download since the app was opened (`@Observable`, MainActor), from all phones: `start`, `pause`, `resume`, `cancel`, `remove`, `clear`, `open`, `reveal`. Decides which ones run. `AppServices` owns the only one. |
| `Downloads/Download.swift` | One file, or one folder with everything in it: its state, progress and speed, and how it is loaded. Also `DownloadSource`, what it needs from the phones. |
| `Downloads/FileWriter.swift` | Writes one file for one attempt. `FilePart` is what the next attempt needs. |
| `Downloads/PartialItem.swift` | The unfinished file or folder on the disk, access to its folder, and `LocalName`, which makes safe and free names. |
| `Downloads/DownloadsButton.swift`, `Downloads/DownloadsView.swift`, `Downloads/DownloadText.swift` | The button with its progress ring (⇧⌘J), the list in its popover, and their words. A click on a finished download opens it, and one on its icon shows it in Finder. |

Invariants:
- Names and paths are private: they stay in memory, are never logged, and are forgotten with the device.
- Show `displayName`, but send `name` back. `FileEntry.id` is the bytes of the name, because Swift takes two spellings of "é" for the same text and Android for two files.
- `HomeView` keeps one `FileBrowser` for each device, so that the page opens where the user left it.
- `path` changes at the click, and `listing` once the files are here, so that a page never slides in empty. After 350 ms without an answer, it shows that it is loading.
- Going back shows the folder as it was at once, and asks the phone again. If nothing changed, its loaded pages stay, otherwise as many are loaded again. It opens where the user had scrolled to. Only the folders above the current one are remembered.
- After `disconnected`, the folder is not loaded again by itself. A phone app without files ends the session when it is asked, and that would never stop.
- A selection belongs to one folder. Select All selects only what is loaded.
- Never put `opacity` on a button that lies on another one. Partly transparent, it lets clicks through, and the mark of a folder would open it.

Download invariants:
- An unfinished download is called `<name>.orbynxdownload` and gets its real name at the end. It never replaces a file: a taken name gets a number.
- `PartialItem` deletes itself unless it is finished: after a cancel, when the device is removed and when the app quits. It survives a closed window. The list is not saved either, because names are private.
- Names come from the phone. Use `LocalName.safe` for everything that is written, and keep the phone's name for asking.
- One `FileWriter` for each attempt, so that a late part never ends up in the next one.
- At most 3 downloads run for each phone, with 4 requests for each folder. Together that must stay below `FileDownloadRequest.maxOpen`.
- After a lost connection, downloads go on by themselves. If the session ends twice without anything having arrived, they fail: a phone app that doesn't know downloads ends it each time it is asked.
- Each run of a download remembers its session (`DeviceConnections.openSessions`). It can end after the phone is back, and must not take the new session for the lost one: then it would wait forever.
- A connected phone that sends nothing for 30 s fails its downloads. That is counted in ticks, not with a clock, because a clock goes on while the Mac sleeps.
- What the user does sets the state at once, and the task ends later. So a task never changes a state that is no longer running, except to `finished`.
- A folder goes on without files that can't be read, and says how many it left out.
- The sandbox marks everything as downloaded (`com.apple.quarantine`), so Gatekeeper checks programs before they open.
- Views with wrapping text in a popover need a fixed height. Otherwise the window can try sizes forever, and the app crashes.

### Sharing (`orbynx-mac/Features/Sharing/`)

| File | Responsibility |
|---|---|
| `SharedFolders.swift` | What the user shares with their phones: folders, and whether the state of this Mac (`@Observable`, MainActor). Saved in user defaults (`orbynx.shared-folders` as bookmarks, `orbynx.shares-status`). `AppServices` owns the only one. |
| `MacFiles.swift` | Lists the shared folders in pages and reads files from them. Like `PhoneFiles` in the Android app. |
| `FileSender.swift` | Reads one file and sends it in parts. Notices when it changed. Sending uses it too. |
| `MacStatus.swift` | Battery, storage, memory, processor and names of this Mac, from the system. |

Invariants:
- No folder is shared until the user picks it. All linked phones see the same ones.
- Paths come from the network. The real path of a file must be in the shared folder, so links that lead out are refused, and so is `..`. Hidden files are left out and refused, also when a phone asks for one by name: they hold keys and passwords.
- It only reads: the bookmarks are read-only.
- What changes in the settings holds at once, also for a download that is on its way.
- If a file changed while it was sent, the last message is `changed`, never `fileEnd`.
- Never log names, paths or the state.

Not implemented yet:
- Sharing a folder with only one phone.

### Sending (`orbynx-mac/Features/Sending/`)

Files that this Mac sends to a phone, like AirDrop. The user collects them in a box and picks the phone.

| File | Responsibility |
|---|---|
| `SendBox.swift` | What the user collected, who gets it, and what is on its way (`@Observable`, MainActor): `add`, `remove`, `clear`, `pick`, `send`, `retry`, `dismiss`, `progress`. `AppServices` owns the only one. |
| `BoxFile.swift` | One file or folder in the box. Also `TemporaryCopy`, a folder for files that other apps make only for Orbynx. |
| `Sending.swift` | Files on their way to one phone (`@Observable`, MainActor): state, progress, speed, and offering them again after a lost connection. Also `OfferSource`, what it needs from the phones. |
| `OutgoingFiles.swift` | Every file in one sending with its number and path, also those in folders, and how much of each has left. |
| `FileDrop.swift` | Reads what is dragged: files, and promises of files, such as from Photos and Mail. |
| `SendBoxPanel.swift` | The window of the box: under the icon, in front of other apps, without taking the keyboard. |
| `SendBoxView.swift`, `SendingRow.swift`, `BoxThumbnail.swift`, `SendingText.swift` | What is in it, and the words. |

`ShareExtension/ShareViewController.swift` is "Orbynx" in the Share menu. It opens the files in Orbynx, which puts them in the box (`AppDelegate.application(_:open:)`). It has no window, and needs no app group: opening a file passes the access to it on. This works only because `Info.plist` says that Orbynx takes every file and folder (`CFBundleDocumentTypes`): macOS refuses it otherwise with "cannot open the specified document or URL" (-10820), but only for a sandboxed caller like the extension, so `open -a` proves nothing. `SharedFilesTests` checks the declaration.

Invariants:
- Names and paths are private: they stay in memory, are never logged, and are forgotten when Orbynx quits.
- The box needs no main window, and sending goes on while it is closed. It opens by itself only for shared files, for files dragged to the icon, and when something went wrong.
- `iconFrame` is `nil` while the icon isn't in the menu bar: the user can hide it, and macOS places it only about 0.2 s after the launch. So shared files that start Orbynx wait for it for a moment. Without an icon, the box opens in the upper right corner.
- Progress counts what left this Mac. `finished` needs the phone's `offerEnded`.
- One sending at a time for each phone. The others wait, and different phones don't wait for each other.
- After a lost connection, a sending waits for the phone and goes on. If three sessions end without anything having arrived, it fails.
- Hidden files in folders are left out, and links are not followed. What can't be read is left out, and the box says how many.
- `add` puts nothing in the box twice. The files are read only when the phone asks, so they must still be there.
- The window is higher than the box, because the box grows. Clicks beside it go to the app behind it, so draw nothing else there.

### Receiving (`orbynx-mac/Features/Receiving/`)

Files that a phone sends to this Mac.

| File | Responsibility |
|---|---|
| `ReceivedFiles.swift` | Every group of files that phones sent (`@Observable`, MainActor): `offered`, `withdrawn`, `remove`, `reveal`, `progress`. Answers the phones. `AppServices` owns the only one. |
| `IncomingFiles.swift` | One group: its state, progress and speed, and how it is loaded and saved. Also `IncomingSource`, what it needs from the phones. |
| `IncomingList.swift`, `IncomingText.swift` | The rows in the box under the menu bar icon, and the words. |

Invariants:
- A linked phone is trusted, so nobody is asked. The files go to the download folder.
- Only the phone knows the names, and says them with the first bytes. Until a file is complete it is called `From <phone>.orbynxdownload`. Every part of its path goes through `LocalName.safe`, and it never replaces a file.
- After a lost connection it keeps its parts and waits for the same offer. Those of a stopped, failed or withdrawn one are deleted, and so are all when Orbynx quits. Complete files stay.
- The last end for each phone is remembered and repeated, because the answer can get lost.
- A phone that is connected but sends nothing for 30 s is given up. That is counted in ticks, as for downloads.
- The banner for them is not about a notification of the phone, so its id starts with `@files`, which no device id does. A click shows the files in Finder.

### Settings (`orbynx-mac/Features/Settings/`)

| File | Responsibility |
|---|---|
| `SettingsView.swift` | The Settings page (⌘,): what phones get from this Mac, the download folder, the theme, what macOS allows with the way to turn on the Share menu, and the version. |
| `SettingsParts.swift` | The groups and rows it is made of. |

Settings for all devices go here. What is about one phone stays on its own page, such as the switch for its clipboard.

### Photos (`orbynx-mac/Features/Photos/`)

| File | Responsibility |
|---|---|
| `PhotosView.swift` | The Photos page of one device: header, the albums or the photos of one, selection bar, and the open photo over them. |
| `AlbumBrowser.swift` | The model of the page (`@Observable`, MainActor): the albums, which one is open (`openAlbum`, `library`), and one `PhotoLibrary` for each that was open before. |
| `PhotoLibrary.swift` | The model of one album (`@Observable`, MainActor): its pages and the selection. Also `PhotoSource`, what the page needs from the phones. |
| `PhotoPictures.swift` | The thumbnails and whole photos in memory, one for all albums of a device. |
| `AlbumGrid.swift` | The albums, each with its newest photo, its name and its number of photos. |
| `PhotoGrid.swift` | The photos of one album by month, or why there are none. |
| `PhotoStatusView.swift`, `PhotoThumbnail.swift` | What both grids share: why nothing is here yet, and a small picture that loads itself. |
| `PhotoViewer.swift` | One photo that fills the page: ← and → to move, Esc to close, ⌘S to download. |
| `ZoomableImage.swift` | Zooming and moving, with `NSScrollView`. |
| `PhotoDecoder.swift` | Decodes pictures from a phone off the main actor. Also `PhotoBuffer`, which takes a whole photo into memory. |
| `PhotoText.swift` | Months, dates, the symbols of albums and other words. |

Invariants:
- Photos, thumbnails and paths stay in memory, are never logged, and are forgotten with the device. Only a download writes to the disk.
- What a phone sends is untrusted. `PhotoDecoder` checks the type and size before it takes memory for the pixels.
- Opening a photo loads the original with `isUrgent`, so it doesn't wait for downloads. Its thumbnail is shown until then.
- `HomeView` keeps one `AlbumBrowser` for each device, so that the page opens in the album where the user left it.
- Which photos belong to an album is the phone's decision (`AlbumKey` in the Android app). The Mac never sorts by folder itself.
- Going back to the albums loads them again, because their numbers may have changed. An album that is gone is forgotten, but not while it is open.
- An album can be empty: Favorites often is, because some gallery apps keep their favorites to themselves. The page says so.
- Coming back to an album looks for new photos, and keeps as many loaded as before. The selection belongs to one album.
- The end of the list asks for each page once. So a reload that interrupts a page must load it afterwards (`wantsMore`), or the list never goes on.
- After `disconnected`, albums and photos are not asked for again by themselves, for the same reason as in Files.
- Downloads go through the only `DownloadManager`, one for each photo.

Not implemented yet:
- Videos, and downloading a whole album at once. A photo that is taken while the page is open appears after Refresh (⌘R).

### Notifications (`orbynx-mac/Features/Notifications/`)

| File | Responsibility |
|---|---|
| `NotificationsView.swift` | The Notifications page of one device: header with search (⌘F) and Clear All (⌘⌫), the list, Undo (⌘Z), the keyboard, and why there is nothing to show. |
| `NotificationRows.swift` | The rows of the list, one stack for each app, and the search. No views. |
| `NotificationCard.swift` | One notification: text or chat bubbles, buttons, snooze, clear, and its animations. |
| `ReplyField.swift` | The suggested answers and the text field. |
| `CardSwipe.swift` | Clearing with two fingers on the trackpad. |
| `AppFilterBar.swift`, `NotificationIcon.swift`, `NotificationText.swift` | The apps to choose from, their icons, and the words. |
| `BannerCenter.swift` | Which news becomes a macOS banner, when it is removed, and what its buttons do. Needs no window. Also `Banner` and the `BannerSystem` protocol, which tests replace. |
| `SystemBanners.swift` | The real `BannerSystem`, on `UserNotifications`. No other logic. |

Invariants:
- Everything in a notification is untrusted text. Show it with `Text(verbatim:)`: no Markdown, no links.
- `NotificationCard` gets values and is `Equatable`. Reading the inbox in it would draw every card again for each change.
- The list gets each key before the reply field in it. Handlers must check `isTyping`, or Return, Space and ⌘⌫ act on the list while someone writes (`NotificationKeyboardTests`).
- The ⌫ key sends U+007F. SwiftUI's `.delete` is another character and never matches it here.
- Menus and other slow parts are made only under the pointer. Frame times with 100 notifications are in the plan (§8).

Banner invariants:
- `NotificationInbox.onNews` decides what is news: what differs from the list after it was complete once, and only what the phone draws attention to. What was there when Orbynx started, after the access was turned on, or written by the phone's user is not.
- macOS saves the text of banners. So each one is removed with its notification, when the user looks at the device's page, and with the device. All are removed when Orbynx starts and quits. No pictures: they would have to be written to disk.
- More than three that came while a phone was away become one banner without text.
- No banner for the page that the user is looking at (`Navigation.watchedDeviceId`).
- A reply that fails gets a new banner that says so. The text stays in the inbox's `drafts`.
- macOS is asked for permission when a phone first shares its notifications, not at launch.

### Messages (`orbynx-mac/Features/Messages/`)

| File | Responsibility |
|---|---|
| `MessagesView.swift` | The Messages page of one device: conversations on the left, the open one on the right, the dialog, and why there is nothing to show. |
| `MessageBrowser.swift` | The model of the page (`@Observable`, MainActor): the conversations, the search, the open `ConversationThread`, and which texts the user has seen. |
| `PagedList.swift` | One long list of the phone, loaded in pages. For conversations, texts and contacts. |
| `MessageSource.swift` | What the page needs from the phones. |
| `ConversationColumn.swift`, `ContactAvatar.swift`, `MessageText.swift` | The left side with search (⌘F) and New Message (⌘N), the round pictures, and the words. |
| `Thread/ConversationThread.swift` | The model of one conversation: its texts, the draft, and what is being sent. |
| `Thread/ThreadRow.swift` | The rows of a conversation: days and bubbles. No views. |
| `Thread/ThreadView.swift`, `Thread/ThreadRowView.swift`, `Thread/MessageInput.swift` | The right side: header, bubbles, and the field to answer. |
| `NewMessage/NewMessage.swift` | The model of the dialog: who gets the text, the contacts, and sending it. |
| `NewMessage/NewMessageView.swift`, `NewMessage/FlowLayout.swift` | The dialog, and the lines of names in it. |

Invariants:
- Texts, names, numbers and drafts stay in memory, are never logged, and are forgotten with the device.
- Everything in a text comes from strangers. Show it with `Text(verbatim:)` or `MessageText.highlighted`: no Markdown, no links.
- `HomeView` keeps one `MessageBrowser` for each device, so that the page opens where the user left it.
- A text written here is an `OutgoingText` until the phone lists it. `settle` finds it by its words, and only among texts newer than those that were there. It keeps its row, so that it doesn't jump or show twice.
- Nothing is sent again by itself. In the dialog, those who got a text leave the list, so that Send never reaches them twice.
- Each person gets a text of their own. More than 20 are refused, because Android asks on the phone before an app sends many.
- Viewing a conversation marks it as read (`markSeen`), and the phone remembers it. The Mac hides the number at once (`seen`), but alone that is not enough: it forgets it when Orbynx quits. `MessageBrowserTests` checks that the phone is told.
- A text is read only if the user can see it: its conversation is open, its texts are loaded, and the window is in front. So one that arrives meanwhile stays unread.
- The phone is told once for each newest text (`told`), and again after a lost connection. Otherwise its answer, `textsChanged`, would make this go on forever.
- The phone's own SMS app still shows the texts as unread, because Android lets only that app change it.
- After `disconnected`, conversations are not loaded again by themselves, for the same reason as in Files.

Not implemented yet:
- Pictures (MMS), RCS and group chats, deleting texts, and choosing the SIM: the phone uses its default one.

### Calls (`orbynx-mac/Features/Calls/`)

| File | Responsibility |
|---|---|
| `CallsView.swift` | The Calls page of one device: header, notice, the calls that go on, and the two halves. Also why there is nothing to show. |
| `CallBrowser.swift` | The model of the page (`@Observable`, MainActor): history and contacts, and which row is open. |
| `SearchableList.swift` | A `PagedList` that can be searched and narrowed, by the phone. |
| `CallSource.swift` | What the page needs from the phones. |
| `CallHistoryPane.swift`, `CallRow.swift` | The left half with search (⌘F) and All or Missed. Its rows: days, and calls with the same person right after each other. |
| `CallContactsPane.swift` | The right half with search (⇧⌘F), which also takes a number to call. And what both halves share. |
| `CallText.swift` | The words and symbols, and the texts to decline with. |
| `Live/LiveCallCard.swift` | The calls that go on, on the page. |
| `Live/CallPanel.swift`, `Live/CallPanelView.swift` | The same in a floating panel, in the upper right corner of the screen. |
| `Live/CallControls.swift`, `Live/CallParts.swift` | What the card and the panel share: buttons, the texts to decline with, avatar, timer, notice. |
| `Live/AudioSourcePicker.swift` | The microphones and speakers of the phone next to each other, one click to switch: earpiece, speaker, wired, and each Bluetooth headset by name. |

Invariants:
- Names, numbers and searches stay in memory, are never logged, and are forgotten with the device. Show them with `Text(verbatim:)` or `MessageText.highlighted`.
- The panel is shown for a call unless the user looks at that phone's Calls page (`Navigation.watchedCallsId`). A phone that rings goes first. Hiding it is for the calls of that moment only.
- The panel needs no window, and never takes the keyboard by itself: only a click in its text field does. Its empty part lets clicks through, so keep its shadow small.
- This Mac makes no sound for a call. The phone rings.
- A missed call never shares a row with other kinds, so that it can't be overlooked.
- After `disconnected`, lists are not loaded again by themselves, for the same reason as in Files.
- Where the sound goes is always visible during a call, not in a menu, as the user asked. Without `audio_access`, the usual ones are shown, and a click explains the setup (`CallAudioHelp`) instead of doing nothing.

Not implemented yet:
- Switching the microphone and speaker on the user's phone. The buttons are there, but the phone lacks the right (see the status). The user decided on 2026-12-27 to go on with it later. Open ways: the developer option and then the script, the dialog for the companion app of a watch (which would list the Mac as one), or Orbynx as the default app for calls. Bluetooth is ruled out in the Decisions Log.
- Dialing tones during a call, merging calls, choosing the SIM card, and deleting from the history.

### Mirroring (`orbynx-mac/Features/Mirroring/`)

| File | Responsibility |
|---|---|
| `ScreenMirror.swift` | The mirroring of one phone (`@Observable`, MainActor): `state`, `shape`, `start`, `stop`, `control`. Also `ScreenMirrors`, which has one for each device. |
| `H264.swift` | Turns H.264 with start codes, as Android writes it, into what CoreMedia wants. Untrusted input. |
| `ScreenDecoder.swift` | Decodes the frames with VideoToolbox. The `ScreenReceiver` of the app. |
| `ScreenDisplay.swift` | Draws the pictures with `AVSampleBufferDisplayLayer`. |
| `ScreenShape.swift` | Size, corners and cameras of a phone's screen, and which side its buttons are on. |
| `MirroringView.swift` | The page: the phone in the middle, and next to it the controls while it is live. Pop Out and Put Back (⇧⌘P). |
| `PhoneScreen.swift` | What is on the drawn phone's screen: the video, or the way to start it. For the page and the phone's own window. |
| `MirrorRail.swift` | The controls next to the phone: the time, Stop (⌘.), Back, Home, Recent Apps and Notifications, and in its own window also Put Back and Close. |
| `PhoneWindow.swift` | A phone in a floating panel of its own: moving, size, which side the controls are on. Also `PhoneWindows`, which has the open ones. |
| `PhoneWindowLayout.swift` | The measures of that window, without AppKit. |
| `FloatingPhone.swift` | The content of that window. |
| `PhoneFrame.swift` | Draws a phone of glass and metal around a screen, with its measures (`PhoneMetrics`) and its buttons (`PhoneButtonPlace`). |
| `SideButtons.swift` | How the volume and power buttons of the drawn phone react to a press and to being held. |
| `ControlAccess.swift` | Whether this Mac can control the phone, and what to do if not. |
| `ScrollFinger.swift` | Turns scrolling into a finger that drags. |
| `StandbyScreen.swift` | What the drawn phone shows while the real one doesn't: a lock screen with Start Mirroring, the question, or what went wrong. |
| `ScreenView.swift` | The display's layer as a view, which turns the mouse and keyboard into `ControlInput`. While this Mac can't control the phone, clicks go through it. |
| `MirrorText.swift` | The words for each `MirrorEnd`. |

- Mirroring goes on while another page is open. The sidebar shows a red dot then. Closing the main window stops it (`AppServices.windowClosed`), unless the phone has its own window.
- A phone's own window stays in front of other apps. It takes the keyboard only after a click on a screen that this Mac controls, to type there. Only the handle at the top of the phone moves the window, as the user asked: dragging anywhere else is for the phone. So the handle must always stay below the menu bar. It is a transparent square around the phone, so that the phone can turn in it. Clicks beside the phone go to the app behind it, so keep its shadow small and draw nothing else there.
- Closing the phone's own window ends mirroring. Put Back goes on in the page. The user must always see it while it goes on.
- The video's layer is in one place at a time, the page or the window. The view that was there before must leave it alone.
- Dragging and resizing follow the pointer on the screen, because the window moves under the gesture. `WindowDragGesture` did not react in a test.
- What the user does with the phone is never logged: it can be a password.
- Without the permission on the phone, every click there and every button says so on the drawn screen (`ScreenMirror.explainControl`). Doing nothing looked broken to the user.
- No finger may stay down on the phone. So a view that goes away, or can't control the phone any more, lifts it first. The phone does the same when the session ends.
- A scroll puts the finger down only once it is longer than a tap can be, and away from the edges. Otherwise a tiny scroll would press something, and one at the edge would be Android's own gesture.
- ⌘ and ⌃ shortcuts stay on the Mac, apart from ⌘V, which types the clipboard's text. Esc is Back.
- Pictures are never logged or saved. After the end, the last one is removed from the layer.
- Each start has a number. What arrives from an earlier one, even its end, is ignored.
- The decoder's pictures are in a form that only the GPU reads, so never read their bytes. Convert them with VideoToolbox.
- `ScreenDisplay` uses the layer's `sampleBufferRenderer`, because the layer itself is only for the main actor. The renderer isn't `Sendable`, so a mutex makes sure that one thread at a time uses it.
- Nothing around the video uses a blur, which would cost time in every frame.

### Clipboard (`orbynx-mac/Features/Clipboard/`)

| File | Responsibility |
|---|---|
| `ClipboardSync.swift` | Puts what is copied on a phone on this Mac's clipboard, and keeps the last `limit` texts of each phone (`@Observable`, MainActor): `received`, `turn`, `history(of:)`, `place`, `remove`, `clear`. Which devices are turned off is saved in user defaults (`orbynx.clipboard-off`). `AppServices` owns the only one. |
| `Pasteboard.swift` | This Mac's clipboard, which tests replace. |
| `ClipboardStatus.swift` | Whether sync works, and if not, why. With its words. |
| `ClipboardView.swift` | The page: the status with the switch, and the history. |
| `ClipboardHistory.swift` | The newest text, and the list of the earlier ones. |

Invariants:
- It goes on without a window.
- Texts stay in memory, are never logged, and are forgotten with the device. Show them with `Text(verbatim:)`: no Markdown, no links.
- This Mac's clipboard is only written, never read: macOS asks the user before an app may read it. `changeCount` tells whether something else was copied.
- It is written with `currentHostOnly`. Otherwise macOS would send the text to the user's other Apple devices through iCloud.
- What was copied while the phone was away must not replace something newer. It is put on the clipboard if nothing else was copied here since the phone left, or if it is at most 60 seconds old. Otherwise the user can copy it on the page.
- The history has each text once: one that is copied again moves to the top. One that was too long to send is shown only until the next one.
- What the user removed must not come back when the phone sends its last text again, so `lastIds` keeps its id.

Not implemented yet:
- From the Mac to the phone, and pictures and files.

### Appearance (`orbynx-mac/Features/Appearance/`)

| File | Responsibility |
|---|---|
| `ThemeGalleryView.swift` | Theme gallery sheet: a live mini preview of every palette, the dark ones first. Choosing one applies it right away through `ThemeStore`. |

### App (`orbynx-mac/App/`)

| File | Responsibility |
|---|---|
| `../MyApp.swift` | The scene: the only window (`MainWindow`). `AppDelegate` starts the services and the menu bar icon at launch, keeps the app going without a window, opens it again from the Dock, and takes the files that the user shared with Orbynx. |
| `AppServices.swift` | Owns the single `PairingService`, `PairingListener`, `DeviceDiscovery`, `DeviceConnections`, `DownloadManager`, `ScreenMirrors`, `PhoneWindows`, `CallPanel`, `SendBox`, `SendBoxPanel`, `ReceivedFiles`, `BannerCenter`, `ClipboardSync`, `SharedFolders` and `Navigation` (`@Observable`, MainActor). All but the listener run from launch until the app quits. |
| `Navigation.swift` | Which device and page the window shows, or the settings, and whether it is in front. It outlives the window. |
| `RootView.swift` | The content of the window: splash, then `HomeView`. |
| `StatusItem.swift` | The icon in the menu bar: a click opens the send box, a right click or ⌃ click the menu, and files can be dragged to it. Shows the percentage while files are sent or received. Not a `MenuBarExtra`, which can do none of this. |
| `MenuBarView.swift` | The menu behind the icon in the menu bar: Send Files, each device with its status, battery and number of notifications, Open Orbynx, Settings, Quit. Also `MenuBarIcon`. |
| `HomeView.swift` | The sidebar, and next to it the list of devices, a page of one device, the settings, or Link New Device. Takes plain values, so it can be previewed and tested without services. Remembers the open sidebar in user defaults (`orbynx.sidebar-open`). |
| `Sidebar.swift` | The logo (opens and closes the sidebar, ⌃⌘S), Devices (⌘0), the device being shown with its battery and the list of others, its pages (⌘1 to ⌘8), the number of notifications and Settings (⌘,). Themes (⇧⌘T) are opened from there or the menu. Closed, it is a rail of icons, and the logo turns into the open icon while the pointer is over it. |
| `DevicePage.swift` | The pages of one device. A new feature gets its own `Features/<Name>/` folder and is shown by `HomeView`. |
| `SplashView.swift` | The launch animation (shortened when Reduce Motion is on). |

App invariants:
- There is one main window, a `Window` and not a `WindowGroup`: a second one would share the pages and the link screen. Only a mirrored phone, the panel for calls and the send box have windows of their own.
- Closing the window ends pairing and stops its listener (`AppServices.windowClosed`), so no phone can connect to it unseen. It also stops mirroring, except for phones in their own window. Everything else goes on.
- While a phone is connected, `AppServices` holds an activity against App Nap, which would delay the heartbeat without a window. The Mac may still sleep.
- Quitting waits at most 1 second for the banners to go.
- Tests run inside the app. `AppDelegate.isTesting` then starts no services, so that they never reach the user's phones or ask for permissions.

UI invariants:
- Opening the sidebar must never change the width of the content: `HomeView` only moves it, and the sidebar's rows keep their place. Laying out the charts in every frame made it stutter (frames of up to 68 ms, now at most 16 ms).
- Device ids and fingerprints are not shown on this Mac, as the user decided. Users compare the six digits when they link a device.

### Shared (`orbynx-mac/Shared/`)

| File | Responsibility |
|---|---|
| `Concurrency/Mutex+Dictionary.swift` | `Mutex.updateValue(forKey:ifMissing:_:)`: an atomic lookup, in-place mutation and write-back on a `Mutex<[Key: Element]>`. |
| `Concurrency/OneShotContinuation.swift` | A continuation that several callbacks may resume; only the first wins. Bridges Network framework callbacks and timeouts to one `await`. |
| `QRCode/QRCodeMatrix.swift` | Encodes text as a QR module grid (Core Image, ISO/IEC 18004), quiet zone trimmed. |
| `Validation/DeviceIdentifier.swift` | The rule for a remote device id: 1–128 ASCII characters from `[A-Za-z0-9-_.]`. Used by pairing and the trusted-device store. |
| `UI/Theme.swift` | Design tokens: the colors of the selected palette, shadows and raised surfaces, type, card style, and button styles. |
| `UI/ThemePalette.swift` | The four light palettes (Obsidian is the default, then Emerald, Sapphire and Copper), the six dark ones (Eclipse, Graphite, Midnight, Aurora, Nebula, Ember) and `ThemeStore`, which saves the choice in user defaults under `orbynx.theme`. |
| `UI/Backdrop.swift` | What is behind every page: the canvas, and in dark palettes a glow in two corners. |
| `UI/Notice.swift`, `UI/Entrance.swift` | `NoticeView`, for something the user should fix, and the `entrance` animation. |
| `UI/PageMessage.swift`, `UI/RoundButton.swift`, `UI/SelectionMark.swift` | What Files and Photos share: why a page is empty, a round button, and the mark that selects something. |
| `UI/SearchField.swift` | A round field to search in, for Notifications and Messages. |
| `UI/BreadcrumbBar.swift` | A row of steps that lead back. Those in the middle move into a menu when there is no room. It measures the names itself: `ViewThatFits` tried every row again in each frame, half of the work of a folder change. |
| `UI/PageSlider.swift` | Shows one page at a time and slides to the next one with Core Animation. For pages with much on them: SwiftUI draws all of both pages again in each frame, which stuttered (about 20 frames per second). A page gets no environment from outside. |
| `UI/QRCodeView.swift` | Draws a `QRCodeMatrix` with rounded modules. A test checks that the styled rendering still scans back to the payload. |
| `UI/OrbitMark.swift` | The animated Orbynx logo mark. |

Theme invariants:
- Views read accent colors through `Theme` (`Theme.primary`, `Theme.accent`, ...), never as hard-coded values, so they follow the selected palette. `Theme` reads the `@Observable` `ThemeStore.shared`, so a view redraws when the palette changes.
- A view that previews a specific palette (the gallery, `OrbitMark(palette:)`) takes the `ThemePalette` as a parameter.
- `ThemeTones` has the colors that differ between light and dark. All light palettes share one, and the status colors are the same in every dark one.
- `canvas` is behind everything and `surface` is for cards. They are the same only in light palettes.
- Text on the accent is `Theme.onAccent`, never white: the accents of dark palettes are bright. What is on white in every palette, such as the QR code, uses `Theme.inkOnWhite`, because `Theme.ink` is light in dark ones. The QR code always stays dark on white, so that every scanner reads it.
- Shadows use `Theme.shadow`, not `Theme.ink`, which would glow white in dark palettes.
- The Android app has the same palettes, ids and colors. `ThemePaletteTests` checks the contrast of the dark ones.
- Palette ids are saved, so never rename one. An unknown saved id falls back to the default.

Mutex invariants:
- The whole update runs under a single lock acquisition, and the body must not block.
- Changes are **written back even if the body throws**. `PairingSessionManager` relies on this to keep a `failed` or `expired` state that is recorded just before an error is thrown. Changing this would let a failed session be retried.

## Decisions Log

Record confirmed technical decisions here (date, decision, rationale).

- **2026-12-21: The long-term device identity is an X25519 key pair.** The public key is exchanged as its 32 raw bytes. The fingerprint is the lowercase hex SHA-256 of those 32 bytes. The private key is stored as 32 raw bytes in the data-protection keychain with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`. *Rationale:* X25519 (RFC 7748) is the static key type used by Noise `_25519_` handshakes, so the identity can serve as a Noise static key directly. It is also available on Android. Raw 32-byte keys need no extra encoding to stay compatible across platforms. Keeping the key on this device only meets the "never store private keys in ordinary files" rule (§11).
- _Replaced on 2026-12-22 by the Noise session._ **2026-12-21: The pairing shared secret is derived with HKDF-SHA256 from an X25519 key agreement against a per-session ephemeral key.** Inputs: `ikm = X25519(Mac ephemeral private, Android public)`, `salt = 16 raw bytes of sessionId (UUID)`, `info = UTF-8 "orbynx/pairing/v1"`, output 32 bytes. Remote keys that are not 32 bytes or that match our own key are rejected, and so is an all-zero X25519 result. *Rationale:* it uses only standard primitives (RFC 7748, RFC 5869) that Android can reproduce exactly. The session-id salt binds the secret to one pairing session, which prevents reuse or replay across sessions. The versioned `info` string lets the derivation change later without the two versions being confused. Any change to these inputs must ship on macOS and Android together.
- _`pk` changed on 2026-12-22, see below._ **2026-12-21: The pairing QR payload is a versioned `orbynx://pair?...` URI** (format in "Pairing" above). *Rationale:* a URI is plain text any QR scanner reads, a custom scheme lets the Android scanner reject unrelated codes (and could open the app from the system camera later), and Android parses it with standard URI tools. Base64url and strict percent-encoding keep each value to one canonical form. The payload only carries public data: the ephemeral public key, endpoint, session id and expiry. Changes ship on macOS and Android together, behind a new `v`.
- _Since 2026-12-22 the Noise handshake proves this key, and no message carries it._ **2026-12-21: The pairing request carries Android's long-term identity key, and that key is pinned.** `remotePublicKey` in a pairing request is Android's 32-byte X25519 identity key. It is the input to the pairing key agreement and the key stored on approval. *Rationale:* pinning the key the device actually used in the handshake ties the stored trust to the pairing. X25519 is also the Noise static key type, so the same key can authenticate later Noise sessions. Android must send its identity key here, not a per-session key.
- **2026-12-21: Trusted devices are stored with SwiftData, local only.** One `TrustedDevice` model behind `TrustedDeviceStore`; no CloudKit. *Rationale:* SwiftData is Apple's built-in persistence for SwiftUI apps and needs no dependency. The store only holds public data (no private keys), so an app-container file is acceptable under §11. Trust must not leave the device or depend on a cloud service (§7). This is a macOS storage choice and is not part of the cross-platform contract; Android picks its own storage.
- **2026-12-21: The device-to-device transport is TCP over Apple's Network framework, with 2-byte big-endian length-prefixed frames.** The Mac listens with `NWListener` and talks over `NWConnection`. Android connects with a plain TCP socket. Frame format in "Communication" above. *Rationale:* TCP over the local network needs no cloud service (§7), and Android's standard socket API reads and writes it directly. Network framework is Apple's supported networking API, and needs no dependency. A 2-byte length is the framing the Noise specification suggests for stream transports and matches Noise's 65535-byte message limit, so Noise messages can travel in these frames unchanged. Framing is part of the cross-platform contract: changes ship on macOS and Android together.
- **2026-12-22: Secure sessions use `Noise_XK_25519_ChaChaPoly_BLAKE2s` from `orbynx-noise`.** `orbynx-noise` is our Rust library on `snow`, exported to Swift and Kotlin with UniFFI. The app links its local Swift package, `../orbynx-shared/packages/apple` (`orbynx-noise` until 2026-12-25). *Rationale:* both apps run the same handshake code. In XK the phone knows the Mac's key before it connects, so it cannot be tricked into pairing with another computer.
- _Replaced on 2026-12-25 by Protocol Buffers._ **2026-12-22: Messages inside the secure channel are 1 type byte followed by JSON.** *Rationale:* fields can be added without breaking older versions, and both platforms have a maintained JSON library.
- **2026-12-22: The QR code carries the Mac's long-term key, as payload version 2.** *Rationale:* Noise XK needs the Mac's key before connecting, and it proves which Mac the phone reached. Android reads version 2 since 2026-12-23.
- **2026-12-22: A session is valid only while `expiry_time - current_time > 0`, with no tolerance.** `exp` is Unix time (UTC), so time zones don't matter. The Mac's clock decides, and is checked again just before storing.
- **2026-12-22: The same phone may link again if its id and key are unchanged.** *Rationale:* it repairs a pairing that only one side still has. A changed key is still refused.
- _The connection check was replaced by the session, see below._ **2026-12-23: The Mac finds phones with Bonjour, and a phone counts as nearby only while it also accepts a connection.** *Rationale:* Bonjour is built into both platforms and needs no server. Services whose owner had vanished stayed listed in a test on this Mac, so being listed is not enough. The user decided that phones do not look for Macs, so the Mac does not announce itself.
- **2026-12-23: The Mac connects to a linked phone by itself and keeps one encrypted session open.** The phone answers and never connects. A device that is removed on one side stays listed on the other until its own user removes it. *Rationale:* the user already linked the phone, so a Connect button would only add a step, and nothing disappears without the user knowing why. All five decisions are in `docs/reconnect-plan.md`.
- **2026-12-23: The Bonjour name is the first 16 characters of the identity fingerprint.** *Rationale:* a linked device is recognized without connecting to strangers. Known limit: people on the same network can recognize the device again later.
- **2026-12-23: Phones publish, and Macs subscribe by topic.** *Rationale:* a phone never sends something that the Mac doesn't know, so the phone app can be updated first. The other way round fails: a phone app older than `subscribe` closes the session, so update the phone first.
- **2026-12-23: Screen time is the phone's data.** The phone's user allows it in the Android settings, and the Mac keeps it in memory only. *Rationale:* which apps someone uses is private.
- **2026-12-23: Long lists are sent in pages, and only the phone knows what a cursor means.** *Rationale:* a message has at most 65 KB. The phone continues after the last name, so files that come or go while someone browses never skip or repeat others. `Page` is generic, so photos and messages can use it.
- **2026-12-24: Files travel in the open Noise session**, in parts of 60 KB between the other messages. Asked for by the user. *Rationale:* it is encrypted and proves both devices already. A second connection would need its own handshake and trust.
- **2026-12-25: Photos are listed by the phone's media index, and loaded as files.** *Rationale:* the index has all folders at once, sorted by date, with thumbnails that Android makes and keeps. The whole photo needs no message of its own, only `urgent`, so that it doesn't wait behind a long download.
- **2026-12-25: Photos are shown in albums, which the phone makes.** Asked for by the user, like in a phone's gallery. *Rationale:* only the phone knows all folders and Android's favorites, and a Mac with a list of 200 photos can't tell which albums exist. Recents and Favorites are always there, a folder only if it has photos.
- **2026-12-25: Messages are the phone's SMS, sent and read by the phone.** Asked for by the user, with contacts, search and a dialog for new ones. *Rationale:* Android gives other apps access to SMS only. Chat apps can be answered through their notifications.
- **2026-12-25: The phone says that its texts changed, and the Mac asks for what it shows.** *Rationale:* there can be tens of thousands. It also tells the Mac that the phone app knows texts at all.
- **2026-12-24: The app may write to `~/orbynx/`**, with a sandbox exception for that folder only (`temporary-exception.files.home-relative-path.read-write`). *Rationale:* the user decided on that folder as the default, and without the exception everyone would have to pick it first. The App Store asks for a reason for such exceptions.
- **2026-12-23: Downloads will go to `~/orbynx/downloads`, unless the user picks another folder.** Decided by the user.
- **2026-12-24: Orbynx stays connected without its window**, with an icon in the menu bar. ⌘Q ends it. Decided by the user. *Rationale:* notifications that need an open window are of little use. It also keeps downloads going.
- **2026-12-24: Six dark palettes next to the four light ones**, on both apps. Asked for by the user. The user picks one, and it sets the appearance of the window; the dark mode of macOS changes nothing.
- **2026-12-24: Notifications travel in the open Noise session, and are never saved.** The seven decisions of the user, such as which ones are left out and Undo for Clear All, are in `docs/notifications-plan.md` §3. *Rationale:* they are private, and the session already encrypts and proves both devices.
- **2026-12-25: The messages are Protocol Buffers**, defined once in `../orbynx-shared/proto`. Asked for by the user. *Rationale:* both apps get the same generated types, encoding and decoding. An app with JSON and one without can't talk to each other, so both are updated together. The steps and results are in `docs/protobuf-plan.md`.
- **2026-12-25: `orbynx-noise` was renamed to `orbynx-shared`**, so that it can hold the messages too. Suggested by the user. The Rust library inside keeps its name, and so do the labels in its `verification.rs`: they are part of the protocol.
- **2026-12-22: Both users confirm the same six-digit code.** *Rationale:* it exposes someone who photographed the QR code and connected first. The session records both approvals, and `complete` refuses to store without them.
- **2026-12-27: The phone's screen comes as H.264 in the open Noise session, and the Mac answers each frame.** Asked for by the user: `MediaProjection` and `MediaCodec` on the phone, TCP and Protocol Buffers between them, VideoToolbox and `AVSampleBufferDisplayLayer` here. *Rationale:* the session already encrypts and proves both devices. TCP drops nothing, so without the answers old frames would pile up on a slow network and the picture would lag behind more and more. VideoToolbox decodes first, instead of giving the layer compressed frames, because only that says at once whether a frame could be shown.
- **2026-12-27: The Mac controls the phone only while it shows its screen.** Asked for by the user, and it replaces the decision of the same day to only show it. *Rationale:* the phone's user allows that each time, and sees it. On Android it needs an accessibility service, which the user turns on once. Orbynx's doesn't ask to read the screen.
- **2026-12-27: Power is a short press, and holding it opens Android's power menu.** *Rationale:* it is what the real button does, and Android lets no app switch the phone off.
- **2026-12-27: Calls are handled from the Mac, but heard on the phone.** Asked for by the user, with WhatsApp as the model: history and contacts next to each other, and a panel for calls. *Rationale:* Android gives the sound of calls to no app. So the Mac chooses the microphone and speaker of the phone, such as a Bluetooth headset.
- **2026-12-27: The phone says what can be done with each call.** *Rationale:* it depends on the phone's permissions and on the other calls. So the Mac never shows a button that can't work.
- **2026-12-27: Muting and choosing the microphone need a setup over adb** (`scripts/install.sh --call-audio`). *Rationale:* Android gives this right (`MANAGE_ONGOING_CALLS`) to the companion apps of watches, and has no switch for it. Presenting the Mac as a watch would be untrue. Everything else works without it.
- **2026-12-27: Calls are not heard on the Mac over Bluetooth, because macOS refuses it.** Tested with a CPH2603 and macOS 26.7.3, with `IOBluetoothHandsFreeDevice` in a small app of its own. The Mac connected as a hands-free device and saw the call. But `transferAudioToComputer` failed with `kIOReturnUnsupported`, and when the phone opened the voice link, the Mac answered `HOST_REJECT_RESOURCES`. Two other projects report the same. Don't build on it unless a new macOS changes that.
- **2026-12-27: The clipboard goes only from the phone to the Mac, as text.** Asked for by the user. It is on for each device until the Mac's user turns it off, because the phone's user has to allow it first anyway.
- **2026-12-27: The Mac keeps the last 20 copied texts of each phone, in memory only.** The user asked for a history of the last ones and left the number open. *Rationale:* 20 can be looked through without a search, and take at most 1.3 MB. They are not saved, because copied text can be a password or a code that no app marked as sensitive.
- **2026-12-27: On the phone, the clipboard has an accessibility service of its own.** *Rationale:* Android tells no app in the background that something was copied, and lets it read nothing. The service hears of taps such as Copy and of dialogs that close, and takes the focus for a moment to read. The one for controlling the phone still gets no events.
- **2026-12-27: A mirrored phone can leave the main window.** Asked for by the user, to use it next to other apps. *Rationale:* it is an `NSPanel` and not a SwiftUI scene, because only that stays in front without taking the keyboard, and has no shape but the phone's.
- **2026-12-28: A phone gets files only from folders that this Mac's user picked.** *Rationale:* the sandbox allows nothing else, and a lost phone must not open the whole Mac. The messages are the ones for the phone's files, so both apps have the same rules in both directions.
- **2026-12-28: Phones see this Mac's battery, storage and load unless the user turns it off.** *Rationale:* both users approved the link, and nothing in it is personal. Folders are off until one is picked.
- **2026-12-28: The Mac has a Settings page in its window**, not a window of its own. Asked for by the user, with a button in the sidebar. Themes moved there. *Rationale:* there is only one main window.
- **2026-12-28: The Mac's own screen time is not shown on the phone.** *Rationale:* macOS gives it to no app.
- **2026-12-29: Files are sent from a box under the menu bar icon, and from the Share menu.** Asked for by the user, with AirDrop as the model and a drawing of the box. The Mac comes first, then Android. *Rationale:* files can be collected from several apps, and the user stays in the app they are in.
- **2026-12-29: A click on the icon opens the box, and a right click the menu.** *Rationale:* the box is what the user drew there, and files dragged to an icon with a menu would have no place to go.
- **2026-12-29: The Mac offers files, and the phone collects them** with the messages for downloads. *Rationale:* the phone can decline, save at its own speed, and go on after a lost connection, with the code for a Mac's files that it has already. No second connection is needed.
- **2026-12-29: Files from a phone are saved without a question, and shown in the box and a banner.** *Rationale:* the user decided the same for the other direction: a linked device is trusted. The box is where files between the devices are already, and it needs no window.
- **2026-12-29: The Share extension hands the files to Orbynx by opening them**, not through an app group. *Rationale:* macOS passes the access to a file on when it is opened, and an app group would need copies of all files.
- **2026-12-31: A free build for other Macs is signed ad hoc and keeps its key in the login keychain.** Asked for by the user, who can't pay for a Developer ID now. *Rationale:* only a paid account can be notarized, and an app of a free account runs only on its own Mac and for a week. The login keychain is weaker, because a backup can take the key to another Mac, so every other build keeps the data-protection keychain. The free build has the id `com.orbynx.mac` and the hardened runtime, which keeps other programs from loading code into it. **It is not published, because it didn't work when the user tried it on the same day:** macOS let it open and it waited for a phone, but its log shows none that connected. The cause is not known. So the README tells people to build the app from source, and the user plans to publish a DMG later. Checked before: it starts, makes its key, and finds it again after a restart. Not tested: another Mac, the Share menu, and an update. A small test program showed that macOS refuses an updated ad hoc app the old item until the user allows it.
