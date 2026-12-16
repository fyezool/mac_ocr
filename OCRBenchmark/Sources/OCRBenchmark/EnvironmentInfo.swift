import Darwin
import Foundation
import OCRCore

// Environment / engine metadata recorded in benchmark JSON.
// Formerly part of main.swift; split out by concern (same module/type).

extension OCRBenchmark {
    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }

    static func environmentInfo() -> BenchmarkEnvironment {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return BenchmarkEnvironment(
            os: "macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
            deviceModel: sysctlString("hw.model") ?? "unknown",
            soc: sysctlString("machdep.cpu.brand_string") ?? "unknown",
            memoryGB: Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
        )
    }

    static func ocrInfo(
        level: String, concurrency: Int, autoLang: Bool, languages: [String] = ["en-US"],
        legacyEngine: Bool = false
    ) -> BenchmarkOCRInfo {
        BenchmarkOCRInfo(
            recognitionLevel: level,
            recognitionLanguages: languages,
            languageCorrection: true,
            automaticallyDetectsLanguage: autoLang,
            concurrency: concurrencyInfo(requested: concurrency),
            forceLegacyEngine: legacyEngine,
            engineAPI: visionEngineAPI(level: level, legacyEngine: legacyEngine),
            engineRevision: visionEngineRevision(level: level, legacyEngine: legacyEngine)
        )
    }

    /// Which Vision request type is used for a given recognition level. The
    /// adaptive ("fast+accurate") path mixes engines on macOS 26, which matters
    /// when interpreting benchmark results.

    static func visionEngineAPI(level: String, legacyEngine: Bool) -> String {
        if level.contains("fast") && level.contains("accurate") {
            return "fast=RecognizeTextRequest,accurate=\(accurateAPI(legacy: legacyEngine))"
        }
        if level == "fast" { return "RecognizeTextRequest" }
        return accurateAPI(legacy: legacyEngine)
    }

    static func accurateAPI(legacy: Bool) -> String {
        if #available(macOS 26.0, *), !legacy { return "RecognizeDocumentsRequest" }
        return "RecognizeTextRequest"
    }

    /// Per-engine revision so the reported revision matches the API actually
    /// used (documents vs text requests differ on macOS 26).

    static func visionEngineRevision(level: String, legacyEngine: Bool) -> String {
        if level.contains("fast") && level.contains("accurate") {
            return
                "fast=\(OCRService.visionRevisionLabel()),accurate=\(accurateRevision(legacy: legacyEngine))"
        }
        if level == "fast" { return OCRService.visionRevisionLabel() }
        return accurateRevision(legacy: legacyEngine)
    }

    static func accurateRevision(legacy: Bool) -> String {
        if #available(macOS 26.0, *), !legacy { return OCRService.documentsRevisionLabel() }
        return OCRService.visionRevisionLabel()
    }

    /// Report requested vs effective concurrency so published sweep graphs are
    /// unambiguous about how many requests actually ran concurrently.

    static func concurrencyInfo(requested: Int) -> BenchmarkConcurrency {
        let policy = ConcurrencyPolicy.benchmark(maxConcurrent: 16)
        return BenchmarkConcurrency(
            requestedConcurrency: requested,
            effectiveConcurrency: OCRService.clampedConcurrency(requested, policy: policy),
            safetyCeiling: policy.ceiling,
            policy: "benchmark",
            benchmarkMode: true,
            globalVisionBudget: OCRService.visionConcurrencyLimit()
        )
    }
}
