# Plan: the phone's notifications on the Mac

For `orbynx-mac` and `orbynx-android`. Written 2026-12-24. The decisions in section 3 were approved on 2026-12-24. Steps 1 to 7 are done: section 8 has the results. Step 8 (real phone) is not finished: the day was logged, and section 8 lists what is still open.

## 1. Result

The Mac shows the notifications that are on the phone, live. Clear one on either device and it disappears on both. From the Mac you can also reply, press a notification's buttons (such as Mark as read) and snooze it.

| Where | What you see |
|---|---|
| Notifications page (⌘5) | Every notification of the phone, stacked by app, with reply, buttons, snooze and clear |
| macOS banner | A new notification, with Reply and Clear in the banner itself |
| Sidebar | The number of notifications next to the page's name |
| Menu bar | A small Orbynx icon, so that it goes on when the window is closed (decision 1) |

**Transport:** the encrypted session that is open already: TCP on the local network, with `Noise_XK_25519_ChaChaPoly_BLAKE2s` on top. There is no new connection, port, key or library, and no server. Only new message types are added.

## 2. What I found

| Finding | Consequence |
|---|---|
| Android lets an app read other apps' notifications only through a `NotificationListenerService`. The system starts that one itself, once the user turns on Notification access. | The phone needs two services. The **listener** reads and acts. A new **foreground service** sends to the Mac and answers it, next to the four that exist. |
| A phone ignores topics it doesn't know, but closes the session on a message type it doesn't know. | The Mac subscribes to the topic `notifications`. It sends commands only after the phone answered that. So an old phone app keeps working. |
| `MacSessions.publish` sends all topics together, for `ReportService`. | It gets the topics as a parameter, so that each service publishes its own. |
| On the Mac, sessions belong to the window (`RootView.task`). Closing the window ends them. | Without a change, there are no banners while the window is closed. See decision 1. |
| Since Android 15, the system hides the text of notifications with one-time codes from most listeners ([official](https://developer.android.com/about/versions/15/behavior-changes-all)). The page exempts companion device apps, but [KDE Connect found](https://invent.kde.org/network/kdeconnect-android/-/merge_requests/492) that the role for computers needs an app that is part of the system. | One-time codes may not be readable on the Mac. In the tests they were, also on the real phone, but only from a test app (section 8). Real SMS and bank codes may differ. Orbynx shows what Android gives it, and doesn't try to get around this. |
| Since Android 13, apps installed outside a store can need one more step before Notification access can be turned on: "Allow restricted settings" in the app's info page. | The phone app explains this step. `scripts/install.sh` doesn't cause it, but opening a downloaded APK does (both tested on Android 17). |
| Some buttons open a screen on the phone. Android blocks that for apps in the background ([rules](https://developer.android.com/guide/components/activities/background-starts)). | Such buttons are left out. The Mac shows only what works from there. |
| An app can mark a button "only on an unlocked phone". Android checks this in its own notification list, not for listeners: in the test, such a button worked on a phone locked with a PIN. | Orbynx checks it itself, and refuses while the phone is locked. |
| OPPO's battery manager freezes the app about 30 seconds after the screen turns off (`orbynx-android/AGENTS.md` §8). | Without a battery exemption, nothing arrives while the screen is off. With it, notifications arrive up to about 6 seconds late (section 8). So the phone app must ask the user for it. |

## 3. Decisions

All seven were approved on 2026-12-24.

| # | Question | Decision | Why |
|---|---|---|---|
| 1 | What happens when the Mac's window is closed? | Orbynx stays connected, with an icon in the menu bar. ⌘Q ends it. | Notifications that need an open window are of little use. |
| 2 | macOS banners with the text? | Yes. macOS asks for permission once. | It is what makes the feature useful. But macOS then keeps the text in its own Notification Center, so it is no longer only in memory. Orbynx removes its banners when the phone clears them, when a device is removed, and when Orbynx starts or quits. |
| 3 | Which notifications are left out? | Ongoing ones (music, calls, running downloads), those marked "this device only", Orbynx's own, and the work profile's | They are noise on a Mac, or the app or employer didn't mean them to leave the phone. |
| 4 | Silent notifications? | On the page, but without a banner | The same as on the phone. Do Not Disturb on the phone also stops the banners. |
| 5 | Clear All? | The cards leave at once, with Undo for 4 seconds. Only then is the phone told. | Clearing can't be undone on the phone. |
| 6 | Reply while the phone is locked? | Yes, unless the app asks for an unlocked phone | The Mac proved its identity, and you are sitting at it. |
| 7 | Keep a history? | No. The page shows what is on the phone now. | Notifications are private. Nothing is saved or logged, like the screen time. |

## 4. Shared contract

```
Mac                                              Phone
  | -- subscribe {topics: [..., notifications]} -> |
  | <---- notificationSync {access, ids} --------- |  what exists now
  | <---- notificationPosted, one for each id ---- |
  |                                                |
  | <---- notificationPosted --------------------- |  new or changed
  | <---- notificationsRemoved ------------------- |  cleared on the phone
  |                                                |
  | -- pressNotification {request, text} --------> |  reply, or a button
  | <---- notificationResult {request} ----------- |
  | <---- notificationPosted or Removed ---------- |  what the app made of it
```

Since 2026-12-25, `../orbynx-shared/proto/orbynx/v1/notifications.proto` defines these messages. The fields below are those of that file, with Swift's names.

| Field | Message | Direction | Content |
|---|---|---|---|
| `20` | `notificationSync` | phone → Mac | `{"access", "ids"}` |
| `21` | `notificationPosted` | phone → Mac | `<notification>` |
| `22` | `notificationsRemoved` | phone → Mac | `{"ids"}` |
| `23` | `dismissNotifications` | Mac → phone | `{"request", "ids"}` |
| `24` | `pressNotification` | Mac → phone | `{"request", "id", "revision", "action", "text"}` |
| `25` | `snoozeNotification` | Mac → phone | `{"request", "id", "minutes"}` |
| `26` | `notificationResult` | phone → Mac | `{"request", "failure"}` |
| `27` | `loadImage` | Mac → phone | `{"id"}` |
| `28` | `image` | phone → Mac | `{"id", "png"}` |

`20` to `28` belong to a session, like `10` to `1F`, and are refused while pairing.

**`<notification>`** (a `PhoneNotification`, written as JSON to be easy to read)

```json
{
  "id": "<32 hex>", "revision": "<16 hex>",
  "app": {"id": "com.whatsapp", "name": "WhatsApp", "icon": "<32 hex>"},
  "title": "Maya", "text": "See you at 7?", "avatar": "<32 hex>",
  "messages": [{"sender": "Maya", "text": "See you at 7?", "time": 1798100000, "mine": false}],
  "time": 1798100000, "alerts": true, "clearable": true,
  "actions": [{"id": 0, "title": "Reply", "kind": "reply", "choices": ["Yes", "On my way"]},
              {"id": 1, "title": "Mark as read", "kind": "button"}]
}
```

- `id` is the first 32 characters of the hex SHA-256 of Android's notification key. The key itself can contain private text, such as a phone number, and has no fixed length. The id stays the same after the phone app restarts.
- `actions[].id` is the action's position in Android's notification.
- `revision` is a hash of all other fields except `alerts`, so that a change of Do Not Disturb is not a change of the notification. So the Mac knows after a reconnect what is really new, without comparing clocks.
- `alerts` is false for silent notifications, for Do Not Disturb, and for updates that the app wants to be quiet.
- **Limits:** at most 200 ids, the newest. Title 200 characters, text 4,000, reply 4,000, 10 messages of 1,000 characters, 5 buttons, 5 choices. The phone shortens until the message has at most 60,000 bytes. The Mac refuses anything larger.
- **Images** are app icons and the pictures of senders: PNG, at most 128 × 128 and 40,000 bytes. Their id is a hash of the content, so the Mac asks for each only once. `png` is missing if the image is gone.

**Rules**

- `notificationSync` replaces the list: whatever is not in `ids` is gone. The `notificationPosted` that follow fill it. Without Notification access, `access` is false and `ids` is empty.
- The phone sends the difference between what this Mac has and what exists now, not each event. A slow network then skips steps in between and never ends up with a wrong list. A notification that changes all the time is sent at most once per second.
- Clear All sends the ids that the user saw. One that arrives meanwhile stays.
- **The Mac never presses a button that the user didn't see.** If the revision has changed, the phone answers `changed`. A reply still goes through if the title and the reply action are the same, because chats often change while someone types.
- The phone answers every command once. `failure` is missing if it worked, otherwise `noAccess`, `gone`, `changed`, `locked` or `failed`. The Mac reads an unknown one as `failed`. "Worked" means that the phone handed it to the app, not that the message was delivered.
- The Mac may have 16 open requests, commands and images together. More ends the session, and so does a command outside this contract.
- `minutes` is 1 to 1,440. Android brings the notification back by itself.

## 5. Security and privacy

- **Anyone can write to this phone, so every notification text is untrusted.** The Mac shows it as plain text: no Markdown, no links to click. The phone removes control characters and those that reverse the direction of text. It must keep the joiner U+200D, or emoji such as 👩‍💻 fall apart, so the check for device names can't be reused.
- A strange notification from some app must never end the session. So the phone makes each one valid before it is sent, and leaves out what it can't.
- Images are decoded with a size limit, off the main actor. One that can't be read becomes the app's first letter.
- Only a Mac with an open session, so with a pinned key, can send commands. The phone acts only on notifications that exist and that it has shown to Macs.
- Text, names and images stay in memory. They are never logged or saved, and are forgotten when the device is removed. The exception is decision 2.

## 6. The phone

```
Android ──> PhoneNotificationListener ──> PhoneNotifications ──> NotificationService ──> MacSessions ──> Noise ──> TCP
 (binds it)   reads, clears, presses        the current list      in its own foreground service
```

| File | Change |
|---|---|
| `notifications/PhoneNotificationListener.kt` | New. The `NotificationListenerService`. Hands over what the system reports, and carries out commands. No other logic. |
| `notifications/PhoneNotifications.kt` | New. The current list as a `StateFlow`, `updates()` with the differences for one Mac, and `perform(command)`. |
| `notifications/NotificationReader.kt` | New. Turns Android's notification into the message: the filter of decision 3, text, chat messages, buttons, limits. |
| `communication/NotificationMessages.kt`, `PeerMessage.kt` | The types `20` to `28`, and `Topic.NOTIFICATIONS`. |
| `devices/session/MacSessions.kt` | `publish(publishers)`, a queue of commands for each session, and `answerNotifications(perform)`. |
| `background/BackgroundService.kt`, `ForegroundService.kt`, `AndroidManifest.xml` | The new service, see below. |
| `devices/MacScreen.kt`, `app/MainActivity.kt`, `app/MainViewModel.kt` | A Notifications row under "Shared with your Macs", with the button to the system settings and the hint about restricted settings. |

**Registered in the foreground services**, with the same factory method as the other four:

```kotlin
/** Sends the phone's notifications to the connected Macs, and does what they ask with them. */
class NotificationService(
    private val sessions: MacSessions,
    private val notifications: PhoneNotifications,
) : BackgroundService {
    override suspend fun run() = coroutineScope {
        launch { notifications.keepListening() } // The system can drop the listener: asks for it again.
        launch { sessions.publish(mapOf(Topic.NOTIFICATIONS to notifications.updates())) }
        sessions.answerNotifications(notifications::perform)
    }
}

class NotificationForegroundService : ForegroundService() {
    override fun createService() = NotificationService(app.sessions, app.notifications)
}
```

It is added to `SERVICES` and, with the type `connectedDevice`, to the manifest. It shares the one notification that the others show, starts and stops with them, and needs no new permission. The listener has its own entry in the manifest, protected by `BIND_NOTIFICATION_LISTENER_SERVICE`, so only the system can use it.

## 7. The Mac

| File | Change |
|---|---|
| `Communication/Messages/NotificationMessages.swift`, `PeerMessage.swift`, `ReportTopic.swift` | The types, their validation, and the topic. |
| `Features/Devices/Session/NotificationInbox.swift` | New. One for each device (`@Observable`): the list, the images, commands on their way. |
| `Features/Devices/Session/DeviceSession.swift`, `DeviceConnections.swift` | Sends commands and waits for their results, like `files`. Fills the inbox. |
| `Features/Notifications/` | New. `NotificationsView`, `NotificationStack`, `NotificationCard`, `ReplyField`, `AppFilterBar`, `NotificationText`. |
| `Features/Notifications/BannerCenter.swift` | New. macOS banners, with `UserNotifications`. |
| `App/AppServices.swift` | New. Owns what `RootView` owns today, so that it outlives the window (decision 1). |
| `App/MenuBarView.swift`, `MyApp.swift` | The menu bar icon: devices, number of notifications, Open Orbynx, Quit. One window instead of a `WindowGroup`, which could open a second one with a second set of services. |
| `App/DevicePage.swift`, `HomeView.swift`, `Sidebar.swift` | The page becomes available, with its number. |

The inbox is not part of `LinkedDevice`: every new notification would then draw the dashboard and its charts again. It is in Devices, not in Notifications, because the sidebar and the menu bar need it too.

**Banners:** one for each new notification with `alerts`. None for what was there when Orbynx started. After a reconnect, only for revisions the Mac has not seen, and more than three become one ("6 new notifications from Pixel 9"). No banner for the device whose Notifications page is in front.

### The page

```
 Notifications                                         ⌕   [ Clear All ]
 12 on Pixel 9 Pro

 ( All 12 )  ( ◉ WhatsApp 4 )  ( ◉ Gmail 6 )  ( ◉ Calendar 2 )

 ╭──────────────────────────────────────────────────────────────────╮
 │ (M)  Maya                                    WhatsApp · 2 min    │
 │  ◉   See you at 7?                                               │
 │      ╭ Yes ╮ ╭ On my way ╮                                       │
 │      ╭──────────────────────────────────────────────╮            │
 │      │ Reply to Maya…                             ➤ │            │
 │      ╰──────────────────────────────────────────────╯            │
 ╰──────────────────────────────────────────────────────────────────╯
   ╰──────────────────────── 3 more ────────────────────────────────╯

 ╭──────────────────────────────────────────────────────────────────╮
 │ (G)  Invoice for December                    Gmail · 14 min      │
 │      Your invoice is ready.       [ Archive ]  [ Snooze ⌄ ]  ✕   │
 ╰──────────────────────────────────────────────────────────────────╯
```

It uses what exists: `Theme` in all ten palettes, `cardStyle`, `entrance`, the button styles. Each app's stack gets a soft tint of its icon's main color, mixed into the palette, so that the page looks alive without leaving the theme.

### Motion

Motion shows what happened to a notification: where it came from and where it went.

| Moment | Animation |
|---|---|
| Page opens | Cards rise one after the other, 40 ms apart, only the first eight |
| New notification | It drops in from above with a spring, the others make room, and its edge glows once in the accent color |
| It changes | The text blends over, numbers roll |
| Stack opens | The cards behind fan out from under the first, and close the same way |
| Pointer on a card | It lifts by 2 points, its shadow deepens, the buttons fade in |
| Clear | The card slides right and fades, and the gap closes. With a trackpad, it follows two fingers and springs back if let go early |
| Clear All | The cards leave in a wave of at most 0.5 seconds, then the Undo pill rises. Undo plays it backwards |
| Reply | The Reply button grows into the text field. On sending, the text flies up into the chat as a bubble, the plane turns into a ring, then into a checkmark |
| Failed | The card comes back with a short shake, and says why in one line. A typed reply is kept |
| Sidebar number | Rolls, and the bell swings once |
| Nothing there | The Orbynx orbit moves slowly around a quiet bell: "All caught up" |

**Rules for smooth motion** (learned from the sidebar and Files):

- Only position, size of the whole card, and opacity move. No live blur, no animated shadow on more than one card at once.
- Lazy lists. No layout of off-screen cards.
- Measured with 100 notifications: no frame over 16 ms. If SwiftUI can't do that for stacks, they use Core Animation like `PageSlider`.
- With Reduce Motion, everything only fades.
- Everything also works without a pointer: arrow keys choose a card, R replies, ⌫ clears, Escape leaves the field. VoiceOver gets each button as an action.

## 8. Steps

Each step is finished and tested before the next. The phone goes first, as an old phone app closes the session on new messages.

| Step | What | Done when |
|---|---|---|
| 1. Try the risky parts | A throwaway build on the emulator and the CPH2603: the listener next to the foreground services, a reply, OPPO's freeze with the screen off (also with background activity allowed in its battery settings), restricted settings, a one-time code | We know what works. **If the phone stays frozen, we decide together before going on.** |
| 2. Messages, both apps | Types `20` to `28` with the same test vectors | Both test suites pass |
| 3. The phone reads | Listener, reader, list, and the row in the phone's settings | Real notifications appear correctly in a device test |
| 4. The phone sends and acts | `NotificationService` as the fifth foreground service, `MacSessions` | The device test reads, replies and clears over real Noise, with the app closed |
| 5. The Mac receives | Session, inbox, commands | The Mac's code works with the emulator, also after a lost connection |
| 6. The page | Cards, stacks, reply, clear, filter, motion | All of section 7, in a light and a dark palette, with the frame times measured |
| 7. Banners and menu bar | `AppServices`, `BannerCenter`, menu bar icon | A reply from a banner arrives with the window closed |
| 8. Real phone | WhatsApp, Gmail, SMS and Calendar over Wi-Fi, for a day | The list of what works is in `AGENTS.md` |

Both `AGENTS.md` files are updated in the step that changes them. Step 7 also changes a rule there: unfinished downloads now survive a closed window, and are deleted only when Orbynx quits.

### Results of step 1 (2026-12-24)

Tried on emulators with Android 17, with two throwaway apps outside the projects: a listener that runs next to two foreground services in one process, and a chat app that posts notifications.

| Tried | Result |
|---|---|
| Listener and foreground services in one process | Works |
| Reply, button, clear, snooze | All work. The chat app got the text of the reply, and a snoozed notification came back by itself |
| Button that opens a screen | Android reports success, but nothing opens. Leaving them out is right |
| Phone locked with a PIN | A reply works. **So does a button that is marked for an unlocked phone only.** Orbynx must refuse it itself |
| Screen off and deep sleep for 40 s | All 40 heartbeats answered, within 85 ms. A notification and a reply went through |
| Process killed | The system restarted the services and the listener within 2 seconds |
| Access turned off and on | The listener is told both times, and the process goes on |
| Phone restarted | The listener comes back by itself, the foreground services don't |
| Notification access page | Opens directly at Orbynx, one switch and one question |
| Installed with adb, as `scripts/install.sh` does | No restricted settings. Marked as a downloaded file, the switch is blocked |
| One-time codes | Not hidden. This emulator didn't recognize them as codes |

Learned for step 3: after a reply, the title and text of a chat still show the other person's last message. Only `messages` has the reply.

**On the real phone** (CPH2603, Android 15, the Mac on its hotspot, not charging), with the same two apps:

| Screen off, locked | Result |
|---|---|
| Without a battery exemption | OPPO froze the app after 12 seconds, although its foreground services and the listener ran. No heartbeat was answered any more, and a new notification didn't wake it |
| With the exemption, a heartbeat each second | All 69 answered, a notification and a reply went through. Too good: the traffic kept it awake |
| With the exemption, a heartbeat every 10 seconds, as in Orbynx | All 12 answered in 2 minutes. OPPO froze the app about 5 seconds after each one, and the next one woke it. Five notifications arrived after 0.1, 2.9, 0.1, 3.6 and 0.1 seconds. None was lost |
| With the exemption, a new connection after 30 seconds of silence | Answered at once |
| One-time codes from the test app | Not hidden |

What follows from this:

- **Step 3 also adds "Keep connected with the screen off"** to the phone's settings page: whether Orbynx has the exemption, and a button to the system's page for it. Without it, the page says that notifications stop when the screen turns off.
- The heartbeat stays at 10 seconds. A shorter one would save a few seconds and cost battery.
- Not tried: hours with the screen off, other phone brands, the exemption's battery use, codes from real SMS and bank apps. They are part of step 8.
- The phone user had given Orbynx the exemption already before this test.

### Results of steps 2 to 6 (2026-12-24)

| Step | Result |
|---|---|
| 2. Messages | The same vectors pass on both |
| 3. and 4. The phone | 161 unit tests and all device tests pass on Android 17. The device test reads, replies and clears over Noise with the app closed |
| 5. The Mac receives | The Mac's code with the real app on the emulator: a new notification after about 0.4 s, a reply back in the chat after 1.1 s. Pictures, a button, snooze, Undo and clear work, also after the phone app was killed |
| 6. The page | Looked at in Obsidian and Midnight. Reply, clear, Clear All, Undo and stacks tried with real key events. 342 Mac tests pass |

**Differences from the plan:** the phone's battery button opens Orbynx's app info, not the battery page, because Android has no public way to open that directly. The stack is part of `NotificationCard`, without a file of its own.

**Frame times**, optimized build, 100 notifications, a 60 Hz window:

| What | Slowest work in one frame | Late frames |
|---|---|---|
| Nothing happens | 0.3 ms | none |
| Stack opens | 16 ms | none |
| Reply opens | 9 ms | none |
| Undo | 13 ms | none |
| Page opens | 18 ms | 1 |
| Clear All | 25 ms | 1 |
| New notification | 24 ms (median of 14, at most 36) | 1 in 14 arrivals |
| Fast scrolling through an open stack of 37 | 25 ms | about 1 in 12 |

So the goal of 16 ms is **not met** for new cards, neither when one arrives nor when scrolling brings them in: SwiftUI needs that long to make a card. Drawing shadows, the age or VoiceOver's actions is not the reason (each was turned off for a test). The stacks don't need Core Animation.

**Not tested:** the trackpad swipe with real fingers (only its logic), Reduce Motion, VoiceOver, the other eight palettes, and notifications of real apps.

### Results of step 7 (2026-12-24)

| Tried | Result |
|---|---|
| Window closed, Orbynx in the background for 50 seconds | The session stayed open, every heartbeat was answered, and each banner was ready within 13 ms |
| Reply from a banner with the window closed | It reached the phone |
| Click on a banner, Open Orbynx, click in the Dock | The window opens. A banner opens it on that device's notifications |
| Closing the window while linking | Linking ends |
| Quitting | Takes about 0.1 seconds |
| All tests | 350 pass |

This was done with a simulated phone over real Noise, in the real app window, and with a stand-in for macOS's Notification Center.

**Added to the plan:** opening a device's Notifications page removes its banners. A reply that fails gets a banner that says why. Banners have no pictures, because macOS would write them to disk. Orbynx keeps its icon in the Dock without a window.

**Not tested:** real banners. macOS must first ask for permission, which only the user can give. So their look, their Reply field, and removing them when Orbynx quits are open, and also hours without a window and a sleeping Mac.

### Results of step 8 so far (2026-12-24 and 25)

CPH2603, Android 15, debug builds of both apps, normal Wi-Fi, with notification access and the battery exemption on.

| Tried | Result |
|---|---|
| Installing both apps over the old ones | The Mac connected by itself, and all five background services run |
| WhatsApp, Gmail, SMS and Calendar: banners, replies, Clear, clearing on the phone | The user reports that everything works, about 2 minutes after the installation. No single results were given |
| 24 hours, from 15:26 to 15:26. Every 5 seconds, a script noted whether Orbynx had a connection | The Mac's lid was closed for about 22 hours of it, so this was no day of normal use |
| Drops with the lid open, on the same Wi-Fi (3) | Each time, the Mac itself had lost its Wi-Fi ("No network route" in the system's log). Orbynx connected again by itself, after 41, 5 and 20 seconds |
| The phone's app overnight | It answered on the same port from 15:26 to 05:17, so it was never restarted. In the morning, the Mac was connected 3 seconds after it had joined the Wi-Fi |
| On another network | The Mac moved to a hotspot at 05:20. No phone announced itself there, also not at 15:30 |

**Still open:**
- Whether the text of a real one-time code is shown or hidden: the user did not say.
- A message while the screen is off and the phone is not charging. The phone was charging all the time, and its screen had been off for 16 seconds.
- Banners that go when Orbynx quits. Orbynx had not been restarted since the installation.
- Whether that hotspot was the phone's own. If so, and Orbynx ran on it, the announcement after a hotspot restart still fails.
- A day of normal use. While the Mac sleeps, no banners can come. What came meanwhile should arrive after it wakes: nobody has checked that yet.

## 9. Tests

| Where | What |
|---|---|
| Unit, both | Vectors for each message. Every limit, one over it, and unknown values. Refused while pairing. |
| Unit, phone | The filter of decision 3. Shortening to 60,000 bytes with emoji. Direction characters removed, joiners kept. Differences: posted, changed, removed, and many changes while the network is slow. Every failure, above all `changed` and `locked`. The 17th command. |
| Device, phone | A test app posts a chat, a reply arrives in it, clearing works, a removed access is noticed. Five foreground services run, and stop after the last Mac was removed. |
| Unit, Mac | The inbox after a sync, a lost connection and a removed device. Which notifications get a banner. Undo of Clear All. An old phone that never answers. |
| Mac, over loopback | `FakePhone` with the real Noise library, also during a download. |
| Mac, by eye | Each animation, Reduce Motion, VoiceOver, all ten palettes. |

## 10. Known limits

- One-time codes may be hidden by Android 15 and later (section 2).
- The Mac can't open the notification's app on the phone.
- "Sent" means that the phone's app took the reply. If WhatsApp then has no internet, only the phone shows it.
- A phone that is offline shows its last list, without buttons.
- After the phone restarts, nothing arrives until Orbynx is opened there once, as today. Android would allow starting after a restart for this type of service, but that is a separate change.
- Not in this plan: pictures inside notifications, ongoing calls and music, muting single apps on the Mac, opening Orbynx at login.

## 11. Sources

- [Notification listener](https://developer.android.com/reference/android/service/notification/NotificationListenerService), read in the Android 37 SDK source on this Mac.
- [Starting foreground services from the background](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start) and [the types that a restart may not start](https://developer.android.com/about/versions/15/behavior-changes-15).
- [Restricted settings](https://www.kaspersky.com/blog/android-restricted-settings/49991/).
- [Text input in macOS notifications](https://developer.apple.com/documentation/usernotifications/untextinputnotificationaction), from macOS 10.14.
