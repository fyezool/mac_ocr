import Darwin
import Foundation
import OCRCore

// Console table + JSON emission for benchmark runs.
// Formerly part of main.swift; split out by concern (same module/type).

extension OCRBenchmark {
    static func printSingleTable(
        results: [OCRItem], totalElapsed: TimeInterval, totalDuration: TimeInterval,
        avgDuration: TimeInterval, imagesPerSecond: Double, successful: Int, failed: Int,
        empty: Int,
        p50: Double, p95: Double, p99: Double, accuracy: AccuracySummary?, concurrency: Int
    ) {
        let header = "Duration     File\(String(repeating: " ", count: 36))Chars  Error"
        print(header)
        print(String(repeating: "─", count: 75))
        for r in results {
            let durationStr = String(format: "%.3fs", r.duration)
            let charCount = r.text.count
            let errorStr = r.error ?? (r.text.isEmpty ? "(no text)" : "")
            let name = r.filename.count > 38 ? String(r.filename.prefix(35)) + "…" : r.filename
            let line =
                "\(durationStr)  \(name.padding(toLength: 40, withPad: " ", startingAt: 0))  \(String(format: "%7d", charCount))  \(errorStr)"
            print(line)
        }

        print(String(repeating: "─", count: 60))
        print("📊 Summary:")
        print("   Concurrency:        \(concurrency)")
        print("   Total images:       \(results.count)")
        print("   Successful OCR:     \(successful)")
        print("   Empty results:      \(empty)")
        print("   Failed:             \(failed)")
        print(String(format: "   Wall-clock time:    %.3fs", totalElapsed))
        print(String(format: "   Sum of durations:  %.3fs", totalDuration))
        print(String(format: "   Average per image: %.3fs", avgDuration))
        print(String(format: "   Throughput:        %.1f images/s", imagesPerSecond))
        print(String(format: "   p50 latency:       %.0f ms", p50 * 1000))
        print(String(format: "   p95 latency:       %.0f ms", p95 * 1000))
        print(String(format: "   p99 latency:       %.0f ms", p99 * 1000))
        if let accuracy, accuracy.compared > 0 {
            let cerMicro =
                accuracy.cerRefSum > 0
                ? Double(accuracy.cerDistSum) / Double(accuracy.cerRefSum) * 100 : 0
            let werMicro =
                accuracy.werRefSum > 0
                ? Double(accuracy.werDistSum) / Double(accuracy.werRefSum) * 100 : 0
            print(
                String(
                    format: "   CER macro (chars): %.3f%%",
                    accuracy.cerSum / Double(accuracy.compared) * 100))
            print(String(format: "   CER micro (chars): %.3f%%", cerMicro))
            print(
                String(
                    format: "   WER macro (words): %.3f%%",
                    accuracy.werSum / Double(accuracy.compared) * 100))
            print(String(format: "   WER micro (words): %.3f%%", werMicro))
            print(
                String(
                    format: "   Exact match:       %.1f%% (%d references)",
                    accuracy.exactSum / Double(accuracy.compared) * 100, accuracy.compared))
        }
    }

    static func buildSingleJSON(
        results: [OCRItem], options: RunOptions, levelLabel: String, concurrency: Int,
        totalElapsed: TimeInterval, totalDuration: TimeInterval, avgDuration: TimeInterval,
        imagesPerSecond: Double, totalImages: Int, successful: Int, failed: Int, empty: Int,
        p50: Double, p95: Double, p99: Double, accuracy: AccuracySummary?
    ) -> [String: Any] {
        let loadMs = results.compactMap(\.loadMs)
        let visionMs = results.compactMap(\.visionMs)
        let queueWaitMs = results.compactMap(\.queueWaitMs)
        let avg = { (a: [Double]) in a.isEmpty ? 0 : a.reduce(0, +) / Double(a.count) }
        let summary: [String: Any] = [
            "total_images": totalImages,
            "successful": successful,
            "empty": empty,
            "failed": failed,
            "wall_clock_seconds": totalElapsed,
            "sum_duration_seconds": totalDuration,
            "avg_duration_seconds": avgDuration,
            "images_per_second": imagesPerSecond,
            "p50_latency_ms": p50 * 1000,
            "p95_latency_ms": p95 * 1000,
            "p99_latency_ms": p99 * 1000,
            "avg_load_ms": avg(loadMs),
            "avg_vision_ms": avg(visionMs),
            "avg_queue_wait_ms": avg(queueWaitMs),
        ]

        var output: [String: Any] = [
            "schema_version": "1.0",
            "corpus_version": options.corpusVersion ?? "",
            "mode": "single",
            "environment": environmentInfo(),
            "ocr": ocrInfo(
                level: levelLabel, concurrency: concurrency, autoLang: options.useAutoLang,
                languages: options.languages ?? ["en-US"], legacyEngine: options.legacyEngine),
            "summary": summary,
            "results": results.map { r in
                [
                    "filename": r.filename,
                    "text": r.text,
                    "error": r.error as Any? ?? NSNull(),
                    "duration_seconds": r.duration,
                    "load_ms": r.loadMs ?? NSNull(),
                    "vision_ms": r.visionMs ?? NSNull(),
                ]
            },
        ]
        if let accuracy { output["accuracy"] = accuracyJSON(accuracy) }
        return output
    }

    static func emitJSON(_ object: [String: Any], path: String?) {
        guard
            let data = try? JSONSerialization.data(
                withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
            let string = String(data: data, encoding: .utf8)
        else {
            print("{}")
            return
        }
        if let path {
            do {
                try string.write(toFile: path, atomically: true, encoding: .utf8)
                print("📄 JSON results saved to: \(path)")
            } catch {
                print("❌ Failed to write JSON: \(error.localizedDescription)")
                print(string)
            }
        } else {
            print(string)
        }
    }

    static func percentiles(_ durations: [Double]) -> (p50: Double, p95: Double, p99: Double) {
        let sorted = durations.sorted()
        func pct(_ p: Double) -> Double {
            guard !sorted.isEmpty else { return 0 }
            return sorted[Int((Double(sorted.count - 1) * p).rounded())]
        }
        return (pct(0.50), pct(0.95), pct(0.99))
    }

    static func pad(_ s: String, _ width: Int) -> String {
        s.count >= width ? s : s + String(repeating: " ", count: width - s.count)
    }
}
