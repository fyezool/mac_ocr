import Foundation
import SwiftUI
import UniformTypeIdentifiers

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

    /// TLS terminating proxy (HTTPS → loopback plain server). Requires a
    /// PKCS#12 identity (.p12) file; see ServerManager.startTLSProxy.
    var tlsEnabled = false
    var tlsPortString: String = "8443"
    var tlsIdentityPath: String = ""
    var tlsIdentityPassword: String = ""

    private let server = ServerManager()

    private static let portKey = "ocr.server.port"
    private static let tokenKey = "ocr.server.token"
    private static let tlsEnabledKey = "ocr.server.tlsEnabled"
    private static let tlsPortKey = "ocr.server.tlsPort"
    private static let tlsIdentityPathKey = "ocr.server.tlsIdentityPath"
    private static let tlsIdentityPasswordKey = "ocr.server.tlsIdentityPassword"

    var urlString: String { "http://\(address):\(server.port)" }
    var authRequired: Bool { !authToken.isEmpty }
    var effectivePort: UInt16 { UInt16(portString) ?? 8080 }
    var effectiveTLSPort: UInt16 { UInt16(tlsPortString) ?? 8443 }
    var tlsURLString: String? { server.tlsURLString }
    var tlsError: String? { server.tlsError }

    init() {
        if let saved = UserDefaults.standard.string(forKey: Self.portKey), !saved.isEmpty {
            portString = saved
        }
        authToken = UserDefaults.standard.string(forKey: Self.tokenKey) ?? ""
        tlsEnabled = UserDefaults.standard.bool(forKey: Self.tlsEnabledKey)
        if let saved = UserDefaults.standard.string(forKey: Self.tlsPortKey), !saved.isEmpty {
            tlsPortString = saved
        }
        tlsIdentityPath = UserDefaults.standard.string(forKey: Self.tlsIdentityPathKey) ?? ""
        tlsIdentityPassword =
            UserDefaults.standard.string(forKey: Self.tlsIdentityPasswordKey) ?? ""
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
        UserDefaults.standard.set(tlsEnabled, forKey: Self.tlsEnabledKey)
        UserDefaults.standard.set(tlsPortString, forKey: Self.tlsPortKey)
        UserDefaults.standard.set(tlsIdentityPath, forKey: Self.tlsIdentityPathKey)
        UserDefaults.standard.set(tlsIdentityPassword, forKey: Self.tlsIdentityPasswordKey)
        server.authToken = authToken.isEmpty ? nil : authToken
        if tlsEnabled {
            server.startTLSProxy(
                port: effectiveTLSPort,
                identityPath: tlsIdentityPath,
                password: tlsIdentityPassword.isEmpty ? nil : tlsIdentityPassword
            )
        }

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
        server.stopTLSProxy()
        server.stop()
        isRunning = false
    }

    func presentTLSIdentityPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [UTType(filenameExtension: "p12") ?? .data]
        panel.prompt = "Select"
        panel.title = "Choose PKCS#12 Identity (.p12)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        tlsIdentityPath = url.path
    }

    func generateToken() {
        authToken = UUID().uuidString
        UserDefaults.standard.set(authToken, forKey: Self.tokenKey)
    }

    func clearLogs() {
        logs = []
    }
}
