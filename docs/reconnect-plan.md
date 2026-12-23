# Plan: reconnecting to a linked phone

For `orbynx-mac` and `orbynx-android`. Written 2026-12-23. It replaces the connection part of step 5 in `../orbynx-android/docs/noise-and-discovery-plan.md`.

## 1. Result

A linked phone connects by itself. When Orbynx is open on both devices and they are on the same network, an encrypted session opens within a few seconds, with no code to scan. Later features (notifications, files, clipboard) send their messages through this session.

| Mac shows | Meaning |
|---|---|
| Connected | An encrypted session is open, and the phone proved that it is the linked one |
| Connecting | The phone just appeared on the network. The Mac is trying it |
| Offline | Not there, Orbynx is not open on it, or it could not prove who it is |
| Removed on phone | The phone's user removed this Mac. Link again, or remove the phone here |

"Connecting" replaces "Nearby": a phone that is nearby is now connected.

## 2. What I found

| Finding | Consequence |
|---|---|
| In Noise XK, the side that connects must know the other's key first. The Mac has stored the phone's key since pairing. | The Mac connects and the phone answers, as you decided. The handshake and library stay the same. Only the roles are swapped compared with pairing. |
| Someone who doesn't know the phone's key fails at the first handshake message. | The phone's open port gives strangers nothing. |
| Nobody else opens sessions, so both sides can't connect at the same moment. | The old plan's rule for two sessions at once is not needed. |
| Several parts of the app will send at the same time. Noise needs messages to leave in the order they were encrypted. | Each side gets one ordered way to send. |
| The Mac can't tell a wrong key from a dropped connection: in both cases, the phone just closes. | Both show Offline. |

**Prototype:** I ran the Swift code below against the Kotlin code below, on the emulator. A linked Mac got a session, and its new name was stored on the phone. A phone with another key was refused. Removing the Mac on the phone ended the session at once, and later attempts got `notLinked`. Steps 1 to 4 are now in the projects, with the changes listed under each step.

## 3. Decisions

All five were approved on 2026-12-23.

| # | Question | Recommendation | Why |
|---|---|---|---|
| 1 | When does the Mac connect? | By itself, as soon as it finds the phone | You linked it already. A Connect button would only add a step. |
| 2 | Phone in the background? | Offline, as now | Staying connected needs a permanent notification on the phone. Decide it with the first feature that needs it, probably notifications. |
| 3 | One side removes the other? | The other side is told, but keeps its entry until its user removes it | Nothing disappears without the user knowing why. |
| 4 | Show the connection on the phone too? | Yes, "Connected" instead of "Linked" on the Mac's card | The phone's user should see when a Mac is connected. |
| 5 | Remove button on the Mac? | Yes, in this plan | The Mac can't remove a phone yet. After reinstalling Orbynx on the phone, its old entry would stay forever. |

## 4. Shared contract

```
Mac                                       Phone
  | -- Noise XK with the pinned key -----> |  looks up the key the Mac proved
  | -- hello {device} -------------------> |  the id must match that key
  | <----------------- hello {device} ---- |  or notLinked, then it closes
  |            the session is open         |
  | -- ping, every 10 s -----------------> |
  | <------------------------------ pong - |
```

- The Mac connects to the port that the phone announces. The Mac is the Noise initiator, and the phone is the responder.
- `<device>` is the same object as in pairing. Its id and kind must match what is stored. Name, model and system are updated from it.
- Each side ends the session after 25 seconds without a message.
- The phone keeps one session for each Mac. A new one replaces the old one.
- `notLinked` can come instead of `hello`, or at any time later. The sender then closes.
- Pairing messages (`01` to `06`) are refused in a session, and session messages are refused while pairing.

| Type | Message | Direction | Body |
|---|---|---|---|
| `10` | `hello` | both, once | `<device>` |
| `11` | `ping` | Mac → phone | none |
| `12` | `pong` | phone → Mac | none |
| `13` | `notLinked` | either way | none |

## 5. Steps

### Step 1. Messages, both apps (done)

Add the four types to `PeerMessage` on both sides, with the same test vectors. Nothing uses them yet.

```swift
case hello(DeviceDescription)                                // 0x10 both ways: opens a session
case ping                                                    // 0x11 Mac → phone, every 10 s
case pong                                                    // 0x12 phone → Mac
case notLinked                                               // 0x13 either way: not trusted, or no longer
```

`PairingExchange` must refuse them. Its last case becomes `default: throw SecureChannelError.unexpectedMessage`.

**Added on request: a page for each device.** Clicking a device's card on the Mac opens `DeviceView`, and tapping a Mac's card on the phone opens `MacScreen`. They show what is stored about the device: name, model, system, type, linked date, id and full fingerprint. The Mac also shows the status, when the phone was last seen and the last connection. Later features for one device go there.

### Step 2. The phone answers (done)

A linked Mac that connects to the phone's port now gets a session. The current Mac app still works with it: its check only connects and closes.

| File | Change |
|---|---|
| `shared/TCPConnection.kt` | Can wrap a connection that a Mac opened. |
| `communication/SecureChannel.kt` | `respond`, and `send` keeps the order when several coroutines send. |
| `devices/MacSessions.kt` | New. The open sessions. |
| `devices/PhoneAnnouncer.kt` | Hands each visitor to `MacSessions`. Ends all sessions when it stops. |
| `devices/DeviceStorageManager.kt` | `find` a Mac by its key, and `describe` to update its name, model and system. |

What changed from the first draft:

- The phone reads the Mac's `hello` before it answers `notLinked`. Closing a connection with unread data can destroy the answer on its way.
- Removing a Mac tells it first and then deletes it. Deleting the last linked Mac ends the announcement, which ends every session at once. A Mac that no longer answers delays its removal by 2 seconds at most.
- Updating a Mac's name uses its own query, which never adds a Mac. Otherwise a Mac that is removed at the same moment could come back.

### Step 3. The Mac connects (done)

| File | Change |
|---|---|
| `Features/Devices/Session/DeviceSession.swift` | New. One open session. |
| `Features/Devices/Session/DeviceConnections.swift` | New. Keeps a session open with each phone. The only source of a device's status. |
| `Features/Devices/Session/DeviceDiscovery.swift` | Only finds phones. The check every 20 seconds is gone: the session replaces it. |
| `Features/Devices/Storage/TrustedDeviceStore.swift` | `publicKey(of:)`, and `recordConnection` also updates the name, model and system. |
| `App/RootView.swift` | Creates `DeviceConnections`, and runs it while the window is open. |

If a phone can't be reached, the Mac tries again every 20 seconds, and at once when Bonjour reports a change. After a session that worked, it tries again after 1 second.

What changed from the first draft:

- A phone can be listed at several places. The Mac tries the handshake at all of them, but says `hello` only on the first that succeeds. Two greetings would make the phone replace the first session with the second, over and over.
- The phone's kind must match too, and its new details are validated like in pairing.
- After `notLinked`, the Mac stops asking until the phone appears again or is linked again.
- Removing a phone never cancels a running attempt, so the phone is told even then. The Mac waits up to 2 seconds for the phone to hang up, because closing at once can lose the message.
- The last connection is stored when a session starts and when it ends.

App Nap: a small test app with a hidden window kept its 10-second timer within 0.7 seconds for 3.5 minutes, with and without `ProcessInfo.beginActivity`. So it is not used. Step 5 repeats this with the real app for longer.

### Step 4. Screens (done)

- **Mac:** the statuses of section 1. The device's page has Remove Device, with a question first, and explains what to do when the phone removed this Mac. The green dot pulses whenever a device becomes connected.
- **Phone:** the Mac's card and page show a green Connected while a session is open, otherwise a gray Linked.

### Step 5. Try it with a real phone (started)

Checked on 2026-12-23 with a CPH2603 (Android 15) and the Mac on its hotspot:

- The Mac connected by itself, and the phone showed Connected.
- Leaving the phone app or killing it ended the session. Opening it connected again within 5 seconds.
- Switching to another app for 1 to 3 seconds kept the session.
- When the phone's screen turns off, the phone goes offline (decision 2).

Still to try:

- Close and open Orbynx on the Mac while it is open on the phone.
- Turn the phone's Wi-Fi off and on, change networks.
- Put the Mac to sleep for a few minutes, and wake it.
- Hide the Mac's window for 10 minutes.
- Remove on each side, while connected and while offline, then link again.
- Both on normal Wi-Fi.

## 6. Tests

| Where | What |
|---|---|
| Unit, both | The four messages and their vectors. Each app refuses the other group of messages. |
| Unit, phone (`MacSessions`) | An unknown key gets `notLinked` and no session. The right key with another id is refused. A second session replaces the first. Silence ends it. Removing the Mac while connected, while offline, and in the middle of connecting. At most four visitors that have not proven a key. |
| Unit, Mac (`DeviceConnections`) | Connects when a phone appears, tries again after a failure, keeps the session if Bonjour drops the entry. Removed on either side. A phone removed while the Mac connects. No status without a session. |
| Mac, over loopback | A full session between two `SecureChannel`s. A phone with the wrong key never gets a session. |
| Emulator | The real handshake with the phone answering, and the port closing with the app. |
| Both together | The Swift and Kotlin code against each other, as in the prototype. |

## 7. Known limits

- The phone is connected only while Orbynx is open on it (decision 2).
- A phone that vanishes without a goodbye shows as Connected for up to 25 seconds.
- If the Mac removes a phone that is offline, the phone keeps the Mac on its list, and is never told. The Mac no longer connects to it, so the user has to remove it there.
- The phone's port is open on all of its networks. A visitor without the phone's key fails at the first message, and at most four unproven visitors are heard at once. Someone on the same network could keep those places busy and so delay a Mac.
- Both apps need the new version. With an old app on the phone, the Mac shows it as Offline.
