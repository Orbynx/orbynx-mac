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

### Layout and conventions

```
orbynx-mac/
  App/                 app shell: root view, routing, launch animation
  Security/            crypto + key storage (no feature logic)
  Features/<Name>/     one folder per feature (Pairing, Devices, Appearance, ...)
  Shared/              cross-feature, non-crypto utilities (incl. UI theme)
orbynx-macTests/       mirrors the source folders
scripts/test.sh        test runner (see below)
```

- The default actor isolation is MainActor. Domain and crypto types are marked `nonisolated` and `Sendable`.
- Errors use typed `throws(...)`, with one error enum per layer. Every error enum conforms to `LocalizedError`.
- Shared mutable state lives in `Synchronization.Mutex`, not in actors or locks.
- Tests use Swift Testing (`@Test`). Run them with `scripts/test.sh`, which runs everything, or narrow it: `scripts/test.sh Security`, `scripts/test.sh PairingServiceTests`, `scripts/test.sh PairingServiceTests/<test>`, `scripts/test.sh --list`.

### Security (`orbynx-mac/Security/`)

| File | Responsibility |
|---|---|
| `DeviceIdentity.swift` | Long-term identity: an X25519 key pair (CryptoKit `Curve25519.KeyAgreement`) and its fingerprint. |
| `DeviceIdentityManager.swift` | Loads the identity from the Keychain, or creates and stores it on first use. Caches it in memory. |
| `KeychainStore.swift` | Minimal generic-password Keychain wrapper with save, load, update and delete. |
| `KeyAgreement.swift` | X25519 key agreement followed by HKDF-SHA256. Parses and validates remote public keys. |
| `SecurityErrors.swift` | `KeychainError`, `KeyAgreementError`, `DeviceIdentityError`. |

Contracts Android must match:
- Identity key: X25519, exchanged as its **32-byte raw public key**. X25519 was chosen because it is the Noise `_25519_` static key type.
- Fingerprint: the **lowercase hex SHA-256 of the 32-byte raw public key**.

Invariants:
- The private key is stored as 32 raw bytes in the data-protection keychain. Service is `com.orbynx.identity`, account is `device-identity.x25519.private`, and access is `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, so the key is never synced or migrated.
- If the stored key is corrupted, loading throws `invalidKeyData`. It is **never** silently regenerated. On a `duplicateItem` race, the manager uses the key that was stored first.
- `KeyAgreement` rejects keys that are not 32 bytes, our own public key sent back (reflected), and an all-zero shared secret (RFC 7748 §6.1). The caller supplies the salt and info.
- The data-protection keychain needs the `keychain-access-groups` entitlement (`orbynx-mac.entitlements`). Without it, `SecItem*` calls fail with -34018.

Not implemented yet:
- Noise handshake and transport.
- Trusted-device store.
- Revocation.
- Detection of a changed remote identity.

### Pairing (`orbynx-mac/Features/Pairing/`)

| File | Responsibility |
|---|---|
| `PairingState.swift` | The state machine and its legal transitions. |
| `PairingSession.swift` | A single-use session (id, created/expires, endpoint, ephemeral key pair, remote fields) and `PairingEndpoint`, which validates host and port. |
| `PairingSessionManager.swift` | Creates and tracks sessions, enforces transitions and expiry, validates remote input, and derives the shared secret. |
| `PairingService.swift` | The flow coordinator (`@Observable`, MainActor). It is the **only** entry point for the UI and the network layer. |
| `PairingError.swift` | Pairing errors, plus mapping from `KeyAgreementError`. |
| `PairingPayload.swift` | The QR payload of a session: encodes it as an `orbynx://pair` URI, and decodes/validates one (pins the format in tests). |
| `LinkDeviceView.swift` | "Link New Device" screen: starts a session through `PairingService`, shows its QR code, countdown and expired/error states. Cancels the session when it leaves the screen. |

State machine:

```
waitingForDevice → exchangingKeys → verifying → paired
any non-completed state → expired | failed
paired, expired, failed = completed (terminal; never reusable)
```

Service API:
- `startPairing(endpoint:)` puts the session in `waitingForDevice`, ready for the QR code.
- `handleIncomingPairing(sessionId:remoteDeviceId:remotePublicKey:)` runs key agreement and moves the session to `verifying`.
- `approvePairing(sessionId:)` moves it to `paired` and returns the shared secret.
- `rejectPairing(sessionId:)` moves it to `failed(.rejectedByUser)`.
- `cancelPairing()` returns to idle.

Contract Android must match (shared secret):

```
ikm  = X25519(Mac ephemeral private key, Android public key)
salt = 16 raw bytes of sessionId (UUID)
info = UTF-8 "orbynx/pairing/v1"
out  = 32 bytes, HKDF-SHA256
```

Contract Android must match (QR payload, version 1):

```
orbynx://pair?v=1&sid=<uuid>&host=<host>&port=<port>&pk=<key>&exp=<unix>
```

- `sid`: lowercase canonical UUID. `port`: decimal 1–65535, no leading zeros. `exp`: whole Unix seconds, rounded down.
- `host`: UTF-8 bytes outside `[A-Za-z0-9-._~]` percent-encoded as uppercase `%XX`. Decoders reject other escapes.
- `pk`: the session's 32-byte raw X25519 **ephemeral** public key, base64url without padding (43 chars).
- Written in that order. Decoders accept any order, reject a missing or repeated parameter, and ignore unknown ones. A meaning change needs a new `v`.
- Golden vector: `PairingPayloadTests.golden`. Android must encode and decode it identically.
- The QR code uses error correction Q (`QRCodeMatrix`).

Invariants:
- Each session uses a fresh **ephemeral** key pair, never the long-term identity. The ephemeral private key and the secret stay in memory only.
- One session at a time: `startPairing` cancels the previous one. Requests and approvals for any session other than the current one throw `sessionNotFound`.
- Finished sessions are removed from the manager, so a replayed message gets `sessionNotFound`.
- The default TTL is 120 s. Expiry is applied whenever a session is read, and a timer also moves the UI to `expired` on time. Tests inject a fake clock through `waitUntil` and `now`.
- `PairingService.currentSession` never contains `sharedSecret`. Only `approvePairing` returns it. The secret is cleared when a session fails or expires.
- Remote input is untrusted. The device id must be ASCII `[A-Za-z0-9-_.]` and at most 128 characters. The public key is validated by `KeyAgreement`. Invalid input fails the session for good.
- Don't call `PairingSessionManager` from views or networking. Go through `PairingService`.

Not implemented yet:
- The network listener and transport. `LinkDeviceView.listenerPort` (47000) is a placeholder, and the QR host is the Mac's first active IPv4 address (`LocalNetworkAddress`).
- Noise handshake integration.
- User-facing fingerprint or SAS confirmation.
- Persisting the trusted device after approval.
- The QR payload does not carry the Mac's long-term identity or device name yet.
- The approval screen (the `verifying` state only shows a status line).

### Devices (`orbynx-mac/Features/Devices/`)

| File | Responsibility |
|---|---|
| `LinkedDevice.swift` | UI model of a linked device (fields follow §8) and `LinkedDevice.mocks`. |
| `DevicesView.swift` | Home screen: device cards with status and fingerprint, empty state, and the Link New Device button. |

Not implemented yet: the list shows `LinkedDevice.mocks`. It must read from the trusted-device store once that exists.

### Appearance (`orbynx-mac/Features/Appearance/`)

| File | Responsibility |
|---|---|
| `ThemeGalleryView.swift` | Theme gallery sheet: a live mini preview of every palette. Choosing one applies it right away through `ThemeStore`. |

### App (`orbynx-mac/App/`)

| File | Responsibility |
|---|---|
| `RootView.swift` | Splash, then routes between Devices and Link New Device. Owns the single `PairingService`. The header shows this Mac's identity fingerprint and the Themes button (⇧⌘T), which opens the theme gallery. |
| `SplashView.swift` | The launch animation (shortened when Reduce Motion is on). |

### Shared (`orbynx-mac/Shared/`)

| File | Responsibility |
|---|---|
| `Concurrency/Mutex+Dictionary.swift` | `Mutex.updateValue(forKey:ifMissing:_:)`: an atomic lookup, in-place mutation and write-back on a `Mutex<[Key: Element]>`. |
| `QRCode/QRCodeMatrix.swift` | Encodes text as a QR module grid (Core Image, ISO/IEC 18004), quiet zone trimmed. |
| `Networking/LocalNetworkAddress.swift` | This Mac's primary non-loopback, non-link-local IPv4 address. |
| `UI/Theme.swift` | Light-only design tokens: the selected palette's accent and ink, shared neutrals and status colors, type, card style, and button styles. |
| `UI/ThemePalette.swift` | The four palettes (Obsidian is the default, then Emerald, Sapphire and Copper) and `ThemeStore`, which saves the choice in user defaults under `orbynx.theme`. |
| `UI/QRCodeView.swift` | Draws a `QRCodeMatrix` with rounded modules. A test checks that the styled rendering still scans back to the payload. |
| `UI/OrbitMark.swift` | The animated Orbynx logo mark. |

Theme invariants:
- Views read accent colors through `Theme` (`Theme.primary`, `Theme.accent`, ...), never as hard-coded values, so they follow the selected palette. `Theme` reads the `@Observable` `ThemeStore.shared`, so a view redraws when the palette changes.
- A view that previews a specific palette (the gallery, `OrbitMark(palette:)`) takes the `ThemePalette` as a parameter.
- Neutrals and status colors (connected, warning, danger) are the same in every palette.
- Palette ids are saved, so never rename one. An unknown saved id falls back to the default.

Mutex invariants:
- The whole update runs under a single lock acquisition, and the body must not block.
- Changes are **written back even if the body throws**. `PairingSessionManager` relies on this to keep a `failed` or `expired` state that is recorded just before an error is thrown. Changing this would let a failed session be retried.

## Decisions Log

Record confirmed technical decisions here (date, decision, rationale).

- **2026-12-21: The long-term device identity is an X25519 key pair.** The public key is exchanged as its 32 raw bytes. The fingerprint is the lowercase hex SHA-256 of those 32 bytes. The private key is stored as 32 raw bytes in the data-protection keychain with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`. *Rationale:* X25519 (RFC 7748) is the static key type used by Noise `_25519_` handshakes, so the identity can serve as a Noise static key directly. It is also available on Android. Raw 32-byte keys need no extra encoding to stay compatible across platforms. Keeping the key on this device only meets the "never store private keys in ordinary files" rule (§11).
- **2026-12-21: The pairing shared secret is derived with HKDF-SHA256 from an X25519 key agreement against a per-session ephemeral key.** Inputs: `ikm = X25519(Mac ephemeral private, Android public)`, `salt = 16 raw bytes of sessionId (UUID)`, `info = UTF-8 "orbynx/pairing/v1"`, output 32 bytes. Remote keys that are not 32 bytes or that match our own key are rejected, and so is an all-zero X25519 result. *Rationale:* it uses only standard primitives (RFC 7748, RFC 5869) that Android can reproduce exactly. The session-id salt binds the secret to one pairing session, which prevents reuse or replay across sessions. The versioned `info` string lets the derivation change later without the two versions being confused. Any change to these inputs must ship on macOS and Android together.
- **2026-12-21: The pairing QR payload is a versioned `orbynx://pair?...` URI** (format in "Pairing" above). *Rationale:* a URI is plain text any QR scanner reads, a custom scheme lets the Android scanner reject unrelated codes (and could open the app from the system camera later), and Android parses it with standard URI tools. Base64url and strict percent-encoding keep each value to one canonical form. The payload only carries public data: the ephemeral public key, endpoint, session id and expiry. Changes ship on macOS and Android together, behind a new `v`.
- _Still open:_ Noise Protocol Framework is the preferred candidate for secure sessions but is not finalized (pattern, cipher and hash are not chosen yet).
