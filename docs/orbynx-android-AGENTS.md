# Orbynx Android — Agent Guide

This repository (`orbynx-android`) is the Android app of Orbynx. Its counterpart is the macOS app, `orbynx-mac`, normally checked out next to this one (`../orbynx-mac`).

Orbynx securely links a user's own devices and lets them talk directly over the local network, with no cloud server. The first goal is one Android phone linked to one Mac. This is a foundation for later features (notifications, files, clipboard), not a file-transfer app.

## 1. Current state and next task

**Android:** an empty Android Studio template. No activity, no networking, no crypto.

**Mac, already built:** device identity, pairing sessions, the QR code, the TCP listener, message framing and the trusted-device store. For now its listener sends every frame straight back (echo) and does not pair anything.

Build in this order. Finish and test each step before starting the next.

1. **Connection test (do this first).** Scan the Mac's QR code, connect over TCP, send the frame `hello from android`, and show the reply. Done when the reply equals what was sent and the Mac's log shows the message.
2. **Device identity.** Generate, protect and reload the long-term X25519 key.
3. **Noise handshake.** Blocked until the open decisions in §9 are made, for both apps together.
4. **Pairing.** Device details, user approval on both sides, storing the trusted Mac.
5. **Reconnect** with the stored identity, and **revoke**.

Out of scope until all five work: file transfer, notifications, clipboard, calls, automatic discovery.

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
- Test-message logging belongs to debug builds only, and is removed when the handshake replaces the echo.
- Compare secrets and authentication tags in constant time (`MessageDigest.isEqual`).

## 4. Contracts shared with the Mac

Put every vector below in a unit test.

### 4.1 QR payload, version 1

```
orbynx://pair?v=1&sid=<uuid>&host=<host>&port=<port>&pk=<key>&exp=<unix>
```

| Field | Rule |
|---|---|
| `v` | Decimal. Only `1` is supported; reject others. |
| `sid` | Session id: a lowercase canonical UUID, exactly 36 characters. |
| `host` | UTF-8. Every byte outside `[A-Za-z0-9-._~]` is written `%XX` in uppercase hex. |
| `port` | Decimal, 1–65535, no sign or leading zeros. |
| `pk` | The session's **temporary** X25519 public key: 32 raw bytes, base64url without padding, 43 characters. It is not the Mac's long-term identity. |
| `exp` | Expiry in whole Unix seconds. Codes last 120 seconds. |

Decoder rules:
- The text must start with exactly `orbynx://pair?`.
- Accept fields in any order. Ignore unknown fields. Reject missing or repeated ones, and any part without `=` or with an empty name.
- `host`: reject unescaped reserved characters, lowercase hex, escapes of characters that need no escaping, invalid UTF-8, an empty host, and leading or trailing whitespace.
- `pk`: reject padding, any other length, and text that does not re-encode to exactly the same string.
- Expiry is separate from decoding. Reject an expired code before connecting, with its own message. The phone's clock may be wrong, so the Mac has the final say.

Golden vector:

```
orbynx://pair?v=1&sid=6f1e2d3c-4b5a-4978-8a6b-5c4d3e2f1a0b&host=192.168.1.10&port=47000&pk=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&exp=1798000000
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
- It closes a connection that sends no complete frame for 30 seconds.

### 4.3 Device identity

- One long-term X25519 key pair for each app installation, created once and kept.
- The public key is exchanged as its **32 raw bytes**, never as X.509/SPKI. Java key APIs return an encoded form, so convert it.
- Fingerprint: lowercase hex SHA-256 of those 32 bytes.
- Vector: 32 zero bytes give `66687aadf862bd776c8fc18b8e9f8e20089714856ee233b3902a591d0d5f2925`.
- If the stored key cannot be read, report an error. Never replace it silently: that would change the phone's identity.

### 4.4 Pairing secret

This is what the Mac implements today. The Noise decision (§9) may replace it, so do not build on it before that is settled.

```
ikm  = X25519(phone long-term private key, pk from the QR code)
salt = the 16 raw bytes of sid, in the order they are written
info = UTF-8 "orbynx/pairing/v1"
out  = HKDF-SHA256(ikm, salt, info), 32 bytes
```

- The phone sends its **long-term** identity key, not a temporary one. The Mac stores that key when the user approves.
- Reject a key that is not 32 bytes, one equal to our own, and an all-zero X25519 result.

Vector (test keys only):

```
private key A  = 32 bytes of 0x11
private key B  = 32 bytes of 0x22
salt           = 00112233445566778899aabbccddeeff
info           = "orbynx/pairing/v1"
out            = 861c2487289cd5ee6c34325b85e4e47f802bdbaa832f06e59de95db2d274042e
```

The result is the same with A's private and B's public key, or B's private and A's public key.

### 4.5 What the phone reports about itself

The Mac rejects the pairing if any of these is invalid:

| Field | Rule |
|---|---|
| Device id | 1–128 ASCII characters from `[A-Za-z0-9-_.]`. Use a random UUID created once per installation, never a hardware id. |
| Name | e.g. `Pixel 9 Pro`. 1–100 characters after trimming, no control characters. |
| Model | e.g. `Google Pixel 9 Pro`. Same rule. |
| Operating system | e.g. `Android 16`. Same rule. |
| Kind | Exactly `phone` or `tablet`. |

How these are encoded inside a frame is **not defined yet**. Do not invent a format: see §9.

## 5. Project facts

- Package and namespace: `com.orbynx.orbynx_android`. One module, `:app`.
- `minSdk` 24, `compileSdk` and `targetSdk` 37, Java 11 bytecode.
- Android Gradle Plugin 9.5.3, Gradle 9.6.0. Versions live in `gradle/libs.versions.toml`.
- AGP 9 compiles Kotlin itself, so do not add the `org.jetbrains.kotlin.android` plugin.
- The template has AppCompat and Material, but no Compose, coroutines, camera or scanner library yet.

Set up in step 1:
- `AndroidManifest.xml` has no launcher activity. Add one.
- Add the `INTERNET` permission.
- **Local network permission:** Android 17 blocks local network access by default for apps targeting SDK 37. Declare `ACCESS_LOCAL_NETWORK` and request it at runtime on API 37 and later, before connecting. Handle refusal with a clear message. Follow the [official guide](https://developer.android.com/privacy-and-security/local-network-permission).
- Ask for the `CAMERA` permission only if the chosen scanner needs it, and only when the user starts a scan.
- `android:allowBackup` is `true` in the template. Exclude the identity key and trusted-device data from cloud backup **and** device transfer before step 2, or a restored phone could copy another's identity.

## 6. Code layout and conventions

Use the same areas as the Mac app, so matching code is easy to find:

```
app/src/main/java/com/orbynx/orbynx_android/
  app/                 activity, navigation, theme
  security/            identity, key storage, key agreement, handshake
  features/pairing/    QR payload, scanner screen, pairing flow
  features/devices/    trusted devices
  shared/networking/   framing, TCP connection
app/src/test/          unit tests, same folders
app/src/androidTest/   tests that need a device (Keystore, camera, UI)
```

- Kotlin only. Keep protocol code (payload, framing, key derivation) free of Android classes, so it runs in fast JVM unit tests.
- `android.util.Base64` does not work in plain JVM tests, and `java.util.Base64` needs API 26 or desugaring. Pick one approach and record it in §8.
- No network, crypto or disk work on the main thread. Use coroutines with `Dispatchers.IO`.
- Blocking socket calls ignore coroutine cancellation. Close the socket when the coroutine is cancelled.
- Set a connect timeout (10 s) and a read timeout. `soTimeout` applies to each read, not the whole frame, so enforce a deadline for the whole frame as well.
- Close the connection when the screen that owns it goes away.
- Use one sealed error type per layer, each with a message a user can understand. Do not swallow exceptions, and always rethrow `CancellationException`.
- Screens show state from a `ViewModel`. They never touch sockets or keys.

## 7. Build and test

```bash
./gradlew :app:testDebugUnitTest
```

```bash
./gradlew :app:installDebug
```

```bash
./gradlew :app:connectedDebugAndroidTest
```

Manual test with the Mac:
1. In `orbynx-mac`, run `scripts/run.sh`. It starts the app and follows its log.
2. Put the phone on the same Wi-Fi as the Mac. Guest and campus networks often block devices from reaching each other; a phone hotspot is a good fallback.
3. Click Link New Device on the Mac and scan the code within two minutes.
4. The Mac's log should show `Device connected from …` and `Test message (18 bytes): "hello from android"`.

Unit tests for step 1 must cover:
- The golden QR vector, and a rejected case for every decoder rule in §4.1.
- The golden frame, maximum size, empty and oversized payloads.
- Reading a frame that arrives one byte at a time, two frames in one read, and a connection that closes in the middle of a frame.
- A full exchange with a local `ServerSocket` that echoes frames.

## 8. Implementation log

Record what exists and which decisions were made (date, decision, reason). Keep it current: later sessions rely on it.

- Nothing implemented yet.

## 9. Open decisions

Ask before settling any of these. The first three affect both apps.

- **Noise configuration.** Noise is the preferred protocol, but the pattern, cipher and hash are not chosen. A candidate is `Noise_XK_25519_ChaChaPoly_SHA256`, where the phone learns the Mac's long-term key from the QR code. The QR code does not carry that key today, so this would need payload version 2.
- **Message format** inside frames for the device id, identity key and device details.
- **How the user confirms** they are linking the right device, for example by comparing a short code on both screens.
- **X25519 on older phones.** Android's built-in X25519 (`XDH`) starts at API 33, and `minSdk` is 24. Either use a library or raise `minSdk`.
- **Protecting the identity key.** One option is an X25519 key encrypted with an AES-GCM key held in Android Keystore, which works on all supported versions. The other is a key created inside Keystore, which needs API 33 and a Noise library that accepts a key it cannot read.
- **QR scanner library** and **UI toolkit** (Compose or Views).
- **Storage** for trusted devices. It holds public data only and never syncs to a cloud.
