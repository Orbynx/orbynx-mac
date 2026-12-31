# Orbynx Android — Agent Guide

This repository (`orbynx-android`) is the Android app of Orbynx. Its counterpart is the macOS app, `orbynx-mac`, normally checked out next to this one (`../orbynx-mac`).

Orbynx securely links a user's own devices and lets them talk directly over the local network, with no cloud server. The first goal is one Android phone linked to one Mac. This is a foundation for later features (notifications, files, clipboard), not a file-transfer app.

## 1. Current state and next task

**Android:** steps 1 to 4 are built: scanning, the phone's identity, the Noise handshake and pairing, up to storing the trusted Mac. Trusted Macs can be removed. While a Mac is linked, the phone announces itself, answers its linked Macs, and publishes its battery and screen time to them, also when the app is closed. Macs can browse its files and photos and download them, and see, answer and clear its notifications, and read, search and send its texts (SMS). They can show its screen live, after its user allowed it on the phone, and then control it: touch, keys and typing. They can show its history of calls and contacts, and answer, decline, end and make calls. The phone sends files to them from a panel at the edge of its screen, or from Android's Share sheet. What is copied on the phone arrives on their clipboard. The other way round, the phone shows how a linked Mac is doing, and browses and downloads files from the folders that the Mac's user shares. See §8 for what is tested and what is not.

**Mac, already built:** its side of the same. It connects to a linked phone by itself and keeps an encrypted session open.

Build in this order. Finish and test each step before starting the next.

1. **Connection test (done, then removed).** Pairing replaced it.
2. **Device identity (done).** Generate, protect and reload the long-term X25519 key.
3. **Noise handshake (done).**
4. **Pairing (done).** Device details, user approval on both sides, storing the trusted Mac. The steps were in `docs/noise-pairing-plan.md`.
5. **Reconnect** with the stored identity, and **revoke**. The steps are in `../orbynx-mac/docs/reconnect-plan.md`. Steps 1 to 4 (messages, the phone answers, the Mac connects, screens) are done. **Step 5** (a real phone) has started: §8 says what is left.

**The Mac finds the phone, never the other way round** (decided by the user on 2026-12-23). Don't add a search for Macs here.

The user started the files feature on 2026-12-23. Browsing is done, and since 2026-12-24 downloading from the phone to the Mac. **Next:** trying downloads on a real phone. Files of the Mac came on 2026-12-28, see below.

The user started photos on 2026-12-25: listing, thumbnails and downloads are built, and the user says that they work on the real phone. Albums followed on the same day, and have not run on a phone yet. Videos were not asked for.

The user started notifications on 2026-12-24 (`../orbynx-mac/docs/notifications-plan.md`). The phone's part, steps 2 to 4, is done. Step 8, a day with the real phone, was logged but is not finished: the plan lists what is open.

The user started messages on 2026-12-25: conversations, search, contacts and sending are built, for SMS only. A screenshot from the user shows them working on the real phone. **Next:** trying the rest of §8.

The user started mirroring on 2026-12-27: the Mac shows the phone's screen live, in a drawn phone. It is built, and the user says that it works on the real phone. **Next:** what §8 lists as not tested. Sound was not asked for.

The user started controlling the phone from the Mac on 2026-12-27: tap, drag, swipe, long press, Back, Home, Recents, notifications, typing, volume and power. It is built, and the user says that it works on the real phone. **Next:** what §8 lists as not tested. On the same day, the user asked for a way to keep the phone unlocked while it charges. It is built, and a first check on the real phone worked. **Next:** what §8 lists as not tested.

The user started calls on 2026-12-27: the history, contacts, calling, answering, declining (also with a text) and ending, and switching the microphone of a call. It is built and has only unit tests, as the user asked. Switching the microphone does not work on the user's phone yet, because it lacks `MANAGE_ONGOING_CALLS` (§5), and the user postponed it on the same day. **Next:** what the user finds with the rest on the real phone, and what §8 lists as not tested.

The user started the clipboard on 2026-12-27: text that is copied on the phone arrives on the Mac's clipboard by itself, not the other way round. It is built, and the user says that it works on the real phone. **Next:** what §8 lists as not tested.

The user started the way from the Mac to the phone on 2026-12-28: a dashboard of the Mac, its shared files, a settings page on both apps, and a new design of this app. It is built and works on an emulator with the Mac's own code. **Next:** trying it on a real phone with the running Mac app, and then what the user picks.

The user started sending files on 2026-12-29, like AirDrop, in both directions and the Mac first. From the Mac to the phone, both sides are built, and the user says that it works on the real phone. The phone takes the files without a question, saves them in `Download/Orbynx`, and shows in a notification how much is here and that they arrived, also while the app is closed. **Next:** what §8 lists as not tested.

The other direction, from the phone to the Mac, was built on the same day on both sides: a panel that is always at the edge of the screen, where the user drops files that they dragged from a file manager, and picks a Mac. The user says that it works on the real phone. **Next:** what §8 lists as not tested.

The user asked for a pause for payments on 2026-12-31, because UPI apps refuse to work while Orbynx has accessibility access: one tap turns off both switches. It is built and works on an emulator. **Next:** trying it on a real phone, with the user's payment apps.

Update this section and §8 whenever a step is completed.

## 2. Rules for the agent

- Implement only the requested step. Look at the existing code first and reuse it.
- The formats in §4 are a **contract with the Mac app**. Never change one here alone. If one looks wrong, stop and ask.
- If this file and the Mac code disagree, the Mac code and its tests are the reference. Report the difference.
- Treat `../orbynx-mac` as read-only while working in this repository.
- Do not choose a cryptographic library, Noise pattern or other item in §9 on your own. Compare options, recommend one, and ask.
- Do not add a dependency without saying why it is needed and that it is maintained.
- Every change to parsing, crypto, framing or trust needs unit tests.
- Say plainly what you tested and what you did not, especially anything not run on a real phone.

## 3. Security rules

- Never write your own cryptographic primitive or handshake. Use standard algorithms from reviewed libraries.
- Never log, transmit, export or back up private keys or shared secrets.
- Everything from the network **and from a QR code** is untrusted. Validate it fully before using it.
- Being able to connect is not trust. Trust needs a completed handshake and the user's approval.
- An IP address is not an identity. The public key is.
- If a known Mac presents a different key, refuse and tell the user. Never accept it silently. To link it again, the user must revoke it first.
- Pairing sessions are single use and expire. Never retry with an old QR code: scan a new one.
- Never log message contents or the six digits.
- Compare secrets and authentication tags in constant time (`MessageDigest.isEqual`).

## 4. Contracts shared with the Mac

Put every vector below in a unit test.

### 4.1 QR payload, version 2

```
orbynx://pair?v=2&sid=<uuid>&host=<host>&port=<port>&pk=<key>&exp=<unix>
```

| Field | Rule |
|---|---|
| `v` | Decimal. Only `2` is supported; reject others. Version 1 carried a temporary key. |
| `sid` | Session id: a lowercase canonical UUID, exactly 36 characters. |
| `host` | UTF-8. Every byte outside `[A-Za-z0-9-._~]` is written `%XX` in uppercase hex. |
| `port` | Decimal, 1–65535, no sign or leading zeros. |
| `pk` | The Mac's **long-term** X25519 identity key: 32 raw bytes, base64url without padding, 43 characters. Noise XK needs it before connecting. |
| `exp` | Expiry in whole Unix seconds. Codes last 120 seconds. |

Decoder rules:
- The text must start with exactly `orbynx://pair?`.
- Accept fields in any order. Ignore unknown fields. Reject missing or repeated ones, and any part without `=` or with an empty name.
- `host`: reject unescaped reserved characters, lowercase hex, escapes of characters that need no escaping, invalid UTF-8, an empty host, and leading or trailing whitespace.
- `pk`: reject padding, any other length, and text that does not re-encode to exactly the same string.
- Expiry is separate from decoding. A session is valid only while `exp - now > 0`, in whole Unix seconds and with no tolerance. Reject an expired code before connecting, with its own message. The phone's clock may be wrong, so the Mac has the final say.
- Refuse a low-order `pk` (`DeviceIdentity.isValidPublicKey`): anyone can pass a handshake with such a key, and the Noise library does not refuse it. The Mac's own decoder does not check this.

Golden vector:

```
orbynx://pair?v=2&sid=6f1e2d3c-4b5a-4978-8a6b-5c4d3e2f1a0b&host=192.168.1.10&port=47000&pk=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&exp=1798000000
```

Here `pk` is the bytes `00 01 02 … 1f`. An IPv6 host `::1` is written `%3A%3A1`.

Pitfalls: do not parse with `android.net.Uri` or `URLDecoder`; they accept input this format rejects (and `URLDecoder` turns `+` into a space). `UUID.fromString` also accepts short forms, so check the format yourself. Write a small strict parser in plain Kotlin.

### 4.2 TCP framing

The Mac listens. The phone connects with a plain TCP socket to `host` and `port` from the QR code. There is no TLS: the secure session will run on top.

```
frame = length (2 bytes, unsigned, big-endian) || payload (length bytes)
1 <= length <= 65535
```

- Golden vector: `hello` is `00 05 68 65 6c 6c 6f`.
- A zero length is invalid: close the connection. Refuse to send an empty or oversized payload.
- TCP is a stream. One `read` can return part of a frame, or several frames. Always read the exact number of bytes (`DataInputStream.readFully`).
- Write the header and payload in one `write`. Allow one writer at a time and one reader at a time.
- A connection that ended, timed out or got a bad header is finished. Open a new one.

How the Mac behaves today:
- It listens only while its Link New Device screen is open, normally on port 47000. Always use the port from the QR code.
- It accepts only devices on the same local network, one at a time. It closes any extra connection.
- It closes a connection if a handshake message or the pairing request takes longer than 10 seconds, and as soon as the pairing session ends.

### 4.3 Device identity

- One long-term X25519 key pair for each app installation, created once and kept.
- The public key is exchanged as its **32 raw bytes**, never as X.509/SPKI. Java key APIs return an encoded form, so convert it.
- Fingerprint: lowercase hex SHA-256 of those 32 bytes.
- Vector: 32 zero bytes give `66687aadf862bd776c8fc18b8e9f8e20089714856ee233b3902a591d0d5f2925`.
- If the stored key cannot be read, report an error. Never replace it silently: that would change the phone's identity.

### 4.4 Secure channel

The Noise session replaces the HKDF pairing secret of earlier versions. The protocol (`Noise_XK_25519_ChaChaPoly_BLAKE2s`), the message types and their order are in `../orbynx-mac/AGENTS.md`, under "Contract Android must match (secure channel)" and "Exchange invariants". Here, `SecureChannel`, `PeerMessage` and `PairingService` implement them. `../orbynx-shared/proto/orbynx/v1` defines every message and its limits, and `cargo proto` generates the types for both apps. `PeerMessageVectors` in the tests is a copy of `../orbynx-shared/vectors/messages.hex`, which `protoc` makes: copy it again after a change.

A missing field reads as 0, `""` or unspecified, never as an error. So check what must be there (`hasPage()`, `isValid`).

Types `01` to `06` are for pairing, `10` to `52` for a session with a linked Mac. Each group is refused in the other place.

A session with a linked Mac (`MacSessions`):
- The Mac connects to the announced port (§4.6) as the Noise initiator, with the phone's pinned key. The phone is the responder.
- The Mac sends `hello`. The phone answers `hello`, or `notLinked` if the proven key is not stored, and then closes. The `hello` id must be the one stored with that key.
- The Mac sends `ping` every 10 seconds and the phone answers `pong`. Each side ends the session after 25 seconds without a message.
- The Mac sends `subscribe` with topics. The phone sends the current `battery` or `screenTime` at once and again whenever it changes. It publishes nothing before that, and ignores unknown topics.
- With the topic `computer`, the phone sends `watchComputer` at once, and again when its user opens or leaves a page that shows a Mac. The Mac answers with `computerState`, and sends another after each change. Only then may the phone send `listFiles`, `downloadFile` and `cancelDownload` to the Mac: an older Mac app would end the session. The answers are the same messages as in the other direction, and each device counts the ids of its own requests. The rules are in the Mac's AGENTS.md, under "Computer".
- The Mac sends `listFiles` with an id, a path and a `PageRequest` (`limit`, `cursor`). The phone answers each with `files`, which has a `Page` (`items`, `next`, `total`), or `filesFailed`. The rules are in the Mac's AGENTS.md, under "Files".
- The Mac sends `downloadFile` with an id, a path and an offset. The phone answers with `fileStart`, `fileData` until the file is complete, and `fileEnd`, or at any point with `downloadFailed`. `cancelDownload` stops it without an answer. The rules are in the same place. A request with `urgent` has a line of its own, next to the other files. One `fileData` has at most 65,500 bytes.
- The Mac sends `listAlbums` with an id and a `PageRequest`. The phone answers with `albums` or `filesFailed`. The rules are in the same place, under "Albums".
- The Mac sends `listPhotos` with an id, a `PageRequest` and the id of an album. The phone answers with `photos` or `filesFailed`. It sends `loadThumbnail`, answered with one `thumbnail`: a JPEG of at most 65,500 bytes, or nothing. The rules are in the same place, under "Photos".
- With the topic `notifications`, the phone sends `notificationSync`, then `notificationPosted` and `notificationsRemoved` for what changed. The Mac sends `dismissNotifications`, `pressNotification` and `snoozeNotification`, each answered with one `notificationResult`, and `loadImage`, answered with `image`. The rules are in the Mac's AGENTS.md, under "Notifications".
- With the topic `texts`, the phone sends `textsChanged` at once and after each change. The Mac then sends `listConversations`, `listTexts` and `listContacts`, each answered with its list or `filesFailed`, `sendText`, answered with one `textResult`, and `markRead`, which has no answer. The rules are in the same place, under "Texts". "Text" is an SMS here, because "message" already means a `PeerMessage`.
- With the topic `mirroring`, the phone sends `mirrorReady` once. The Mac then sends `startMirror`, and the phone asks its user. The answer is `mirrorVideo` and then one `mirrorFrame` after the other, or `mirrorEnded`. The Mac answers each whole frame with `mirrorFrameReceived`. `stopMirror` has no answer. The rules are in the same place, under "Mirroring".
- With the topic `control`, the phone sends `controlState` at once and after each change. While it shows its screen, the Mac then sends `touchScreen`, `pressKey` and `typeText`, which have no answer. The rules are in the same place, under "Control".
- With the topic `calls`, the phone sends `callState` at once and after each change. The Mac then sends `listCalls`, answered with `calls` or `filesFailed`, `listContacts`, and `placeCall`, `controlCall` and `changeCallAudio`, each answered with one `callResult`. The rules are in the same place, under "Calls". Declining with a text is `controlCall` and then `sendText`.
- With the topic `clipboard`, the phone sends `clipboardState` at once and after each change, and `clipboardText` for the last copied text and each new one. The rules are in the same place, under "Clipboard".
- With the topic `offers`, the phone sends `offerReady` once. The Mac then sends `offerFiles` and `withdrawOffer`. The phone collects the files with `downloadFile` and `offered`, and ends it with `offerEnded`. The rules are in the same place, under "Offers".
- The topic `phoneOffers` is the other direction, and says that the Mac takes files. The phone then sends `offerFiles` and `withdrawOffer`, answers `downloadFile` with `offered`, and hears from `offerEnded` how it went. An older Mac doesn't subscribe to it, and must never get an offer.
- `notLinked` may also come later, when a user removes the other device. The receiver keeps its entry until its own user removes it.

### 4.5 What the phone reports about itself

`ThisPhone` makes these. The Mac rejects the pairing if any is invalid, and `DeviceDescription.isValid` holds the Mac to the same rules:

| Field | Rule |
|---|---|
| Device id | 1–128 ASCII characters from `[A-Za-z0-9-_.]`. Use a random UUID created once per installation, never a hardware id. |
| Name | e.g. `Pixel 9 Pro`. 1–100 characters after trimming, no control characters. |
| Model | e.g. `Google Pixel 9 Pro`. Same rule. |
| Operating system | e.g. `Android 16`. Same rule. |
| Kind | Exactly `phone` or `tablet`. |

They travel in a `DeviceDescription` (§4.4).

### 4.6 Announcing the phone

`PhoneAnnouncer` implements it. The Mac's side is `DeviceDiscovery`.

- mDNS service type `_orbynx._tcp`, in the `local` domain, with no TXT record.
- The name is the first 16 characters of this phone's fingerprint. Vector: 32 zero bytes give `66687aadf862bd77`. The system adds ` (2)` if the name is taken, and the Mac accepts that.
- The announced port must accept TCP connections: the Mac connects as soon as it finds the phone, and keeps the session open (§4.4). A visitor that sends nothing is closed quietly.
- A visitor is unknown until the Noise handshake proves its key (§4.4).

## 5. Project facts

- Package and namespace: `com.orbynx.orbynx_android`. One module of its own, `:app`. Two more come from `../orbynx-shared`.
- `minSdk` 33, `compileSdk` and `targetSdk` 37, Java 11 bytecode.
- Android Gradle Plugin 9.5.3, Gradle 9.6.0. Versions live in `gradle/libs.versions.toml`.
- AGP 9 compiles Kotlin itself, so do not add the `org.jetbrains.kotlin.android` plugin.
- Compose, coroutines, Room (with KSP), CameraX and ML Kit barcode scanning.
- `../orbynx-shared` (`orbynx-noise` until 2026-12-25) has what both apps share. Run `cargo android` and `cargo proto` there first, and again after pulling a change of it: Git ignores the generated code. Its `README.md` explains the setup, and how to add a message.
- Noise comes from the module `:orbynx-noise` in `../orbynx-shared/packages/android`. Its native library loads only on a device, so JVM tests use a fake `MessageChannel`.
- The messages come from the module `:orbynx-protocol` in `../orbynx-shared/packages/android-protocol`: Protocol Buffers, with the Lite runtime. It has the R8 rule that they need.
- The Kotlin version is set in the root `build.gradle.kts` and must match the Compose compiler plugin.
- Compose BOM 2026.11 and later needs the Android 37.1 platform. The project uses 37.0, so it stays on 2026.09.00 until `compileSdk` is raised.

- Release builds shrink the whole app with R8. Libraries that create classes by name need a rule in `app/proguard-rules.pro` that keeps the constructor too (`{ <init>(); }`): this Gradle plugin no longer keeps it when only the class is kept. Such a problem shows only when a release build runs, so run one after adding or updating a library.

Permissions and backup:
- `CAMERA` and, on API 37 and later, `ACCESS_LOCAL_NETWORK` are requested when the scanner opens. Android 17 blocks local network access without the second one ([official guide](https://developer.android.com/privacy-and-security/local-network-permission)). Do not request it on older versions.
- The announcement needs the same local network permission. It does not ask for it: without it, it tries again every 10 seconds.
- `POST_NOTIFICATIONS` is requested on the list of Macs once one is linked. The background services run without it, but show no notification.
- The foreground service has the type `connectedDevice`, which covers devices on the network and has no time limit (`dataSync` has one). It needs one permission of a [list](https://developer.android.com/develop/background-work/services/fgs/service-types), so `CHANGE_NETWORK_STATE` is declared only for that.
- `WAKE_LOCK` is for a partial wake lock, which `ForegroundService` holds only while `TransferService` sends a file, and for one that keeps the screen on while a Mac shows it.
- `FOREGROUND_SERVICE_MEDIA_PROJECTION` is for recording the screen. Android wants a foreground service with the type `mediaProjection` before the recording starts, so `ForegroundService` adds that type only then. Android shows its own question for each recording, and a yes works once. No app may skip it.
- `PACKAGE_USAGE_STATS` is for the screen time. The user turns it on in the system settings (Usage access), which the settings page opens. `<queries>` in the manifest lets the app read the names of apps with an icon.
- `MANAGE_EXTERNAL_STORAGE` ("All files access") is for browsing the files and photos. Without it, Android shows an app only its own files and media. The user turns it on in the system settings, which the settings page opens. Taking it back ends the app's process. Google Play allows it only for some kinds of apps, after a review.
- Notification access is not a permission but a switch in the system settings, which the settings page opens. The system then binds `PhoneNotificationListener`, which only it can (`BIND_NOTIFICATION_LISTENER_SERVICE`). For an app from a downloaded file, the user must first allow restricted settings in the app info.
- `READ_SMS`, `SEND_SMS` and `READ_CONTACTS` are for the texts. The settings page asks for them, the contacts separately: without them, Macs see numbers and no names. Android 15 can refuse SMS to an app from a downloaded file until the user allows restricted settings in the app info. Google Play allows SMS permissions only for some kinds of apps. The app doesn't need a phone with a SIM (`uses-feature`, not required).
- The control of the phone is not a permission but a switch in the accessibility settings, which the settings page opens. The system then binds `PhoneControlService`, which only it can (`BIND_ACCESSIBILITY_SERVICE`). `control_service.xml` asks for gestures and typing, not for events or the content of windows: keep it like that. For an app from a downloaded file, the user must first allow restricted settings. Google Play allows this only with a declaration and a review.
- The clipboard has a switch of its own in the accessibility settings, Orbynx Clipboard, which the settings page opens. The system then binds `ClipboardWatchService`. `clipboard_service.xml` asks for taps, short messages, announcements and changes of the window in front, never for the content of windows or for what is typed: keep it like that. The event for a window can have a dialog's text in it, which must not be read. For an app from a downloaded file, the user must first allow restricted settings. Android shows once for each copied text that Orbynx pasted from the clipboard, unless the user turned that off in the privacy settings.
- `TURN_SCREEN_ON` is for the power button on a Mac, which turns the screen on again.
- The battery exemption has no permission here either. The settings page shows whether Orbynx has it, and opens the app info, where the user picks Unrestricted.
- `SYSTEM_ALERT_WINDOW` ("Display over other apps") is for the panel at the edge of the screen, which must be there while another app is open. The user turns it on in the system settings, which the settings page opens. For an app from a downloaded file, the user may first have to allow restricted settings. Without it, the Share sheet and Send files in the app still work.
- Saving a Mac's files in `Download/Orbynx` needs no permission: `MediaStore` lets every app add files there.
- Backup and device transfer are off for everything, so a restored phone cannot copy another's identity.

- `READ_CALL_LOG`, `READ_PHONE_STATE`, `ANSWER_PHONE_CALLS`, `CALL_PHONE` and `READ_CONTACTS` are for calls. The settings page asks for them. Without the contacts, Macs see numbers and no names.
- `MANAGE_ONGOING_CALLS` is for muting and holding calls, and for choosing their microphone. Android has no switch for it: it gives it to the companion apps of watches, or over adb (`../orbynx-mac/scripts/install.sh --call-audio`). Without it, everything else about calls works. ColorOS (CPH2603, Android 15) refuses it over adb until "Disable permission monitoring" is on in the developer options, although it lists the right as granted to adb.

## 6. Code layout and conventions

One folder for each area. Only `devices/` and `files/` have folders below them, one for each responsibility. Its screens and what those folders share stay in `devices/` itself:

```
app/src/main/java/com/orbynx/orbynx_android/
  app/            OrbynxApplication (creates the services), MainActivity, MainViewModel, splash, themes screen
  background/     BackgroundService (PresenceService, ReportService, FileService, PhotoService, TransferService, NotificationService, TextService, MirrorService, ControlService, CallService, ClipboardService, ComputerService, OfferService, SendService, PanelService, UnlockedService), ForegroundService, TransferNotifications (OfferNotifications, SendingNotifications)
  security/       DeviceIdentity, DeviceIdentityManager, KeystoreStorage
  pairing/        PairingPayload, PairingSessionValidator, PairingService, ScanScreen, CameraScanner
  devices/        DevicesScreen, MacScreen, MacHero, MacDrawing, MacText, ThisPhone
    monitoring/   PhoneBattery, PhoneScreenTime, ScreenTimeCalculator
    session/      MacSessions, MacRequests, PhoneAnnouncer
    storage/      TrustedMac, DeviceDatabase, DeviceStorageError, DeviceStorageManager
  files/          PhoneFiles, FileContent
    mac/          MacBrowser, MacFilesScreen, MacDownloads, MacOffers, OfferSheet, Pace, PhoneDownloads, DownloadsScreen, MacFileText
  sending/        FileTray, OutgoingFiles, SharedFiles, EdgePanel, PanelChoice, TrayContent, SendActivity, SendingText
  settings/       SettingsScreen, PhoneAccess, PaymentPause
  photos/         PhonePhotos, AlbumKey, MediaStorePhotos
  notifications/  PhoneNotifications, NotificationReader, PhoneNotificationListener
  messages/       PhoneTexts (with ReadMarks), PhoneNumbers, SystemTexts, TextSender
  calls/          PhoneCalls, LiveCalls (with CallTracker), SystemCalls (with SystemCallLog), PhoneCallService
  mirroring/      PhoneMirror, ScreenVideo, ScreenCapture, MirrorConsent
  clipboard/      PhoneClipboard, CopySigns, WindowTrail, ClipboardWatchService
  control/        PhoneControl, PhoneControlService, StayUnlocked
  communication/  SecureChannel, PeerMessage, Page, and the limits and checks: DeviceMessages, ReportMessages, FileMessages, PhotoMessages, NotificationMessages, TextMessages, MirrorMessages, ControlMessages, CallMessages, ClipboardMessages, ComputerMessages, OfferMessages. TimePosition is where a list by time goes on
  shared/         TCPConnection, MessageFrame, NetworkError, LocalNetwork, PrintableText, theme, common UI (Components, Page, Meters)
app/src/test/          unit tests, same folders
app/src/sharedTest/    TestMessages: short ways to make messages, for both kinds of tests
app/src/androidTest/   tests that need a device (Keystore, X25519, Room, Noise, mDNS, the foreground service)
```

- Kotlin only. Keep protocol code (payload, framing, key derivation) free of Android classes, so it runs in fast JVM unit tests.
- Use `java.util.Base64`. `android.util.Base64` does not work in plain JVM tests.
- No network, crypto or disk work on the main thread. Use coroutines with `Dispatchers.IO`.
- Blocking socket calls ignore coroutine cancellation. Close the socket when the coroutine is cancelled.
- Set a connect timeout (10 s) and a read timeout. `soTimeout` applies to each read, not the whole frame, so enforce a deadline for the whole frame as well.
- Close the connection when the screen that owns it goes away.
- Use one sealed error type per layer, each with a message a user can understand. Do not swallow exceptions, and always rethrow `CancellationException`.
- Screens show state from a `ViewModel`. They never touch sockets or keys.

## 7. Build and test

Gradle needs Java. If the terminal reports "Unable to locate a Java Runtime", use the one in Android Studio:

```bash
export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
```

With more than one device connected, `installDebug` installs on all of them. Set `ANDROID_SERIAL` to pick one (`adb devices` lists them).

```bash
./gradlew :app:testDebugUnitTest
```

```bash
./gradlew :app:installDebug
```

```bash
./gradlew :app:connectedDebugAndroidTest
```

Without a camera (emulator), a debug build takes the text of a QR code from adb. It is checked like a scanned one. `10.0.2.2` is the computer that runs the emulator:

```bash
adb shell "am start -n com.orbynx.orbynx_android/.app.MainActivity --es code '<orbynx://pair?...>'"
```

To run a release build, sign the unsigned APK for testing. It installs over a debug build and keeps its data. It ignores codes from adb, so it needs a camera:

```bash
./gradlew :app:assembleRelease
```

```bash
~/Library/Android/sdk/build-tools/36.0.0/apksigner sign --ks ~/.android/debug.keystore --ks-pass pass:android --out app/build/outputs/apk/release/app-release-test.apk app/build/outputs/apk/release/app-release-unsigned.apk
```

```bash
adb install -r app/build/outputs/apk/release/app-release-test.apk
```

Manual test with the Mac:
1. In `orbynx-mac`, run `scripts/run.sh`. It starts the app and follows its log.
2. Put the phone on the same Wi-Fi as the Mac. Guest and campus networks often block devices from reaching each other; a phone hotspot is a good fallback.
3. Click Link New Device on the Mac and scan the code within two minutes.
4. Both screens must show the same six digits. Confirm on both, in any order.
5. Each device must list the other as linked. Also try They Don't Match on each side, and an expired code.

Unit tests must cover:
- The golden QR vector, and a rejected case for every decoder rule in §4.1.
- The golden frame, maximum size, empty and oversized payloads.
- Reading a frame that arrives one byte at a time, two frames in one read, and a connection that closes in the middle of a frame.
- Every way pairing can end, on either side and at each step, and that nothing is saved unless this phone's user confirmed.

## 8. Implementation log

Record what exists and which decisions were made (date, decision, reason). Keep it current: later sessions rely on it.

**Services**
- `PairingSessionValidator`: `validate(scannedText)` returns the session, or throws a `PairingError`. It checks the format, that the address is a private IPv4 one, the time left, and the Mac's key. Nothing connects before it passes.
- `PairingService`: `connect(scannedText)`, `decide(codesMatch)`, `reset()` and `state` (`Idle`, `Connecting`, `Confirm`, `WaitingForMac`, `Linked`, `Failed`). It validates the code, connects, exchanges the pairing messages and saves the Mac. The phone never creates sessions. Invariants:
  - A Mac is saved only after this phone's user confirmed the digits **and** the Mac then sent `PairAccept`. An earlier `PairAccept` ends the pairing.
  - It listens to the Mac while the user compares, so a decline, expiry or lost connection shows at once.
  - Saving the Mac and sending `PairStored` belong together: leaving the screen does not stop it in between.
  - `Linked` means that the Mac hung up normally after `PairStored`. Any other ending is `NotFinished`: this phone has the Mac, the Mac may not have this phone, and a new code repairs it.
- `SecureChannel` (behind `MessageChannel`): the Noise handshake, `initiate` for pairing and `respond` for a session, then `send` and `receive` a `PeerMessage` on a `TCPConnection`. Any error closes it, and so does cancelling a call: Noise can't continue after a lost message. A finished handshake proves the Mac's key, it does not make the Mac trusted.
- `PeerMessage`: `decodePeerMessage`. The types are generated. Decoding checks only the shape, so a `DeviceDescription` is untrusted until `isValid`. Never log a message: `toString` has everything in it.
- `TCPConnection`: frames over a socket that either side opened. Cancelling or timing out closes it. Reads are not buffered, so nothing can be read after a close.
- `DeviceStorageManager`: the only code that uses the database. `devices` are the Macs approved on both devices, with their pinned key (table `trusted_macs`). `checkCanTrust`, `trust`, `find`, `describe`, `revoke`. `describe` updates the name, model and system, and never adds a Mac. A known id with another key throws `IdentityChanged`, and a known key under another id throws `IdentityInUse`. The check and the write are one transaction. Linking again with the same id and key updates only the name, model and system. Only `PairingService` calls `trust`.
- `BackgroundService`: the interface for work that goes on when the app is closed, with one function, `run()`. `PresenceService` keeps the phone online (`PhoneAnnouncer.run`, which also answers the heartbeat), `ReportService` sends the battery and screen time (`MacSessions.publish(publishers)`), `FileService` answers requests for folders (`MacSessions.answerFiles`), `PhotoService` those for albums and photos (`MacSessions.answerPhotos`), and `TransferService` sends the files that Macs download (`MacSessions.sendFiles`) and keeps the phone awake meanwhile. `NotificationService` sends the notifications and does what Macs ask with them (`MacSessions.answerNotifications`). `TextService` tells Macs when the texts changed, lists them and sends new ones (`MacSessions.answerTexts`). `MirrorService` shows Macs the screen (`MacSessions.answerMirroring`), and keeps it on meanwhile. `ControlService` does what the user of that Mac does there (`MacSessions.answerControl`). `ClipboardService` sends Macs what is copied. `ComputerService` asks Macs how they are doing and loads their files (`MacSessions.sendRequests`, `MacDownloads.run`), and keeps the phone awake meanwhile. `UnlockedService` keeps the phone unlocked while its user wants that.
- `ForegroundService`: the one Android service, which runs every `BackgroundService`. To add another, write a `BackgroundService` and add it to `createServices()`. The manifest stays the same. Invariants:
  - `MainActivity` calls `start` whenever the app comes on screen and a Mac is linked. Android refuses a start from the background.
  - It runs while a Mac is linked and stops itself after the last one was removed. If the system ends it, the system starts it again (`START_STICKY`).
  - A `BackgroundService` that returns ends all of them, and opening the app starts them again. Today only `PresenceService` does, when the identity can't be read: no Mac can connect then. One that can't do its own work, but leaves the others useful, must not return.
  - Its notification says which Mac is connected, whether files are being sent or loaded, and which Mac sees the screen, and controls it. It has Stop Mirroring then, and Allow Control if that is still off, which opens the accessibility settings.
  - Show the notification only with `showNotification`. `NotificationManager.notify` can overtake an earlier `startForeground`, and then "Showing this screen" stayed after the end.
- `PhoneAnnouncer`: `run()` announces this phone while a Mac is linked, until cancelled (§4.6). Close the port to end a pending `accept`: it ignores cancellation, and waiting for it hangs. It hands each visitor to `MacSessions.answer`, closes it afterwards, and ends all of them when the announcement ends. It announces the name anew when `LocalNetwork.changes` reports a Wi-Fi or hotspot change. Invariants:
  - A network change keeps the port, so that open sessions go on.
  - Each announcement also starts a search for one second (`retryAllNetworks`) and ignores what it finds. Registering the name again is not enough: the system prepares a hotspot for mDNS only once, and only a search makes it try again. This is not a search for Macs.
  - It waits a second after a change, because changes come in groups. So the first announcement also comes after a second.
- `MacSessions`: the open sessions with linked Macs. `answer(visitor)` runs one from the handshake to its end, `connected` has the ids of the connected Macs, and `unlink(id)` removes a Mac. Invariants:
  - Always remove a Mac with `unlink`, not `revoke`. It tells the Mac first, because deleting the last Mac ends every session.
  - A session is registered before the Mac's details are saved, so a Mac that is being removed never keeps one.
  - Read `hello` before answering `notLinked`: closing with unread data can destroy the answer on its way.
  - One session for each Mac: a new one replaces the old one. At most four visitors that have not proven a linked key are heard at once.
  - `answer` keeps the heartbeat going, and `publish()` sends the reports of all sessions. Neither needs the other: a subscription is kept until `publish` runs.
  - `answerFiles(list)` answers one request at a time for each Mac, apart from `answer`, so a slow folder never holds up the heartbeat. Requests wait until it runs. Only the newest 8 are kept, because the Mac's user has moved on from the others.
  - `answerPhotos(albums, list, thumbnail)` answers one request for albums and one for photos at a time for each Mac. It makes four thumbnails at a time for each Mac. More than 16 open ones end the session.
  - `sendFiles(read)` sends one file after the other for each Mac, in the order it asked. The urgent ones have a line of their own, so a photo that someone wants to see never waits for a long download. A Mac may have 16 open requests: one more, or an id twice, ends the session. The heartbeat and other answers go in between the parts, because `send` is fair. A cancelled file stops between two parts, never during `send`.
  - `isSending` stays `true` for a second after the last file, so that the wake lock and the notification don't flicker.
  - `answerNotifications(perform, image)` answers commands and image requests in their order, for each Mac. More than 16 open ones, or a command outside the contract, end the session.
  - `answerTexts(list, markRead, send)` answers one list at a time for each Mac, and sends one text after the other, apart from the lists. More than 16 open texts, or one outside the contract, end the session.
  - `answerMirroring(show)` shows the screen, apart from everything else. A new `startMirror` or a `stopMirror` cancels `show`, but never a message on its way.
  - `answerControl(perform)` hands over touches, keys and texts in their order, with the request for the screen. One for another screen is ignored. One outside the contract, or more than 1,024 that wait, end the session.
  - `publishers` are the flows a Mac can subscribe to, by topic. Each service calls `publish` with its own. A new subscription stops the old flows but never a message on its way: cancelling `send` closes the channel. A flow must not fail, because that would end the session.
  - `offer(macId, files)` offers files of this phone and returns how it ended. It throws `Disconnected` if the session ended first: offer the same ones again, with the same id. Cancelling it takes them back. There is one at a time for each Mac.
  - `sendOffered()` answers the requests for them, in a line of its own next to the shared files, also with 16 open requests at most. A request after the end gives `notFound`.
- `MacRequests`: what this phone asks one Mac for in one session: its state, folders and files. `MacSessions` has one for each session, and offers `computers`, `answering`, `files` and `download`. Invariants:
  - Nothing is asked before the first `computerState`, also no `cancelDownload`.
  - Each request ends: with its answer, with the session, or after 15 seconds (a download after 30 seconds without a part). An answer that nobody waits for is ignored. One outside the contract ends the session.
  - A file must have exactly the announced bytes. While a part is written, nothing more is read, so the Mac never sends faster than this phone can save.
  - `ComputerState` is untrusted (`isValid`). It stays in memory and is forgotten with the Mac.
- `MacBrowser`: where the user is in the shared folders of one Mac. What is there is shown at once, but the Mac is asked again whenever a folder comes into view, because its user may have stopped sharing it. After `NoAccess` or `NotFound`, the names are forgotten.
- `MacDownloads`: the downloads since the app's process started, one at a time. Without Android classes. Invariants:
  - After a lost connection, or a pause, it goes on where it was if size and time of change are the same, and otherwise from the start. If two sessions in a row end without a byte, it fails.
  - Removing one deletes only an unfinished file. The list is not saved, because names are private.
  - Progress is shown four times a second, not for each part.
- `MacOffers`: the files that Macs send to this phone, one after the other for each Mac. Without Android classes. `OfferService` runs it. Invariants:
  - A linked Mac is trusted, so its files are taken without a question. Only if the user turned on "Ask before receiving" in the settings, nothing is loaded before they said yes.
  - The answer and what is here are kept for the next session, but only in memory: after the process ended, it starts over.
  - The last end for each Mac is remembered and repeated, because the answer can get lost.
  - Files that are complete stay, also after a stop. The unfinished one is deleted once the offer is over.
  - A question disappears 30 seconds after its Mac left.
- `FileContent`, `fileAnswer`, `sendContent` (`files/`): the whole answer to a request for a file, for the shared files and for those that the user sends.
- `FileTray`: the files that the user collects for a Mac, who gets them, and what is on its way. Without Android classes: `FileOpener` is what it needs from the system. `SendService` runs it. Invariants:
  - A file is opened as soon as it is added, and stays open until it was sent or removed. Another app lets Orbynx read it only for a moment, but an open file stays readable. So there are at most 1,000.
  - The Mac asks for the files, so after a lost connection it goes on where it was. If three sessions in a row end without anything having left, it fails.
  - A failed one keeps its files, so that the user can send them again. That is a new offer.
  - `sendings` and the names stay in memory and are never logged.
- `SharedFiles`: the `FileOpener` of the system. Invariants:
  - It takes only `content` addresses, and none of Orbynx itself. With a path, another app could have Orbynx send its own files, such as the identity key.
  - What isn't a real file, for example because it comes from a cloud, is copied first. The copy is deleted at once and only stays open.
- `EdgePanel`: the handle at the edge of the screen, in a window over other apps. `PanelService` shows it while a Mac is linked, the user allowed it and didn't turn it off (`PanelChoice`). Invariants:
  - It grows into a place to drop files when a drag with files starts, and a tap or a swipe opens the tray. It can be moved along both edges.
  - It never takes the keyboard. Only what it draws gets touches, so the window is never larger than that.
  - Its content must not be called `Content`: inside `ComposeView(...).apply`, that is the view's own function, which then calls itself until the app crashes. It was so until 2026-12-31. `EdgePanelDeviceTest` draws the real panel.
  - `OnReceiveContentListener` gets the dropped files, because only with it the system asks for the permission to read them without an activity. The permission ends with the last reference to the `ContentInfo`, so keep that until all files are open.
  - The listener for drags only looks and returns `false`. With `true`, the files would never arrive.
- `SendActivity`: the same tray as a sheet, for Android's Share sheet, for Send files in the app and for the system's list of files. Any app can open it, so nothing is sent before the user taps Send.
- `TransferNotifications`: what `OfferNotifications` and `SendingNotifications` share. The latter shows how much has left, with Stop, and then that it is on the Mac.
- `OfferNotifications`: the progress with Stop, and that the files arrived. Before that the question with Accept and Decline, if the user wants it. They are apart from the notification of `ForegroundService`, which runs them. Both name the first file. What arrived stays until the user dismisses it, also after the service started again. Never log their titles.
- `PhoneDownloads`: saves them in `Download/Orbynx` with `MediaStore`. Until one is complete, only Orbynx sees it. A name that is taken gets a number, so nothing is replaced. Names come from the network, so use `savedName`. What a killed process left behind is deleted at the next start.
- `batteryStatus()` (`PhoneBattery`): a flow from the system's battery broadcast. It repeats only when the level, state or source changes.
- `PhoneScreenTime`: the last 7 days from the system's usage events, every 5 minutes, and as soon as the user allowed it. The system tells about that change: asking again and again would drain the battery in the background. It leaves out the home screen. Never log it.
- `ScreenTimeCalculator`: adds up the events by day, hour and app, without Android classes. A killed app sends only `ACTIVITY_STOPPED`, never `ACTIVITY_PAUSED`, so both end it. A stop within 10 seconds after a pause is ignored if the screen was shown again, because it belongs to the old window.
- `PhoneFiles`: `list(request)` reads one page of a folder in the shared storage (internal storage only, no SD card). It always has an answer. Invariants:
  - The path comes from the network. It must never leave the shared storage, because the app's own files hold the identity key: parts like `..` are refused, and so are links that lead out.
  - The cursor is the position of the last entry (`d` or `f`, then its name), not a number. So files that come or go between two pages never skip or repeat others.
  - A page ends early if its entries are larger than `MAX_PAGE_BYTES`, so that it fits in one frame (`firstPage`, which photos use too).
  - `read(request)` is the whole answer to a download, as a flow that never fails. It reads four parts ahead, so that the network doesn't wait for the disk. If the file changed on the way, the last message is `changed`, never `fileEnd`: a Mac must not keep half of the old file and half of the new.
  - Names that start with a dot are left out and not counted. A folder that can't be read is a failure, never an empty folder.
  - Never log paths or names.
- `PhonePhotos`: `albums(request)` is one page of the albums, `list(request)` one page of an album, the newest first, and `thumbnail(request)` a small JPEG. All always have an answer. Invariants:
  - Recents and Favorites are always there, other albums only if they have photos. An album that is gone has no photos, which is not a failure.
  - The cursor is the date and id of the last photo, not a number, so a new photo moves no others.
  - Many photos have no date in them, and Android gives a negative one for broken dates. Both get the date of the file (`takenSeconds`). Otherwise they would come last, in 1970.
  - A photo outside the contract is left out, because it would end the session.
  - The whole photo is a file: `PhoneFiles.read` sends it.
  - Never log paths.
- `AlbumKey`: which album a photo is in, from its path, and the name and place of an album, from its id. So the id is also the cursor of a page. Without Android classes. Invariants:
  - The id of a folder is its path. The others start with a slash, which no path does.
  - Camera is `DCIM/Camera` with everything below it. Screenshots are all folders with that name. WhatsApp is everything below `WhatsApp/Media`, so that sent photos don't get an album of their own. Every other folder is one album, called like the folder.
- `MediaStorePhotos`: reads Android's media index, internal storage only. It uses the collection of files, which All files access opens, not the one for images. The system makes the thumbnails and keeps them.
- `PhoneNotificationListener`: the service that the system binds. It only passes on what the system says, and carries out what `PhoneNotifications` decides.
- `PhoneNotifications`: the current list, `updates()` with the differences for one Mac, `image(id)` and `perform(command)`. Invariants:
  - `updates()` compares what the Mac has with what exists now, so a slow network skips steps and never leaves a wrong list. Each notification is sent at most once per second.
  - It acts only on what exists and Macs were shown. A changed notification gives `Changed`, except a reply in the same conversation.
  - The summary of a group is hidden while the group has others, and cleared with the last of them.
  - Android does not enforce "only on an unlocked phone" for listeners, so it is checked here.
  - The system can drop the listener. `keepListening()` asks for it again.
  - Never log titles, texts, names or Android's keys: a key can contain a phone number.
- `PhoneTexts`: `answer(request)` for conversations, texts and contacts, `changes` for Macs, and `send(request)`. All always have an answer. It has no Android classes: `TextStore` is what it needs from the system, and `SystemTexts` is that. Invariants:
  - It only lists and sends. It never deletes, and never marks a text as read in Android's list, which only the default SMS app can.
  - `ReadMarks` remembers up to where Macs have seen each conversation, by time and id, and `unread` leaves those out. It must survive a restart, never goes back, and holds no names, numbers or texts (`SavedReadMarks`, in the preferences `read-texts`). A mark that changes something is a change for all Macs, one that doesn't is not, or Macs would mark forever.
  - A text is sent at most once, never again after a failure or a missing answer (`Unconfirmed`).
  - A text or conversation outside the contract is made valid or left out, because it would end the session.
  - The user can take the permissions back at any time. That is `NoAccess`, not an error.
  - Never log texts, names or numbers.
- `PhoneNumbers`: which numbers are the same (`key`), which can get a text, and `ContactNames`, the name for a number.
- `TextSender`: sends one text with Android's `SmsManager`, in parts if it is long, and waits up to 40 seconds until the mobile network took all of them. With two SIMs, it uses the default one for SMS.
- `PhoneCalls`: `states()` for Macs, `list(request)` for the history, and `perform(request)`, which always has an answer. It has no Android classes: `CallStore` and `CallController` are what it needs from the system. Invariants:
  - The sound of a call never leaves the phone, because Android gives it to no app. Macs can only choose where it goes.
  - Each call says what can be done with it now (`actions`), so that Macs show no button that can't work.
  - While `PhoneCallService` runs, it handles the calls, otherwise `SystemCalls`. If the service is allowed, what `SystemCalls` sees waits 1.5 seconds for it. Otherwise the same call would come up twice with different ids.
  - A call outside the contract is made valid or left out, because it would end the session.
  - Never log names or numbers.
- `SystemCalls`: sees and handles calls with normal permissions, for one call at a time. `CallTracker` turns the states of the phone into calls. Android says neither when an outgoing call was answered nor who holds, so there is no time for those. With a second caller, only Answer is offered: Android would end the other call instead of declining.
- `PhoneCallService`: an `InCallService` next to the app for calls, which the system starts for each call with `MANAGE_ONGOING_CALLS`. It knows every call, and can mute, hold and choose the device: with endpoints since Android 14, before that with audio routes and Bluetooth devices.
- `PhoneMirror`: `show(request)` is the whole answer to a Mac, `watcher` the name of the Mac that sees the screen, and `stop()` is for the phone's user. Without Android classes. Invariants:
  - The user is asked each time, and nothing is recorded before.
  - One Mac at a time, counted from the question on. Another one gets `BUSY`.
  - At most 8 frames are on their way (`MAX_ON_THE_WAY`). If the network is slower, the encoder waits and the screen skips frames. So the Mac never shows an old picture, and nothing piles up.
  - `show` uses a channel (`channelFlow`), not a plain `flow`: the recording can end while a frame waits to be sent, and a plain flow may not emit the reason after that. It would end the whole session.
  - Never log or save a frame.
- `ScreenCapture`: records with `MediaProjection` and compresses with `MediaCodec` (H.264). The system draws the screen into the encoder's surface, so the pixels stay on the GPU. The long side has at most 1,920 pixels, with up to 60 frames per second and 2 to 12 Mbit/s. Invariants:
  - A projection allows one virtual display. So a new encoder gives the same display its surface.
  - A new encoder starts when the screen was turned or its size changed, and when the Mac asks for a key frame.
  - Android ends the recording by itself, for example when the phone is locked (from Android 15 QPR1). Apps that protect their windows are black.
- `MirrorConsent`: gets the user's yes. With the app on screen, it opens Android's question at once. Otherwise a notification opens it, because Android allows no screen from the background. It waits 60 seconds.
- `PhoneControl`: carries out what a Mac's user does, one after the other, and knows whether the phone's user allows it (`isAllowed`). Without Android classes: `ControlTarget` is what it needs from the system. Invariants:
  - `ControlService` lets only the Mac control the phone whose request `PhoneMirror.shown` has, and only until the end of the recording.
  - The finger never stays down: it is lifted when nobody sees the screen any more, when the phone was turned, and when its end got lost.
  - What arrives while the finger moves is one movement, so it never falls behind.
  - A movement starts exactly where the last one ended, in whole pixels. Otherwise Android gives up the finger.
  - If the phone's user touches the screen, the rest of the Mac's finger is ignored.
  - Never log what is typed: it can be a password.
- `PhoneControlService`: the `ControlTarget` of the system, an accessibility service that the system binds. Invariants:
  - A slow answer to a gesture is not a failure. Giving up the finger then would leave it down for good.
  - Android hands a key to an app one step later than text. So before a text after keys, it waits until the app has them (`afterKeys`).
  - It waits up to a second for a text field that is just opening, because people type right after a tap.
  - The volume works as with the phone's own buttons: while nothing plays, the first press only shows the slider.
- `StayUnlocked`: whether the phone stays unlocked, because nobody can unlock it from a Mac, and Android ends the recording when it locks. The settings page has the switch, and the notification says "Stays unlocked". Only `Context.isUnlocked` and `SavedStayUnlocked` use Android. Invariants:
  - Off until the phone's user turns it on, and only while the phone is plugged in, with 3 seconds for chargers that are gone for a moment. A phone that is taken away must lock.
  - It never unlocks the phone, and lets go of a locked one. Otherwise the lock screen would stay on.
  - `PhoneControlService.keepUnlocked` shows a window of one transparent pixel with `FLAG_KEEP_SCREEN_ON`. It turns down the light (`screenBrightness`) and never covers the screen: a cover would be in the recording too.
  - The screen gets dark 30 seconds after the last touch. A Mac's finger doesn't count.
- `PaymentPause`: turns off both accessibility switches before the user pays, from the settings page or the notification, because many payment apps refuse to work with them. Without Android classes. Invariants:
  - It really turns them off (`disableSelf`). Never hide Orbynx from another app, and never call it an accessibility tool (`isAccessibilityTool`): it isn't one.
  - Android lets only the user turn them on again. So it remembers which ones were on, also after a restart, until each is on again (`turnedOn`, called by both services) or the user leaves them off.
- `PhoneClipboard`: `updates()` for Macs, `look()` when something was probably copied, and `run()`, which reads it. Without Android classes: `ClipboardReader` is what it needs from the system. Invariants:
  - It reads the clipboard only while a Mac subscribed to it, and keeps the text only that long.
  - The id of a text is Android's time of the copy. So the same copy has the same id also after a restart, and a new copy of the same text another one.
  - Android gives a locked phone's clipboard to nobody, so it waits until the phone is unlocked.
  - After a sign that something was copied, it looks after 250 ms, and once more after 750 ms if there is nothing new. A wrong sign costs only that. After a weak sign, such as a closed dialog, it looks only once.
  - Opening Orbynx also looks, in case a copy was missed.
  - Never log what was copied.
- `ClipboardWatchService`: the `ClipboardReader` of the system, an accessibility service that the system binds. Android tells no app in the background that something was copied. Invariants:
  - `CopySigns` looks for the system's words for Copy and Cut on what was tapped, and in short messages. Events are never kept or logged.
  - `WindowTrail` notices that a dialog was closed, from the names of the windows' classes. Android drops the tap on a button that closes its own dialog, because the button is gone before the tap is reported (`View.sendAccessibilityEventUncheckedInternal`). "Copy link" in WhatsApp is such a button. Never remove this sign because the others seem enough.
  - Don't rely on the system's own announcement of a copy: Android 15 makes it before its window is there, so it is usually lost (`ClipboardOverlayController.setClipData`).
  - Android gives the clipboard only to the app with the focus. So a window of one transparent pixel takes it for a moment. It has `FLAG_ALT_FOCUSABLE_IM`, which leaves the keyboard open.
  - What an app marked as sensitive (`EXTRA_IS_SENSITIVE`) isn't even read. Text and web links are taken as they are, and nothing is loaded from other apps.
- `NotificationReader`: turns Android's notification into the message. It leaves out ongoing and local ones, Orbynx's own and the work profile's, and buttons that open a screen, which Android blocks. It makes everything valid, because one strange notification must not end the session. Pictures come only from data in the notification, never from an address in it.
- `MacScreen`: the dashboard of one linked Mac (`Route.Mac`): its state, files and details, and Remove. It shows Connected while `MacSessions.connected` has the Mac. With one Mac, `DevicesScreen` shows it large (`MacHero`), otherwise each has a card. A Mac without a battery is drawn as a desktop. Features for one Mac go here.
- `SettingsScreen`: everything that is not about one Mac: what is shared with all Macs, the connection, the theme and this phone. `PhoneAccess` is what is allowed now, read again whenever the app comes on screen. Android has a different place for each permission, so each feature has a sheet that says what it is for and which switch to look for. A new permission belongs there, not on the page of a Mac.
- `Page`, `Group`, `Meter` (`shared/`): what all pages are made of. Use them for new pages, so that they look alike. A meter has one color, and says with words and an icon when something is wrong.
- `MainViewModel.routes`: the open pages, the last one on top. Android's Back closes one.
- `ThisPhone`: what Macs are told about this phone. The id is random and kept in preferences.
- `ThemePalette` and `ThemeStore` (`shared/Theme.kt`): the palettes and the one in use. `ThemeTones` has the colors that differ between light and dark. Invariants:
  - The ids, order and colors are the same as on the Mac. Ids are saved, so never rename one.
  - `canvas` is behind everything and `surface` is for cards. They are the same only in light palettes.
  - Text on the accent is `onAccent`, never white: the accents of dark palettes are bright.
  - A dark palette needs its own `windowTheme` with its canvas (`themes.xml`, `colors.xml`). The system uses it for the next launch, so that it doesn't flash white. `ThemePaletteTest` checks this and the contrast.
- `KeystoreStorage`: secrets in `noBackupFilesDir`, encrypted with a Keystore AES key. It never overwrites a secret.

**Tested:** unit tests (payload, validator, messages, framing, TCP, pairing, sessions) and device tests (Keystore, X25519, Room and its migrations, Noise, sessions) on an Android 17 emulator.
**Checked on 2026-12-23:** the app on the emulator, with its real screens, paired with the real Mac code over TCP: the Mac approving first and last, the Mac declining, linking again, and removing the Mac. The code came from adb, not the camera.
**Confirmed by the user on 2026-12-23:** linking a real phone (CPH2603, Android 15) with the running Mac app, with the Mac on the phone's hotspot.
**Release build, checked on 2026-12-23 on the emulator:** it opens, keeps the phone's identity, opens the scanner, and pairs with the real Mac code (linked, declined, still linked after a restart). The QR code was a picture read by ML Kit in a test copy of the build, not the camera.
**Announcing, checked on 2026-12-23:** the real phone (Android 15), locked and with the Mac on its hotspot, was found and reached by the Mac, using a test that ran the announcer. On the emulator, the app announced only while a Mac was linked and the app was open, and turning it did not interrupt that. Not tested: opening the app itself on the real phone.
**Mac page, checked on 2026-12-23 on the emulator** with a made-up Mac in the database: the card opens it, and Back and the system's back key return to the list.
**Sessions, checked on 2026-12-23:** the Mac's code linked with the app on the emulator, then reconnected to it: the new name was stored, pings were answered, another key got `notLinked`, a wrong id and a wrong phone key were refused, and removing the Mac on the phone ended the session with `notLinked`. The port was forwarded by adb, so mDNS was not part of it.
**Reconnecting, checked on 2026-12-23 with the emulator:** the Mac's own connecting code found the app with Bonjour, connected by itself and stayed connected for 35 seconds. Leaving the app ended the session and opening it connected again. Removing on either side told the other. The phone showed Connected and Linked at the right times. A relay on the Mac carried the connection, because the emulator is not on the local network.
**Real phone, checked on 2026-12-23** (CPH2603, Android 15, with the Mac on its hotspot, a debug build and the running Mac app): the Mac connected by itself and the phone showed Connected. Leaving the app or killing it ended the session, and opening it connected again within 5 seconds. Switching away for 1 to 3 seconds kept the session. When the screen turns off, the phone goes offline, as decided.
**Battery and screen time, checked on 2026-12-23 on the emulator** (Android 17): the Mac's code paired with the app, got the battery, saw it change from charging to 37% on battery, was told that screen time is not allowed, and got it by itself once it was. System UI's total equalled the system's own. The totals of an emulator are too high after the computer slept: it freezes with the app on screen.
**Confirmed by the user on 2026-12-23:** the battery and screen time of a real phone (CPH2603, Android 15) look right on the Mac's dashboard. Both apps were installed with `../orbynx-mac/scripts/install.sh` over wireless debugging, and the phone was still linked.
**In the background, checked on 2026-12-23 on an emulator** (Android 17), with a small stand-in for the Mac app that uses the real Noise library, over a port forwarded by adb. The session stayed open and every ping was answered within 40 ms while the app was swiped away, the screen was off and Doze was forced. Battery changes and the screen time arrived. After its process was killed, the system restarted both services within 2 seconds and the Mac could connect again. Removing the Mac stopped both and the notification. The release build connected, showed the notification, and stopped after removing the Mac.
**In the background on a real phone, checked on 2026-12-23** (CPH2603, Android 15, a debug build, the real Mac app, normal Wi-Fi): the Mac connected by itself, and the session went on after the app was swiped away. **Known problem:** about 30 seconds after the screen turns off, OPPO's battery manager freezes the process, although its foreground services run (log: `OplusHansManager: freeze uid … scene: LcdOff`). The session ends, and the Mac's new attempts get no answer. Not tried yet: allowing background activity for Orbynx in the phone's battery settings, and whether it connects again when the screen turns on.
**Files, checked on 2026-12-23 on the emulator** (Android 17), with the Mac's own code paired with the app over a port forwarded by adb and the app in the background: the top of the storage, folders, file types, and all 5,000 files of one folder in pages of 100 (9.3 seconds together). `Android/data` was refused as unreadable, and paths that lead out as not found. The user's side of allowing it was not part of this: adb turned on the access. The release build was only built, not run.
**Dark palettes, checked on 2026-12-24 on the emulator** (Android 17, debug build): Eclipse, Midnight and Nebula in the app, with the list, a made-up Mac's page, the remove dialog, the scanner and a cold start, and Copper as before. The others were seen only in the gallery. The release build was only built.
**Downloads, checked on 2026-12-24 on the emulator** (Android 17, debug build), with the Mac's own download manager connected to the app's services over a port forwarded by adb: a file of 300 MB with a pause in the middle had the same SHA-256 on both (about 40 to 70 MB/s), a folder with 400 small files took 1.2 seconds, and a small file arrived while the large one was paused. In another run, the phone closed the connection during the folder: the Mac connected again and everything arrived. `ForegroundServiceDeviceTest` also downloads 20 MB with no screen open, and checks that the wake lock is held during that and released afterwards. The release build was only built, not run.
**Offline after a hotspot restart, found on 2026-12-24** in the Mac's log (CPH2603, Android 15): the phone's hotspot restarted while the app ran on. For 6 minutes the Mac searched but never saw the name, also after linking again. It came back within a second of a change in the phone's internet connection. The app now announces anew after such a change. On the emulator (Android 17), a device test starts and stops the real hotspot twice, and the system's log showed the retry with each announcement. That emulator does not have the fault, and the phone's log was not available, so the fault inside Android is a conclusion from its source.
**Notifications, checked on 2026-12-24 on the emulator** (Android 17, debug build), with the Mac's own code over a port forwarded by adb: a new notification reached the Mac in about 0.4 seconds and turning on the access in 0.2. Replies, a button, snooze, clear and pictures worked. After the process was killed, the Mac connected again and got what had come meanwhile. `ForegroundServiceDeviceTest` reads, replies and clears with the app closed. Both settings buttons opened the right page. Before that, a throwaway build on the CPH2603 (Android 15) showed that OPPO freezes the app 12 seconds after the screen turns off, and that with the battery exemption notifications arrive at most 3.6 seconds late. The release build was only built, not run.
**Notifications on a real phone, reported by the user on 2026-12-24** (CPH2603, Android 15, debug build, normal Wi-Fi): WhatsApp, Gmail, SMS and Calendar work, without single results. The app then answered on the same port until 05:17 the next day, so the system never ended it overnight. Three short drops were the Mac's own Wi-Fi.
**Photos on a real phone, reported by the user on 2026-12-25** (CPH2603, Android 15, debug build): they work, without single results. The user asked for no emulator checks.
**Paging of photos, checked on 2026-12-25** with that phone's own index, read with adb, in the app's code on the Mac: 33 pages had all 6,520 photos once, 1,267 of them in the same second as another, and the largest page had 38 KB. It also showed 334 photos with a date before 1970, which came last until then.
**Messages on a real phone, seen in a screenshot from the user on 2026-12-25** (CPH2603, Android 15, debug build): the permissions, the conversations with contact names and unread counts, an open conversation, and a sent text.
**Messages, checked on 2026-12-25 with unit tests:** the contract, sessions, conversations, search, contacts and sending with a made-up store, and what was read on a Mac. The code that talks to Android (`SystemTexts`, `TextSender`) has no tests.
**Protocol Buffers, checked on 2026-12-25 with unit tests:** the 81 shared vectors, sessions, pairing and every feature. The device tests only compile, and the release build was only built.
**Protocol Buffers on a real phone, checked on 2026-12-26** (CPH2603, Android 15, debug build, the real Mac app, both installed with `../orbynx-mac/scripts/install.sh`): still linked after the update, the Mac connected by itself, and one connection stayed open for more than a minute. The app did not crash.
**One foreground service, checked on 2026-12-27:** 205 unit tests, and all 41 device tests on the emulator (Android 17, debug build). With no screen open, `ForegroundServiceDeviceTest` connects as a Mac, reads the battery, downloads 20 MB, uses notifications, and removes and links the Mac again, with exactly one Android service running. Photos, texts and an unreadable identity were not part of it. The release build was only built, not run.
**Mirroring, checked on 2026-12-27 with unit tests** (222 in all) **and on the emulator** (Android 17): all 41 device tests pass with the debug build. `ForegroundServiceDeviceTest` also records the real screen with the app closed: the question from a notification, turning the phone, a new key frame, Stop Mirroring, and a stop from the Mac. The Mac's own code, paired with the app over a port forwarded by adb, showed the screen upright and turned after a tap on Android's Share screen. In 20 to 30 seconds, 241 frames came from the debug build and 153 from the release build, at most 49 in one second, and none failed. Decoding took 2 to 3 ms. The emulator encodes in software, so this says little about the speed of a phone. While nothing moves, 10 to 11 tiny frames come each second. These runs found a mistake: stopping on the phone often ended the whole session (see `PhoneMirror`). It is fixed and has a test.
**Mirroring on a real phone, reported by the user on 2026-12-27** (CPH2603, Android 15, debug build, the real Mac app, both installed with `../orbynx-mac/scripts/install.sh`): it works, without single results. Before that, the phone was still linked after the update, and the Mac connected by itself and stayed connected for the 40 seconds that were watched.
**Control, checked on 2026-12-27 with unit tests** (233 in all) **and on the emulator** (Android 17): all 41 device tests pass with the debug build. `ForegroundServiceDeviceTest` also controls another app with the Orbynx app closed: a tap that lands within 2 pixels, a long press, a flick with its speed, typing with an emoji, Backspace, Delete, the arrows and Enter right after a tap on the field, both volume keys, Back, Home, Recents, notifications, the power menu, and the screen off and on again. The Mac's own code, with real mouse and key events in the phone's own window, did the same with a **release build** over a port forwarded by adb, and scrolled. Allow Control opened the accessibility settings. These runs found mistakes, which are fixed: a finger that stayed down on a busy phone, text that overtook keys, tiny scrolls that would have been taps, and an old notification that stayed (see `ForegroundService`). On this emulator, the video came up to 3 seconds late while something moved, and 11 to 33 ms while nothing did. All of that was its software encoder: 1 to 4 frames were on their way.
**Control on a real phone, reported by the user on 2026-12-27** (CPH2603, Android 15, debug build, the real Mac app): it works, also dragging on the screen in the phone's own window, without single results. At first nothing did, because the switch on the phone was still off and the drawn phone didn't say so. Now it does, and the notification has Allow Control. That button was added after the user's test: all 41 device tests pass with it, but nobody has pressed it yet.
**Staying unlocked, checked on 2026-12-27 with unit tests** (239 in all) **and on the emulator** (Android 17, debug build): all 42 device tests pass. `StayUnlockedDeviceTest` uses the real window: the screen stays on longer than Android's own time, gets dark after 30 seconds, stays dark when a Mac touches it, gets bright when someone touches the phone, can be turned off, and turns off after unplugging. The switch in the app did the same with the app closed. With a PIN, the phone was locked after unplugging, and stayed locked when it charged again. An emulator has no real light, so how dark it gets was not seen.
**Staying unlocked on a real phone, checked on 2026-12-27** (CPH2603, Android 15, debug build, charging by USB, while the Mac showed its screen): after 30 seconds, the brightness fell from 1799 to 35, the phone stayed awake, and the Mac stayed connected. This was watched for less than a minute. The user says that the picture on the Mac stays bright.
**Calls, checked on 2026-12-27 with unit tests:** the contract, sessions, the history with search and pages, and following calls, with a made-up store and controller. The code that talks to Android (`SystemCalls`, `SystemCallLog`, `PhoneCallService`) has no tests and never ran.
**Clipboard, checked on 2026-12-27 with unit tests** (268 in all): the contract, when it is read, what is left out, and the signs of a copy. `ClipboardWatchService` has no tests. That a window with the focus is enough to read the clipboard is taken from Android's source. After the installation on the real phone (CPH2603, Android 15, debug build), the system had bound the service, and its log showed that Orbynx could read the clipboard once. Which app was in front then, and whether the text reached the Mac, was not checked.
**Links that were not synced, found on 2026-12-27** by the user (CPH2603, Android 15) and in that phone's log: a text copied from WhatsApp's menu, with its message "copied", was read half a second later. Two copies from a dialog had no message, and Orbynx never tried to read them. `WindowTrail` is the fix. It has unit tests (274 in all).
**Clipboard on a real phone, reported by the user on 2026-12-27** (CPH2603, Android 15, debug build, the real Mac app): it works after that fix, without single results.
**The Mac's dashboard, its files, settings and the new design, checked on 2026-12-28 with unit tests** (315 in all) **and on the emulator** (Android 17, debug build): all 48 device tests pass. `ForegroundServiceDeviceTest` also loads a file from a Mac with the app closed, and `PhoneDownloadsDeviceTest` uses the real Download folder. The Mac's own code, in a test, linked with the app and connected over a port forwarded by adb. The dashboard showed the real battery, storage, memory and load of that Mac. Folders and pages opened, and files up to 400 MB had the same SHA-256 on both, also one whose connection was cut in the middle. Pause, a Mac that shares nothing, two Macs, and removing one worked. With the app in the background, a download ran at 60 to 80 MB/s, with its page open at 10 to 40: this emulator draws in software. All pages were looked at in Copper and Eclipse, some also in Obsidian, with large text and turned. These runs found mistakes, which are fixed: folders that a Mac no longer shared were still listed, and a cancel went to a Mac that doesn't know it. The release build opened, with its settings and the scanner, but was not linked with a Mac.
**Not tested yet:** the dashboard, files, settings and new design on a real phone, over Wi-Fi, with the running Mac app, with the screen off, and in a release build. Whether opening and sharing a downloaded file works with other apps: only the case without a matching app was seen. Also the clipboard on a phone in detail: whether ColorOS gives the window the focus over every app, and shows or announces a copy, which apps' copy buttons are missed (those without words, or with a message in another language than English), Ctrl+C on a keyboard, and whether the moment without focus disturbs an app. Also calls on a phone, apart from the permissions, which the user allowed on the CPH2603 on 2026-12-27: answering, declining with and without a text, ending, calling, two calls at once, two SIM cards, hidden numbers, and calls while the phone is locked. Whether `--call-audio` is enough for `PhoneCallService` is taken from Android's documentation and source, and some makers may change it. Also staying unlocked on a real phone for longer: unplugging, its fast charger, and what hours of the same picture do to the screen. Also control on a real phone in detail: how fast it reacts, OPPO's own gestures, turning the phone while touching it, a phone that is locked with a PIN, and other keyboards. Also mirroring on a real phone in detail: its speed, sharpness and delay were not measured, nor its battery use. Also turning and locking the phone, stopping on either side, starting it with the app closed, a long time, whether OPPO's battery manager disturbs it, and a release build. Also mirroring together with a large download. Also the single foreground service on a real phone with the Mac app. Also every feature with the new messages on a phone, and linking a phone with them. Also messages on a phone beyond the screenshot above: how fast a search is in many texts, the dialog for a new one, failures, long texts, two SIMs, what was read on a Mac after a restart of either app, and with the app closed or the screen off. Also albums on any phone: which ones the CPH2603 has, whether its gallery marks favorites in Android's index, and photos that are in no folder. Also scrolling through all photos on the real phone, and photos in a release build. Notifications on the real phone with the screen off and not charging, for a whole day, and real one-time codes. Also the new announcement after a hotspot restart on the real phone. Also downloads on a real phone, over Wi-Fi, with the screen off (OPPO's battery manager may still freeze the app, as above), and leaving the Wi-Fi in the middle. The dark palettes on a real phone, files on a real phone, the way to the "All files access" page, and taking the access back. Also the battery use of the background services, and whether a sleeping Wi-Fi chip misses the Mac's search; they do not start after the phone restarts, until the app is opened. Also battery and screen time in a release build on a real phone, removing on either side with a real phone, normal Wi-Fi, a sleeping Mac, a Mac window hidden for long, the release build on a real phone, a real phone with Android 17 (local network permission), and a phone whose clock is wrong (unit tests only).

**Files that a Mac sends, checked on 2026-12-29 with unit tests** (338 in all) **and on the emulator** (Android 17, debug build): with the app closed, `ForegroundServiceDeviceTest` declines an offer in its notification, accepts another one, and finds both files with the right content in their folder. The test plays the Mac. **Open:** the same test then failed 4 times in its later part on the control: three times at opening Recents, once because of a late video frame. The version before passed 5 of 5 runs, so look into this.
**Files that a Mac sends on a real phone, reported by the user on 2026-12-29** (CPH2603, Android 15): it works, without single results. The user said so again after the question was turned off by default and the notifications got the name of the file, with a debug build and the real Mac app. There are 339 unit tests. That "arrived" stays after the service started again has none. The device test was changed for all this, but only compiled, as the user asked for no emulator.
**Not tested yet:** offers on a real phone in detail: with the screen off, many or large files, after a lost connection outside unit tests, and in a release build, which was only built. The question in the app, the list and the switch were not looked at.

**Files to a Mac, checked on 2026-12-29 with unit tests** (356 in all): the contract, sessions, collecting, sending, a lost connection, stopping, and what the Mac answers. `SharedFiles`, `EdgePanel` and `SendActivity` talk to Android and have no tests. That an overlay gets files dragged from another app is taken from Android's source. The Mac's side has its own unit tests. It did not run on an emulator, as the user asked.
**Files to a Mac on a real phone, reported by the user on 2026-12-29:** it works, without single results.
**Not tested yet:** sending to a Mac in detail: which file managers let files be dragged to the panel, whether it is in the way of other apps, turning the phone, the Share sheet with several apps, files from a cloud, many or large files, a lost connection outside unit tests, the screen off, and a release build, which was only built.

**Pause for payments, checked on 2026-12-31 with unit tests** (364 in all) **and on the emulator** (Android 17): the button in the settings and the one in the notification turned off both switches in Android's list, in the debug build, and the one in the notification also in a release build. Turn On Again opened the accessibility settings. `PaymentPauseDeviceTest` uses the real switches. In a run of all 51 device tests, 50 passed. `PhoneFilesDeviceTest` failed once, right after the app's data was cleared, and then passed 3 times. `StayUnlockedDeviceTest` failed once on a freshly started emulator, and then passed 3 times. The cause of that one is not known.
**Crash of the panel, found on 2026-12-31** by a device test: with a linked Mac and Display over other apps allowed, the app crashed each time it showed the panel, also in the published APK 1.0. It is fixed and has a test (see `EdgePanel`). On the emulator, release build 1.0.1 installed over 1.0, kept the linked Mac, and did not crash.
**Not tested yet:** the pause on a real phone, whether each payment app works after it, and pausing while a Mac shows the screen.

**Decisions**
- **2026-12-31: Device ids and fingerprints are not shown on this phone**, as the user decided, like on the Mac. *Reason:* nobody needs them. Users compare the six digits when they link a Mac.
- **2026-12-31: A pause for payments turns off the accessibility switches**, as the user asked, after UPI apps refused to work. *Reason:* the check belongs to the payment apps, and Google exempts only reviewed services for people with disabilities. One tap is the least work that is still honest.
- **2026-12-29: The place for files is an overlay at the edge of the screen**, as the user asked for one that is always there. *Reason:* only a window over other apps can take what is dragged out of a file manager. Not every file manager lets files leave it, so the Share sheet and the system's list of files do the same.
- **2026-12-29: The Mac says that it takes files by subscribing to a topic of its own.** *Reason:* a phone ignores topics that it doesn't know, so both apps can be updated in any order.
- **2026-12-29: The phone takes files from a linked Mac without asking**, as the user decided. It replaces the decision of the same day to ask each time. *Reason:* both users approved the link, so the Mac is trusted, and a notification shows what comes and can stop it. Who wants to be asked can turn that on in the settings. The files go to `Download/Orbynx`, like those that the phone downloads.
- **2026-12-28: The phone asks the Mac for files with the messages that the Mac uses for the phone's**, over the same session. *Reason:* the rules are the same, and so is the code that checks them. The phone still never looks for Macs or connects to one.
- **2026-12-28: Files from a Mac go to `Download/Orbynx`, one at a time.** *Reason:* every file manager shows that folder, it needs no permission, and several at once would not be faster over one connection.
- **2026-12-28: Permissions moved from the page of a Mac to a settings page.** Asked for by the user. *Reason:* they hold for all Macs.
- **2026-12-28: No new library for the design.** *Reason:* the drawn Mac, the icons and the meters are a few shapes in Compose, and follow the palette.
- **2026-12-27: The clipboard is read with an accessibility service of its own.** *Reason:* since Android 10, only the keyboard and the app with the focus can read it. The other ways are replacing the user's keyboard, or reading the system's log, which needs adb and a yes each time. It is not a part of `PhoneControlService`, so that controlling the phone still needs no events, and the user can allow one without the other.
- **2026-12-27: Passwords that an app marks as sensitive stay on the phone.** *Reason:* on the Mac, other apps could keep them in a history of the clipboard.
- **2026-12-27: Calls work with normal permissions, and their audio only after a setup over adb.** *Reason:* Orbynx should not replace the phone's own app for calls, and muting or choosing the microphone needs `MANAGE_ONGOING_CALLS`. Android gives that to the companion app of a watch. Saying that a Mac is a watch would get it too, but it would tell the user something untrue.
- **2026-12-27: The screen travels as H.264 in the open Noise session**, over TCP and as Protocol Buffers, as the user asked. *Reason:* the session already encrypts and proves both devices, and every phone and Mac has H.264 in hardware. The Mac answers each frame, which keeps the delay small although TCP never drops anything.
- **2026-12-27: Macs control the phone with an accessibility service**, as the user asked for control. It replaces the decision of the same day to only show the screen. *Reason:* Android has no other way for an app to touch others. It asks neither for events nor for the content of windows, and works only for the Mac that the user lets see the screen.
- **2026-12-27: The phone can stay unlocked while it charges**, with `FLAG_KEEP_SCREEN_ON` in an overlay, as the user asked. *Reason:* no app may unlock a phone. The overlay belongs to the accessibility service, so it needs no permission to draw over other apps.
- **2026-12-27: Power locks the screen, and a long press opens Android's power menu.** *Reason:* no app may switch a phone off. In the menu, the Mac's user can.
- **2026-12-27: One foreground service runs all background services**, as the user decided. It replaces seven subclasses with a factory method. *Reason:* they differed only in what they created, and ran in the same process anyway. `MacSessions` and the background services stay as they were.
- **2026-12-25: Orbynx remembers by itself what was read on a Mac.** Asked for by the user. *Reason:* Android ignores changes to its texts from any app but the default SMS app. So that app still shows them as unread.
- **2026-12-25: Messages are SMS only.** *Reason:* Android gives other apps no access to RCS chats, and MMS has pictures and several recipients, which nobody asked for. Orbynx does not become the default SMS app, so the user's own one stays in charge.
- **2026-12-25: Photos come from the media index**, not from a search through the folders. *Reason:* it knows all folders, dates and sizes at once, leaves out hidden folders and the trash, and has thumbnails.
- **2026-12-25: Favorites come from Android's index (`IS_FAVORITE`).** *Reason:* it is the only list of favorites that other apps can read. A gallery app that keeps its own is not visible to Orbynx.
- **2026-12-24: The user gives the battery exemption in the app info**, not in a system dialog. *Reason:* the dialog needs a permission that Google Play allows only for some apps, and the direct page for one app's battery use is not a public API.
- **2026-12-24: The fake chat app in `androidTest` is written in Java.** *Reason:* it runs in the test app's own process, which has no Kotlin library.
- **2026-12-24: Files travel in the open Noise session**, as the user asked, not on a second connection and without TLS. *Reason:* the session already encrypts and proves both devices. Files are not compressed, and the socket buffers are left to the system: photos and videos are compressed already, and the system tunes the buffers better.
- **2026-12-24: The phone sends one file at a time and keeps no state about downloads.** The Mac asks for the rest of a file with an offset, and decides from size and date whether it is still the same. *Reason:* pausing and lost connections need nothing on the phone.
- **2026-12-23: Files are read with "All files access"**, not the system's folder picker. *Reason:* the user wants to browse all files and folders from the Mac at any time, also while the app is closed. The picker needs the phone's user for each folder and can't open the top of the storage.
- **2026-12-23: Folders are requested, not subscribed to**, in pages that continue after the last name. *Reason:* a folder can have thousands of files, a message at most 65 KB, and files change while someone browses.
- **2026-12-23: The phone stays connected in the background**, with foreground services and a permanent notification, as the user decided. It replaces decision 2 of `../orbynx-mac/docs/reconnect-plan.md` ("offline, as now"). The services were created with the factory method pattern, also as the user decided, until 2026-12-27.
- **2026-12-23: The phone announces itself and never looks for Macs**, with Android's own `NsdManager`. *Reason:* the user wants the phone to be reached from the Mac. No new dependency is needed.
- **2026-12-22: JCA for cryptography, not Tink.** Tink marks its `X25519` class as alpha and not for production. JCA has X25519 from API 33, so `minSdk` is 33.
- **2026-12-22: The identity key is encrypted by a Keystore key, not created inside Keystore.** Noise libraries usually need the raw private key. The file holds the 32-byte public key followed by the 32-byte private key.
- **2026-12-22: Room for saved Macs.** Every schema change needs a migration and a device test that opens a file of the old version. Commit the files in `app/schemas`. Their folder is named after the full class name of `DeviceDatabase`, so rename it if the class moves.
- **2026-12-23: Trusted Macs have their own table** (database version 2). *Reason:* every row in it was approved, so an untrusted address can never be taken for a trusted Mac.
- **2026-12-23: The Macs saved by the old connection test are deleted** (version 3), as the user decided. They have no key, so they could never become trusted.
- **2026-12-23: R8 shrinks the whole app**, not only some packages (`packageScope`, from the project template). *Reason:* limited to `androidx`, `kotlin` and `kotlinx`, it separated two Kotlin classes and the release build crashed on start.
- **2026-12-24: Six dark palettes** (Eclipse, Graphite, Midnight, Aurora, Nebula, Ember) next to the four light ones, as the user asked. The user picks one; the system's dark mode changes nothing.
- **2026-12-22: Jetpack Compose for the UI, with the Mac's palettes and ids.**
- **2026-12-22: CameraX with the bundled ML Kit model.** Codes are read on the phone and the scanner screen can follow the theme.
- **2026-12-22: Only private or link-local IPv4 addresses are accepted from a QR code**, so a code cannot send the phone to an internet server. The Mac only offers IPv4 today.

## 9. Decisions made with the Mac

All were approved by the user on 2026-12-22. The reasons are in the Decisions Log of `../orbynx-mac/AGENTS.md`. Ask before changing any of them: they affect both apps.

- **Noise configuration:** `Noise_XK_25519_ChaChaPoly_BLAKE2s`, from `../orbynx-shared` on both platforms.
- **The Mac's long-term key is in the QR code**, as payload version 2.
- **Message format:** Protocol Buffers, since 2026-12-25. Before that, it was 1 type byte followed by JSON, which the apps no longer read. Update both apps together.
- **Session time:** valid only while `exp - now > 0`, with no tolerance. The Mac checks again just before it stores the phone.
- **User confirmation:** both users confirm the same six digits.
- **Linking again** is allowed for the same id and key. A changed key is refused.
