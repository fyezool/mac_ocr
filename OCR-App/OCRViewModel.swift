import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Settings

enum RecognitionMode: String, Codable, CaseIterable, Identifiable {
    case accurate
    case fast
    case adaptive

    var id: String { rawValue }

    var label: String {
        switch self {
        case .accurate: "Accurate"
        case .fast: "Fast"
        case .adaptive: "Adaptive"
        }
    }

    var help: String {
        switch self {
        case .accurate: "Best quality, native document layout on macOS 26"
        case .fast: "~3× faster, may miss small or dense text"
        case .adaptive: "Fast probe, then accurate retry on low-confidence files"
        }
    }
}

enum LanguagePreset: String, Codable, CaseIterable, Identifiable {
    case english
    case englishMalay
    case chinese
    case japanese
    case korean
    case multi

    var id: String { rawValue }

    var label: String {
        switch self {
        case .english: "English"
        case .englishMalay: "English + Malay"
        case .chinese: "Chinese + English"
        case .japanese: "Japanese + English"
        case .korean: "Korean + English"
        case .multi: "Multi (EN/MS/ZH/JA/KO)"
        }
    }

    var identifiers: [String] {
        switch self {
        case .english: ["en-US"]
        case .englishMalay: ["ms-MY", "en-US"]
        case .chinese: ["zh-Hans", "en-US"]
        case .japanese: ["ja-JP", "en-US"]
        case .korean: ["ko-KR", "en-US"]
        case .multi: ["en-US", "ms-MY", "zh-Hans", "ja-JP", "ko-KR"]
        }
    }
}

struct OCRSettings: Codable, Equatable {
    var mode: RecognitionMode = .accurate
    var languagePreset: LanguagePreset = .english
    var automaticallyDetectsLanguage = true
    /// Region-aware small-text re-OCR. Uses the structured pipeline, so it
    /// applies to Accurate/Fast modes (Adaptive already re-runs wholesale).
    var enhanceSmallText = false
    /// Comma-separated domain vocabulary, e.g. "Sdn Bhd, SST, RM".
    var customWordsString = ""
    var adaptiveThreshold = 0.75

    var customWords: [String] {
        customWordsString
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    func makeConfiguration() -> OCRConfiguration {
        var config = OCRConfiguration.default
        config.recognitionLanguages = languagePreset.identifiers.map {
            Locale.Language(identifier: $0)
        }
        config.automaticallyDetectsLanguage = automaticallyDetectsLanguage
        config.enhanceSmallText = enhanceSmallText
        config.customWords = customWords
        return config
    }
}

enum ExportFormat: String, CaseIterable {
    case txt
    case markdown = "md"
    case json

    var label: String {
        switch self {
        case .txt: "Text (.txt)"
        case .markdown: "Markdown (.md)"
        case .json: "JSON (.json)"
        }
    }

    func render(results: [OCRItem]) -> String {
        switch self {
        case .txt:
            return results.map { "--- \($0.filename) ---\n\($0.text)" }.joined(separator: "\n\n")
        case .markdown:
            return results.map {
                "## \($0.filename)\n\n\($0.text.isEmpty ? "_(no text recognized)_" : $0.text)"
            }
            .joined(separator: "\n\n")
        case .json:
            // Strip sourcePath: exports shouldn't leak absolute local paths.
            let stripped = results.map {
                OCRItem(
                    filename: $0.filename, text: $0.text, error: $0.error, duration: $0.duration)
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            guard let data = try? encoder.encode(stripped),
                let text = String(data: data, encoding: .utf8)
            else { return "[]" }
            return text
        }
    }
}

// MARK: - OCR State

@MainActor
@Observable
final class OCRViewModel {
    var files: [URL] = []
    var results: [OCRItem]?
    var isBusy = false
    var isCollecting = false
    var errorMessage: String?
    var elapsed: TimeInterval = 0
    var selectedResultIndex: Int = 0
    var isDragOver = false
    var progressDone = 0
    var progressTotal = 0
    var settings = OCRSettings()
    /// Mutated only by the view model itself (append/clear + persistence);
    /// views read it. Internal so @Observable tracks it.
    var history: [HistoryEntry] = []

    private var generation = 0
    private var ocrTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?
    private var startTime: Date?

    var hasFiles: Bool { !files.isEmpty }
    var hasResults: Bool { results != nil && !results!.isEmpty }
    var hasError: Bool { errorMessage != nil }
    var fileCount: Int { files.count }
    var resultCount: Int { results?.count ?? 0 }
    var progressFraction: Double {
        progressTotal > 0 ? Double(progressDone) / Double(progressTotal) : 0
    }

    var selectedResult: OCRItem? {
        guard let r = results, selectedResultIndex >= 0, selectedResultIndex < r.count else {
            return nil
        }
        return r[selectedResultIndex]
    }

    private static let settingsKey = "ocr.settings.v1"
    private static let historyKey = "ocr.history.v1"
    private static let maxHistoryEntries = 30

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.settingsKey),
            let decoded = try? JSONDecoder().decode(OCRSettings.self, from: data)
        {
            settings = decoded
        }
        if let data = UserDefaults.standard.data(forKey: Self.historyKey),
            let decoded = try? JSONDecoder().decode([HistoryEntry].self, from: data)
        {
            history = decoded
        }
    }

    /// Persist current settings. Called by the OCR tab's
    /// `onChange(of: settings)` — @Observable properties can't carry didSet.
    func persistSettings() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: Self.settingsKey)
    }

    // MARK: - File intake

    /// Expand folders off the main thread, then *append* (deduplicated by
    /// path) to the current file list. Dropping a second batch no longer
    /// discards the first.
    func addURLs(_ urls: [URL]) {
        guard !isBusy, !urls.isEmpty else { return }
        isCollecting = true
        Task { [weak self] in
            let collected = await Task.detached(priority: .userInitiated) { () -> [URL] in
                var collected: [URL] = []
                for url in urls {
                    var isDir: ObjCBool = false
                    FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
                    if isDir.boolValue {
                        collected.append(contentsOf: OCRService.collectImages(from: url))
                    } else if Self.isUnderIngestLimit(url) {
                        collected.append(url)
                    }
                }
                return collected
            }.value
            guard let self else { return }
            self.isCollecting = false
            self.appendFiles(collected)
        }
    }

    private func appendFiles(_ newFiles: [URL]) {
        let known = Set(files.map(\.path))
        let fresh = newFiles.filter { !known.contains($0.path) }
        guard !fresh.isEmpty else { return }
        files.append(contentsOf: fresh)
        // Mid-run appends (drop landed while collecting, user hit Run first):
        // keep the files but don't invalidate the in-flight run — its path
        // snapshot is unaffected and finishRun must still publish results.
        guard !isBusy else { return }
        generation &+= 1
        results = nil
        errorMessage = nil
        selectedResultIndex = 0
    }

    func presentOpenPanel() {
        guard !isBusy else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image, UTType(filenameExtension: "pdf") ?? .pdf]
        panel.prompt = "Add"
        panel.title = "Add Images or Folders"
        guard panel.runModal() == .OK else { return }
        addURLs(panel.urls)
    }

    func removeFiles(at offsets: IndexSet) {
        guard !isBusy else { return }
        files.remove(atOffsets: offsets)
        if files.isEmpty {
            results = nil
            selectedResultIndex = 0
        }
    }

    func removeFile(_ url: URL) {
        guard !isBusy else { return }
        files.removeAll { $0 == url }
        if files.isEmpty {
            results = nil
            selectedResultIndex = 0
        }
    }

    private nonisolated static func isUnderIngestLimit(_ url: URL) -> Bool {
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else {
            return true
        }
        return Int64(size) <= OCRService.maxIngestBytes
    }

    // MARK: - Running OCR

    func runOCR() {
        guard !files.isEmpty, !isBusy else { return }
        isBusy = true
        errorMessage = nil
        elapsed = 0
        progressDone = 0
        progressTotal = files.count
        startTime = Date()
        let gen = generation
        let paths = files.map(\.path)
        let snapshot = settings

        startTimer()

        ocrTask = Task { [weak self] in
            guard let self else { return }
            let items = await self.executeOCR(paths: paths, settings: snapshot, generation: gen)
            self.finishRun(items: items, generation: gen)
        }
    }

    /// Cancel the in-flight run. Vision calls in flight may finish their
    /// current file, but no new file/page starts and results are discarded.
    func cancelOCR() {
        ocrTask?.cancel()
    }

    private func executeOCR(paths: [String], settings: OCRSettings, generation gen: Int) async
        -> [OCRItem]
    {
        var config = settings.makeConfiguration()
        let onProgress: @Sendable (Int, Int) -> Void = { [weak self] done, total in
            Task { @MainActor [weak self] in
                guard let self, gen == self.generation else { return }
                self.progressDone = done
                self.progressTotal = total
            }
        }

        switch settings.mode {
        case .accurate, .fast:
            if settings.mode == .fast { config.recognitionLevel = .fast }
            if settings.enhanceSmallText {
                let structured = await OCRService.recognizeTextStructured(
                    paths: paths, config: config, onProgress: onProgress)
                return structured.map {
                    OCRItem(
                        filename: $0.filename, text: $0.text, error: $0.error, duration: $0.duration
                    )
                }
            }
            return await OCRService.recognizeText(
                paths: paths, config: config, onProgress: onProgress)
        case .adaptive:
            config.recognitionLevel = .accurate
            return await OCRService.recognizeTextAdaptive(
                paths: paths,
                config: config,
                threshold: settings.adaptiveThreshold,
                onProgress: onProgress
            )
        }
    }

    private func finishRun(items: [OCRItem], generation gen: Int) {
        timerTask?.cancel()
        timerTask = nil
        if Task.isCancelled {
            isBusy = false
            progressDone = 0
            progressTotal = 0
            return
        }
        // A clear/new batch superseded this run and already reset state;
        // never let a stale completion clobber a newer run's UI.
        guard gen == generation else { return }
        elapsed = startTime.map { Date().timeIntervalSince($0) } ?? 0
        results = items
        isBusy = false
        progressDone = 0
        progressTotal = 0
        selectedResultIndex = 0
        saveToHistory()
    }

    private func startTimer() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let start = self.startTime, self.isBusy else { break }
                self.elapsed = Date().timeIntervalSince(start)
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    func clearAll() {
        ocrTask?.cancel()
        ocrTask = nil
        timerTask?.cancel()
        timerTask = nil
        files = []
        results = nil
        errorMessage = nil
        elapsed = 0
        isBusy = false
        isCollecting = false
        progressDone = 0
        progressTotal = 0
        generation &+= 1
        selectedResultIndex = 0
    }

    // MARK: - Copy / export

    func copyAll() {
        guard let r = results, !r.isEmpty else { return }
        let text = ExportFormat.txt.render(results: r)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func copySelected() {
        guard let item = selectedResult else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.text, forType: .string)
    }

    func saveResults(format: ExportFormat = .txt) {
        guard let r = results, !r.isEmpty else { return }
        let text = format.render(results: r)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format == .txt || format == .markdown ? .plainText : .json]
        panel.nameFieldStringValue =
            "ocr_results_\(Int(Date().timeIntervalSince1970)).\(format.rawValue)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: - History persistence

    func saveToHistory() {
        guard let r = results, !r.isEmpty else { return }
        let entry = HistoryEntry(
            id: UUID(),
            date: Date(),
            fileCount: files.count,
            totalDuration: elapsed,
            hasErrors: r.contains(where: { $0.error != nil }),
            mode: settings.mode.rawValue,
            results: r
        )
        history.append(entry)
        if history.count > Self.maxHistoryEntries {
            history.removeFirst(history.count - Self.maxHistoryEntries)
        }
        saveHistory()
    }

    func clearHistory() {
        history = []
        saveHistory()
    }

    private func saveHistory() {
        guard let data = try? JSONEncoder().encode(history) else { return }
        UserDefaults.standard.set(data, forKey: Self.historyKey)
    }
}

// MARK: - Models

struct HistoryEntry: Identifiable, Codable {
    let id: UUID
    let date: Date
    let fileCount: Int
    let totalDuration: TimeInterval
    let hasErrors: Bool
    let mode: String?
    let results: [OCRItem]
}
