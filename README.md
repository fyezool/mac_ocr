# OCR Batch Processor

macOS app for batch OCR using Apple Vision, accelerated by the Apple Neural
Engine (ANE). Built-in LAN HTTP server for OCR automation on the local network.

## Features

- **Batch OCR** — Drag & drop images or folders (PNG, JPG, GIF, BMP, TIFF, HEIC,
  WebP, **PDF**) and run OCR on all of them
- **PDF support** — Each PDF page rendered at 200 DPI and OCR'd as its own result
  entry (`file.pdf (page N)`)
- **macOS 26 Document Intelligence** — Uses `RecognizeDocumentsRequest` where
  available for native paragraph / table / list structure; falls back to
  bounding-box reconstruction on older systems
- **Parallel processing** — Bounded concurrency (up to 4 requests in the app by
  default) via `clampedConcurrency`, enforced process-wide by a `VisionGate`
  that caps total in-flight Vision requests across the app UI + HTTP server
  (the benchmark raises the budget to its 16-way ceiling for `--sweep`); the
  bound reflects an empirically observed working-set performance cliff, not a
  documented Apple hardware limit
- **Live timer + progress** — Elapsed time and determinate per-file progress, with
  **Cancel** (no new files/pages start after cancelling)
- **Add Files button** (⌘O) alongside drag & drop — drops *append* (deduplicated),
  the loaded list shows names/sizes and supports per-file removal before running
- **Settings** (persisted) — Accurate/Fast/Adaptive mode, language presets
  (EN, EN+MS, ZH, JA, KO, multi), auto-detect toggle, small-text enhancement,
  custom vocabulary, adaptive threshold slider
- **Column-aware layout** — the legacy reconstruction detects a column gutter and
  reads left column → right column (full-width titles stay on top), guarded so
  receipts/tables are never shredded into stacked fragments
- **Image preview** beside each result (specific PDF page for multi-page PDFs)
- **File dropdown** — Browse per-file results via dropdown on native and web UI
- **Copy & Export** — Copy individual file text, copy all, export `.txt` / `.md` / `.json`
- **Clear** — Reset to initial state
- **Network Server** — In-process LAN HTTP server for local OCR automation, with
  configurable port and optional shared-secret token auth for `POST /ocr`
- **Agent API** — `POST /ocr` with an `options` JSON field returns structured
  blocks + confidence and supports `fast`/`accurate`/`adaptive` modes, language
  selection, custom vocabulary, a retry confidence threshold, and region-aware
  small-text upscaling (`enhance_small_text`)
- **Web camera capture** — Take a photo in the web UI (requires HTTPS via your
  reverse proxy) and OCR it with the same pipeline
- **History tab** — Persisted past OCR runs (last 30, on disk): expand a session
  to re-read or copy its per-file text
- **Dark mode** — System-adaptive colors throughout

## Performance

Measured on **Apple M3 Pro** — 467 screenshots (mixed formats):

| Mode | Wall-clock | Throughput | Per-file | Accuracy |
|------|-----------|-----------|----------|----------|
| Accurate, sequential | 159s | 2.9 img/s | 0.34s | ~98% |
| **Accurate, parallel** ⭐ | **56.9s** | **8.2 img/s** | 0.49s | ~98% |
| Fast, parallel | 9.0s | 51.7 img/s | 0.08s | ~58% |

**Accurate + parallel** is the recommended mode — 3× faster than sequential
with no accuracy loss. Fast mode is useful for pre-screening but misses ~40%
of text on screenshots. See `docs/ANE_ENGINEERING_RULESET.md` for the ANE
constraints behind these settings.

## Quick Start

### Build with the script (no Xcode UI needed)

```bash
./build.sh                 # release → ./dist/OCR App.app
./build.sh --debug         # debug build
./build.sh --dmg           # also package ./dist/OCR App.dmg
./build.sh --open          # build then launch
./build.sh --output ~/Desktop   # custom output dir
```

### Build in Xcode (development)

Open `OCR-App.xcodeproj` in Xcode (macOS 15+), then **Cmd+R**.

> **Note:** The app is ad-hoc signed. On other Macs, right-click → Open to
> bypass Gatekeeper the first time.

### Distribute a .dmg (no Apple Developer Program fee)

```bash
./build.sh --dmg
```

Creates `dist/OCR App.dmg`. Host it anywhere — your own server, a shared drive,
or GitHub Releases. Users mount the DMG and drag the app to **/Applications**.

Because the app isn't signed with an Apple Developer ID or notarized, Gatekeeper
shows a warning on first launch. Users bypass it once via **right-click → Open**,
or **System Settings → Privacy & Security → Open Anyway**. This is fine for
trusted users on your own network. Only distribution to unknown/public users
needs the paid **$99/year Apple Developer Program** for Developer ID signing +
notarization.

## Usage

### GUI App

1. **Drag & drop** files or folders onto the window, or click **Add Files…** (⌘O) —
   batches append; remove individual files from the list before running
2. Pick a **mode** (Accurate / Fast / Adaptive), **language**, and optional
   small-text enhancement / custom words, then click **Run OCR** (or press ⏎) —
   live timer + per-file progress, with **Cancel**
3. Browse results via **file dropdown** — image preview sits beside its text
4. **Copy** individual text, **Copy All**, or **Export** as `.txt` / `.md` / `.json`
5. **✕ Clear All** to reset
6. **Fast mode** is for quick pre-screening (~6× faster, may miss text);
   **Adaptive** probes fast and retries only low-confidence files accurately

### Network Server

1. Go to the **Server** tab and click **Start Server**
2. The app shows the LAN address (e.g. `http://192.168.2.6:8080`)
3. Open it from any device on your network
4. Select files or take a photo → tap **Run OCR** — results page shows dropdown + per-file output
5. **💾 Save All** / **📋 Copy** / **✕ Clear**

> **⚠️ Security:** by default the LAN server has **no authentication** — anyone
> who can reach the listening interface can submit files for OCR. Set a token in
> **Server tab → Server Settings → Token** to require `X-OCR-Token` /
> `Authorization: Bearer` on `POST /ocr` (the port is also configurable there),
> and optionally enable the **HTTPS (TLS proxy)** with your own `.p12` identity
> (see `API.md`). The server binds all interfaces; the displayed address is the
> primary LAN IP. Even with token + TLS, use it only on networks you trust, and
> expose it externally only through your own reverse proxy (e.g. OPNsense) with
> access control.

API details in [`API.md`](API.md). Notable options:
- `?format=json` or `?format=txt` — output format
- `?fast=1` — fast recognition mode
- Uploads over **64MB**, individual files over **16MB**, or batches over 16 files are rejected (HTTP 413)

### CLI Benchmark

```bash
cd OCRBenchmark
swift package clean 2>&1   # once, after moving directories

# Accurate + parallel (default, recommended)
swift run -c release OCRBenchmark ~/Screenshots

# Fast + parallel (pre-screening)
swift run -c release OCRBenchmark ~/Screenshots --fast

# Accurate + sequential (baseline)
swift run -c release OCRBenchmark ~/Screenshots --sequential

# Set concurrency explicitly (max 16)
swift run -c release OCRBenchmark ~/Screenshots --concurrency 6

# Sweep concurrency 1,2,3,4,5,6,8 → find the real optimum
swift run -c release OCRBenchmark ~/Screenshots --sweep --json sweep.json

# Resolution sweep 512…4096 (+native) vs CER/WER/latency/throughput
swift run -c release OCRBenchmark ~/Screenshots --resize-sweep --references ~/gt --json resize.json

# Adaptive cascade: fast probe → retry accurate on low-confidence items.
# Routing uses mean/min/p10/low-ratio confidence, not just the mean.
# Benchmarked against always-accurate (throughput, p95, CER/WER).
swift run -c release OCRBenchmark ~/Screenshots --adaptive --json adaptive.json

# Sweep the adaptive threshold (0.50–0.95) to find the accuracy/latency frontier
swift run -c release OCRBenchmark ~/Screenshots --adaptive-sweep --references ~/gt --json adapt_sweep.json

# Languages / engine pinning / downscaling
swift run -c release OCRBenchmark ~/Screenshots --lang ms-MY,en-US --json results.json
swift run -c release OCRBenchmark ~/Screenshots --legacy-engine --json results.json
swift run -c release OCRBenchmark ~/Screenshots --resize-to 1024 --json results.json

# Accuracy: CER/WER/exact-match against <basename>.txt ground truth
swift run -c release OCRBenchmark ~/Screenshots --references ~/gt --json results.json

# JSON output (also records OS, SoC, RAM, Vision revision, engine API, p50/p95/p99)
swift run -c release OCRBenchmark ~/Screenshots --json results.json
```

Benchmark JSON records the environment (OS, device model, SoC, RAM), the OCR
configuration (recognition level, languages, requested vs effective concurrency
with the safety ceiling, Vision revision, engine pinning), the Vision request
type actually used (`engine_api` — e.g. `RecognizeTextRequest` vs macOS 26's
`RecognizeDocumentsRequest`, which differ on the accurate path), and per-file
latency percentiles (p50/p95/p99). With `--references` it reports both **macro**
and **micro** (corpus-level) CER/WER plus exact match. `--sweep`,
`--resize-sweep`, and `--adaptive-sweep` expose concurrency, input resolution,
and the adaptive retry threshold as measured dimensions instead of assuming the
hard-coded defaults are optimal. `--legacy-engine` forces the
`RecognizeTextRequest` path even on macOS 26 so engine-dependent comparisons
stay apples-to-apples. The adaptive output records per-file `engine_used`
(`fast` vs `fast+accurate`) and `retry_reason` (empty/mean/min/low-ratio), so
you can learn which images genuinely need the expensive accurate pass.

Repeated runs with stats:
```bash
./tools/batch_benchmark.sh ~/Screenshots
```

## Project Structure

```
├── build.sh                     # Build .app from the terminal
├── OCR-App/                     # macOS GUI application (SwiftUI)
│   ├── OCR_App.swift            # App entry point
│   ├── ContentView.swift        # Tab container (OCR / Server / History)
│   ├── OCRTabView.swift         # OCR tab UI (drop, run, results)
│   ├── OCRViewModel.swift       # OCR state + actions
│   ├── ServerTabView.swift      # Server tab UI
│   ├── ServerViewModel.swift    # Server state
│   └── HistoryTabView.swift     # History tab
├── OCR-App.xcodeproj/           # Xcode project
├── OCRBenchmark/                # CLI benchmark tool (Swift Package)
│   └── Sources/OCRCore/         # SHARED implementation (compiled into the
│       ├── OCRService.swift         app and benchmark): OCR + PDF + enhance
│       ├── ServerSupport.swift      + parsing (multipart, magic bytes, models)
│       └── ServerManager.swift      + the embedded HTTP server (BSD sockets + GCD)
│   └── Tests/OCRCoreTests/      # Unit + live-server integration tests
├── docs/
│   └── ANE_ENGINEERING_RULESET.md  # ANE/Vision constraints for agents
├── API.md                       # HTTP API documentation
└── tools/
    └── batch_benchmark.sh       # Multi-run benchmark wrapper
```

> **Note:** the GUI, the HTTP server, and the benchmark all compile the **same**
> `OCRCore` sources — what you benchmark is what you deploy. The server's
> parsing/validation logic lives in `ServerSupport` and the socket server in
> `ServerManager`, both unit-testable; `Tests/OCRCoreTests` even spins up a live
> server and drives it over real HTTP requests.

## Cross-OS / Cross-Chip Benchmark Corpus

`corpus/` is a fixed, versioned set of images + golden transcripts for comparing
OCR accuracy and latency **across macOS versions and Apple Silicon chips**. The
ground truth is generated from the same string that renders each image, so CER is
exact by construction and the set is reproducible on any host.

```bash
# 1. (re)generate the corpus — images, references, manifest.json (corpus_version)
swift tools/gen_corpus.swift

# 2. run all modes on THIS machine (legacy RecognizeTextRequest = the engine
#    available on every macOS, so numbers stay comparable across OS versions)
BENCH_RUNS=3 tools/cross_bench.sh

# 3. after running #2 on each machine you care about, merge them:
python3 tools/cross_compare.py          # prints table + writes corpus/results/comparison.md
```

- 13 samples: printed paragraph, monospaced receipt, small text, two-column,
  rotated, script font (Apple Chancery — *font recognition, not handwriting*),
  Malay, low-res, noisy, dense numbers, long document, one-page PDF, and a
  two-page PDF (which validates the per-page reference convention
  `foo.page-NNN.txt`).
- Metrics are reported **normalized** (case/whitespace/punctuation insensitive)
  **and strict** (`cer_macro_strict` etc.), so punctuation/case regressions
  can't hide behind normalization.
- The runner fixes `--concurrency 4` and tags each result JSON by
  hostname/model/macOS, e.g. `legacy_accurate_mbp_Mac14-2_macos15.json`.
- `CORPUS_NATIVE=1` additionally runs the macOS 26 documents engine
  (`RecognizeDocumentsRequest`) as a machine-local signal; the legacy pass
  remains the cross-OS baseline.
- Per-machine result JSONs live under `corpus/results/` and are gitignored.
- `cross_compare.py` prints per-machine CER (normalized + strict), WER, exact%,
  p95 latency and throughput, plus a **per-category CER matrix** so it's
  obvious where Vision breaks.

> **Synthetic vs real data:** this is a **synthetic** corpus (`NSBitmapImageRep`
> + system fonts, ground truth derived from the render string) — it measures
> how well Vision reads text rendered by Apple's own font stack, which is
> reproducible but *not* representative of real-world capture (JPEG/camera/
> shadows/blur/real handwriting). Treat its absolute numbers as an upper bound
> on real-world accuracy. A real-world corpus (`corpus/real/v1/…`) is the
> intended next step and needs real labeled images.

## Photo-simulated corpus (`corpus/real/v1`)

`tools/gen_real_corpus.swift` renders 8 scenes (receipt on a table, book page,
whiteboard, street sign, photographed screenshot, café menu, newspaper, product
label) and applies photographic degradations — perspective warp, blur, glare/
vignette, noise speckle, downscale resampling, JPEG artifacts. These are
**simulated** photos, not real ones: ground truth is the exact rendered string,
so CER stays exact by construction, but the difficulty profile (rotated label,
low light, glare) is capture-like rather than pristine.

```bash
swift tools/gen_real_corpus.swift            # regenerate corpus/real/v1
swift run -c release --package-path OCRBenchmark OCRBenchmark \
  corpus/real/v1/images --legacy-engine --references corpus/real/v1/references
```

Baseline on this machine (M3 Pro, legacy engine): macro CER **0.112**, micro
0.069 — hardest is the rotated label (0.48), easiest the resampled screenshot
(~0). The macOS 26 documents engine measured *worse* on these photos (macro
0.322, whiteboard unreadable) — a useful reminder to benchmark before trusting
the newer engine on camera input. To benchmark **real** phone photos, drop an
image + same-basename transcript into `corpus/real/v1/{images,references}` and
add a manifest entry with `"simulated": false`; no code changes needed.

## Requirements

- macOS 15+ (macOS 26 recommended for Document Intelligence)
- Xcode 16+
- Swift 6.0+ (for CLI tools)

## Supported Formats

PNG, JPG, JPEG, GIF, BMP, TIFF, TIF, HEIC, WebP, PDF

## Research Basis

Speed optimizations are informed by research into the Apple Neural Engine and
on-device OCR:

- **S1** (ANE architecture, arXiv 2606.22283): Vision routes through Core ML →
  ANE; documents ANE roofline on M-series including M3 Pro.
- **S2** (OCR→Core ML case study, Hugging Face 2025): ANE is ~12× more
  power-efficient than CPU and ~4× more efficient than GPU for OCR.
- **S3** (practitioner report): Vision OCR achieves ~99% perceived accuracy.
- **S4** (MLX batch scaling, arXiv 2510.18921): Apple Silicon shows sub-linear
  latency scaling with batch size, motivating parallel processing.
- **ANE ruleset**: empirically observed ~32MB-class working-set performance
  cliff (app keeps a conservative 2–4 concurrency band), 200 DPI PDF rendering,
  250MB ingest limit — implemented and documented in
  `docs/ANE_ENGINEERING_RULESET.md`.
