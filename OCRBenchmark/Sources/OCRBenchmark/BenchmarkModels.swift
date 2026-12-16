import Foundation

// Typed Codable mirrors of every benchmark JSON payload. These replace the
// historical `[String: Any]` dictionaries: field names/types are checked by
// the compiler, and CodingKeys preserve the exact snake_case wire format
// (including omit-vs-null semantics: `accuracy`/`retry_reason` keys are
// absent rather than null when not applicable, matching the old output).

struct BenchmarkEnvironment: Codable {
    let os: String
    let deviceModel: String
    let soc: String
    let memoryGB: Double

    enum CodingKeys: String, CodingKey {
        case os
        case deviceModel = "device_model"
        case soc
        case memoryGB = "memory_gb"
    }
}

struct BenchmarkConcurrency: Codable {
    let requestedConcurrency: Int
    let effectiveConcurrency: Int
    let safetyCeiling: Int
    let policy: String
    let benchmarkMode: Bool
    let globalVisionBudget: Int

    enum CodingKeys: String, CodingKey {
        case requestedConcurrency = "requested_concurrency"
        case effectiveConcurrency = "effective_concurrency"
        case safetyCeiling = "safety_ceiling"
        case policy
        case benchmarkMode = "benchmark_mode"
        case globalVisionBudget = "global_vision_budget"
    }
}

struct BenchmarkOCRInfo: Codable {
    let recognitionLevel: String
    let recognitionLanguages: [String]
    let languageCorrection: Bool
    let automaticallyDetectsLanguage: Bool
    let concurrency: BenchmarkConcurrency
    let forceLegacyEngine: Bool
    let engineAPI: String
    let engineRevision: String

    enum CodingKeys: String, CodingKey {
        case recognitionLevel = "recognition_level"
        case recognitionLanguages = "recognition_languages"
        case languageCorrection = "language_correction"
        case automaticallyDetectsLanguage = "automatically_detects_language"
        case concurrency
        case forceLegacyEngine = "force_legacy_engine"
        case engineAPI = "engine_api"
        case engineRevision = "engine_revision"
    }
}

struct AccuracyPerFile: Codable {
    let filename: String
    let cer: Double
    let wer: Double
    let exact: Bool
    let cerStrict: Double
    let werStrict: Double
    let exactStrict: Bool

    enum CodingKeys: String, CodingKey {
        case filename, cer, wer, exact
        case cerStrict = "cer_strict"
        case werStrict = "wer_strict"
        case exactStrict = "exact_strict"
    }
}

struct BenchmarkAccuracy: Codable {
    let compared: Int
    let cerMacro: Double
    let cerMicro: Double
    let werMacro: Double
    let werMicro: Double
    let exactMatch: Double
    let cerMacroStrict: Double
    let cerMicroStrict: Double
    let werMacroStrict: Double
    let werMicroStrict: Double
    let exactMatchStrict: Double
    let perFile: [AccuracyPerFile]

    enum CodingKeys: String, CodingKey {
        case compared
        case cerMacro = "cer_macro"
        case cerMicro = "cer_micro"
        case werMacro = "wer_macro"
        case werMicro = "wer_micro"
        case exactMatch = "exact_match"
        case cerMacroStrict = "cer_macro_strict"
        case cerMicroStrict = "cer_micro_strict"
        case werMacroStrict = "wer_macro_strict"
        case werMicroStrict = "wer_micro_strict"
        case exactMatchStrict = "exact_match_strict"
        case perFile = "per_file"
    }
}

/// One block of run statistics, shared by adaptive/resize/sweep outputs.
/// The adaptive-only fields are optional and omitted (not null) when unset.
struct RunStatsBlock: Codable {
    let items: Int
    let successful: Int
    let failed: Int
    let empty: Int
    let wallClockSeconds: Double
    let throughputItemsS: Double
    let p50LatencyMs: Double
    let p95LatencyMs: Double
    let p99LatencyMs: Double
    var fastPassP95Ms: Double?
    var retryPassP95Ms: Double?
    var accuracy: BenchmarkAccuracy?
    var perFile: [AdaptivePerFile]?
    var threshold: Double?
    var retriedFiles: Int?
    var retriedRatio: Double?

    static let zero = RunStatsBlock(
        items: 0, successful: 0, failed: 0, empty: 0, wallClockSeconds: 0,
        throughputItemsS: 0, p50LatencyMs: 0, p95LatencyMs: 0, p99LatencyMs: 0
    )

    enum CodingKeys: String, CodingKey {
        case items, successful, failed, empty
        case wallClockSeconds = "wall_clock_seconds"
        case throughputItemsS = "throughput_items_s"
        case p50LatencyMs = "p50_latency_ms"
        case p95LatencyMs = "p95_latency_ms"
        case p99LatencyMs = "p99_latency_ms"
        case fastPassP95Ms = "fast_pass_p95_ms"
        case retryPassP95Ms = "retry_pass_p95_ms"
        case accuracy
        case perFile = "per_file"
        case threshold
        case retriedFiles = "retried_files"
        case retriedRatio = "retried_ratio"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(items, forKey: .items)
        try c.encode(successful, forKey: .successful)
        try c.encode(failed, forKey: .failed)
        try c.encode(empty, forKey: .empty)
        try c.encode(wallClockSeconds, forKey: .wallClockSeconds)
        try c.encode(throughputItemsS, forKey: .throughputItemsS)
        try c.encode(p50LatencyMs, forKey: .p50LatencyMs)
        try c.encode(p95LatencyMs, forKey: .p95LatencyMs)
        try c.encode(p99LatencyMs, forKey: .p99LatencyMs)
        try c.encodeIfPresent(fastPassP95Ms, forKey: .fastPassP95Ms)
        try c.encodeIfPresent(retryPassP95Ms, forKey: .retryPassP95Ms)
        try c.encodeIfPresent(accuracy, forKey: .accuracy)
        try c.encodeIfPresent(perFile, forKey: .perFile)
        try c.encodeIfPresent(threshold, forKey: .threshold)
        try c.encodeIfPresent(retriedFiles, forKey: .retriedFiles)
        try c.encodeIfPresent(retriedRatio, forKey: .retriedRatio)
    }
}

struct AdaptivePerFile: Codable {
    let filename: String
    let engineUsed: String
    let meanConfidence: Double?
    let minConfidence: Double?
    let p10Confidence: Double?
    let lowConfRatio: Double?
    let retryReason: String?

    enum CodingKeys: String, CodingKey {
        case filename
        case engineUsed = "engine_used"
        case meanConfidence = "mean_confidence"
        case minConfidence = "min_confidence"
        case p10Confidence = "p10_confidence"
        case lowConfRatio = "low_conf_ratio"
        case retryReason = "retry_reason"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(filename, forKey: .filename)
        try c.encode(engineUsed, forKey: .engineUsed)
        // Confidences encode as explicit nulls (historical behavior);
        // retry_reason is simply absent for non-retried files.
        try c.encode(meanConfidence, forKey: .meanConfidence)
        try c.encode(minConfidence, forKey: .minConfidence)
        try c.encode(p10Confidence, forKey: .p10Confidence)
        try c.encode(lowConfRatio, forKey: .lowConfRatio)
        try c.encodeIfPresent(retryReason, forKey: .retryReason)
    }
}

struct EngineProbeInfo: Codable {
    let api: String
    let revision: String
}

struct AdaptiveEngines: Codable {
    let fast: EngineProbeInfo
    let accurate: EngineProbeInfo
}

struct SingleSummary: Codable {
    let totalImages: Int
    let successful: Int
    let empty: Int
    let failed: Int
    let wallClockSeconds: Double
    let sumDurationSeconds: Double
    let avgDurationSeconds: Double
    let imagesPerSecond: Double
    let p50LatencyMs: Double
    let p95LatencyMs: Double
    let p99LatencyMs: Double
    let avgLoadMs: Double
    let avgVisionMs: Double
    let avgQueueWaitMs: Double

    enum CodingKeys: String, CodingKey {
        case totalImages = "total_images"
        case successful, empty, failed
        case wallClockSeconds = "wall_clock_seconds"
        case sumDurationSeconds = "sum_duration_seconds"
        case avgDurationSeconds = "avg_duration_seconds"
        case imagesPerSecond = "images_per_second"
        case p50LatencyMs = "p50_latency_ms"
        case p95LatencyMs = "p95_latency_ms"
        case p99LatencyMs = "p99_latency_ms"
        case avgLoadMs = "avg_load_ms"
        case avgVisionMs = "avg_vision_ms"
        case avgQueueWaitMs = "avg_queue_wait_ms"
    }
}

struct SingleResultEntry: Codable {
    let filename: String
    let text: String
    let error: String?
    let durationSeconds: Double
    let loadMs: Double?
    let visionMs: Double?

    enum CodingKeys: String, CodingKey {
        case filename, text, error
        case durationSeconds = "duration_seconds"
        case loadMs = "load_ms"
        case visionMs = "vision_ms"
    }

    // error/load_ms/vision_ms were explicit nulls in the dictionary output;
    // synthesized Codable would omit nil optionals, so encode them directly.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(filename, forKey: .filename)
        try c.encode(text, forKey: .text)
        try c.encode(error, forKey: .error)
        try c.encode(durationSeconds, forKey: .durationSeconds)
        try c.encode(loadMs, forKey: .loadMs)
        try c.encode(visionMs, forKey: .visionMs)
    }
}

struct SingleRunOutput: Codable {
    let schemaVersion: String
    let corpusVersion: String
    let mode: String
    let environment: BenchmarkEnvironment
    let ocr: BenchmarkOCRInfo
    let summary: SingleSummary
    let results: [SingleResultEntry]
    let accuracy: BenchmarkAccuracy?

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case corpusVersion = "corpus_version"
        case mode, environment, ocr, summary, results, accuracy
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(corpusVersion, forKey: .corpusVersion)
        try c.encode(mode, forKey: .mode)
        try c.encode(environment, forKey: .environment)
        try c.encode(ocr, forKey: .ocr)
        try c.encode(summary, forKey: .summary)
        try c.encode(results, forKey: .results)
        try c.encodeIfPresent(accuracy, forKey: .accuracy)
    }
}

struct RepeatedPass: Codable {
    let run: Int
    let wallClockSeconds: Double
    let throughputImgS: Double
    let p95LatencyMs: Double

    enum CodingKeys: String, CodingKey {
        case run
        case wallClockSeconds = "wall_clock_seconds"
        case throughputImgS = "throughput_img_s"
        case p95LatencyMs = "p95_latency_ms"
    }
}

struct RepeatedMedian: Codable {
    let wallClockSeconds: Double
    let throughputImgS: Double
    let p95LatencyMs: Double
    let minWallSeconds: Double
    let maxWallSeconds: Double
    let wallStddevSeconds: Double

    enum CodingKeys: String, CodingKey {
        case wallClockSeconds = "wall_clock_seconds"
        case throughputImgS = "throughput_img_s"
        case p95LatencyMs = "p95_latency_ms"
        case minWallSeconds = "min_wall_seconds"
        case maxWallSeconds = "max_wall_seconds"
        case wallStddevSeconds = "wall_stddev_seconds"
    }
}

struct RepeatedRunOutput: Codable {
    let schemaVersion: String
    let corpusVersion: String
    let mode: String
    let runs: Int
    let environment: BenchmarkEnvironment
    let ocr: BenchmarkOCRInfo
    let median: RepeatedMedian
    let passes: [RepeatedPass]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case corpusVersion = "corpus_version"
        case mode, runs, environment, ocr, median, passes
    }
}

struct SweepRun: Codable {
    let concurrency: BenchmarkConcurrency
    let wallClockSeconds: Double
    let throughputImgS: Double
    let p50LatencyMs: Double
    let p95LatencyMs: Double
    let p99LatencyMs: Double
    let successful: Int
    let failed: Int
    let empty: Int
    let accuracy: BenchmarkAccuracy?

    enum CodingKeys: String, CodingKey {
        case concurrency
        case wallClockSeconds = "wall_clock_seconds"
        case throughputImgS = "throughput_img_s"
        case p50LatencyMs = "p50_latency_ms"
        case p95LatencyMs = "p95_latency_ms"
        case p99LatencyMs = "p99_latency_ms"
        case successful, failed, empty, accuracy
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(concurrency, forKey: .concurrency)
        try c.encode(wallClockSeconds, forKey: .wallClockSeconds)
        try c.encode(throughputImgS, forKey: .throughputImgS)
        try c.encode(p50LatencyMs, forKey: .p50LatencyMs)
        try c.encode(p95LatencyMs, forKey: .p95LatencyMs)
        try c.encode(p99LatencyMs, forKey: .p99LatencyMs)
        try c.encode(successful, forKey: .successful)
        try c.encode(failed, forKey: .failed)
        try c.encode(empty, forKey: .empty)
        try c.encodeIfPresent(accuracy, forKey: .accuracy)
    }
}

struct SweepOutput: Codable {
    let schemaVersion: String
    let corpusVersion: String
    let mode: String
    let environment: BenchmarkEnvironment
    let ocr: BenchmarkOCRInfo
    let concurrencyLevels: [Int]
    let runs: [SweepRun]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case corpusVersion = "corpus_version"
        case mode, environment, ocr
        case concurrencyLevels = "concurrency_levels"
        case runs
    }
}

struct AdaptiveRunOutput: Codable {
    let schemaVersion: String
    let corpusVersion: String
    let mode: String
    let environment: BenchmarkEnvironment
    let ocr: BenchmarkOCRInfo
    let engines: AdaptiveEngines
    let adaptiveThreshold: Double
    let retriedFiles: Int
    let totalFiles: Int
    let adaptive: RunStatsBlock
    let baselineAccurate: RunStatsBlock
    let speedupWallX: Double

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case corpusVersion = "corpus_version"
        case mode, environment, ocr, engines
        case adaptiveThreshold = "adaptive_threshold"
        case retriedFiles = "retried_files"
        case totalFiles = "total_files"
        case adaptive
        case baselineAccurate = "baseline_accurate"
        case speedupWallX = "speedup_wall_x"
    }
}

struct AdaptiveSweepOutput: Codable {
    let schemaVersion: String
    let corpusVersion: String
    let mode: String
    let environment: BenchmarkEnvironment
    let ocr: BenchmarkOCRInfo
    let thresholds: [Double]
    let baselineWallSeconds: Double
    let runs: [RunStatsBlock]
    let baselineAccurate: RunStatsBlock

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case corpusVersion = "corpus_version"
        case mode, environment, ocr, thresholds
        case baselineWallSeconds = "baseline_wall_seconds"
        case runs
        case baselineAccurate = "baseline_accurate"
    }
}

struct ResizeRun: Codable {
    let maxPixelSide: Int
    let wallClockSeconds: Double
    let throughputImgS: Double
    let p50LatencyMs: Double
    let p95LatencyMs: Double
    let items: Int
    let accuracy: BenchmarkAccuracy?

    enum CodingKeys: String, CodingKey {
        case maxPixelSide = "max_pixel_side"
        case wallClockSeconds = "wall_clock_seconds"
        case throughputImgS = "throughput_img_s"
        case p50LatencyMs = "p50_latency_ms"
        case p95LatencyMs = "p95_latency_ms"
        case items, accuracy
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(maxPixelSide, forKey: .maxPixelSide)
        try c.encode(wallClockSeconds, forKey: .wallClockSeconds)
        try c.encode(throughputImgS, forKey: .throughputImgS)
        try c.encode(p50LatencyMs, forKey: .p50LatencyMs)
        try c.encode(p95LatencyMs, forKey: .p95LatencyMs)
        try c.encode(items, forKey: .items)
        try c.encodeIfPresent(accuracy, forKey: .accuracy)
    }
}

struct ResizeSweepOutput: Codable {
    let schemaVersion: String
    let corpusVersion: String
    let mode: String
    let environment: BenchmarkEnvironment
    let ocr: BenchmarkOCRInfo
    let sizes: [Int]
    let runs: [ResizeRun]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case corpusVersion = "corpus_version"
        case mode, environment, ocr, sizes, runs
    }
}
