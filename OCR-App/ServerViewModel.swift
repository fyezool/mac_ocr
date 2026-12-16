import Foundation
import SwiftUI

// MARK: - Server ViewModel

@MainActor
@Observable
final class ServerViewModel {
    var isRunning = false
    var address: String = ""
    var logs: [ServerLogEntry] = []
    var errorMessage: String?
    var clients: [ConnectedClient] = []

    /// Port text-field value (validated on Start; invalid → 8080).
    var portString: String = "8080"
    /// Optional shared-secret token for POST /ocr. Empty = open (LAN-trusted
    /// default, as before). Persisted locally.
    var authToken: String = ""

    private let server = ServerManager()

    private static let portKey = "ocr.server.port"
    private static let tokenKey = "ocr.server.token"

    var urlString: String { "http://\(address):\(server.port)" }
    var authRequired: Bool { !authToken.isEmpty }
    var effectivePort: UInt16 { UInt16(portString) ?? 8080 }

    init() {
        if let saved = UserDefaults.standard.string(forKey: Self.portKey), !saved.isEmpty {
            portString = saved
        }
        authToken = UserDefaults.standard.string(forKey: Self.tokenKey) ?? ""
    }

    func toggle() {
        if isRunning {
            stop()
        } else {
            start()
        }
    }

    func start() {
        // Persist current settings, then apply them to the manager.
        UserDefaults.standard.set(portString, forKey: Self.portKey)
        UserDefaults.standard.set(authToken, forKey: Self.tokenKey)
        server.authToken = authToken.isEmpty ? nil : authToken

        server.onStatusChange = { [weak self] on, info in
            Task { @MainActor in
                guard let self else { return }
                self.isRunning = on
                // info is the URL string — extract just the IP
                if let url = URL(string: info), let host = url.host {
                    self.address = host
                } else {
                    self.address = info
                }
                if !on, info.hasPrefix("Error:") {
                    self.errorMessage = info
                }
            }
        }
        server.onNewLogEntry = { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.logs = Array(self.server.recentLog)
            }
        }
        server.onClientsChanged = { [weak self] clients in
            Task { @MainActor in
                self?.clients = clients
            }
        }
        server.start(port: effectivePort)
    }

    func stop() {
        server.stop()
        isRunning = false
    }

    func generateToken() {
        authToken = UUID().uuidString
        UserDefaults.standard.set(authToken, forKey: Self.tokenKey)
    }

    func clearLogs() {
        logs = []
    }
}
