import CoreGraphics
import Foundation
import OrbynxProtocol

/// The pictures of one phone's photos, for all its albums. They stay in memory
/// only, and empty themselves when macOS needs it.
final class PhotoPictures {
    private let thumbnails = PhotoCache(megabytes: 200)
    private let originals = PhotoCache(megabytes: 300)
    private let deviceId: String
    private let source: PhotoSource

    init(deviceId: String, source: PhotoSource) {
        (self.deviceId, self.source) = (deviceId, source)
    }

    /// The thumbnail, if it is here already.
    func thumbnail(of photo: Photo) -> CGImage? { thumbnails[photo] }

    /// `nil` if there is none, or if the task was cancelled.
    func loadThumbnail(of photo: Photo) async -> CGImage? {
        if let known = thumbnails[photo] { return known }
        guard let jpeg = await source.thumbnail(deviceId, photo.id), let image = await PhotoDecoder.thumbnail(jpeg) else { return nil }
        thumbnails[photo] = image
        return image
    }

    /// The whole photo, if it is here already.
    func original(of photo: Photo) -> CGImage? { originals[photo] }

    /// Gets the whole photo, to look at it. Cancel the task to stop the phone too.
    func loadOriginal(of photo: Photo) async throws(FileTransferError) -> CGImage {
        if let known = originals[photo] { return known }
        let buffer = PhotoBuffer()
        try await source.fetch(deviceId, photo.path, buffer)
        guard let image = await PhotoDecoder.original(buffer.data) else {
            throw .notSaved("This Mac can't show this photo. You can still download it.")
        }
        originals[photo] = image
        return image
    }
}

/// Decoded pictures by photo, not by its id: an edited one keeps the id.
private final class PhotoCache {
    private final class Key: NSObject {
        let photo: Photo
        init(_ photo: Photo) { self.photo = photo }
        override var hash: Int { photo.hashValue }
        override func isEqual(_ other: Any?) -> Bool { (other as? Key)?.photo == photo }
    }

    private let images = NSCache<Key, CGImage>()

    init(megabytes: Int) { images.totalCostLimit = megabytes << 20 }

    subscript(photo: Photo) -> CGImage? {
        get { images.object(forKey: Key(photo)) }
        set {
            guard let newValue else { return images.removeObject(forKey: Key(photo)) }
            images.setObject(newValue, forKey: Key(photo), cost: newValue.bytesPerRow * newValue.height)
        }
    }
}
