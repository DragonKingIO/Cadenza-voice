# Screenshot and text recognition

Start from the menu bar, **Settings → Shortcuts → Screenshot**, or a shortcut you record yourself. Nothing is assigned by default; the recorder accepts almost any combination and suggests free ones.

Naming: **Settings → Speech** is the voice-input engine (speech to text). **Settings → Text Recognition** is the screenshot OCR engine (image to text). They are separate pages with separate engines and consent.

## What it does

1. Takes a frozen picture of every screen (ScreenCaptureKit; needs Screen Recording permission) and dims it.
2. Drag an area, or click a window to select it. Corner marks and edge bars resize it; dragging inside moves it. Shift keeps a square / locks the aspect ratio. A loupe shows pixel colour: **C** copies it (Shift switches HEX / RGB).
3. **Tool strip** (vertical, beside the selection, two columns): rectangle `R`, ellipse `O`, arrow `A`, pen `P`, highlighter `H`, number marker `N`, text `T`, mosaic `M`, blur `B`, eraser `E`; undo / redo; delete when a mark is selected. Marks stay editable: select, move, resize, restyle, delete. Up to 100 undo steps.
4. **Options capsule** (below the action bar, appears for the chosen tool): fill or outline, arrow style, text style, three thickness steps drawn as glyphs, and **eight colour swatches** (red, orange, yellow, green, blue, purple, black, white). It only shows the options that tool uses.
5. **Action capsule** (below the selection, with words): *Recognize Text*, *Translate*, *Pin*, *Save*, and the main action *Copy*, plus close.
6. Esc leaves; Return or ⌘C copies; ⌘S saves; ⌘Z / ⇧⌘Z undo / redo; right-click clears the selection.

More ways, from the menu: full screen, delayed (3 / 5 / 10 s), repeat last area, and *Screenshot and copy text* (optional second shortcut, no selection UI beyond the area).

### Record a region

Choose **More Capture Options → Record region (silent)** in the menu bar, select an area and confirm. Use the floating controls to pause, resume or stop. Preview the result and choose **Save** for an MP4, or discard it. Cadenza uses a temporary local video file until you save or discard the recording. An unexpected exit can leave a temporary file behind.

Only the selected area is recorded. Other windows that move into it can appear in the video. The MP4 has no audio track. You can still dictate into another app while recording. Cadenza reduces video frame rate during dictation to give speech recognition priority. A change to the Dock alone does not end recording. Sleep, session changes, a change in the recorded display’s geometry, or low disk space can interrupt it.

### Recents & Clipboard

Keep an image or recognized text from the capture toolbar, then open **More Capture Options → Recents & Clipboard** to use it again. Entries stay in memory for up to one hour, with limits of 40 items and 24 MiB. A saved movie entry points to the file on disk. Removing it from Recents leaves the file in place.

Automatic clipboard collection starts off. **Collect newly copied text** applies to the current session and does not import existing clipboard contents. You can exclude apps by bundle ID. Password managers, sensitive clipboard markers and some common secret formats are filtered, but unmarked sensitive text may still be included. Turn collection off before copying sensitive information and clear Recents to remove existing entries.

### Recognition

*Recognize Text* opens an editable text window. Use **Back** to select lines on the image when positions are available. Click lines, ⌘A selects all, *Copy* copies the selection. QR and bar codes found in the area are listed with Copy / Open. *Open window* shows the selected lines, or the full result if no lines are selected.

Tall images are read in overlapping sections with Apple Vision. Select recognized lines and use **Cover selected text** to hide them in the image. Review the result before sharing, especially when recognition missed a line.

### Translate a screenshot

Hold Space to compare the translated image with the original, then release to return to the translation.

Apple Vision and Apple translation are selected by default. No service account, API key or model selection is required. Download the language pair before going offline. Online OCR and vision models are optional. When the local-only lock is on, the app uses Apple Vision and Apple translation in place of remote services and keeps your saved selections for later. Installed PP-OCR and explicitly selected loopback models remain available.

Select an area and click **Translate**, or choose **Capture and Translate** from the menu bar and drag over the text. You can also translate a pinned image. Direct translation reads the image locally with Apple Vision or your selected PP-OCR model.

For individual lines, click **Recognize Text**, select the lines, then choose **Translate Selection**. This first recognition step uses your configured OCR engine, including a cloud provider if you have enabled uploads.

The translation appears over the original words. Wrapped lines of a sentence or paragraph are joined before translation, so the sentence stays whole; menu entries, table cells, list items and headings are translated separately. Switch between original and translated images, copy the text, or copy, save or pin the displayed image. On an existing pin, choose Translate again to restore the original. The app uses nearby colours to fill text areas and wraps longer translations into available space. Busy photographs or dense columns can still affect readability. Use **Copy Translation** for the complete text.

In **Settings → Text Recognition**, choose the target language, font and translation service. Apple translates in place on macOS 15 and later and may ask to download languages. macOS 14.4 through 14.x uses the system panel for Apple translation. For DeepL, save your API key and enable text sharing. For a custom service, add a Chat Completions profile in **AI Models**, then select it and allow text sharing for translation. Screenshot settings are independent of dictation.

OCR on the current selection includes visible annotations. Blur and mosaic regions are covered with solid blocks before recognition. Pinned images have already been flattened. Keep sensitive areas outside the selection.

For OCR with a custom model, pick a vision profile supporting image input, allow image sharing and turn on its OCR switch. Text-only OCR results open in the editor. Direct translation still uses local OCR to find the line positions. See [privacy details](../PRIVACY.md#screenshots-and-text-recognition).

### Pins

Pin floats the picture above other windows. Hover over the image and click **Close** in its upper-right corner, double-click the picture, or right-click and choose **Close**. With the pin focused, Esc or ⌘W closes that pin. On narrow images, use the context menu to reach tools that no longer fit.

Scroll to zoom, hold ⌥ while scrolling to change opacity, or rotate the picture in 90° steps. Click-through sends mouse clicks to the app underneath. To turn it off, open the menu bar panel and choose **Pinned Images → Make Clickable Again**. The same submenu can hide, show or close all pins.

## Recognition engines

`OCREngine` is the seam; `OCRRouter` picks one and handles consent, credentials, reachability and fallback.

| Engine | Where it runs | Needs |
|---|---|---|
| Apple Vision (default) | this Mac, offline | nothing |
| Baidu AI Cloud OCR | `aip.baidubce.com` | API Key + Secret Key; optional high-accuracy mode |
| Tencent Cloud OCR | `ocr.tencentcloudapi.com` | Secret ID + Secret Key + region (TC3-HMAC-SHA256 signing) |
| Google Cloud Vision | `vision.googleapis.com` | API Key (sent in a header) |
| PP-OCR model set (optional download) | this Mac, offline | one download in Settings → Text Recognition; needs a build with the onnxruntime headers (`tools/fetch-sherpa-onnx.sh`) |

### On-device models (PP-OCR)

A PP-OCR set is three files: a text detection model (`det.onnx`), a recognition model (`rec.onnx`) and its dictionary (`dict.txt`).
They are installed, selected and deleted in Settings → Text Recognition with the same machinery as the speech models
(`LocalModelCenter`: resumable download, SHA-256 and size checks, verification before activation, atomic install). A model entry
has `kind: "ppocr"`, `languages: []`, the three files under exactly those names, and `requiredFiles` listing them:

```json
{ "id": "ppocr-mobile-zh-en", "version": "1.0.0", "kind": "ppocr", "languages": [],
  "files": [ { "name": "det.onnx", "urls": ["https://…"], "sha256": "…", "size": 0 },
             { "name": "rec.onnx", "urls": ["https://…"], "sha256": "…", "size": 0 },
             { "name": "dict.txt", "urls": ["https://…"], "sha256": "…", "size": 0 } ],
  "requiredFiles": ["det.onnx", "rec.onnx", "dict.txt"], "…": "see docs/LOCAL-MODELS.md for the other fields" }
```

`swift tools/manifest-tool.swift hash <file>` prints the SHA-256 and size to fill in. Before a set is activated the engine loads it
and checks that the dictionary fits the recognition model and that the detector answers at the size of its input; a set that does
not fit is rejected.

How it reads (`PPOCR.swift`, `PPOCREngine.swift`, following the PaddleOCR reference pipeline): the picture is resized to a multiple of
32 (long side at most 960) and normalized in BGR order; the detection map is thresholded at 0.3 and each connected group becomes a
rectangle (score at least 0.6, grown by the unclip ratio 1.5); each rectangle is cut out, turned a quarter turn if it is tall, resized
to height 48 and read by the recognition model; the characters come from CTC greedy decoding, and lines below 0.5 confidence are dropped.

Two sets are built in. PP-OCRv5 mobile (recommended; detection about 4.8 MB, recognition about 16.6 MB, dictionary 74 KB, from the RapidOCR project's release v3.9.2) is newer and kept the spaces between English words in our test pictures. PP-OCRv4 mobile is the earlier, smaller set: detection and recognition models (ONNX, converted by the RapidOCR project, pinned to a repository commit, Apache-2.0, about 15.6 MB together) and the PaddleOCR v2.7.1 character dictionary.

Known limits: lines are found as upright rectangles, so slanted text is read less reliably, and there is no 180° direction classifier. The PP-OCRv4 recognition model sometimes drops the space between English words (it predicts it for some words and not for others), so Apple Vision or the v5 set is the better choice for English-only text; PP-OCRv5 sometimes splits one Chinese line into two pieces at a wide punctuation mark, which are then joined with a space; a fixed rule that guesses the spaces from the character spacing would break words in other fonts, so none is applied.
If the chosen set is not installed, cannot be loaded or fails while reading, Apple Vision reads the text and the screenshot view says why
(or the error is shown when "fall back" is off).

Acceptance with a real set that is already on disk, which downloads nothing: `Cadenza --selftest-local-ocr-real` reads three generated pictures with the
installed set (or the folder in `CADENZA_OCR_MODEL_DIR`) and prints the text and time per picture. `Cadenza --selftest-local-ocr-download` additionally downloads the built-in set into a temporary folder with the app's own downloader, checks and activates it, reads a picture and deletes it again (it needs the network). The automatic tests use small
hand-made ONNX models, which prove the plumbing but not the accuracy of a real model.

An online engine is used only when the keys are saved (macOS Keychain, `ocr.<provider>.<field>`) **and** the per-provider upload switch is on. *Test connection* is click-only and sends one small test image. If the service fails, there is no network, or upload is not allowed, **Fall back to this Mac** (on by default) recognizes with Apple Vision and the screenshot view says why. See `PRIVACY.md`.

## Design is our own

The layout, icons and wording are original to this project and deliberately differ from other screenshot tools:

- Two to three floating parts instead of one long icon row: a tool strip, an options capsule, and a labelled action capsule.
- Primary action is a worded **Copy** button, not a tick/cross pair.
- Selection handles are L-shaped corner marks and edge bars, drawn in the system accent colour.
- 39 icons drawn from scratch (`resources/shot-*.svg`, 24×24, single-colour, template-tinted). No icon is copied or traced.
- The colour row is eight plain swatches with a soft highlight; there is no colour wheel.
- Features we have not built (emoji stickers, long screenshot, share) are not shown.

When adding features keep it that way: design from our own concept, never from another app's artwork.

## Tests

`--selftest-screenshot` is one of the suites CI runs. The preview flags (`--preview-screenshot-output=out.png`,
`--preview-screenshot-icons=icons.png`) draw a synthetic desktop offscreen; they open no window and capture nothing. Cloud
engines are tested against recorded request and response shapes, not live accounts (the Tencent signature is checked against
an independent implementation).

## Not yet verified

Real capture on a Mac with the permission granted, global shortcuts on a real keyboard, multi-display behaviour, in-canvas text typing, the save panel, pinned windows, and live calls to Baidu, Tencent and Google with real accounts. These need a person at the machine.
