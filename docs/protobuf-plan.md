# Plan: Protocol Buffers for the messages

For `orbynx-mac` and `orbynx-android`. Written 2026-12-25. The user approved the decisions in section 3 on the same day. All steps are done, except that you have not reported yet how the features work on the real phone (step 5): section 6 has the results. Steps 2 to 6 are on the branch `protobuf` of each repository.

## 1. Result

The messages between the devices are described once, in `.proto` files. One command generates the Swift and the Kotlin/Java types from them, with their encoding and decoding.

| | Today | After |
|---|---|---|
| Where a message is defined | Twice by hand: 10 Swift files, 7 Kotlin files, and a table in `AGENTS.md` | Once, in `.proto` |
| Type byte and `switch` | By hand: one line for encoding and one for decoding, for each of 47 messages, in both apps | Generated (`oneof`) |
| Body | JSON, by `Codable` and `kotlinx.serialization` | Protobuf |
| Pictures of notifications | Base64 in JSON | Bytes |

**What stays the same:** TCP, frames, the Noise handshake and encryption, the QR code, Bonjour, the stored keys and devices, and the order of the messages. Linked devices stay linked.

**What Protobuf doesn't do:** it checks types, not values. Every limit (`isValid`) stays handwritten in both apps.

**The cost:** the JSON bodies are encoded by libraries already, so only the `switch` and the doubled types go away. In exchange, both apps get a runtime library, and most of the code that uses a message changes (section 4).

## 2. What I found

### Installed on this Mac

| Tool | Version | Note |
|---|---|---|
| `protobuf` (Homebrew) | 37.1 | The newest release |
| `swift-protobuf` (Homebrew) | 1.44.0 | The newest release. This is only the generator. The app also needs the library. |
| `protoc` in the terminal | **35.1** | Comes from miniconda, which is first in `PATH` and hides 37.1. `cargo proto` must use the one from Homebrew. |

### Research

| Finding | Consequence |
|---|---|
| Google recommends the Lite runtime for Android ([lite.md](https://github.com/protocolbuffers/protobuf/blob/main/java/lite.md)). | Android gets `protobuf-kotlin-lite` 4.37.1. |
| Code from a newer `protoc` is not supported with an older Java runtime ([guarantee](https://protobuf.dev/support/cross-version-runtime-guarantee)). `protoc` 37.1 belongs to Java 4.37.1. | `cargo proto` refuses any other `protoc`, so that `brew upgrade` can't break this quietly. |
| Java 4.x is supported until 31 March 2028. 5.x is planned for early 2027 ([versions](https://protobuf.dev/support/version-support/)). | Start with 4.37.1. |
| `swift-protobuf` has a build plugin for Xcode. Its docs recommend it only for "leaf packages", because Xcode doesn't find `protoc` well ([docs](https://github.com/apple/swift-protobuf/blob/1.44.0/Sources/protoc-gen-swift/Docs.docc/spm-plugin.md)). | Not used. |
| The Gradle plugin works with Android Gradle Plugin 9 since 0.10.0 ([release](https://github.com/google/protobuf-gradle-plugin/releases/tag/v0.10.0)). Its tests cover 9.0.1 and an alpha of 9.1. We use 9.5.3. | Not needed: one command can generate for both apps. |
| The Lite runtime finds fields by name, which R8 can break. | A keep rule in the module, and a run of the release build. |
| `project.xcproj` refers to a local package by its folder, and the one of `orbynx-noise` is called `apple`. | The generated Swift becomes a second library in that package, not a package of its own. |
| `cargo android` deletes `packages/android/src/main/kotlin` each time it runs. | The generated Kotlin needs a Gradle module of its own. |
| The name `orbynx-noise` is also in two labels that both devices mix into the pairing code (`src/verification.rs`). | They stay as they are when the repository is renamed. Otherwise a new app and an old one can't connect. |

### Tried with the installed tools

I wrote the whole contract as `.proto` files (appendix) and ran it through `protoc` 37.1, for Swift, Java Lite and Kotlin. It worked without warnings.

- Swift keeps today's names, such as `FileEntry`, and everything is `nonisolated`. That matters because the app's default is MainActor.
- The numbers of the `oneof` can be the same as today's type bytes.
- An old app and a new one refuse each other's messages, and never misread them: a JSON `hello` fails to decode as Protobuf, and the new one starts with `82`, which is no type today.

| Message | JSON | Protobuf |
|---|---|---|
| `battery` | 47 bytes | 9 bytes |
| `hello` | 92 | 51 |
| A chat notification with two messages | 563 | 284 |
| A picture of 40,000 bytes | 53,387 | 40,043 |
| `ping` | 1 | 3 |
| A part of a file with 61,440 bytes | 61,445 (no JSON) | at most 61,455 |

Compiling the generated code came with step 1 (section 6).

## 3. Decisions

| # | Question | Decision | Why |
|---|---|---|---|
| 1 | Where do the `.proto` files live? | In `orbynx-noise`, renamed to `orbynx-shared`, as you suggested. Only the repository gets the new name. The Rust library inside is still called `orbynx-noise`, and `OrbynxNoise` in the apps. | Both apps use that repository already, and it has the packages and the build command. The library is still only about Noise, so its name stays right, and no `import` changes. |
| 2 | Do the generated types replace ours, or do we convert between them? | Replace them | Converting needs two handwritten functions for each type in each app. That is more code by hand than today. |
| 3 | How is the code generated? | A new command, `cargo proto`, for both apps. Git ignores the result, as for `cargo apple` and `cargo android`. | The same `protoc` makes both sides, and Xcode and Gradle need no plugin. The result is about 47,000 lines, 34,000 of them Java. |
| 4 | Can a new app talk to an old one? | No. Both are updated together. | Supporting both formats would keep all the old code. `scripts/install.sh` updates both anyway. |

An alternative to know about: Square's Wire also reads `.proto` files and makes Kotlin data classes, which are closer to our code. I did not examine it, because you chose Google's.

## 4. What changes in the code

### The shared repository

`+` marks what is new:

```
orbynx-shared/                  was orbynx-noise
  src/, tests/                  the Rust library orbynx-noise, unchanged
+ proto/orbynx/v1/              the contract: device, page, reports, files, photos, notifications, texts, peer_message
  xtask/                        cargo apple, cargo android, + cargo proto
  packages/apple/               one Swift package with OrbynxNoise and + OrbynxProtocol (swift-protobuf, exactly 1.44.0)
  packages/android/             the Gradle module of the Noise library, unchanged
+ packages/android-protocol/    a Gradle module with the generated Java and Kotlin, protobuf-kotlin-lite 4.37.1 and the R8 rule
```

`cargo proto` checks the versions, then runs this. It needs neither the NDK nor a build of the Rust library, so it takes seconds:

```bash
"$(brew --prefix protobuf)/bin/protoc" -Iproto \
  --plugin="$(brew --prefix swift-protobuf)/bin/protoc-gen-swift" \
  --swift_opt=Visibility=Public --swift_opt=FileNaming=DropPath \
  --swift_out=packages/apple/Sources/OrbynxProtocol \
  --java_out=lite:packages/android-protocol/src/main/java \
  --kotlin_out=lite:packages/android-protocol/src/main/kotlin \
  proto/orbynx/v1/*.proto
```

What the rename touches:

| Where | Change |
|---|---|
| GitHub and the folder on this Mac | `orbynx-noise` becomes `orbynx-shared`. GitHub forwards the old address. |
| `orbynx-mac` | One path in `project.xcproj` |
| `orbynx-android` | One path in `settings.gradle.kts` |
| Documents | The `AGENTS.md` of all three repositories and the `README.md` |
| **Not changed** | The crate, `OrbynxNoise`, `uniffi.orbynx_noise`, `:orbynx-noise`, and the two labels in `src/verification.rs` |

### Both apps

| Now | After |
|---|---|
| `PeerMessage.encoded()` and `init(decoding:)`, `encode()` and `decode()` | `serializedData()` and `PeerMessage(serializedBytes:)`, `toByteArray()` and `parseFrom()`. Any failure, or no content, stays `unexpectedMessage`. |
| `case .battery(let status)` in Swift | The same, on `message.content` |
| `is PeerMessage.Battery ->` in Kotlin | `ContentCase.BATTERY -> message.battery` |
| `String?`, `nil` | `hasCursor` and `cursor`. Reading without asking gives `""` or `0`. |
| `isValid`, `displayName`, limits | The same code, as extensions |
| `Page<Item>` | Protobuf has no generics, so each list has `items`, `next` and `total`. `Page` stays as a type inside each app. |
| `encodedSize()` with JSON, for pages | `serializedSize` |

`FileData`, `Thumbnail` and the other names stay. Two get the same name in both apps: `TextMessage` (`Text` in Kotlin) and `PhoneContact` (`Contact`).

**Size:** on the Mac, 53 files in `Features` and 31 test files name one of these types. On Android, `PeerMessage` alone is used 175 times in the app and 353 times in tests. Android is the larger part.

### Rules that are easy to miss

1. **A missing field no longer fails.** JSON refuses a message without `kind`, while Protobuf reads it as `KIND_UNSPECIFIED`. So `isValid` must refuse what JSON refused: an unspecified kind of file or device, and a missing `page`, `app`, `device` or `text`. Each gets a test.
2. **Unknown values keep their meaning:** an unknown battery state is `unknown`, an unknown failure is `failed`, an unknown reason is `unreadable` or `refused`.
3. **The largest parts shrink.** The envelope takes up to 15 bytes. A thumbnail of 65,514 bytes, allowed today, would not fit in a frame. The new limit for `fileData` and `thumbnail` is 65,500.
4. **The `revision` of a notification is a hash of the encoded message.** Protobuf [doesn't promise](https://protobuf.dev/programming-guides/serialization-not-canonical/) the same bytes after an update of the library. Then old notifications would look new on the Mac. So it gets a hash of its own over the fields.
5. **Generated types print their content** in `toString()` and `debugDescription`. The rule that nothing is logged stays, and now also covers `FileData`, which hides its bytes today.
6. **Field numbers are never reused.** A removed one becomes `reserved`.
7. **A new message still needs care:** a device that doesn't know it closes the session, as today. Protobuf would allow ignoring it, but that is a change of its own.

## 5. Steps

Each step ends with its tests. Steps 3 and 4 are on a branch in each repository and are merged together, because only both work.

1. **Rename and set up.** Done.
   1. Rename the repository and its folder, and change the paths and documents. Both apps must build as before.
   2. Add `cargo proto` with only `ping` and `hello`, and the two libraries. Encode and decode one message in a test in each app, and build the Android release with R8. *This answers what I could not try. If it fails, the messages are still as they were.*
2. **The contract.** All 47 messages. New test vectors as hex, made with `protoc --encode`, so that neither app checks itself. The same ones go into `PeerMessageTests` and `PeerMessageTest`.
3. **The Mac.** `SecureChannel` first, then validation, `DeviceSession`, each feature, `FakePhone` and the tests. Remove the handwritten types.
4. **Android.** `SecureChannel`, validation, `firstPage`, the notification hash, `MacSessions`, each feature and the tests. Remove `kotlinx-serialization-json` and its plugin.
5. **Real devices.** Install both with `scripts/install.sh`, the phone first. You try linking a phone again, battery, files with a download, photos, notifications with a reply, and texts.
6. **Documents.** In both `AGENTS.md`: the contract points to the `.proto` files, the table of JSON bodies goes, the decision of 2026-12-22 (type byte and JSON) is marked as replaced, and the setup is explained.

## 6. Results

**Step 1, 2026-12-25:**

- `native-packages` was merged into `main`, and the repository renamed on GitHub and on this Mac. All tests of both apps passed afterwards.
- `cargo proto` generates `hello` and `ping` in about 2 seconds.
- Both apps encode the two messages to the bytes that `protoc --encode` makes, read them back, and refuse a JSON `hello`: `ProtocolTests` on the Mac, `ProtocolTest` on Android.
- R8: a copy of the Android app that uses the messages built as a release. The names of all fields that the runtime looks up are still in it. It was not run on a phone.
- Android Studio and Xcode need to load the projects again after the rename.

**Step 2, 2026-12-25:**

- All 47 messages are in `orbynx-shared/proto/orbynx/v1`, with their rules as comments. Those files count now, not the draft in the appendix.
- `cargo proto` also makes 81 test vectors with `protoc`. Both apps have a copy.
- One name differs from the draft: `clear_notifications` became `dismiss_notifications`. Generated Swift has a method `clear…` for every optional field, so it would have been called `clearNotifications_p`.

**Step 3, 2026-12-25:** the Mac uses the generated types, and nothing encodes JSON any more. All 431 tests pass. In one run before that, `picturesAreAskedForOnce` failed. It expects a picture to stay in an `NSCache`, which macOS may empty at any time.

**Step 4, 2026-12-25:**

- The phone uses them too, and `kotlinx-serialization-json` is gone. All 205 unit tests pass.
- `revision` is a hash over the fields. A test compares it with a value that was calculated without the app.
- Protobuf is smaller, so 200 of the longest file names fit in one page now, unless their types are long too.
- The device tests only compile. The release build works, and the names of the fields that the runtime looks up are in it. Neither ran on a phone.

**Step 5, 2026-12-26:** both apps were installed with `scripts/install.sh`, the phone (CPH2603, Android 15) first. They were still linked, connected by themselves, and one connection stayed open for more than a minute. The phone app did not crash. Open: linking a phone again, battery, screen time, files with a download, photos, notifications with a reply, and texts.

**Step 6, 2026-12-26:**

- The table in `AGENTS.md` stays, with the number, direction and type of each message instead of its JSON body. The `.proto` files have the fields.
- The setup is in the `README.md` of `orbynx-shared`, and both `AGENTS.md` point to it. New clones of `orbynx-shared` and `orbynx-android` built with these steps, and the generated messages were the same. For the Mac, only the Swift package was built that way, not the app, and the tools were installed already.

## Appendix: the draft of the contract

Every file also starts with these lines, and with its imports:

```proto
syntax = "proto3";
package orbynx.v1;
option java_package = "com.orbynx.protocol";
option java_multiple_files = true;
option swift_prefix = "";
```

`optional` marks what can be missing today. The meaning and the limits of each field are those in `AGENTS.md`, and move into comments in step 2.

### `peer_message.proto`

```proto
message Empty {}

// The numbers are those of the type byte that this replaces. Never reuse one.
message PeerMessage {
  oneof content {
    PairRequest pair_request = 0x01;
    DeviceDescription pair_details = 0x02;
    Empty pair_confirm = 0x03;
    Empty pair_accept = 0x04;
    Empty pair_stored = 0x05;
    PairReject pair_reject = 0x06;

    DeviceDescription hello = 0x10;
    Empty ping = 0x11;
    Empty pong = 0x12;
    Empty not_linked = 0x13;
    Subscribe subscribe = 0x14;
    BatteryStatus battery = 0x15;
    ScreenTime screen_time = 0x16;
    FileListRequest list_files = 0x17;
    FileList files = 0x18;
    FileListFailure files_failed = 0x19;
    FileDownloadRequest download_file = 0x1A;
    FileStart file_start = 0x1B;
    FileData file_data = 0x1C;
    FileEnd file_end = 0x1D;
    FileDownloadFailure download_failed = 0x1E;
    CancelDownload cancel_download = 0x1F;
    NotificationSync notification_sync = 0x20;
    PhoneNotification notification_posted = 0x21;
    NotificationsRemoved notifications_removed = 0x22;
    ClearNotifications clear_notifications = 0x23;
    PressNotification press_notification = 0x24;
    SnoozeNotification snooze_notification = 0x25;
    NotificationResult notification_result = 0x26;
    ImageRequest load_image = 0x27;
    NotificationImage image = 0x28;
    PhotoListRequest list_photos = 0x29;
    PhotoList photos = 0x2A;
    ThumbnailRequest load_thumbnail = 0x2B;
    Thumbnail thumbnail = 0x2C;
    AlbumListRequest list_albums = 0x2D;
    AlbumList albums = 0x2E;
    ConversationListRequest list_conversations = 0x2F;
    ConversationList conversations = 0x30;
    TextListRequest list_texts = 0x31;
    TextList texts = 0x32;
    ContactListRequest list_contacts = 0x33;
    ContactList contacts = 0x34;
    SendTextRequest send_text = 0x35;
    SendTextResult text_result = 0x36;
    TextsChange texts_changed = 0x37;
    MarkReadRequest mark_read = 0x38;
  }
}
```

### `device.proto`

```proto
message DeviceDescription {
  string id = 1;
  string name = 2;
  string model = 3;
  string os = 4;
  Kind kind = 5;
  enum Kind { KIND_UNSPECIFIED = 0; KIND_PHONE = 1; KIND_TABLET = 2; KIND_COMPUTER = 3; }
}

message PairRequest {
  string session_id = 1;  // Lowercase UUID, as in the QR code.
  DeviceDescription device = 2;
}

message PairReject {
  Reason reason = 1;
  enum Reason { REASON_UNSPECIFIED = 0; REASON_DECLINED = 1; REASON_EXPIRED = 2; REASON_REFUSED = 3; }
}
```

### `page.proto`

```proto
message PageRequest {
  int32 limit = 1;
  optional string cursor = 2;
}
```

### `reports.proto`

```proto
message Subscribe {
  repeated Topic topics = 1;
  enum Topic { TOPIC_UNSPECIFIED = 0; TOPIC_BATTERY = 1; TOPIC_SCREEN_TIME = 2; TOPIC_NOTIFICATIONS = 3; TOPIC_TEXTS = 4; }
}

message BatteryStatus {
  int32 level = 1;
  State state = 2;
  Source source = 3;  // Unspecified when nothing is plugged in.
  enum State { STATE_UNSPECIFIED = 0; STATE_CHARGING = 1; STATE_DISCHARGING = 2; STATE_FULL = 3; STATE_NOT_CHARGING = 4; }
  enum Source { SOURCE_UNSPECIFIED = 0; SOURCE_AC = 1; SOURCE_USB = 2; SOURCE_WIRELESS = 3; SOURCE_DOCK = 4; }
}

message ScreenTime {
  bool access = 1;
  repeated Day days = 2;
  message Day {
    string date = 1;
    int32 seconds = 2;
    repeated int32 hours = 3;
    repeated App apps = 4;
  }
  message App { string id = 1; string name = 2; int32 seconds = 3; }
}
```

### `files.proto`

```proto
message FileListRequest { int32 id = 1; string path = 2; PageRequest page = 3; }
message FileList { int32 id = 1; repeated FileEntry items = 2; optional string next = 3; int32 total = 4; }

message FileEntry {
  string name = 1;
  Kind kind = 2;
  int64 modified = 3;
  optional int64 size = 4;
  optional string type = 5;
  optional int32 items = 6;
  enum Kind { KIND_UNSPECIFIED = 0; KIND_FOLDER = 1; KIND_FILE = 2; }
}

// The other answer to every request for a page of something.
message FileListFailure {
  int32 id = 1;
  Reason reason = 2;
  enum Reason { REASON_UNSPECIFIED = 0; REASON_NO_ACCESS = 1; REASON_NOT_FOUND = 2; REASON_UNREADABLE = 3; }
}

message FileDownloadRequest { int32 id = 1; string path = 2; int64 offset = 3; bool urgent = 4; }
message FileStart { int32 id = 1; int64 size = 2; int64 modified = 3; }
message FileData { int32 id = 1; bytes content = 2; }
message FileEnd { int32 id = 1; }
message FileDownloadFailure {
  int32 id = 1;
  Reason reason = 2;
  enum Reason { REASON_UNSPECIFIED = 0; REASON_NO_ACCESS = 1; REASON_NOT_FOUND = 2; REASON_UNREADABLE = 3; REASON_CHANGED = 4; }
}
message CancelDownload { int32 id = 1; }
```

### `photos.proto`

```proto
message AlbumListRequest { int32 id = 1; PageRequest page = 2; }
message AlbumList { int32 id = 1; repeated PhotoAlbum items = 2; optional string next = 3; int32 total = 4; }

message PhotoAlbum {
  string id = 1;
  string name = 2;
  Kind kind = 3;
  int32 count = 4;
  Photo cover = 5;  // Missing if it has no photos.
  enum Kind { KIND_UNSPECIFIED = 0; KIND_RECENTS = 1; KIND_CAMERA = 2; KIND_FAVORITES = 3; KIND_SCREENSHOTS = 4; KIND_FOLDER = 5; }
}

message PhotoListRequest { int32 id = 1; PageRequest page = 2; optional string album = 3; }
message PhotoList { int32 id = 1; repeated Photo items = 2; optional string next = 3; int32 total = 4; }

message Photo {
  string id = 1;
  string path = 2;
  int64 taken = 3;
  int64 size = 4;
  optional string type = 5;
  optional int32 width = 6;
  optional int32 height = 7;
}

message ThumbnailRequest { int32 id = 1; string photo = 2; }
message Thumbnail { int32 id = 1; bytes jpeg = 2; }
```

### `notifications.proto`

```proto
message NotificationSync { bool access = 1; repeated string ids = 2; }

message PhoneNotification {
  string id = 1;
  string revision = 2;
  App app = 3;
  string title = 4;
  string text = 5;
  optional string avatar = 6;
  repeated Message messages = 7;
  int64 time = 8;
  bool alerts = 9;
  bool clearable = 10;
  repeated Action actions = 11;

  message App { string id = 1; string name = 2; optional string icon = 3; }
  message Message { optional string sender = 1; string text = 2; int64 time = 3; bool mine = 4; }
  message Action {
    int32 id = 1;
    string title = 2;
    Kind kind = 3;
    repeated string choices = 4;
    enum Kind { KIND_UNSPECIFIED = 0; KIND_REPLY = 1; KIND_BUTTON = 2; }
  }
}

message NotificationsRemoved { repeated string ids = 1; }
message ClearNotifications { int32 request = 1; repeated string ids = 2; }
message PressNotification { int32 request = 1; string id = 2; string revision = 3; int32 action = 4; optional string text = 5; }
message SnoozeNotification { int32 request = 1; string id = 2; int32 minutes = 3; }

message NotificationResult {
  int32 request = 1;
  optional Failure failure = 2;  // Missing if it worked.
  enum Failure { FAILURE_UNSPECIFIED = 0; FAILURE_NO_ACCESS = 1; FAILURE_GONE = 2; FAILURE_CHANGED = 3; FAILURE_LOCKED = 4; FAILURE_FAILED = 5; }
}

message ImageRequest { string id = 1; }
message NotificationImage { string id = 1; optional bytes png = 2; }
```

### `texts.proto`

```proto
message TextsChange { bool access = 1; }

message ConversationListRequest { int32 id = 1; PageRequest page = 2; optional string query = 3; }
message ConversationList { int32 id = 1; repeated Conversation items = 2; optional string next = 3; int32 total = 4; }

message Conversation {
  string id = 1;
  repeated Recipient recipients = 2;
  TextMessage text = 3;
  int32 unread = 4;
  bool can_reply = 5;
  message Recipient { string number = 1; optional string name = 2; }
}

message TextListRequest { int32 id = 1; string conversation = 2; PageRequest page = 3; }
message TextList { int32 id = 1; repeated TextMessage items = 2; optional string next = 3; int32 total = 4; }

message TextMessage {
  string id = 1;
  string text = 2;
  int64 time = 3;
  bool mine = 4;
  State state = 5;  // Unspecified if it arrived or was sent.
  enum State { STATE_UNSPECIFIED = 0; STATE_SENDING = 1; STATE_FAILED = 2; }
}

message ContactListRequest { int32 id = 1; PageRequest page = 2; optional string query = 3; }
message ContactList { int32 id = 1; repeated PhoneContact items = 2; optional string next = 3; int32 total = 4; }
message PhoneContact { string name = 1; string number = 2; optional string type = 3; }

message SendTextRequest { int32 request = 1; string to = 2; string text = 3; }
message SendTextResult {
  int32 request = 1;
  optional string conversation = 2;
  optional Failure failure = 3;  // Missing if the mobile network took it.
  enum Failure { FAILURE_UNSPECIFIED = 0; FAILURE_NO_ACCESS = 1; FAILURE_NO_SERVICE = 2; FAILURE_FAILED = 3; FAILURE_UNCONFIRMED = 4; }
}
message MarkReadRequest { string conversation = 1; string text = 2; }
```
