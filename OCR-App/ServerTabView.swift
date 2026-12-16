import SwiftUI

// MARK: - Server Tab

struct ServerTabView: View {
    @Environment(ServerViewModel.self) private var server: ServerViewModel

    private var portBinding: Binding<String> {
        Binding(get: { server.portString }, set: { server.portString = $0 })
    }
    private var tokenBinding: Binding<String> {
        Binding(get: { server.authToken }, set: { server.authToken = $0 })
    }
    private var tlsEnabledBinding: Binding<Bool> {
        Binding(get: { server.tlsEnabled }, set: { server.tlsEnabled = $0 })
    }
    private var tlsPortBinding: Binding<String> {
        Binding(get: { server.tlsPortString }, set: { server.tlsPortString = $0 })
    }
    private var tlsPathBinding: Binding<String> {
        Binding(get: { server.tlsIdentityPath }, set: { server.tlsIdentityPath = $0 })
    }
    private var tlsPasswordBinding: Binding<String> {
        Binding(get: { server.tlsIdentityPassword }, set: { server.tlsIdentityPassword = $0 })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerSection
                statusCard
                settingsCard

                if let err = server.errorMessage {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(err)
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.red.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                if server.isRunning {
                    clientsSection
                }

                if !server.logs.isEmpty {
                    logSection
                } else {
                    emptyLogState
                }

            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack {
            Label("Network Server", systemImage: "network")
                .font(.title2.bold())

            Spacer()

            Button(server.isRunning ? "Stop Server" : "Start Server") {
                server.toggle()
            }
            .buttonStyle(.borderedProminent)
            .tint(server.isRunning ? .red : .accentColor)
            .controlSize(.large)
        }
    }

    // MARK: - Status Card

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(server.isRunning ? Color.green : Color.red)
                    .frame(width: 10, height: 10)

                Text(server.isRunning ? "Running" : "Stopped")
                    .font(.subheadline.bold())
                    .foregroundStyle(server.isRunning ? .green : .secondary)
            }

            if server.isRunning {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Server Address")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text(server.urlString)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.fill.quinary)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }

                Text("LAN HTTP API — the address above is reachable from local-network devices.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Label(
                    server.authRequired
                        ? "Token auth is ON — POST /ocr requires X-OCR-Token"
                        : "Token auth is OFF — anyone on the LAN can submit OCR jobs",
                    systemImage: server.authRequired ? "lock.fill" : "lock.open"
                )
                .font(.caption)
                .foregroundStyle(server.authRequired ? .green : .orange)

                if let tlsURL = server.tlsURLString {
                    Text("HTTPS: \(tlsURL)")
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                } else if let tlsError = server.tlsError {
                    Text("TLS: \(tlsError)")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .padding(16)
        .background(.fill.quinary)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(.separator, lineWidth: 1)
        )
    }

    // MARK: - Settings Card

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Server Settings", systemImage: "gearshape")
                .font(.headline)

            HStack(spacing: 8) {
                Text("Port:")
                    .font(.subheadline)
                    .frame(width: 44, alignment: .leading)
                TextField("8080", text: portBinding)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                    .disabled(server.isRunning)
                Text(server.isRunning ? "changes apply after restart" : "")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Spacer()
            }

            HStack(spacing: 8) {
                Text("Token:")
                    .font(.subheadline)
                    .frame(width: 44, alignment: .leading)
                SecureField("empty = no auth (LAN-trusted)", text: tokenBinding)
                    .textFieldStyle(.roundedBorder)
                    .disabled(server.isRunning)
                Button("Generate") { server.generateToken() }
                    .disabled(server.isRunning)
                if !server.authToken.isEmpty {
                    Button("Clear") { server.authToken = "" }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .disabled(server.isRunning)
                }
            }

            Text(
                "Clients send the token as an X-OCR-Token header or Authorization: Bearer …; the web UI reads ?token= from its URL. GET / and /health stay open (except POST /ocr). Stop the server to change settings."
            )
            .font(.caption)
            .foregroundStyle(.secondary)

            Divider()

            Toggle("HTTPS (TLS proxy)", isOn: tlsEnabledBinding)
                .toggleStyle(.checkbox)
                .font(.subheadline.bold())
                .disabled(server.isRunning)
                .help(
                    "Terminate TLS with Network.framework and forward to the plain server on loopback"
                )

            if server.tlsEnabled {
                HStack(spacing: 8) {
                    Text("HTTPS port:")
                        .font(.subheadline)
                        .frame(width: 92, alignment: .leading)
                    TextField("8443", text: tlsPortBinding)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 90)
                        .disabled(server.isRunning)
                    Spacer()
                }

                HStack(spacing: 8) {
                    Text("Identity (.p12):")
                        .font(.subheadline)
                        .frame(width: 92, alignment: .leading)
                    TextField("path to .p12 identity", text: tlsPathBinding)
                        .textFieldStyle(.roundedBorder)
                        .disabled(server.isRunning)
                    Button("Choose…") { server.presentTLSIdentityPanel() }
                        .disabled(server.isRunning)
                }

                HStack(spacing: 8) {
                    Text("Password:")
                        .font(.subheadline)
                        .frame(width: 92, alignment: .leading)
                    SecureField("PKCS#12 password", text: tlsPasswordBinding)
                        .textFieldStyle(.roundedBorder)
                        .disabled(server.isRunning)
                }

                Text(
                    "Generate with: openssl req -x509 -newkey rsa:2048 -nodes -subj \"/CN=<host>\" -keyout key.pem -out cert.pem -days 3650 && openssl pkcs12 -export -inkey key.pem -in cert.pem -out identity.p12"
                )
                .font(.caption.monospaced())
                .foregroundStyle(.tertiary)
            }
        }
        .padding(16)
        .background(.fill.quinary)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(.separator, lineWidth: 1)
        )
    }

    // MARK: - Connected Clients

    private var clientsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Connected Clients", systemImage: "person.2")
                    .font(.headline)

                Spacer()

                Text("\(server.clients.filter(\.isActive).count) active")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.fill.quaternary)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }

            if server.clients.isEmpty {
                HStack {
                    Image(systemName: "person.fill.questionmark")
                        .foregroundStyle(.tertiary)
                    Text("Waiting for connections…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            } else {
                ForEach(server.clients) { client in
                    ClientRow(client: client)
                }
            }
        }
        .padding(16)
        .background(.fill.quinary)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(.separator, lineWidth: 1)
        )
    }

    // MARK: - Log Section

    private var logSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Recent Activity")
                    .font(.headline)
                Spacer()
                Button("Clear", systemImage: "trash") {
                    server.clearLogs()
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            }

            ForEach(Array(server.logs.reversed().prefix(20).enumerated()), id: \.element.id) {
                _, entry in
                LogRow(entry: entry)
            }
        }
        .padding(16)
        .background(.fill.quinary)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(.separator, lineWidth: 1)
        )
    }

    // MARK: - Empty state

    private var emptyLogState: some View {
        VStack(spacing: 12) {
            Image(systemName: "antenna.radiowaves.left.and.right.slash")
                .font(.system(size: 32))
                .foregroundStyle(.tertiary)
            Text("No server activity yet")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("Start the server and send requests to see logs here")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }
}

// MARK: - Client Row

private struct ClientRow: View {
    let client: ConnectedClient

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(client.isActive ? Color.green : Color.gray.opacity(0.4))
                .frame(width: 8, height: 8)

            Image(systemName: client.isActive ? "desktopcomputer" : "desktopcomputer")
                .font(.caption)
                .foregroundStyle(client.isActive ? .secondary : .tertiary)

            Text(client.ip)
                .font(.caption.monospaced())
                .foregroundStyle(client.isActive ? .primary : .secondary)

            Text(client.path)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer()

            Text(
                client.isActive
                    ? "connected \(Text(client.connectedAt, style: .relative))"
                    : "\(Text(String(format: "%.1fs", client.duration)))"
            )
            .font(.caption.monospaced())
            .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
        .background(.fill.quaternary.opacity(client.isActive ? 0.3 : 0.1))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - Log Row

private struct LogRow: View {
    let entry: ServerLogEntry

    var body: some View {
        HStack(spacing: 8) {
            Text(entry.method)
                .font(.caption.bold().monospaced())
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(statusColor.opacity(0.15))
                .foregroundStyle(statusColor)
                .clipShape(RoundedRectangle(cornerRadius: 4))

            Text(entry.filename.isEmpty ? entry.path : entry.filename)
                .font(.caption.monospaced())
                .lineLimit(1)

            Spacer()

            Text(String(format: "%.2fs", entry.duration))
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
        .background(.fill.quaternary.opacity(0.3))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var statusColor: Color {
        switch entry.status {
        case 200..<300: .green
        case 400..<500: .orange
        default: .red
        }
    }
}
