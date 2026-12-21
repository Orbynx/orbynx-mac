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

## Decisions Log

Record confirmed technical decisions here (date, decision, rationale).

- _None recorded yet._ (Noise Protocol Framework is the preferred candidate but not yet finalized.)
