import ImageIO
import Photos
import UIKit

/// A photo or screenshot that travels with a question. The Mac picks the file name.
struct Picture: Encodable, Equatable {
    let screen: Bool
    let bytes: Data
    static let limit = 800 * 1024
    static let albumLimit = 6 * 1024 * 1024

    /// Only the pixels, so the original's date, place and camera stay on the iPhone.
    static func jpeg(_ source: UIImage, limit: Int = limit) -> Data? {
        let size = source.size
        let edge = max(size.width, size.height)
        guard edge.isFinite, min(size.width, size.height) >= 1, limit > 0 else { return nil }
        for target in [2556, 1860, 1350, 1024, 768, 512, 320] {
            let ratio = min(source.scale, CGFloat(target) / edge)
            let bounds = CGRect(x: 0, y: 0, width: max(1, floor(size.width * ratio)), height: max(1, floor(size.height * ratio)))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            format.preferredRange = .standard
            let data = UIGraphicsImageRenderer(bounds: bounds, format: format).jpegData(withCompressionQuality: 0.83) { canvas in
                UIColor.white.setFill()
                canvas.fill(bounds)
                source.draw(in: bounds)
            }
            if !data.isEmpty && data.count <= limit { return data }
        }
        return nil
    }
}

/// Photos and screenshots saved in the two minutes before the question.
enum RecentPictures {
    static let window: TimeInterval = 120
    struct Item {
        let id: String
        let date: Date
        let picture: Picture
    }

    static func fits(_ date: Date, asked: Date) -> Bool { (0...window).contains(asked.timeIntervalSince(date)) }

    static func gather(asked: Date, photos: Bool, screens: Bool, used: Set<String>,
                       found: @escaping @MainActor @Sendable (Item) -> Void) async {
        var left = Picture.albumLimit
        var seen = used
        // A screenshot can take a moment to reach the library.
        for delay in [0, 400, 900] {
            do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
            var new = [PHAsset]()
            let assets = fetch(asked: asked)
            for index in 0..<assets.count {
                let asset = assets.object(at: index)
                guard asset.isScreenshot ? screens : photos, !seen.contains(asset.localIdentifier),
                      let date = asset.creationDate, fits(date, asked: asked) else { continue }
                new.append(asset)
            }
            for (index, asset) in new.enumerated() {
                guard !Task.isCancelled, left > 0 else { return }
                let share = min(Picture.limit, left / (new.count - index))
                guard let bytes = autoreleasepool(invoking: { jpeg(asset, limit: share) }), !Task.isCancelled else { continue }
                seen.insert(asset.localIdentifier)
                left -= bytes.count
                await found(Item(id: asset.localIdentifier, date: asset.creationDate ?? asked,
                                 picture: .init(screen: asset.isScreenshot, bytes: bytes)))
            }
        }
    }

    private static func fetch(asked: Date) -> PHFetchResult<PHAsset> {
        let options = PHFetchOptions()
        options.includeHiddenAssets = false
        options.includeAssetSourceTypes = .typeUserLibrary
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate <= %@",
                                        asked.addingTimeInterval(-window) as NSDate, asked as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        return PHAsset.fetchAssets(with: .image, options: options)
    }

    private static func jpeg(_ asset: PHAsset, limit: Int) -> Data? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = false  // never wait for iCloud
        options.isSynchronous = true
        var original: Data?
        PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in original = data }
        guard let original, !Task.isCancelled, let source = CGImageSourceCreateWithData(original as CFData, nil) else { return nil }
        let thumbnail: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                          kCGImageSourceCreateThumbnailWithTransform: true,
                                          kCGImageSourceThumbnailMaxPixelSize: 2556]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnail as CFDictionary) else { return nil }
        return Picture.jpeg(UIImage(cgImage: image), limit: limit)
    }
}

private extension PHAsset {
    var isScreenshot: Bool { mediaSubtypes.contains(.photoScreenshot) }
}

/// Collects them while the person is still talking, so sending does not have to wait.
@MainActor final class PictureCollector {
    static let photosKey = "photos"
    static let screensKey = "screenshots"
    static let sentKey = "picturesSent"
    private let store: UserDefaults
    private var found = [RecentPictures.Item]()
    private var open = true
    private var search: Task<Void, Never>?

    init(store: UserDefaults) { self.store = store }

    func start(asked: Date) {
        let photos = store.bool(forKey: Self.photosKey), screens = store.bool(forKey: Self.screensKey)
        guard photos || screens, [.authorized, .limited].contains(PHPhotoLibrary.authorizationStatus(for: .readWrite)) else { return }
        let used = Set(sent(since: asked).keys)
        search = Task.detached(priority: .userInitiated) { [weak self] in
            await RecentPictures.gather(asked: asked, photos: photos, screens: screens, used: used) { self?.add($0) }
        }
    }

    func add(_ item: RecentPictures.Item) { if open { found.append(item) } }

    /// Whatever has arrived by now is all there is.
    func finish(send: Bool) -> [Picture] {
        open = false
        search?.cancel()
        if !send { found = [] }
        return found.sorted { $0.date < $1.date }.map(\.picture)
    }

    /// The Mac has them now, so they do not go along with the next question.
    func remember() {
        guard !found.isEmpty else { return }
        var recent = sent(since: Date())
        for item in found { recent[item.id] = item.date.timeIntervalSince1970 }
        store.set(recent, forKey: Self.sentKey)
        found = []
    }

    /// Pictures that already went along with a recent question. They are not sent twice.
    private func sent(since date: Date) -> [String: Double] {
        let oldest = date.timeIntervalSince1970 - RecentPictures.window
        return (store.dictionary(forKey: Self.sentKey) as? [String: Double] ?? [:]).filter { $0.value >= oldest }
    }
}
