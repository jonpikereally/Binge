//
//  TMDBStub.swift
//  BingeTests
//
//  A stand-in for TMDB inside tests: each stub gets its own made-up host,
//  and requests to it are answered by the test's handler without touching
//  the network. Also makes small JPEGs for image replies and fake frames.
//

import CoreGraphics
import Foundation
@testable import Binge

/// One test's TMDB. Requests go to https://<random>.test/3/… and /t/p/….
final class TMDBStub: @unchecked Sendable {
    /// Returns the HTTP status and body, or throws a URLError to fail the
    /// request as a dropped connection would.
    typealias Handler = @Sendable (URLRequest) throws -> (status: Int, body: Data)

    let host = "tmdb-\(UUID().uuidString.lowercased()).test"
    let session: URLSession

    var endpoints: TMDBEndpoints {
        let base = URL(string: "https://\(host)/")!
        return TMDBEndpoints(api: base.appending(path: "3/"), images: base.appending(path: "t/p/"))
    }

    /// Every request made so far, oldest first.
    var requests: [URLRequest] { StubURLProtocol.requests(for: host) }

    /// The paths requested so far, such as "/3/search/tv".
    var paths: [String] { requests.compactMap { $0.url?.path() } }

    init(_ handler: @escaping Handler) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        session = URLSession(configuration: configuration)
        StubURLProtocol.register(host, handler)
    }

    deinit {
        StubURLProtocol.unregister(host)
    }

    // MARK: Ready-made replies

    static func json(_ text: String, status: Int = 200) -> (status: Int, body: Data) {
        (status, Data(text.utf8))
    }

    static let rejected = json(#"{"status_code":7,"status_message":"Invalid API key: You must be granted a valid key.","success":false}"#,
                               status: 401)
    static let notFound = json(#"{"status_code":34,"status_message":"The resource you requested could not be found."}"#,
                               status: 404)
}

/// Answers requests for the hosts TMDBStub registers.
final class StubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: TMDBStub.Handler] = [:]
    nonisolated(unsafe) private static var log: [String: [URLRequest]] = [:]

    static func register(_ host: String, _ handler: @escaping TMDBStub.Handler) {
        lock.withLock { handlers[host] = handler }
    }

    static func unregister(_ host: String) {
        lock.withLock {
            handlers[host] = nil
            log[host] = nil
        }
    }

    static func requests(for host: String) -> [URLRequest] {
        lock.withLock { log[host] ?? [] }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let request = request
        let host = request.url?.host() ?? ""
        let handler = Self.lock.withLock { () -> TMDBStub.Handler? in
            Self.log[host, default: []].append(request)
            return Self.handlers[host]
        }
        do {
            guard let handler else { throw URLError(.cannotFindHost) }
            let reply = try handler(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: reply.status,
                                           httpVersion: "HTTP/1.1", headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: reply.body)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

/// A plain-coloured JPEG of the given size.
func testJPEG(width: Int, height: Int, gray: CGFloat = 0.5) -> Data {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(CGColor(gray: gray, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return ImageData.jpeg(context.makeImage()!)!
}

/// A thread-safe value a stub's handler can read while the test changes it.
final class Box<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) { stored = value }

    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
