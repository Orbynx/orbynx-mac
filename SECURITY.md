# Security policy

Orbynx gives a computer access to a phone, so security problems matter a lot. This document explains
how to report one, and what Orbynx does and doesn't protect against.

## Report a problem

Please don't open a public issue. Use
[a private report](https://github.com/Orbynx/orbynx-mac/security/advisories/new) instead, and include
the following:

- What an attacker can do, and what they need for it.
- The steps to reproduce it.
- The versions of both apps, macOS, and Android.

Leave out real messages, phone numbers, and keys. If the problem is in the protocol and affects both
apps, one report is enough.

Orbynx has no older releases that get fixes. Only the current state of `main` does.

## How Orbynx protects you

- **Each device has its own key.** It's an X25519 key pair, made on the device. On the Mac, the private
  key is in the Keychain, only on this device. It's never sent, synced, or logged.
- **Linking needs both people.** The QR code works once, for two minutes. Both people confirm the same
  six digits, which shows if someone else connected first.
- **The key is the identity.** Names and addresses are never trusted. A linked device that shows another
  key is refused, until you remove it and link it again.
- **Everything is encrypted.** Each session is a new `Noise_XK_25519_ChaChaPoly_BLAKE2s` handshake.
  Changed or repeated messages end the session.
- **What a phone sends is checked.** Sizes, names, paths, and pictures are validated before the app uses
  them. Downloaded files are marked as downloaded, so macOS checks programs before they open.
- **Private things stay in memory.** Notifications, messages, calls, and copied text aren't saved. macOS
  saves the text of a banner until it's removed, which Orbynx does when you've seen it and when it quits.
- **You decide what phones see.** No folder of this Mac is shared until you pick it, and hidden files are
  left out. The status of this Mac is shared unless you turn it off.

## What it doesn't protect against

- Someone who uses your unlocked Mac can use the linked phone, as far as the phone allows it.
- Malware on one of the devices can see what Orbynx sees there.
- Others on the same network can notice that a phone runs Orbynx, and recognize it again later: its
  announcement has a part of its public key's fingerprint. They can't read anything or connect.
- A linked phone is trusted. Files that it sends are saved without a question.

Orbynx uses reviewed libraries for encryption, but no one has audited the app as a whole.

## If you lose a device

On the other device, open the lost one in Orbynx and remove it. It can't connect any more after that.
