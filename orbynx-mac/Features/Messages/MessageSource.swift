import OrbynxProtocol

/// What the Messages page needs from the connected phones.
struct MessageSource {
    /// `nil` while nothing may be asked. See `DeviceConnections.textsState`.
    var state: (_ deviceId: String) -> DeviceConnections.TextsState?
    var conversations: (_ deviceId: String, _ query: String?, PageRequest) async throws(FileListError) -> Page<Conversation>
    var texts: (_ deviceId: String, Conversation.ID, PageRequest) async throws(FileListError) -> Page<TextMessage>
    var contacts: (_ deviceId: String, _ query: String?, PageRequest) async throws(FileListError) -> Page<PhoneContact>
    /// The user has seen this conversation up to this text.
    var markRead: (_ deviceId: String, Conversation.ID, TextMessage.ID) -> Void
    /// Returns the conversation it is in, if the phone knows it.
    var send: (_ deviceId: String, _ text: String, _ number: String) async throws(TextSendError) -> Conversation.ID?
}
