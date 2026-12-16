import PDFKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - OCR Tab

struct OCRTabView: View {
    @Environment(OCRViewModel.self) private var app: OCRViewModel
    @State private var isHovering = false

    // Manual bindings into the @Observable model's nested settings struct
    // (@Environment values can't be $ projected; onChange persists changes).
    private var modeBinding: Binding<RecognitionMode> {
        Binding(get: { app.settings.mode }, set: { app.settings.mode = $0 })
    }
    private var languagePresetBinding: Binding<LanguagePreset> {
        Binding(get: { app.settings.languagePreset }, set: { app.settings.languagePreset = $0 })
    }
    private var autoDetectBinding: Binding<Bool> {
        Binding(
            get: { app.settings.automaticallyDetectsLanguage },
            set: { app.settings.automaticallyDetectsLanguage = $0 })
    }
    private var enhanceBinding: Binding<Bool> {
        Binding(get: { app.settings.enhanceSmallText }, set: { app.settings.enhanceSmallText = $0 })
    }
    private var thresholdBinding: Binding<Double> {
        Binding(
            get: { app.settings.adaptiveThreshold }, set: { app.settings.adaptiveThreshold = $0 })
    }
    private var customWordsBinding: Binding<String> {
        Binding(
            get: { app.settings.customWordsString }, set: { app.settings.customWordsString = $0 })
    }
    private var selectedResultBinding: Binding<Int> {
        Binding(get: { app.selectedResultIndex }, set: { app.selectedResultIndex = $0 })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if app.isBusy {
                    progressSection
                }

                if app.isCollecting {
                    collectingSection
                }

                if app.hasError, let err = app.errorMessage {
                    errorSection(err)
                }

                if app.hasFiles && !app.hasResults && !app.hasError {
                    readySection
                }

                if app.hasResults {
                    resultsSection
                }

                if !app.hasFiles && !app.hasResults && !app.hasError {
                    emptyState
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .contentShape(Rectangle())
        .onChange(of: app.settings) { _, _ in
            app.persistSettings()
        }
        .onDrop(
            of: [.fileURL, .url, UTType("public.file-url") ?? .fileURL], isTargeted: $isHovering
        ) { providers in
            handleDrop(providers: providers)
            return true
        }
        .background {
            dropTargetOverlay
                .opacity(isHovering ? 1 : 0)
                .animation(.easeInOut(duration: 0.2), value: isHovering)
        }
    }

    // MARK: - Progress

    private var progressSection: some View {
        VStack(spacing: 8) {
            ProgressView(value: app.progressFraction, total: 1) {
                Text("Processing…")
            }
            .progressViewStyle(.linear)

            HStack(spacing: 4) {
                Image(systemName: "clock")
                    .foregroundStyle(.secondary)
                Text(
                    "⏱ \(String(format: "%.1f", app.elapsed))s  •  \(app.progressDone)/\(app.progressTotal) files"
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)

                Spacer()

                Button("Cancel") { app.cancelOCR() }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.red)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.fill.quinary)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Collecting

    private var collectingSection: some View {
        VStack(spacing: 8) {
            ProgressView()
                .scaleEffect(0.8)
            Text("Reading files…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
    }

    // MARK: - Error

    private func errorSection(_ msg: String) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(msg)
                .font(.subheadline)
                .foregroundStyle(.red)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.red.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Results

    private var resultsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Results")
                    .font(.headline)
                Spacer()

                Button("✕ Clear All") { app.clearAll() }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)

                Button("📋 Copy All") { app.copyAll() }
                    .buttonStyle(.borderless)

                Menu {
                    ForEach(ExportFormat.allCases, id: \.self) { format in
                        Button("Save \(format.label)") { app.saveResults(format: format) }
                    }
                } label: {
                    Text("💾 Export")
                }
                .menuStyle(.borderlessButton)
            }

            HStack(spacing: 6) {
                Image(systemName: "clock")
                    .foregroundStyle(.secondary)
                    .font(.caption)
                Text("\(app.resultCount) file(s)  •  \(String(format: "%.1f", app.elapsed))s total")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let r = app.results {
                    let totalSw = r.reduce(0) { $0 + $1.duration }
                    Text("  •  \(String(format: "%.1f", totalSw))s processing")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.bottom, 4)

            if let r = app.results, r.count > 1 {
                Picker("File:", selection: selectedResultBinding) {
                    ForEach(Array(r.enumerated()), id: \.offset) { i, item in
                        let suffix = item.error != nil ? " ⚠️" : ""
                        Text("\(i + 1). \(item.filename)\(suffix)").tag(i)
                    }
                }
                .pickerStyle(.menu)
            }

            if let item = app.selectedResult {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(item.filename)
                            .font(.subheadline.bold())
                        Spacer()
                        Button("Copy") { app.copySelected() }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.tint)
                        if let error = item.error, !error.isEmpty {
                            Text("⚠️ \(error)")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }

                    HStack(alignment: .top, spacing: 12) {
                        ResultPreview(item: item)

                        Text(item.text.isEmpty ? "(no text recognized)" : item.text)
                            .font(.body.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Color(nsColor: .textBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(.separator, lineWidth: 1)
                            )
                    }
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

    // MARK: - Ready (files loaded, not yet processed)

    private var readySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Image(systemName: "doc.badge.plus")
                    .foregroundStyle(.secondary)
                Text("\(app.fileCount) file(s) loaded")
                    .font(.headline)

                Spacer()

                Button {
                    app.presentOpenPanel()
                } label: {
                    Label("Add Files…", systemImage: "plus")
                }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(app.isBusy)

                Button("Clear") { app.clearAll() }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .disabled(app.isBusy)
            }

            fileList

            Divider()

            settingsControls

            HStack {
                Spacer()
                Button {
                    app.runOCR()
                } label: {
                    Label("Run OCR", systemImage: "text.viewfinder")
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: [])
                .disabled(app.isBusy)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(.fill.quinary)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(.separator, lineWidth: 1)
        )
    }

    private var fileList: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(app.files.prefix(100).enumerated()), id: \.offset) { index, url in
                HStack(spacing: 8) {
                    Image(systemName: Self.iconName(for: url))
                        .foregroundStyle(.secondary)
                    Text(url.lastPathComponent)
                        .font(.callout)
                        .lineLimit(1)
                    Spacer()
                    Text(Self.fileSizeText(for: url))
                        .font(.caption.monospaced())
                        .foregroundStyle(.tertiary)
                    Button {
                        app.removeFiles(at: IndexSet(integer: index))
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .disabled(app.isBusy)
                    .help("Remove file")
                }
                .padding(.vertical, 2)
            }
            if app.files.count > 100 {
                Text("…and \(app.files.count - 100) more file(s)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var settingsControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Picker("Mode:", selection: modeBinding) {
                    ForEach(RecognitionMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .help(app.settings.mode.help)

                Picker("Language:", selection: languagePresetBinding) {
                    ForEach(LanguagePreset.allCases) { preset in
                        Text(preset.label).tag(preset)
                    }
                }
                .labelsHidden()
                .help("Recognition languages (priority order)")
            }

            HStack(spacing: 16) {
                Toggle("Auto-detect language", isOn: autoDetectBinding)
                    .toggleStyle(.checkbox)
                    .font(.subheadline)
                    .help("Detect the dominant language per image instead of using only the preset")

                Toggle("Enhance small text", isOn: enhanceBinding)
                    .toggleStyle(.checkbox)
                    .font(.subheadline)
                    .help(
                        "Re-OCR small-text regions upscaled (structured pipeline; Accurate/Fast modes)"
                    )
                    .disabled(app.settings.mode == .adaptive)
            }

            if app.settings.mode == .adaptive {
                HStack(spacing: 8) {
                    Text("Adaptive threshold:")
                        .font(.subheadline)
                    Slider(value: thresholdBinding, in: 0.5...0.95, step: 0.05)
                    Text(String(format: "%.2f", app.settings.adaptiveThreshold))
                        .font(.caption.monospaced())
                        .frame(width: 36, alignment: .leading)
                }
                .help(
                    "Files whose fast-probe mean confidence falls below this are retried accurately"
                )
            }

            HStack(spacing: 8) {
                Text("Custom words:")
                    .font(.subheadline)
                TextField(
                    "comma-separated vocabulary, e.g. Sdn Bhd, SST, RM", text: customWordsBinding
                )
                .textFieldStyle(.roundedBorder)
                .font(.callout)
            }
        }
    }

    private static func iconName(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "pdf": "doc.richtext"
        case "png", "jpg", "jpeg", "gif", "bmp", "tiff", "tif", "heic", "webp": "photo"
        default: "doc"
        }
    }

    private static func fileSizeText(for url: URL) -> String {
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else {
            return ""
        }
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "text.viewfinder")
                .font(.system(size: 48))
                .foregroundStyle(.tertiary)
            Text("Drag images or folders here\nto extract text")
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text("drop anywhere on this window")
                .font(.subheadline)
                .foregroundStyle(.tertiary)

            Button {
                app.presentOpenPanel()
            } label: {
                Label("Add Files…", systemImage: "folder.badge.plus")
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut("o", modifiers: .command)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
    }

    // MARK: - Drop overlay

    private var dropTargetOverlay: some View {
        ZStack {
            Color.accentColor.opacity(0.08)
            RoundedRectangle(cornerRadius: 16)
                .stroke(style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                .foregroundStyle(.tint)
                .padding(20)
            VStack(spacing: 12) {
                Image(systemName: "arrow.down.doc.fill")
                    .font(.system(size: 40))
                Text("Drop images or folders")
                    .font(.title2.bold())
            }
            .foregroundStyle(.tint)
        }
    }

    // MARK: - Drop handling

    private func handleDrop(providers: [NSItemProvider]) {
        guard !providers.isEmpty else { return }

        Task {
            // Load URLs off the main thread — loadObject can deadlock if we
            // block the main run loop while waiting for its completion.
            // Folder expansion + ingest-limit filtering happen in the
            // view model (addURLs), on a detached task.
            var urls: [URL] = []
            for provider in providers {
                if let url = await Self.loadURL(from: provider) {
                    urls.append(url)
                }
            }
            guard !urls.isEmpty else { return }
            await MainActor.run { self.app.addURLs(urls) }
        }
    }

    /// Load a file URL from an item provider without blocking the caller.
    private static func loadURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadObject(ofClass: NSURL.self) { item, _ in
                continuation.resume(returning: (item as? NSURL) as? URL)
            }
        }
    }
}

// MARK: - Result Preview

/// Thumbnail of the source image (or the specific PDF page) next to its text.
private struct ResultPreview: View {
    let item: OCRItem
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "doc.viewfinder")
                    .font(.system(size: 28))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: 220, height: 160)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(.separator, lineWidth: 1)
        )
        .task(id: "\(item.filename)|\(item.sourcePath ?? "")") {
            image = Self.loadPreview(for: item)
        }
    }

    private static func loadPreview(for item: OCRItem) -> NSImage? {
        guard let path = item.sourcePath else { return nil }
        let url = URL(fileURLWithPath: path)
        if url.pathExtension.lowercased() == "pdf" {
            guard let doc = PDFDocument(url: url) else { return nil }
            let pageIndex = max((OCRService.pageNumber(from: item.filename) ?? 1) - 1, 0)
            guard pageIndex < doc.pageCount, let page = doc.page(at: pageIndex) else { return nil }
            let thumb = page.thumbnail(of: NSSize(width: 440, height: 320), for: .mediaBox)
            guard let cg = thumb.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                return nil
            }
            return NSImage(cgImage: cg, size: thumb.size)
        }
        return NSImage(contentsOf: url)
    }
}
