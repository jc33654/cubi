import Foundation
import Testing
@testable import CubiKit

// No network: a URLProtocol answers instead, from routes each test registers under a host of its own
// (tests run side by side). The answers are the shapes a release download takes: 200 with a body, a 302 to
// another URL (GitHub's assets redirect to a storage host), a 404, a body that keeps coming.

private final class Routes: @unchecked Sendable {
    static let shared = Routes()
    private let lock = NSLock()
    private var table: [String: Answer] = [:]
    enum Answer { case body(Data, length: Int?), redirect(String), status(Int), endless }
    subscript(url url: String) -> Answer? {
        get { lock.lock(); defer { lock.unlock() }; return table[url] }
        set { lock.lock(); table[url] = newValue; lock.unlock() }
    }
    /// The header fields of the request each URL was asked with, as the protocol was handed them.
    private var asked: [String: [String: String]] = [:]
    func note(_ url: String, _ headers: [String: String]) { lock.lock(); asked[url] = headers; lock.unlock() }
    func headers(_ url: String) -> [String: String]? { lock.lock(); defer { lock.unlock() }; return asked[url] }
}

private final class Stub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let client else { return }
        Routes.shared.note(url.absoluteString, request.allHTTPHeaderFields ?? [:])
        switch Routes.shared[url: url.absoluteString] {
        case .body(let data, let length):
            var headers = ["Content-Type": "application/zip"]
            if let length { headers["Content-Length"] = String(length) }
            client.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!,
                               cacheStoragePolicy: .notAllowed)
            client.urlProtocol(self, didLoad: data)
            client.urlProtocolDidFinishLoading(self)
        case .redirect(let to):
            let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": to])!
            client.urlProtocol(self, wasRedirectedTo: URLRequest(url: URL(string: to)!), redirectResponse: response)
            // As the HTTP loader does: a redirect the session declines leaves the 302 itself as the answer.
            client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client.urlProtocolDidFinishLoading(self)
        case .status(let code):
            client.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: [:])!,
                               cacheStoragePolicy: .notAllowed)
            client.urlProtocolDidFinishLoading(self)
        case .endless:
            client.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [:])!,
                               cacheStoragePolicy: .notAllowed)
            for _ in 0..<64 { client.urlProtocol(self, didLoad: Data(count: 1024)) }
            client.urlProtocolDidFinishLoading(self)
        case nil:
            client.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
        }
    }
}

private func stubbed() -> URLSessionConfiguration {
    let c = URLSessionConfiguration.ephemeral
    c.protocolClasses = [Stub.self]
    return c
}

private func host() -> String { "https://t\(UUID().uuidString.prefix(8).lowercased()).example" }

/// The stub hosts stand in for GitHub's; the real list is PluginDownload.githubHosts.
private func hosts(_ urls: String...) -> Set<String> { Set(urls.compactMap { URL(string: $0)?.host }) }

@Test func aHTTPSAnswerIsFetchedWhole() async {
    let h = host(), body = Data("PK zip body".utf8)
    Routes.shared[url: h + "/a.zip"] = .body(body, length: body.count)
    #expect(await PluginDownload.fetch(URL(string: h + "/a.zip")!, hosts: hosts(h), configuration: stubbed()) == .success(body))
}

@Test func plainHTTPOrAHostOffTheListIsRefusedBeforeAnythingIsSent() async {
    #expect(await PluginDownload.fetch(URL(string: "http://github.com/a.zip")!, configuration: stubbed()) == .failure(.notHTTPS))
    #expect(await PluginDownload.fetch(URL(string: "file:///etc/hosts")!, configuration: stubbed()) == .failure(.notHTTPS))
    let h = host()
    Routes.shared[url: h + "/a.zip"] = .body(Data("x".utf8), length: 1)
    // The default list is GitHub's: the stub host is not on it.
    #expect(await PluginDownload.fetch(URL(string: h + "/a.zip")!, configuration: stubbed()) == .failure(.hostNotAllowed))
    #expect(PluginDownload.githubHosts == ["github.com", "release-assets.githubusercontent.com"])
    // The host alone is not enough: another port on it is refused too.
    #expect(await PluginDownload.fetch(URL(string: "https://github.com:8443/a.zip")!, configuration: stubbed()) == .failure(.hostNotAllowed))
    #expect(PluginDownload.allowed(URL(string: "https://github.com:443/a.zip")!, PluginDownload.githubHosts))
}

// The 30 s in the redirect tests is only how long a stuck answer may hold a test: every answer expected
// here comes at once, none is a timeout. (It was 5; on a CI runner one of these once had no answer by then.)
@Test func aRedirectIsFollowedOnlyToHTTPSOnTheList() async {
    let h = host(), storage = host(), body = Data("from storage".utf8)
    Routes.shared[url: h + "/latest.zip"] = .redirect(storage + "/a.zip")
    Routes.shared[url: storage + "/a.zip"] = .body(body, length: nil)
    #expect(await PluginDownload.fetch(URL(string: h + "/latest.zip")!, limits: .init(bytes: 1 << 20, timeout: 30), hosts: hosts(h, storage),
                                       configuration: stubbed()) == .success(body))

    let secret = Data("must not be fetched".utf8)
    let plain = "http://" + h.dropFirst("https://".count) + "/plain.zip"
    let other = host() + "/other.zip"
    Routes.shared[url: plain] = .body(secret, length: nil)
    Routes.shared[url: other] = .body(secret, length: nil)
    for target in [plain, other] {
        let from = h + "/to-\(UUID().uuidString).zip"
        Routes.shared[url: from] = .redirect(target)
        let result = await PluginDownload.fetch(URL(string: from)!, limits: .init(bytes: 1 << 20, timeout: 30), hosts: hosts(h),
                                                 configuration: stubbed())
        #expect(result != .success(secret), "\(target)")
        #expect(result == .failure(.status(302)), "\(target)")
    }
}

/// What the stub protocol is handed: the one header Cubi sets, before and after a redirect. What goes on
/// the wire (the system adds its own Accept headers there) is not seen here.
@Test func everyRequestCarriesCubisNameAndNothingElseOfCubis() async {
    let h = host(), storage = host(), body = Data("x".utf8)
    Routes.shared[url: h + "/a.zip"] = .redirect(storage + "/b.zip")
    Routes.shared[url: storage + "/b.zip"] = .body(body, length: nil)
    #expect(await PluginDownload.fetch(URL(string: h + "/a.zip")!, limits: .init(bytes: 1 << 20, timeout: 30), hosts: hosts(h, storage),
                                       configuration: stubbed()) == .success(body))
    #expect(PluginDownload.userAgent == "Cubi")
    for url in [h + "/a.zip", storage + "/b.zip"] {
        #expect(Routes.shared.headers(url) == ["User-Agent": "Cubi"], "\(url)")
    }
}

@Test func anythingButOKIsAStatusFailure() async {
    let h = host()
    Routes.shared[url: h + "/missing.zip"] = .status(404)
    #expect(await PluginDownload.fetch(URL(string: h + "/missing.zip")!, hosts: hosts(h), configuration: stubbed()) == .failure(.status(404)))
}

@Test func moreThanTheLimitIsRefusedWhetherAnnouncedOrNot() async {
    let h = host()
    Routes.shared[url: h + "/announced.zip"] = .body(Data(count: 10), length: 1 << 30)
    #expect(await PluginDownload.fetch(URL(string: h + "/announced.zip")!, limits: .init(bytes: 1000, timeout: 10), hosts: hosts(h),
                                       configuration: stubbed()) == .failure(.tooLarge))
    Routes.shared[url: h + "/endless.zip"] = .endless
    #expect(await PluginDownload.fetch(URL(string: h + "/endless.zip")!, limits: .init(bytes: 4096, timeout: 10), hosts: hosts(h),
                                       configuration: stubbed()) == .failure(.tooLarge))
}

@Test func aHostThatCannotBeReachedIsAFailureNotACrash() async {
    let h = host()
    #expect(await PluginDownload.fetch(URL(string: h + "/none.zip")!, hosts: hosts(h), configuration: stubbed()) == .failure(.failed))
}
