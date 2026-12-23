# Plan: finding linked devices with Bonjour (mDNS)

For `orbynx-mac` and `orbynx-android`. Written 2026-12-23. It replaces the discovery part of step 5 in `../orbynx-android/docs/noise-and-discovery-plan.md`. The rest of that step, opening encrypted sessions, stays a separate step after this one.

## 1. Result

Each linked device shows its real status, without the user doing anything:

| Status | Meaning | When |
|---|---|---|
| Offline | Not on this network, or Orbynx is not open there | Now |
| Nearby | Its name is on the network **and** it answers | This plan |
| Connected | An encrypted session is open | The reconnect step, later |

**The Mac finds the phone, never the other way round.** The phone announces itself while Orbynx is open on it.

## 2. What I found first

| Finding | Consequence |
|---|---|
| The Mac shows Offline for every device because the store fills in that value. Nothing looks for devices. | Step 1. |
| A device that leaves without saying goodbye (Wi-Fi lost, app killed) stays listed. I advertised two services whose owner was gone. Both stayed listed, and neither answered within 6 seconds. A live one answered in under 40 ms. | Being listed is not enough. The Mac also checks that the device answers, and repeats it. |
| If a name is taken, Bonjour renames the second one to `name (2)`. | Compare only the first 16 characters. |
| A device that was just linked shows "Last seen: Never". | Show when it was linked, until something newer is known. |
| Apple requires the service type in `NSBonjourServices` ([TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)). | The Mac target gets an `Info.plist` with that one key. Xcode still generates the rest. |

## 3. Shared contract

- Service type: `_orbynx._tcp`, in the `local` domain. No TXT record.
- Instance name: the first 16 characters of the identity fingerprint, in lowercase hex. Vector: 32 zero bytes give `66687aadf862bd77`.
- Compare only the first 16 characters. The rest must be empty or start with ` (`.
- The advertised port must accept TCP connections. A connection that sends nothing is only a check, so close it quietly.
- **A name proves nothing.** Anyone on the network can advertise it. It may only change the text Nearby or Offline. Trust still needs the Noise handshake with the pinned key.
- Never store or send an address learned this way.

## 4. Steps

### Step 1. Mac (done 2026-12-23)

Tested with real Bonjour and a simulated phone on this Mac, checking every 3 seconds: Nearby 1 second after it appeared, Offline 11 seconds after it vanished without a goodbye, Offline 1 second after a goodbye. Not tested: macOS blocking the local network (only the notice itself was checked).

| File | Change |
|---|---|
| `Communication/Transport/OrbynxService.swift` | New. The service type and names of §3. |
| `Features/Devices/Session/DeviceDiscovery.swift` | New. Finds linked devices and checks that they answer. The only source of a device's status. |
| `Communication/Transport/TCPConnection.swift` | Can connect to a Bonjour service. |
| `Features/Devices/LinkedDevice.swift` | The status can be filled in. New `lastSeenAt`. |
| `Features/Devices/DevicesView.swift` | Shows the live status, how many devices are nearby, and what to do if macOS blocks the local network. |
| `App/RootView.swift` | Runs discovery while the window is open. |
| `Info.plist` | New. `NSBonjourServices`. |

How it works:

```swift
@Observable
final class DeviceDiscovery {
    /// macOS does not let the app use the local network.
    private(set) var isBlocked = false

    /// Every linked device with its live status, for the views.
    var devices: [LinkedDevice]

    /// Searches until the task is cancelled.
    func run() async
}
```

1. `run()` follows the trusted-device store. With no linked device it does nothing, so a new user is not asked for network access before they link something.
2. Bonjour reports the names on the network. Names of devices that are not linked are ignored.
3. For each linked device it finds, it opens a TCP connection and closes it. If that works, the device is Nearby.
4. It repeats this every 20 seconds. If the device does not answer twice in a row, it is Offline, although Bonjour may still list it.
5. If the device says goodbye, it is Offline at once.

### Step 2. Android (done 2026-12-23)

The phone only announces itself. It never looks for Macs, as the user decided. `devices/PhoneAnnouncer.kt` does it, with `NsdManager` and no new dependency:

```kotlin
class PhoneAnnouncer(
    macs: Flow<List<TrustedMac>>,
    fingerprint: () -> String,
    announce: suspend (name: String, port: Int) -> Unit,
) {
    /** Announces this phone while a Mac is linked, until cancelled. */
    suspend fun run()
}
```

- A `ServerSocket(0)` accepts connections and closes them. Nothing is read.
- It runs while the app is on screen, and for 5 seconds after. In the background the phone is Offline. Staying visible needs a foreground service with a permanent notification: a later decision.
- Android 17 needs `ACCESS_LOCAL_NETWORK`, which the scanner already asks for.

### Step 3. Try it with a real phone

- Open and close Orbynx on the phone, turn its Wi-Fi off, change networks, and put the Mac to sleep.
- The Mac on the phone's hotspot works: checked with a test that announced from the locked phone. Opening the app itself is still to be tried.

### After this plan: reconnect

Open an encrypted session with a nearby device, using its pinned key. That makes the status Connected, and replaces the check in step 1. It needs new message types, which both apps must agree on first.

## 5. Tests

| Where | What |
|---|---|
| Unit, Mac | Names: the vector, `(2)`, other names. Nearby only after an answer. A listed device that stops answering, one missed answer, goodbye. A device linked while its name is already listed. A removed device. Unknown names are never contacted. |
| Unit, Mac | A listener that accepts makes the check pass, and a closed port makes it fail. |
| On this Mac, by hand | Real Bonjour in the sandboxed app: a simulated phone appears, stops answering, and leaves. |

## 6. Known limits

- Anyone on the same network can see the 16 characters and recognize the device again later. Changing names need a shared secret, and can come later.
- Someone who copies a linked device's name can make it look Nearby. They gain nothing else.
- A phone that vanishes without a goodbye is shown as Nearby for up to about 30 seconds.
- Guest and campus networks often block Bonjour, or block devices from reaching each other. The device then stays Offline.
