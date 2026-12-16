import AppKit
import CoreImage
import Foundation

// Photo-simulated corpus generator (corpus/real/v1).
//
// IMPORTANT: these are NOT real photographs. Each scene renders text from a
// known string, then applies photographic degradations (perspective warp,
// blur, vignette/glare, noise, downscale resampling, JPEG artifacts) so the
// benchmark exercises Vision under capture-like conditions instead of the
// pristine renders in corpus/. Ground truth is the exact rendered string,
// so CER/WER remain exact by construction.
//
// To use REAL photos instead: drop an image into corpus/real/v1/images/ and
// a same-basename transcript — the text as printed, one file per image —
// into corpus/real/v1/references/<basename>.txt, add a manifest entry with
// "simulated": false, and run the benchmark with --references as usual.
//
// Usage: swift tools/gen_real_corpus.swift [outputDir]
//   default outputDir: corpus/real/v1 (relative to repo root / cwd)

let outRoot = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "corpus/real/v1"
let imagesDir = outRoot + "/images"
let refsDir = outRoot + "/references"
for d in [imagesDir, refsDir] {
    try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
}

// MARK: - Deterministic RNG (reproducible speckle/noise)

struct RNG {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func double(_ lo: Double, _ hi: Double) -> Double {
        lo + (hi - lo) * Double(next() % 1_000_000) / 1_000_000.0
    }
    mutating func int(_ lo: Int, _ hi: Int) -> Int { lo + Int(next() % UInt64(hi - lo + 1)) }
}

// MARK: - Drawing helpers

func renderCanvas(width: Int, height: Int, draw: (NSGraphicsContext) -> Void) -> CGImage {
    let image = NSImage(size: NSSize(width: width, height: height))
    image.lockFocus()
    guard let ctx = NSGraphicsContext.current else { fatalError("no graphics context") }
    draw(ctx)
    image.unlockFocus()
    guard let tiff = image.tiffRepresentation,
        let rep = NSBitmapImageRep(data: tiff),
        let cg = rep.cgImage
    else { fatalError("could not rasterize canvas") }
    return cg
}

func fillGradient(
    _ ctx: NSGraphicsContext, colors: [NSColor], in rect: NSRect, vertical: Bool = true
) {
    guard let gradient = NSGradient(colors: colors) else { return }
    gradient.draw(in: rect, angle: vertical ? -90 : 0)
}

func speckle(_ ctx: NSGraphicsContext, in rect: NSRect, rng: inout RNG, count: Int, alpha: Double) {
    for _ in 0..<count {
        let shade = rng.double(0.35, 0.65)
        NSColor(calibratedWhite: shade, alpha: alpha * rng.double(0.4, 1.0)).setFill()
        let s = rng.double(1, 3.5)
        NSRect(
            x: rect.origin.x + rng.double(0, rect.width),
            y: rect.origin.y + rng.double(0, rect.height), width: s, height: s
        ).fill()
    }
    _ = ctx
}

func drawText(
    _ text: String, in rect: NSRect, font: NSFont, color: NSColor,
    align: NSTextAlignment = .left, lineSpacing: CGFloat = 6
) {
    let style = NSMutableParagraphStyle()
    style.alignment = align
    style.lineSpacing = lineSpacing
    (text as NSString).draw(
        in: rect,
        withAttributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style,
        ])
}

// MARK: - CoreImage degradations

let ciContext = CIContext(options: [.cacheIntermediates: false])

func ciImage(_ cg: CGImage) -> CIImage { CIImage(cgImage: cg) }

func applyPerspective(_ img: CIImage, inset: CGFloat) -> CIImage {
    let e = img.extent
    let f = CIFilter(name: "CIPerspectiveTransform")!
    f.setValue(img, forKey: kCIInputImageKey)
    // CIImage coordinates are y-up: "top" is maxY. (Getting this backwards
    // flips the whole scene 180° — measured: OCR reads rotated glyphs as
    // Cyrillic and CER lands ~0.9.)
    f.setValue(CIVector(x: e.minX + inset, y: e.maxY - e.height * 0.06), forKey: "inputTopLeft")
    f.setValue(
        CIVector(x: e.maxX - inset * 1.4, y: e.maxY - e.height * 0.045), forKey: "inputTopRight")
    f.setValue(
        CIVector(x: e.minX + inset * 0.4, y: e.minY + e.height * 0.055), forKey: "inputBottomLeft")
    f.setValue(
        CIVector(x: e.maxX - inset * 0.7, y: e.minY + e.height * 0.04), forKey: "inputBottomRight")
    return f.outputImage ?? img
}

func applyBlur(_ img: CIImage, radius: CGFloat) -> CIImage {
    let f = CIFilter(name: "CIGaussianBlur")!
    f.setValue(img, forKey: kCIInputImageKey)
    f.setValue(radius, forKey: kCIInputRadiusKey)
    return f.outputImage ?? img
}

func applyVignette(_ img: CIImage, intensity: Double) -> CIImage {
    let f = CIFilter(name: "CIVignette")!
    f.setValue(img, forKey: kCIInputImageKey)
    f.setValue(intensity, forKey: "inputIntensity")
    f.setValue(min(img.extent.width, img.extent.height) * 0.75, forKey: "inputRadius")
    return f.outputImage ?? img
}

func applyExposure(_ img: CIImage, ev: Double) -> CIImage {
    let f = CIFilter(name: "CIExposureAdjust")!
    f.setValue(img, forKey: kCIInputImageKey)
    f.setValue(ev, forKey: "inputEV")
    return f.outputImage ?? img
}

func applyColorControls(_ img: CIImage, saturation: Double, contrast: Double, brightness: Double)
    -> CIImage
{
    let f = CIFilter(name: "CIColorControls")!
    f.setValue(img, forKey: kCIInputImageKey)
    f.setValue(saturation, forKey: kCIInputSaturationKey)
    f.setValue(contrast, forKey: kCIInputContrastKey)
    f.setValue(brightness, forKey: kCIInputBrightnessKey)
    return f.outputImage ?? img
}

func downscaleUpscale(_ cg: CGImage, factor: CGFloat) -> CGImage {
    let w = max(Int(CGFloat(cg.width) * factor), 1)
    let h = max(Int(CGFloat(cg.height) * factor), 1)
    // Resample via CGContext draw down then back up: the double resampling
    // is what softens like a photographed screen.
    func draw(_ image: CGImage, into size: CGSize) -> CGImage {
        let ctx = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(origin: .zero, size: size))
        return ctx.makeImage()!
    }
    let down = draw(cg, into: CGSize(width: w, height: h))
    return draw(down, into: CGSize(width: cg.width, height: cg.height))
}

func finalize(_ img: CIImage, cropInset: CGFloat, jpegQuality: CGFloat, file: String) {
    let e = img.extent.insetBy(dx: cropInset, dy: cropInset)
    guard let cg = ciContext.createCGImage(img, from: e) else {
        fatalError("CI render failed for \(file)")
    }
    guard
        let data = NSBitmapImageRep(cgImage: cg).representation(
            using: .jpeg, properties: [.compressionFactor: jpegQuality])
    else { fatalError("JPEG encode failed for \(file)") }
    try! data.write(to: URL(fileURLWithPath: imagesDir + "/" + file))
}

// MARK: - Scenes

struct Scene {
    let file: String
    let reference: String
    let degradations: [String]
    let notes: String
}

var scenes: [Scene] = []

// 1. Receipt photographed on a wooden table.
do {
    var rng = RNG(state: 11)
    let lines: [(String, String)] = [
        ("WARUNG MAKMUR SDN BHD", ""),
        ("14 Jalan Tun Razak", ""),
        ("Kuala Lumpur", ""),
        ("", ""),
        ("Nasi Lemak Ayam", "RM 16.50"),
        ("Teh Tarik", "RM 4.50"),
        ("Roti Bakar", "RM 5.00"),
        ("", ""),
        ("SUBTOTAL", "RM 26.00"),
        ("SST 6%", "RM 1.56"),
        ("TOTAL", "RM 27.56"),
        ("", ""),
        ("Terima kasih!", ""),
    ]
    let reference = lines.map { $0.0.isEmpty ? $0.1 : ($0.1.isEmpty ? $0.0 : $0.0 + " " + $0.1) }
        .joined(separator: "\n")
    let font = NSFont.monospacedSystemFont(ofSize: 34, weight: .regular)
    let cg = renderCanvas(width: 1100, height: 1500) { ctx in
        fillGradient(
            ctx,
            colors: [
                NSColor(calibratedRed: 0.42, green: 0.30, blue: 0.20, alpha: 1),
                NSColor(calibratedRed: 0.30, green: 0.20, blue: 0.13, alpha: 1),
            ],
            in: NSRect(x: 0, y: 0, width: 1100, height: 1500))
        speckle(
            ctx, in: NSRect(x: 0, y: 0, width: 1100, height: 1500), rng: &rng, count: 900,
            alpha: 0.10)
        // Shadow, then paper.
        NSColor.black.withAlphaComponent(0.35).setFill()
        NSRect(x: 250, y: 180, width: 620, height: 1140).fill()
        NSColor(calibratedRed: 0.97, green: 0.95, blue: 0.90, alpha: 1).setFill()
        NSRect(x: 235, y: 195, width: 620, height: 1140).fill()
        var y = 1240.0
        for (left, right) in lines {
            if !left.isEmpty {
                drawText(
                    left, in: NSRect(x: 275, y: y, width: 380, height: 44), font: font,
                    color: .black)
            }
            if !right.isEmpty {
                drawText(
                    right, in: NSRect(x: 660, y: y, width: 160, height: 44), font: font,
                    color: .black,
                    align: .right)
            }
            y -= 62
        }
    }
    var img = ciImage(cg)
    img = applyPerspective(img, inset: 60)
    img = applyBlur(img, radius: 0.7)
    img = applyVignette(img, intensity: 0.5)
    finalize(img, cropInset: 30, jpegQuality: 0.82, file: "receipt_photo.jpg")
    scenes.append(
        Scene(
            file: "receipt_photo.jpg", reference: reference,
            degradations: ["perspective", "blur 0.7", "vignette", "jpeg 0.82"],
            notes: "Receipt on gradient table background with speckle noise"))
}

// 2. Book page with binder shadow.
do {
    let body =
        "The old library stood at the end of the lane, its windows lit long after dark. "
        + "Every evening, Mara would climb the narrow stairs with a borrowed book "
        + "and read until the lamps were dimmed. She kept a notebook of the passages "
        + "she loved, copying them out in careful pencil script, because she believed "
        + "that writing a sentence by hand was the surest way to remember it."
    let reference = body
    let cg = renderCanvas(width: 1400, height: 1000) { ctx in
        fillGradient(
            ctx,
            colors: [
                NSColor(calibratedRed: 0.96, green: 0.93, blue: 0.84, alpha: 1),
                NSColor(calibratedRed: 0.88, green: 0.83, blue: 0.71, alpha: 1),
            ],
            in: NSRect(x: 0, y: 0, width: 1400, height: 1000), vertical: false)
        // Binder shadow on the left edge.
        NSGradient(colors: [.clear, NSColor.black.withAlphaComponent(0.28)])?
            .draw(in: NSRect(x: 0, y: 0, width: 180, height: 1000), angle: 0)
        drawText(
            body, in: NSRect(x: 220, y: 180, width: 1080, height: 680),
            font: NSFont.systemFont(ofSize: 37), color: NSColor(calibratedWhite: 0.12, alpha: 1),
            lineSpacing: 14)
        drawText(
            "Chapter Twelve", in: NSRect(x: 220, y: 880, width: 600, height: 60),
            font: NSFont.boldSystemFont(ofSize: 44), color: NSColor(calibratedWhite: 0.10, alpha: 1)
        )
    }
    var img = ciImage(cg)
    img = applyVignette(img, intensity: 0.7)
    img = applyBlur(img, radius: 0.5)
    img = applyColorControls(img, saturation: 0.9, contrast: 1.02, brightness: 0.0)
    finalize(img, cropInset: 12, jpegQuality: 0.85, file: "book_page.jpg")
    scenes.append(
        Scene(
            file: "book_page.jpg", reference: reference,
            degradations: ["vignette", "blur 0.5", "jpeg 0.85"],
            notes: "Book paragraph with binder shadow and page gradient"))
}

// 3. Whiteboard marker notes.
do {
    var rng = RNG(state: 33)
    let reference = """
        SPRINT 14 — NOTES
        - Fix OCR retry bug (P1)
        - Benchmark on M1 vs M3 Pro
        - Order: invoice > receipt > menu
        - Ship DMG Friday
        """
    let cg2 = renderCanvas(width: 1500, height: 900) { ctx in
        NSColor(calibratedWhite: 0.93, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 1500, height: 900).fill()
        // Smudge streaks (erased marker ghosts).
        for _ in 0..<26 {
            let y = rng.double(40, 860)
            NSColor(calibratedWhite: 0.82, alpha: rng.double(0.12, 0.30)).setFill()
            NSRect(
                x: rng.double(0, 900), y: y, width: rng.double(120, 480), height: rng.double(6, 16)
            ).fill()
        }
        let marker = NSColor(calibratedRed: 0.08, green: 0.14, blue: 0.45, alpha: 1)
        let red = NSColor(calibratedRed: 0.72, green: 0.10, blue: 0.08, alpha: 1)
        drawText(
            "SPRINT 14 — NOTES", in: NSRect(x: 90, y: 760, width: 1100, height: 80),
            font: NSFont.boldSystemFont(ofSize: 64), color: marker)
        drawText(
            "- Fix OCR retry bug (P1)\n- Benchmark on M1 vs M3 Pro\n- Order: invoice > receipt > menu\n- Ship DMG Friday",
            in: NSRect(x: 90, y: 250, width: 1300, height: 460),
            font: NSFont.boldSystemFont(ofSize: 54), color: marker, lineSpacing: 26)
        drawText(
            "P1", in: NSRect(x: 1050, y: 630, width: 160, height: 80),
            font: NSFont.boldSystemFont(ofSize: 64), color: red)
    }
    var img = ciImage(cg2)
    img = applyPerspective(img, inset: 45)
    img = applyExposure(img, ev: -0.15)
    img = applyBlur(img, radius: 0.8)
    finalize(img, cropInset: 24, jpegQuality: 0.8, file: "whiteboard.jpg")
    scenes.append(
        Scene(
            file: "whiteboard.jpg", reference: reference,
            degradations: ["perspective", "blur 0.8", "exposure -0.15", "jpeg 0.8"],
            notes: "Marker board with smudge ghosts"))
}

// 4. Directional sign with glare.
do {
    let reference = """
        PERPUSTAKAAN
        KOMUNITI
        BUKA 9.00 — 17.00
        """
    let cg = renderCanvas(width: 1400, height: 900) { ctx in
        NSColor(calibratedRed: 0.07, green: 0.28, blue: 0.52, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 1400, height: 900).fill()
        NSColor.white.withAlphaComponent(0.85).setStroke()
        NSGraphicsContext.current?.cgContext.setLineWidth(10)
        NSBezierPath(rect: NSRect(x: 36, y: 36, width: 1328, height: 828)).stroke()
        drawText(
            "PERPUSTAKAAN\nKOMUNITI", in: NSRect(x: 120, y: 470, width: 1160, height: 340),
            font: NSFont.boldSystemFont(ofSize: 118), color: .white, align: .center, lineSpacing: 18
        )
        drawText(
            "BUKA 9.00 — 17.00", in: NSRect(x: 120, y: 150, width: 1160, height: 110),
            font: NSFont.boldSystemFont(ofSize: 72), color: .white, align: .center)
    }
    var img = ciImage(cg)
    img = applyPerspective(img, inset: 110)
    // Glare: diagonal white gradient composited after the warp.
    let glare = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: 0.16)).cropped(
        to: img.extent)
    let f = CIFilter(name: "CIBlendWithAlphaMask")!
    f.setValue(img, forKey: kCIInputImageKey)
    f.setValue(glare, forKey: kCIInputBackgroundImageKey)
    let mask = CIFilter(name: "CILinearGradient")!
    mask.setValue(CIVector(x: img.extent.minX, y: img.extent.maxY), forKey: "inputPoint0")
    mask.setValue(CIVector(x: img.extent.maxX, y: img.extent.minY), forKey: "inputPoint1")
    mask.setValue(CIColor(red: 0, green: 0, blue: 0, alpha: 0), forKey: "inputColor0")
    mask.setValue(CIColor(red: 1, green: 1, blue: 1, alpha: 1), forKey: "inputColor1")
    f.setValue(mask.outputImage, forKey: kCIInputMaskImageKey)
    img = f.outputImage ?? img
    img = applyBlur(img, radius: 0.6)
    finalize(img, cropInset: 20, jpegQuality: 0.78, file: "sign.jpg")
    scenes.append(
        Scene(
            file: "sign.jpg", reference: reference,
            degradations: ["strong perspective", "glare gradient", "blur 0.6", "jpeg 0.78"],
            notes: "Blue directional sign photographed at an angle"))
}

// 5. Photographed screenshot (downscale/upscale softening + heavy JPEG).
do {
    let reference = """
        Invoice #INV-2049
        Billed to: Hadiman Trading
        Amount due: RM 1,250.00
        Due date: 30 Jun 2026
        Payment ref: PAY-88123
        """
    let cg = renderCanvas(width: 1000, height: 760) { _ in
        NSColor(calibratedWhite: 0.98, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 1000, height: 760).fill()
        NSColor(calibratedRed: 0.10, green: 0.35, blue: 0.75, alpha: 1).setFill()
        NSRect(x: 0, y: 690, width: 1000, height: 70).fill()
        drawText(
            "Invoice #INV-2049", in: NSRect(x: 60, y: 580, width: 600, height: 70),
            font: NSFont.boldSystemFont(ofSize: 52), color: .black)
        drawText(
            "Billed to: Hadiman Trading\nAmount due: RM 1,250.00\nDue date: 30 Jun 2026\nPayment ref: PAY-88123",
            in: NSRect(x: 60, y: 240, width: 850, height: 300),
            font: NSFont.systemFont(ofSize: 40), color: .black, lineSpacing: 18)
    }
    let softened = downscaleUpscale(cg, factor: 0.5)
    var img = ciImage(softened)
    img = applyBlur(img, radius: 1.1)
    finalize(img, cropInset: 16, jpegQuality: 0.55, file: "screenshot_photo.jpg")
    scenes.append(
        Scene(
            file: "screenshot_photo.jpg", reference: reference,
            degradations: ["downscale 0.5x + upscale", "blur 1.1", "jpeg 0.55"],
            notes: "Screen content photographed (resampling + heavy JPEG)"))
}

// 6. Café menu under warm spotlight.
do {
    let reference = """
        MAKANAN
        Nasi Lemak ....... RM 12
        Mee Hailam ....... RM 14
        MINUMAN
        Teh Tarik ........ RM 4
        Kopi O ........... RM 3
        """
    let cg = renderCanvas(width: 1200, height: 1300) { ctx in
        fillGradient(
            ctx,
            colors: [
                NSColor(calibratedRed: 0.16, green: 0.11, blue: 0.07, alpha: 1),
                NSColor(calibratedRed: 0.08, green: 0.05, blue: 0.03, alpha: 1),
            ],
            in: NSRect(x: 0, y: 0, width: 1200, height: 1300))
        // Spotlight pool (radial-ish: translucent ellipse stack).
        for i in (0...24).reversed() {
            let t = Double(i) / 24.0
            NSColor(calibratedRed: 1.0, green: 0.85, blue: 0.6, alpha: 0.012).setFill()
            let inset = CGFloat(180 + (1 - t) * 320)
            NSRect(
                x: inset * 0.6, y: 1300 - (inset + 620), width: 1200 - inset * 1.2,
                height: 620 + inset
            ).fill()
        }
        let cream = NSColor(calibratedRed: 0.96, green: 0.90, blue: 0.78, alpha: 1)
        drawText(
            "MAKANAN", in: NSRect(x: 180, y: 1010, width: 840, height: 90),
            font: NSFont.boldSystemFont(ofSize: 76), color: cream)
        drawText(
            "Nasi Lemak ....... RM 12\nMee Hailam ....... RM 14",
            in: NSRect(x: 180, y: 790, width: 900, height: 180),
            font: NSFont.systemFont(ofSize: 52), color: cream, lineSpacing: 22)
        drawText(
            "MINUMAN", in: NSRect(x: 180, y: 580, width: 840, height: 90),
            font: NSFont.boldSystemFont(ofSize: 76), color: cream)
        drawText(
            "Teh Tarik ........ RM 4\nKopi O ........... RM 3",
            in: NSRect(x: 180, y: 360, width: 900, height: 180),
            font: NSFont.systemFont(ofSize: 52), color: cream, lineSpacing: 22)
    }
    var img = ciImage(cg)
    img = applyVignette(img, intensity: 0.85)
    img = applyBlur(img, radius: 0.6)
    finalize(img, cropInset: 14, jpegQuality: 0.8, file: "menu.jpg")
    scenes.append(
        Scene(
            file: "menu.jpg", reference: reference,
            degradations: ["spotlight falloff", "vignette 0.85", "blur 0.6", "jpeg 0.8"],
            notes: "Café menu in warm low light"))
}

// 7. Newspaper columns with print noise.
do {
    var rng = RNG(state: 77)
    let left =
        "Council approves late-night market trial\n"
        + "The council voted on Monday to trial a late-night market along the riverfront, "
        + "with traders reporting strong demand after the recent weekend closure. "
        + "Officials said the six-month trial would be reviewed in December."
    let right =
        "Rain expected over the weekend\n"
        + "The meteorological department expects heavy rain over the highlands this "
        + "weekend, with flash-flood warnings for low-lying areas. Residents are "
        + "advised to keep drains clear and limit travel during storms."
    let reference = left + "\n" + right
    let cg = renderCanvas(width: 1500, height: 1100) { ctx in
        NSColor(calibratedRed: 0.93, green: 0.91, blue: 0.85, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 1500, height: 1100).fill()
        speckle(
            ctx, in: NSRect(x: 0, y: 0, width: 1500, height: 1100), rng: &rng, count: 2600,
            alpha: 0.16)
        let font = NSFont.systemFont(ofSize: 30)
        let dark = NSColor(calibratedWhite: 0.15, alpha: 1)
        drawText(
            left, in: NSRect(x: 90, y: 180, width: 620, height: 780), font: font, color: dark,
            lineSpacing: 10)
        // Column rule.
        NSColor(calibratedWhite: 0.6, alpha: 1).setFill()
        NSRect(x: 745, y: 180, width: 3, height: 780).fill()
        drawText(
            right, in: NSRect(x: 790, y: 180, width: 620, height: 780), font: font, color: dark,
            lineSpacing: 10)
    }
    var img = ciImage(cg)
    img = applyBlur(img, radius: 0.7)
    img = applyColorControls(img, saturation: 0.85, contrast: 0.94, brightness: 0.03)
    finalize(img, cropInset: 18, jpegQuality: 0.72, file: "newspaper.jpg")
    scenes.append(
        Scene(
            file: "newspaper.jpg", reference: reference,
            degradations: ["print speckle noise", "blur 0.7", "contrast 0.94", "jpeg 0.72"],
            notes: "Two-column newsprint with aged paper"))
}

// 8. Product label shot at an angle.
do {
    let reference = """
        SERI AYU
        Sambal Tumis
        Bahan: cili kering, bawang, ikan bilis
        Berat bersih: 200g
        """
    let cg = renderCanvas(width: 1300, height: 900) { ctx in
        fillGradient(
            ctx,
            colors: [
                NSColor(calibratedRed: 0.16, green: 0.42, blue: 0.34, alpha: 1),
                NSColor(calibratedRed: 0.09, green: 0.28, blue: 0.22, alpha: 1),
            ],
            in: NSRect(x: 0, y: 0, width: 1300, height: 900))
        ctx.cgContext.saveGState()
        let center = NSPoint(x: 650, y: 450)
        ctx.cgContext.translateBy(x: center.x, y: center.y)
        ctx.cgContext.rotate(by: -10.0 * CGFloat.pi / 180.0)
        ctx.cgContext.translateBy(x: -center.x, y: -center.y)
        NSColor(calibratedRed: 0.97, green: 0.94, blue: 0.86, alpha: 1).setFill()
        NSRect(x: 300, y: 220, width: 700, height: 460).fill()
        NSColor(calibratedRed: 0.75, green: 0.20, blue: 0.12, alpha: 1).setFill()
        NSRect(x: 300, y: 560, width: 700, height: 120).fill()
        drawText(
            "SERI AYU", in: NSRect(x: 340, y: 585, width: 620, height: 80),
            font: NSFont.boldSystemFont(ofSize: 66), color: .white)
        drawText(
            "Sambal Tumis\nBahan: cili kering, bawang, ikan bilis\nBerat bersih: 200g",
            in: NSRect(x: 340, y: 300, width: 640, height: 230),
            font: NSFont.systemFont(ofSize: 38), color: NSColor(calibratedWhite: 0.15, alpha: 1),
            lineSpacing: 14)
        ctx.cgContext.restoreGState()
    }
    var img = ciImage(cg)
    img = applyPerspective(img, inset: 35)
    img = applyBlur(img, radius: 0.6)
    finalize(img, cropInset: 16, jpegQuality: 0.8, file: "label.jpg")
    scenes.append(
        Scene(
            file: "label.jpg", reference: reference,
            degradations: ["rotated label (10°)", "perspective", "blur 0.6", "jpeg 0.8"],
            notes: "Product label photographed at an angle"))
}

// MARK: - Write references + manifest

for scene in scenes {
    let base = (scene.file as NSString).deletingPathExtension
    try! scene.reference.write(
        toFile: refsDir + "/" + base + ".txt", atomically: true, encoding: .utf8)
}

let manifestEntry: [[String: Any]] = scenes.map { s in
    [
        "filename": s.file,
        "reference": (s.file as NSString).deletingPathExtension + ".txt",
        "simulated": true,
        "degradations": s.degradations,
        "notes": s.notes,
    ]
}
let manifest: [String: Any] = [
    "corpus_version": "real-v1-photo-sim",
    "simulated_warning":
        "Rendered text with simulated photographic degradations — NOT real photographs. See gen_real_corpus.swift header.",
    "files": manifestEntry,
]
let manifestData = try! JSONSerialization.data(
    withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
try! manifestData.write(to: URL(fileURLWithPath: outRoot + "/manifest.json"))

print("Wrote \(scenes.count) photo-simulated scenes to \(outRoot)/images (+references/)")
for s in scenes { print("  \(s.file): \(s.degradations.joined(separator: ", "))") }
