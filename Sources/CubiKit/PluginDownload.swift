import Foundation

/// Fetching a plugin's release asset (0.4 B2b) into memory, so the bytes that get verified are the bytes
/// that get unpacked. HTTPS on GitHub's hosts only, before and after any redirect (GitHub's release downloads redirect; the
/// signature is what is trusted, but a plain-HTTP hop would show what is being fetched). A size limit and
/// a timeout, so a slow or endless answer cannot hold Cubi or fill its memory.
public enum PluginDownload {
    public struct Limits: Sendable {
        public var bytes: Int
        public var timeout: TimeInterval
        /// Far above today's plugins (sprint's zip is about 130 KB); the unpacked limit is PluginArchive's.
        public static let standard = Limits(bytes: 20 << 20, timeout: 60)
        public init(bytes: Int, timeout: TimeInterval) { self.bytes = bytes; self.timeout = timeout }
    }

    /// Where a release asset may come from, as seen 2026-12-14: github.com answers 302 to
    /// release-assets.githubusercontent.com (`releases/latest` first goes to github.com itself). A move
    /// to another host makes installs fail with `.hostNotAllowed` until this list follows.
    public static let githubHosts: Set<String> = ["github.com", "release-assets.githubusercontent.com"]

    /// The one header Cubi sets, on every request and again after a redirect: its name, no version. The
    /// rest (Accept, Accept-Language, Accept-Encoding) are whatever the system's loader adds.
    public static let userAgent = "Cubi"

    public enum Failure: Error, Equatable, Sendable {
        case notHTTPS
        case hostNotAllowed
        case status(Int)
        case tooLarge
        case failed
    }

    /// The whole body of `url`, or why not. `configuration` is for tests (a stub protocol); the app uses the default.
    public static func fetch(_ url: URL, limits: Limits = .standard, hosts: Set<String> = githubHosts,
                             configuration: URLSessionConfiguration = .ephemeral) async -> Result<Data, Failure> {
        guard url.scheme?.lowercased() == "https" else { return .failure(.notHTTPS) }
        guard allowed(url, hosts) else { return .failure(.hostNotAllowed) }
        configuration.timeoutIntervalForRequest = limits.timeout
        configuration.timeoutIntervalForResource = limits.timeout
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: Allowed(hosts: hosts), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            var request = URLRequest(url: url)
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.url?.scheme?.lowercased() == "https" else { return .failure(.notHTTPS) }
            guard let final = http.url, allowed(final, hosts) else { return .failure(.hostNotAllowed) }
            guard http.statusCode == 200 else { return .failure(.status(http.statusCode)) }
            if http.expectedContentLength > Int64(limits.bytes) { return .failure(.tooLarge) }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > limits.bytes { return .failure(.tooLarge) }
            }
            return .success(data)
        } catch {
            return .failure(.failed)
        }
    }

    static func allowed(_ url: URL, _ hosts: Set<String>) -> Bool {
        url.scheme?.lowercased() == "https" && url.host.map { hosts.contains($0.lowercased()) } == true
            && (url.port == nil || url.port == 443)
    }

    /// Follows a redirect only to an https URL on an allowed host; anything else ends the request there.
    final class Allowed: NSObject, URLSessionTaskDelegate, Sendable {
        let hosts: Set<String>
        init(hosts: Set<String>) { self.hosts = hosts }
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? {
            guard request.url.map({ PluginDownload.allowed($0, hosts) }) == true else { return nil }
            var next = request
            next.setValue(PluginDownload.userAgent, forHTTPHeaderField: "User-Agent")
            return next
        }
    }
}
