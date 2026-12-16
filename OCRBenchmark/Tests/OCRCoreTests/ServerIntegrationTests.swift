import AppKit
import Foundation
import OCRCore
import XCTest

/// Spins up the real socket `ServerManager` and drives it with actual HTTP
/// requests — the closest thing to a black-box server test we can run in SPM.
final class ServerIntegrationTests: XCTestCase {

    private func randomPort() -> UInt16 {
        UInt16.random(in: 20000...49000)
    }

    private func startServer(token: String? = nil) async throws -> (server: ServerManager, url: URL)
    {
        let srv = ServerManager()
        srv.authToken = token
        srv.start(port: randomPort())
        for _ in 0..<100 where !srv.isRunning {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(srv.isRunning, "server failed to start")
        guard let url = URL(string: srv.urlString) else {
            srv.stop()
            XCTFail("bad url \(srv.urlString)")
            throw URLError(.badURL)
        }
        return (srv, url)
    }

    private func stopServer(_ srv: ServerManager) async {
        srv.stop()
        for _ in 0..<50 where srv.isRunning {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private func makePNG() -> Data? {
        let w = 320
        let h = 80
        guard
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: 36),
            .foregroundColor: NSColor.black,
        ]
        ("Integration Test 2026" as NSString).draw(at: CGPoint(x: 12, y: 24), withAttributes: attrs)
        guard let img = ctx.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])
    }

    private static func multipartBody(
        boundary: String, files: [(name: String, data: Data)], options: String?
    ) -> Data {
        var body = Data()
        for f in files {
            body.append(
                "--\(boundary)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"\(f.name)\"\r\nContent-Type: application/octet-stream\r\n\r\n"
                    .data(using: .utf8)!)
            body.append(f.data)
            body.append("\r\n".data(using: .utf8)!)
        }
        if let options {
            body.append(
                "--\(boundary)\r\nContent-Disposition: form-data; name=\"options\"\r\n\r\n".data(
                    using: .utf8)!)
            body.append(options.data(using: .utf8)!)
            body.append("\r\n".data(using: .utf8)!)
        }
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        return body
    }

    private static func post(
        _ baseURL: URL, files: [(name: String, data: Data)], options: String?, format: String?,
        token: String? = nil
    ) async throws -> (status: Int, data: Data) {
        let boundary = "----test-\(UUID().uuidString)"
        var components = URLComponents(
            url: baseURL.appendingPathComponent("ocr"), resolvingAgainstBaseURL: false)!
        if let format { components.queryItems = [URLQueryItem(name: "format", value: format)] }
        var req = URLRequest(url: components.url!)
        req.httpMethod = "POST"
        req.setValue(
            "multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if let token { req.setValue(token, forHTTPHeaderField: "X-OCR-Token") }
        req.httpBody = multipartBody(boundary: boundary, files: files, options: options)
        req.timeoutInterval = 60
        let (data, resp) = try await URLSession.shared.data(for: req)
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    func testServerPlainRoundTrip() async throws {
        guard let png = makePNG() else { return XCTFail("could not make PNG") }
        let (srv, url) = try await startServer()
        defer { srv.stop() }

        let (status, data) = try await Self.post(
            url, files: [("test.png", png)], options: nil, format: "json")
        XCTAssertEqual(status, 200)
        let resp = try JSONDecoder().decode(BatchOCRResponse.self, from: data)
        XCTAssertEqual(resp.results.count, 1)
        XCTAssertEqual(resp.results[0].filename, "test.png")
    }

    func testServerStructuredRoundTrip() async throws {
        guard let png = makePNG() else { return XCTFail("could not make PNG") }
        let (srv, url) = try await startServer()
        defer { srv.stop() }

        let (status, data) = try await Self.post(
            url, files: [("test.png", png)], options: "{\"mode\":\"accurate\",\"structured\":true}",
            format: nil)
        XCTAssertEqual(status, 200)
        let resp = try JSONDecoder().decode(StructuredBatchResponse.self, from: data)
        XCTAssertFalse(resp.results.isEmpty)
        XCTAssertEqual(resp.results[0].filename, "test.png")
        XCTAssertEqual(resp.strategy, "accurate")
        XCTAssertFalse(resp.engineRevision.isEmpty)
        XCTAssertEqual(resp.engineAPI, "RecognizeTextRequest")
    }

    func testServerAdaptiveRoundTrip() async throws {
        guard let png = makePNG() else { return XCTFail("could not make PNG") }
        let (srv, url) = try await startServer()
        defer { srv.stop() }

        let (status, data) = try await Self.post(
            url, files: [("test.png", png)], options: "{\"mode\":\"adaptive\"}", format: nil)
        XCTAssertEqual(status, 200)
        let resp = try JSONDecoder().decode(StructuredBatchResponse.self, from: data)
        XCTAssertEqual(resp.strategy, "adaptive")
        XCTAssertFalse(resp.results.isEmpty)
    }

    func testServerRejectsBadMagicBytes() async throws {
        let fake: Data = Data("this is not an image, just plain text bytes padding".utf8)
        let (srv, url) = try await startServer()
        defer { srv.stop() }

        let (status, data) = try await Self.post(
            url, files: [("fake.png", fake)], options: nil, format: "json")
        XCTAssertEqual(status, 400)
        XCTAssertTrue(String(data: data, encoding: .utf8)?.contains("Invalid file content") == true)
    }

    func testServerHealth() async throws {
        let (srv, url) = try await startServer()
        defer { srv.stop() }

        let (data, resp) = try await URLSession.shared.data(
            from: url.appendingPathComponent("health"))
        XCTAssertEqual((resp as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertTrue(String(data: data, encoding: .utf8)?.contains("\"status\":\"ok\"") == true)
    }

    func testServerServesFilePicker() async throws {
        let (srv, url) = try await startServer()
        defer { srv.stop() }

        let (data, resp) = try await URLSession.shared.data(from: url)
        XCTAssertEqual((resp as? HTTPURLResponse)?.statusCode, 200)
        let html = String(data: data, encoding: .utf8) ?? ""
        XCTAssertTrue(html.contains("type=\"file\""), "web UI missing a file input")
        XCTAssertTrue(html.contains("id=\"file\""), "web UI file input missing id")
        XCTAssertTrue(
            html.contains("accept=\"image/*,application/pdf\""), "file input accept list wrong")
        XCTAssertTrue(html.contains("for=\"file\""), "tap zone is not wired to the picker")
    }

    func testServerAcceptsBodyLargerThanHeaderCap() async throws {
        // Regression: when header + body arrive in one read, the total could
        // exceed the 32KB header cap and be misrejected as 413. A >32KB body
        // must still be accepted.
        let w = 800
        let h = 240
        guard
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return XCTFail("ctx") }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        srand48(7)  // deterministic random noise: PNG of this won't compress small
        for _ in 0..<(w * h / 6) {
            let x = Int(drand48() * Double(w))
            let y = Int(drand48() * Double(h))
            ctx.setFillColor(CGColor(red: drand48(), green: drand48(), blue: drand48(), alpha: 1))
            ctx.fill(CGRect(x: x, y: y, width: 2, height: 2))
        }
        guard let img = ctx.makeImage(),
            let png = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])
        else { return XCTFail("png") }
        XCTAssertGreaterThan(png.count, 32 * 1024, "test needs a body over the 32KB header cap")

        let (srv, url) = try await startServer()
        defer { srv.stop() }
        let (status, data) = try await Self.post(
            url, files: [("big.png", png)], options: nil, format: "json")
        XCTAssertEqual(
            status, 200, ">32KB body rejected: \(String(data: data, encoding: .utf8) ?? "")")
    }

    func testConcurrentRequestsAllSucceed() async throws {
        guard let png = makePNG() else { return XCTFail("could not make PNG") }
        let (srv, url) = try await startServer()
        defer { srv.stop() }

        // The OCR gate allows 2 concurrent jobs, so stay at or under that cap.
        async let r1: (Int, Data) = Self.post(
            url, files: [("a.png", png)], options: nil, format: "json")
        async let r2: (Int, Data) = Self.post(
            url, files: [("b.png", png)], options: "{\"mode\":\"fast\"}", format: nil)
        async let health: (Data, URLResponse) = URLSession.shared.data(
            from: url.appendingPathComponent("health"))
        let (s1, d1) = try await r1
        let (s2, d2) = try await r2
        let (_, hr) = try await health
        XCTAssertEqual(s1, 200)
        XCTAssertEqual(s2, 200)
        XCTAssertEqual((hr as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(try JSONDecoder().decode(BatchOCRResponse.self, from: d1).results.count, 1)
        XCTAssertEqual(
            try JSONDecoder().decode(StructuredBatchResponse.self, from: d2).strategy, "fast")
    }

    func testOCRCapacityReturns429() async throws {
        guard let png = makePNG() else { return XCTFail("could not make PNG") }
        let (srv, url) = try await startServer()
        defer { srv.stop() }

        // Fire 3 concurrent OCRs; the gate allows 2, so at least one must be 429.
        async let r1: (Int, Data) = Self.post(
            url, files: [("a.png", png)], options: nil, format: "json")
        async let r2: (Int, Data) = Self.post(
            url, files: [("b.png", png)], options: nil, format: "json")
        async let r3: (Int, Data) = Self.post(
            url, files: [("c.png", png)], options: nil, format: "json")
        let statuses = [try await r1.0, try await r2.0, try await r3.0].sorted()
        XCTAssertTrue(statuses.filter { $0 == 200 }.count >= 2, "expected >=2 OK, got \(statuses)")
        XCTAssertTrue(statuses.filter { $0 == 429 }.count >= 1, "expected a 429, got \(statuses)")
    }

    func testConcurrentBadRequestDoesNotBlockGoodOnes() async throws {
        guard let png = makePNG() else { return XCTFail("could not make PNG") }
        let (srv, url) = try await startServer()
        defer { srv.stop() }
        let fake = Data("this is not an image, just plain text bytes padding".utf8)

        async let good: (Int, Data) = Self.post(
            url, files: [("good.png", png)], options: nil, format: "json")
        async let bad: (Int, Data) = Self.post(
            url, files: [("bad.png", fake)], options: nil, format: "json")
        async let health: (Data, URLResponse) = URLSession.shared.data(
            from: url.appendingPathComponent("health"))
        let (gs, _) = try await good
        let (bs, _) = try await bad
        let (_, hr) = try await health
        XCTAssertEqual(gs, 200)
        XCTAssertEqual(bs, 400)
        XCTAssertEqual((hr as? HTTPURLResponse)?.statusCode, 200)
    }

    func testServerRequiresTokenWhenConfigured() async throws {
        guard let png = makePNG() else { return XCTFail("could not make PNG") }
        let (srv, url) = try await startServer(token: "s3cr3t-token")
        defer { srv.stop() }

        // No token → 401; wrong token → 401; correct header → 200.
        let (noToken, _) = try await Self.post(
            url, files: [("a.png", png)], options: nil, format: "json")
        XCTAssertEqual(noToken, 401)
        let (wrong, _) = try await Self.post(
            url, files: [("a.png", png)], options: nil, format: "json", token: "wrong")
        XCTAssertEqual(wrong, 401)
        let (right, data) = try await Self.post(
            url, files: [("a.png", png)], options: nil, format: "json", token: "s3cr3t-token")
        XCTAssertEqual(right, 200)
        XCTAssertEqual(try JSONDecoder().decode(BatchOCRResponse.self, from: data).results.count, 1)

        // Health stays open but reports auth is required.
        let (health, hresp) = try await URLSession.shared.data(
            from: url.appendingPathComponent("health"))
        XCTAssertEqual((hresp as? HTTPURLResponse)?.statusCode, 200)
        let healthBody = String(data: health, encoding: .utf8) ?? ""
        XCTAssertTrue(healthBody.contains("\"auth_required\":true"), healthBody)
        XCTAssertTrue(healthBody.contains("\"version\""), healthBody)
    }

    func testServerVersionEndpoint() async throws {
        let (srv, url) = try await startServer()
        defer { srv.stop() }

        let (data, resp) = try await URLSession.shared.data(
            from: url.appendingPathComponent("version"))
        XCTAssertEqual((resp as? HTTPURLResponse)?.statusCode, 200)
        let body = String(data: data, encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains("\"engine\":\"vision\""), body)
        XCTAssertTrue(body.contains("\"engine_revision\""), body)
        XCTAssertTrue(body.contains("\"auth_required\":false"), body)
    }

    /// Session delegate that trusts any server cert (test-only, for the
    /// loopback self-signed TLS proxy).
    private final class TrustAnyDelegate: NSObject, URLSessionDelegate {
        func urlSession(
            _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
            completionHandler:
                @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
        ) {
            if let trust = challenge.protectionSpace.serverTrust {
                completionHandler(.useCredential, URLCredential(trust: trust))
            } else {
                completionHandler(.performDefaultHandling, nil)
            }
        }
    }

    private func makeTestIdentity(in dir: URL) throws -> String {
        func run(_ args: [String]) throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
            p.arguments = args
            p.standardOutput = Pipe()
            p.standardError = Pipe()
            try p.run()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else {
                throw NSError(domain: "openssl", code: Int(p.terminationStatus))
            }
        }
        let key = dir.appendingPathComponent("key.pem").path
        let cert = dir.appendingPathComponent("cert.pem").path
        let p12 = dir.appendingPathComponent("id.p12").path
        try run([
            "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-subj", "/CN=localhost",
            "-keyout", key, "-out", cert, "-days", "2",
        ])
        try run([
            "pkcs12", "-export", "-inkey", key, "-in", cert, "-out", p12,
            "-passout", "pass:testpass", "-name", "ocrtest",
        ])
        return p12
    }

    func testTLSProxyServesHTTPS() async throws {
        guard FileManager.default.fileExists(atPath: "/usr/bin/openssl") else {
            throw XCTSkip("openssl not available on this host")
        }
        guard let png = makePNG() else { return XCTFail("could not make PNG") }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ocr-tlstest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let p12: String
        do {
            p12 = try makeTestIdentity(in: dir)
        } catch {
            throw XCTSkip("could not generate test identity: \(error)")
        }

        let (srv, _) = try await startServer()
        defer { srv.stop() }

        let tlsPort = randomPort()
        XCTAssertTrue(
            srv.startTLSProxy(port: tlsPort, identityPath: p12, password: "testpass"),
            srv.tlsError ?? "TLS proxy failed to start")
        for _ in 0..<100 where srv.tlsPort == nil {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertNotNil(srv.tlsPort, srv.tlsError ?? "TLS listener never became ready")

        let session = URLSession(
            configuration: .ephemeral, delegate: TrustAnyDelegate(), delegateQueue: nil)
        let base = URL(string: "https://127.0.0.1:\(tlsPort)")!

        // /health over HTTPS reports the TLS port.
        let (health, hresp) = try await session.data(from: base.appendingPathComponent("health"))
        XCTAssertEqual((hresp as? HTTPURLResponse)?.statusCode, 200)
        let healthBody = String(data: health, encoding: .utf8) ?? ""
        XCTAssertTrue(healthBody.contains("\"tls_enabled\":true"), healthBody)

        // Full OCR round-trip through the TLS-terminating proxy.
        let boundary = "----tls-test-\(UUID().uuidString)"
        var req = URLRequest(url: URL(string: "https://127.0.0.1:\(tlsPort)/ocr?format=json")!)
        req.httpMethod = "POST"
        req.setValue(
            "multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = Self.multipartBody(
            boundary: boundary, files: [("tls.png", png)], options: nil)
        req.timeoutInterval = 60
        let (data, resp) = try await session.data(for: req)
        XCTAssertEqual((resp as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(try JSONDecoder().decode(BatchOCRResponse.self, from: data).results.count, 1)
    }

    func testServerRejectsInvalidOptionsJSON() async throws {
        guard let png = makePNG() else { return XCTFail("could not make PNG") }
        let (srv, url) = try await startServer()
        defer { srv.stop() }

        let (status, data) = try await Self.post(
            url, files: [("a.png", png)], options: "{not json", format: "json")
        XCTAssertEqual(status, 400)
        XCTAssertTrue(String(data: data, encoding: .utf8)?.contains("Invalid options") == true)
    }
}
