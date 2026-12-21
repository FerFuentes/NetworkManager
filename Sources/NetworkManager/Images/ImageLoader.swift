import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Downloads images and other remote files once: identical requests in flight share one download, decoded images
/// stay in memory, and the bytes stay on disk in a `URLCache` between launches.
///
/// ```swift
/// let image = await ImageLoader.shared.image(from: url)
/// ```
public actor ImageLoader {
    /// A loader with 50 MB of memory and 200 MB of disk.
    public static let shared = ImageLoader()

    private let session: URLSession
    private let cache: URLCache
    private var inFlight: [URL: Task<Data, any Error>] = [:]
    #if canImport(UIKit)
    private let images = NSCache<NSURL, UIImage>()
    #endif

    /// A loader keeping decoded images up to `memoryCapacity` bytes and downloads up to `diskCapacity` bytes in
    /// `Caches/<directoryName>`. Pass `configuration` to stub the network in tests; its cache is replaced.
    public init(
        memoryCapacity: Int = 50 * 1024 * 1024,
        diskCapacity: Int = 200 * 1024 * 1024,
        directoryName: String = "NetworkManager.ImageLoader",
        configuration: URLSessionConfiguration = .default
    ) {
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: directoryName)
        cache = URLCache(memoryCapacity: 0, diskCapacity: diskCapacity, directory: directory)
        configuration.urlCache = cache
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        session = URLSession(configuration: configuration)
        #if canImport(UIKit)
        images.totalCostLimit = memoryCapacity
        #endif
    }

    /// The bytes at `url`, from disk when cached, else downloaded once however many callers ask at the same time.
    public func data(from url: URL) async throws(NetworkError) -> Data {
        if let running = inFlight[url] {
            return try await Self.value(of: running)
        }
        let session = session
        let task = Task<Data, any Error> {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse else { throw NetworkError.nonHTTPResponse }
            guard (200..<300).contains(http.statusCode) else {
                throw NetworkError.http(HTTPError(statusCode: http.statusCode, data: data))
            }
            return data
        }
        inFlight[url] = task
        defer { inFlight[url] = nil }
        return try await Self.value(of: task)
    }

    #if canImport(UIKit)
    /// The image at `url`, or `nil` when it cannot be downloaded or is not an image.
    public func image(from url: URL) async -> UIImage? {
        if let cached = images.object(forKey: url as NSURL) { return cached }
        guard let data = try? await data(from: url), let image = UIImage(data: data) else { return nil }
        images.setObject(image, forKey: url as NSURL, cost: data.count)
        return image
    }
    #endif

    /// Forgets everything in memory and on disk.
    public func removeAll() {
        cache.removeAllCachedResponses()
        #if canImport(UIKit)
        images.removeAllObjects()
        #endif
    }

    private static func value(of task: Task<Data, any Error>) async throws(NetworkError) -> Data {
        do {
            return try await task.value
        } catch {
            throw NetworkError(error)
        }
    }
}
