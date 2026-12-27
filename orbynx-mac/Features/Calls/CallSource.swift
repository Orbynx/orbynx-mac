import OrbynxProtocol

/// What the Calls page needs from the connected phones.
struct CallSource {
    var history: (_ deviceId: String, _ query: String?, _ missed: Bool, PageRequest) async throws(FileListError) -> Page<CallRecord>
    var contacts: (_ deviceId: String, _ query: String?, PageRequest) async throws(FileListError) -> Page<PhoneContact>
}
