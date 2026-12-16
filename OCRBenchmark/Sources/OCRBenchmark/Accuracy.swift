import Darwin
import Foundation
import OCRCore

// Accuracy metrics (CER/WER, strict + normalized) against reference transcripts.
// Formerly part of main.swift; split out by concern (same module/type).

extension OCRBenchmark {
    static func computeAccuracy(results: [OCRItem], referencesDir: String) -> AccuracySummary {
        var summary = AccuracySummary()
        for r in results {
            let base = baseName(r.filename)
            // Multi-page PDF convention: "foo.pdf (page N)" → "foo.page-NNN.txt".
            // Falls back to "foo.txt" (whole-document reference) for single-page
            // PDFs and images, preserving the old layout.
            var refPath = (referencesDir as NSString).appendingPathComponent("\(base).txt")
            if let page = OCRService.pageNumber(from: r.filename) {
                let pageRef = (referencesDir as NSString).appendingPathComponent(
                    "\(base).page-\(String(format: "%03d", page)).txt")
                if FileManager.default.fileExists(atPath: pageRef) {
                    refPath = pageRef
                }
            }
            guard let reference = try? String(contentsOfFile: refPath, encoding: .utf8) else {
                continue
            }

            let c = cerDetail(reference: reference, predicted: r.text)
            let w = werDetail(reference: reference, predicted: r.text)
            let sc = cerStrictDetail(reference: reference, predicted: r.text)
            let sw = werStrictDetail(reference: reference, predicted: r.text)
            let exact = normalize(reference) == normalize(r.text) ? 1.0 : 0.0
            let strictExact = reference == r.text ? 1.0 : 0.0
            summary.compared += 1
            summary.cerSum += c.rate
            summary.cerDistSum += c.dist
            summary.cerRefSum += c.refCount
            summary.werSum += w.rate
            summary.werDistSum += w.dist
            summary.werRefSum += w.refCount
            summary.exactSum += exact
            summary.strictCerSum += sc.rate
            summary.strictCerDistSum += sc.dist
            summary.strictCerRefSum += sc.refCount
            summary.strictWerSum += sw.rate
            summary.strictWerDistSum += sw.dist
            summary.strictWerRefSum += sw.refCount
            summary.strictExactSum += strictExact
            summary.perFile.append(
                AccuracyPerFile(
                    filename: r.filename, cer: c.rate, wer: w.rate, exact: exact == 1.0,
                    cerStrict: sc.rate, werStrict: sw.rate, exactStrict: strictExact == 1.0
                ))
        }
        return summary
    }

    static func accuracyJSON(_ a: AccuracySummary) -> BenchmarkAccuracy {
        guard a.compared > 0 else {
            return BenchmarkAccuracy(
                compared: 0, cerMacro: 0, cerMicro: 0, werMacro: 0, werMicro: 0,
                exactMatch: 0, cerMacroStrict: 0, cerMicroStrict: 0, werMacroStrict: 0,
                werMicroStrict: 0, exactMatchStrict: 0, perFile: []
            )
        }
        return BenchmarkAccuracy(
            compared: a.compared,
            cerMacro: a.cerSum / Double(a.compared),
            cerMicro: a.cerRefSum > 0 ? Double(a.cerDistSum) / Double(a.cerRefSum) : 0,
            werMacro: a.werSum / Double(a.compared),
            werMicro: a.werRefSum > 0 ? Double(a.werDistSum) / Double(a.werRefSum) : 0,
            exactMatch: a.exactSum / Double(a.compared),
            cerMacroStrict: a.strictCerSum / Double(a.compared),
            cerMicroStrict: a.strictCerRefSum > 0
                ? Double(a.strictCerDistSum) / Double(a.strictCerRefSum) : 0,
            werMacroStrict: a.strictWerSum / Double(a.compared),
            werMicroStrict: a.strictWerRefSum > 0
                ? Double(a.strictWerDistSum) / Double(a.strictWerRefSum) : 0,
            exactMatchStrict: a.strictExactSum / Double(a.compared),
            perFile: a.perFile
        )
    }

    static func baseName(_ filename: String) -> String { OCRService.baseName(filename) }

    static func normalize(_ s: String) -> String { OCRService.normalizeText(s) }

    static func levenshtein<Element: Equatable>(_ a: [Element], _ b: [Element]) -> Int {
        OCRService.levenshteinDistance(a, b)
    }

    static func cerDetail(reference: String, predicted: String) -> (
        rate: Double, dist: Int, refCount: Int
    ) { OCRService.cerDetail(reference: reference, predicted: predicted) }

    static func werDetail(reference: String, predicted: String) -> (
        rate: Double, dist: Int, refCount: Int
    ) { OCRService.werDetail(reference: reference, predicted: predicted) }

    static func cerStrictDetail(reference: String, predicted: String) -> (
        rate: Double, dist: Int, refCount: Int
    ) { OCRService.cerStrictDetail(reference: reference, predicted: predicted) }

    static func werStrictDetail(reference: String, predicted: String) -> (
        rate: Double, dist: Int, refCount: Int
    ) { OCRService.werStrictDetail(reference: reference, predicted: predicted) }
}
