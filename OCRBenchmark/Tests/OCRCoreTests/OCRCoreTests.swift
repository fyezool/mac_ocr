import XCTest

@testable import OCRCore

final class OCRCoreTests: XCTestCase {

    // MARK: - Text normalization / metrics

    func testNormalizeText() {
        XCTAssertEqual(
            OCRService.normalizeText("  Hello   WORLD\nfoo\tbar "), "hello world foo bar")
        XCTAssertEqual(OCRService.normalizeText(""), "")
    }

    func testLevenshtein() {
        XCTAssertEqual(OCRService.levenshteinDistance(Array("kitten"), Array("sitting")), 3)
        XCTAssertEqual(OCRService.levenshteinDistance(Array("abc"), Array("abc")), 0)
        XCTAssertEqual(OCRService.levenshteinDistance(Array(""), Array("abc")), 3)
        XCTAssertEqual(OCRService.levenshteinDistance(["a", "b"], ["a"]), 1)
    }

    func testCERDetail() {
        let exact = OCRService.cerDetail(reference: "RM 1,250.00", predicted: "RM 1,250.00")
        XCTAssertEqual(exact.rate, 0, accuracy: 1e-9)
        XCTAssertEqual(exact.refCount, 11)  // "rm 1,250.00"
        XCTAssertEqual(exact.dist, 0)

        let sub = OCRService.cerDetail(reference: "abc", predicted: "axc")
        XCTAssertEqual(sub.dist, 1)
        XCTAssertEqual(sub.rate, 1.0 / 3.0, accuracy: 1e-9)

        let empty = OCRService.cerDetail(reference: "", predicted: "x")
        XCTAssertEqual(empty.rate, 1)
    }

    func testStrictMetrics() {
        // Normalization hides punctuation/case differences; strict must not.
        let norm = OCRService.cerDetail(reference: "RM 1,250.00", predicted: "rm 1.250.00")
        let strict = OCRService.cerStrictDetail(reference: "RM 1,250.00", predicted: "rm 1.250.00")
        XCTAssertGreaterThan(strict.rate, norm.rate, "strict CER should penalize case/punctuation")

        XCTAssertEqual(OCRService.cerStrictDetail(reference: "Hello", predicted: "hello").dist, 1)
        XCTAssertEqual(OCRService.cerStrictDetail(reference: "Hello", predicted: "Hello").dist, 0)
        XCTAssertEqual(
            OCRService.werStrictDetail(reference: "one TWO", predicted: "one two").dist, 1)
        XCTAssertEqual(
            OCRService.werStrictDetail(reference: "one two", predicted: "one two").dist, 0)
    }

    func testPageNumberExtraction() {
        XCTAssertEqual(OCRService.pageNumber(from: "foo.pdf (page 3)"), 3)
        XCTAssertEqual(OCRService.pageNumber(from: "foo.pdf (page 12)"), 12)
        XCTAssertNil(OCRService.pageNumber(from: "foo.png"))
        XCTAssertNil(OCRService.pageNumber(from: "foo.pdf"))
        XCTAssertNil(OCRService.pageNumber(from: ""))
    }

    func testWERDetail() {
        let exact = OCRService.werDetail(reference: "one two three", predicted: "one two three")
        XCTAssertEqual(exact.rate, 0, accuracy: 1e-9)
        XCTAssertEqual(exact.refCount, 3)

        let sub = OCRService.werDetail(reference: "one two three", predicted: "one five three")
        XCTAssertEqual(sub.dist, 1)
        XCTAssertEqual(sub.rate, 1.0 / 3.0, accuracy: 1e-9)
    }

    func testBaseName() {
        XCTAssertEqual(OCRService.baseName("photo.png"), "photo")
        XCTAssertEqual(OCRService.baseName("doc.pdf (page 3)"), "doc")
        XCTAssertEqual(OCRService.baseName("a.b.c.jpg"), "a.b.c")
    }

    func testPercentile() {
        XCTAssertEqual(OCRService.percentileValue([1, 2, 3, 4, 5], 0.5), 3)
        XCTAssertEqual(OCRService.percentileValue([5, 4, 3, 2, 1], 0.95), 5)
        XCTAssertNil(OCRService.percentileValue([], 0.5))
    }

    // MARK: - Adaptive routing

    func testShouldRetryEmptyText() {
        let d = OCRService.shouldRetry(
            textIsEmpty: true, meanConfidence: 0.99, minConfidence: 0.9, lowConfidenceRatio: 0,
            threshold: 0.75)
        XCTAssertTrue(d.retry)
        XCTAssertEqual(d.reason, "empty_text")
    }

    func testShouldRetryMinConfidenceHidesBehindHighMean() {
        let d = OCRService.shouldRetry(
            textIsEmpty: false, meanConfidence: 0.91, minConfidence: 0.20, lowConfidenceRatio: 0.1,
            threshold: 0.75)
        XCTAssertTrue(d.retry)
        XCTAssertEqual(d.reason, "min_confidence")
    }

    func testShouldRetryLowRatio() {
        let d = OCRService.shouldRetry(
            textIsEmpty: false, meanConfidence: 0.8, minConfidence: 0.6, lowConfidenceRatio: 0.3,
            threshold: 0.75)
        XCTAssertTrue(d.retry)
        XCTAssertEqual(d.reason, "low_ratio")
    }

    func testShouldRetryMeanBelowThreshold() {
        let d = OCRService.shouldRetry(
            textIsEmpty: false, meanConfidence: 0.6, minConfidence: 0.6, lowConfidenceRatio: 0,
            threshold: 0.75)
        XCTAssertTrue(d.retry)
        XCTAssertEqual(d.reason, "mean_confidence")
    }

    func testShouldRetryAccept() {
        let d = OCRService.shouldRetry(
            textIsEmpty: false, meanConfidence: 0.9, minConfidence: 0.6, lowConfidenceRatio: 0,
            threshold: 0.75)
        XCTAssertFalse(d.retry)
        XCTAssertNil(d.reason)
    }

    // MARK: - Coordinate conversion (Vision bottom-left → bitmap top-left)

    func testBitmapRectConversion() {
        let r = OCRService.bitmapRect(
            fromNormalized: [0.1, 0.1, 0.2, 0.05], imageWidth: 1000, imageHeight: 2000)
        XCTAssertNotNil(r)
        XCTAssertEqual(r!.x, 100, accuracy: 1e-9)
        XCTAssertEqual(r!.y, 1700, accuracy: 1e-9)  // (1 - 0.1 - 0.05) * 2000
        XCTAssertEqual(r!.width, 200, accuracy: 1e-9)
        XCTAssertEqual(r!.height, 100, accuracy: 1e-9)
    }

    func testBitmapRectTopAndBottom() {
        // Top of the image: block bottom at y=0.9 with height 0.1 → bitmap y=0.
        let top = OCRService.bitmapRect(
            fromNormalized: [0, 0.9, 0.5, 0.1], imageWidth: 100, imageHeight: 100)
        XCTAssertEqual(top!.y, 0, accuracy: 1e-9)
        // Bottom of the image (y=0) maps to bitmap y = H - h.
        let bottom = OCRService.bitmapRect(
            fromNormalized: [0, 0, 0.5, 0.1], imageWidth: 100, imageHeight: 100)
        XCTAssertEqual(bottom!.y, 90, accuracy: 1e-9)
    }

    func testBitmapRectBadInput() {
        XCTAssertNil(
            OCRService.bitmapRect(fromNormalized: [0.1, 0.2], imageWidth: 100, imageHeight: 100))
    }

    // MARK: - Concurrency policy

    func testConcurrencyClamp() {
        XCTAssertEqual(OCRService.clampedConcurrency(0), 1)
        XCTAssertEqual(OCRService.clampedConcurrency(4), 4)
        XCTAssertEqual(OCRService.clampedConcurrency(16), 16)
        XCTAssertEqual(OCRService.clampedConcurrency(99), 16)
        XCTAssertEqual(OCRService.clampedConcurrency(8, policy: .production(maxConcurrent: 4)), 4)
        XCTAssertEqual(OCRService.clampedConcurrency(8, policy: .benchmark(maxConcurrent: 16)), 8)
    }

    // MARK: - Global Vision request budget

    func testVisionBudgetDefaultsToProductionCeiling() {
        XCTAssertEqual(OCRService.visionConcurrencyLimit(), OCRService.defaultVisionConcurrency)
        XCTAssertEqual(OCRService.defaultVisionConcurrency, 4)
    }

    func testVisionBudgetCanBeRaisedAndRestored() {
        let original = OCRService.visionConcurrencyLimit()
        OCRService.setVisionConcurrencyLimit(16)
        XCTAssertEqual(OCRService.visionConcurrencyLimit(), 16)
        OCRService.setVisionConcurrencyLimit(1)
        XCTAssertEqual(OCRService.visionConcurrencyLimit(), 1)
        OCRService.setVisionConcurrencyLimit(original)
        XCTAssertEqual(OCRService.visionConcurrencyLimit(), original)
    }

    /// Regression test for the check-then-enqueue race that could park an
    /// acquirer forever: the capacity check + claim-or-enqueue must be atomic.
    func testVisionGateAcquireReleaseRoundtrip() async {
        let gate = OCRService.visionGate
        gate.setLimit(2)
        await gate.acquire()
        await gate.acquire()  // budget exhausted (active == limit)

        // A third acquirer must block, then complete once a slot is released.
        let thirdFinished = await withTaskGroup(of: Bool.self) { group -> Bool in
            group.addTask {
                await gate.acquire()
                gate.release()
                return true
            }
            try? await Task.sleep(nanoseconds: 100_000_000)  // let it enqueue
            gate.release()  // free one slot
            var done = false
            for await ok in group where ok { done = true }
            return done
        }
        XCTAssertTrue(thirdFinished, "blocked acquirer never resumed")

        gate.release()
        gate.release()  // release the two original holds
        gate.setLimit(OCRService.defaultVisionConcurrency)
    }

    /// High-contention stress: many tasks acquire → random short hold → release.
    /// The old implementation could deadlock here; run several limits/rounds.
    func testVisionGateStressNoHang() async {
        let gate = OCRService.visionGate
        for limit in [1, 2, 4, 16] {
            for _ in 0..<3 {
                gate.setLimit(limit)
                let tasks = 1000
                await withTaskGroup(of: Bool.self) { group in
                    for _ in 0..<tasks {
                        group.addTask {
                            await gate.acquire()
                            try? await Task.sleep(nanoseconds: UInt64.random(in: 0...5_000_000))
                            gate.release()
                            return true
                        }
                    }
                    var done = 0
                    for await ok in group where ok { done += 1 }
                    XCTAssertEqual(done, tasks, "gate deadlocked at limit \(limit)")
                }
            }
        }
        gate.setLimit(OCRService.defaultVisionConcurrency)
    }

    // MARK: - PDF render scale

    func testPDFRenderScaleLetter() {
        // US Letter in points (612 × 792): 200 DPI target is 200/72 ≈ 2.777…
        let bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let scale = OCRService.renderScale(for: bounds)
        XCTAssertEqual(scale, 200.0 / 72.0, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(792 * scale, 4096)
    }

    func testPDFRenderScaleCapped() {
        // Huge page: 200 DPI would exceed the 4096px cap, so scale is clamped.
        let bounds = CGRect(x: 0, y: 0, width: 2000, height: 3000)
        let scale = OCRService.renderScale(for: bounds)
        XCTAssertEqual(3000 * scale, 4096, accuracy: 1e-6)
        XCTAssertLessThanOrEqual(3000 * scale, 4096)
    }

    func testPDFRenderScaleCustomCap() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        XCTAssertEqual(
            OCRService.renderScale(for: bounds, maxPixelSide: 512), 0.512, accuracy: 1e-6)
    }

    // MARK: - Progress + adaptive cascade (GUI hooks)

    private func writeTempPNG(text: String) throws -> String {
        let w = 400
        let h = 120
        let style = NSMutableParagraphStyle()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 28),
            .foregroundColor: NSColor.black,
            .paragraphStyle: style,
        ]
        let nsImage = NSImage(size: NSSize(width: w, height: h))
        nsImage.lockFocus()
        NSColor.white.drawSwatch(in: NSRect(x: 0, y: 0, width: w, height: h))
        (text as NSString).draw(
            in: NSRect(x: 10, y: 40, width: w - 20, height: 40),
            withAttributes: attrs)
        nsImage.unlockFocus()
        guard let tiff = nsImage.tiffRepresentation,
            let rep = NSBitmapImageRep(data: tiff),
            let data = rep.representation(using: .png, properties: [:])
        else { throw NSError(domain: "test", code: 2) }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ocr-progress-\(UUID().uuidString).png")
        try data.write(to: url)
        return url.path
    }

    func testRecognizeReportsProgressToTotal() async throws {
        let p1 = try writeTempPNG(text: "Hello progress")
        let p2 = try writeTempPNG(text: "Second file")
        defer {
            try? FileManager.default.removeItem(atPath: p1)
            try? FileManager.default.removeItem(atPath: p2)
        }

        final class Box: @unchecked Sendable {
            var seen: [(Int, Int)] = []
            let lock = NSLock()
        }
        let box = Box()
        let items = await OCRService.recognizeText(paths: [p1, p2]) { done, total in
            box.lock.lock()
            box.seen.append((done, total))
            box.lock.unlock()
        }
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(box.seen.last?.0, 2)
        XCTAssertEqual(box.seen.last?.1, 2)
        XCTAssertEqual(box.seen.map(\.0), Array(1...2))
    }

    // MARK: - Layout reconstruction (pure)

    private func line(
        _ text: String, x: Double, y: Double, w: Double = 0.4, h: Double = 0.03, conf: Float? = nil
    ) -> OCRService.LayoutLine {
        OCRService.LayoutLine(text: text, confidence: conf, x: x, y: y, width: w, height: h)
    }

    func testLayoutSingleColumnOrderingAndBreaks() {
        // Input deliberately scrambled; Vision y-up, so y=0.90 is the top line.
        let lines = [
            line("New para", x: 0.1, y: 0.75, conf: 0.8),
            line("Second line", x: 0.1, y: 0.865, conf: 0.4),
            line("First line", x: 0.1, y: 0.90, conf: 0.9),
        ]
        let result = OCRService.reconstructLayout(lines: lines)
        XCTAssertEqual(result.text, "First line\nSecond line\n\nNew para")
        XCTAssertEqual(result.stats.mean ?? 0, 0.7, accuracy: 1e-6)
        XCTAssertEqual(result.stats.min ?? 0, 0.4, accuracy: 1e-6)
        XCTAssertEqual(result.stats.lowRatio ?? 0, 1.0 / 3.0, accuracy: 1e-6)
    }

    func testLayoutTwoColumnReadsLeftThenRight() {
        let lines = [
            line("R1", x: 0.55, y: 0.90),
            line("L1", x: 0.05, y: 0.90),
            line("R2", x: 0.55, y: 0.85),
            line("L2", x: 0.05, y: 0.85),
            line("L3", x: 0.05, y: 0.80),
        ]
        let text = OCRService.reconstructLayout(lines: lines).text
        XCTAssertLessThan(
            text.range(of: "L3")!.lowerBound, text.range(of: "R1")!.lowerBound,
            "left column must finish before right column starts: \(text)")
        XCTAssertEqual(text, "L1\n\nL2\n\nL3\n\nR1\n\nR2")
    }

    func testLayoutSpanningTitleStaysFirst() {
        let lines = [
            line("L1", x: 0.05, y: 0.90),
            line("R1", x: 0.55, y: 0.90),
            line("Title", x: 0.05, y: 0.96, w: 0.9),
            line("L2", x: 0.05, y: 0.85),
            line("R2", x: 0.55, y: 0.85),
            line("L3", x: 0.05, y: 0.80),
        ]
        let text = OCRService.reconstructLayout(lines: lines).text
        XCTAssertTrue(text.hasPrefix("Title"), "spanning title should lead: \(text)")
        XCTAssertLessThan(text.range(of: "L3")!.lowerBound, text.range(of: "R1")!.lowerBound)
    }

    func testLayoutFullWidthLinesDoNotFalseTriggerColumns() {
        let lines = (0..<5).map { i in
            line("Line\(i)", x: 0.05, y: 0.90 - Double(i) * 0.05, w: 0.9)
        }
        let text = OCRService.reconstructLayout(lines: lines).text
        XCTAssertTrue(text.hasPrefix("Line0"))
        XCTAssertTrue(text.hasSuffix("Line4"))
    }

    func testLayoutReceiptRowsAreNotShreddedIntoColumns() {
        // Receipt geometry (measured on corpus/receipt.png): short item
        // names, narrow qty column, right-aligned amounts sharing rows.
        // A gutter exists between columns, but the fill guard must reject
        // it so rows stay row-wise instead of stacking per column.
        var lines: [OCRService.LayoutLine] = []
        let rows: [(String, String, String)] = [
            ("Nasi Lemak", "2", "RM 12.00"),
            ("Mee Goreng", "1", "RM 8.50"),
            ("Teh Tarik", "2", "RM 4.00"),
            ("Kopi 0", "1", "RM 2.50"),
        ]
        for (i, row) in rows.enumerated() {
            let y = 0.90 - Double(i) * 0.10
            lines.append(line(row.0, x: 0.02, y: y, w: 0.12))
            lines.append(line(row.1, x: 0.25, y: y, w: 0.02))
            lines.append(line(row.2, x: 0.35, y: y, w: 0.09))
        }
        let text = OCRService.reconstructLayout(lines: lines).text
        let amount1 = text.range(of: "RM 12.00")!.lowerBound
        let item2 = text.range(of: "Mee Goreng")!.lowerBound
        XCTAssertLessThan(amount1, item2, "receipt rows must stay row-wise: \(text)")
    }

    func testAdaptiveReturnsItemsInOrderIncludingMissingFile() async throws {
        let p1 = try writeTempPNG(text: "Adaptive hello")
        defer { try? FileManager.default.removeItem(atPath: p1) }

        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("ocr-missing-\(UUID().uuidString).png").path

        let items = await OCRService.recognizeTextAdaptive(paths: [p1, missing])
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].filename, (p1 as NSString).lastPathComponent)
        XCTAssertFalse(items[0].text.isEmpty)
        XCTAssertNotNil(items[1].error)
    }
}
