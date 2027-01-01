# Changelog

What changed in each version, for people who use Cadenza. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).
Each release is also published, with its package and checksum, on
[GitHub Releases](https://github.com/DragonKingIO/Cadenza-voice/releases).

## 1.3.15 — 2027-01-01

### Added

- Record a selected area as a silent MP4. Pause, resume, preview, save or discard the recording. Dictation stays available while you record.
- Keep selected images and text in Recents. Clipboard history is off by default and only collects new text when enabled for the current session.

### Improved

- Read tall screenshots in sections, keep columns in reading order and cover selected text before sharing an image.
- Hold Space to compare a translated screenshot with the original. Local OCR and translation can recover from some temporary failures without sending data to another service.
- Capture work yields to dictation. Opening or quitting an app no longer ends a recording just because the Dock changes size.

## 1.3.14 — 2026-12-27

### Improved

- Qwen3-ASR 0.6B can now run on the GPU on supported Apple silicon Macs. Recognition stays on the Mac. Intel Macs and systems without the required Metal support use the CPU.
- When Qwen uses Metal, short Mandarin dictation can use neighboring words and pronunciation to resolve close alternatives in a single recognition pass.
- Qwen now checks for quiet speech near frame boundaries and can reuse completed sections of a long recording. Releasing the shortcut can interrupt an obsolete Metal preview. A CPU preview finishes before the final decode and its outdated result is discarded.

## 1.3.13 — 2026-12-23

### Improved

- In-place screenshot translation joins the wrapped lines of a sentence before translating, so the result reads as one sentence. Menus, table cells, list items and buttons stay separate.
- Text of the same size starts from one size in the translated image and shrinks only where a translation needs the room, and the original letters no longer leave traces behind it.

### Fixed

- Only one copy of Cadenza runs at a time. A second copy, for example an unpacked backup that macOS reopened at login, made every dictation appear twice. The copy in Applications takes priority.

## 1.3.12 — 2026-12-20

### Added

- Read translations directly on screenshots and pinned images, compare with the original and copy or save the result. Choose the target language and font in Text Recognition settings.
- Keep Apple translation as the default, or choose DeepL or a compatible AI model. Text translation and image OCR have separate permissions.
- Open recognized text in an editable window. A custom vision model can read the selected area when you allow image sharing.

### Improved

- Longer translations wrap into available space around text. The layout checks for nearby labels, icons and column dividers.
- Translated images follow local gradients and repeated textures. Rendering runs away from the main UI thread.

## 1.3.11 — 2026-12-18

### Added

- Translate a screenshot, a pinned image or selected lines with Apple’s on-device translation on macOS 14.4 or later. The first use may require language downloads.
- On macOS 15 and later, compare the original with the translation, correct OCR mistakes, choose another target language and copy the translation.
- Screenshot tools now use felt icons in all five theme colours, with clean edges on light and dark backgrounds.

### Fixed

- The Close button stays within pinned screenshots as you zoom or rotate them. Esc and ⌘W close the focused pin.
- Opening a result immediately after copying text preserves the crop for the Back button.
- Automatic translation skips unsupported pairs such as English and British English.
- Moving or resizing a selection discards pending recognition results for the old area.

## 1.3.10 — 2026-12-13

### Added

- Choose Sky, Mint, Berry, Lilac or Caramel in General. Each palette changes the settings icons, menu bar panel and recording waveform together. Your choice of recording indicator stays separate.

### Fixed

- Switching local models no longer waits on an in-progress load to clear the cache.
- Releasing the dictation key stops new rolling previews while preserving the final audio.
- When running under Rosetta, screenshot recognition can use the native Apple silicon component of the same app.

## 1.2.2 — 2026-10-12

### Fixed
- Voice and translation shortcuts now accept Control, Option or Command combinations while preserving reserved system and editing shortcuts. Shortcut editors pause all app bindings until saved or cancelled and check conflicts with screenshot and OCR bindings.
- When Left Option dictation shares a prefix with Option + F translation, one listener routes the complete key cycle. Translation consumes its key presses, repeats and releases instead of typing repeated special characters, and shared Option waits 300 ms before confirming dictation.
- Local dictation captures the shared modifier's initial audio in a bounded on-device buffer. Confirmation replays those frames in order; a discarded candidate stops capture without starting recognition. Cloud and Apple recognition keep their existing startup behavior.
- Modifier release uses the event flags instead of stale key-state tables. Bounded polling grace handles delayed events without leaving recording stuck or cancelling a normal release.
- Ordinary Chrome single-line inputs can be verified when Chrome explicitly reports no optional accessibility subrole. Password fields, failed security queries and changed focus remain protected.

### Validation and limitations
- Added regression coverage for shortcut recording, translation routing, repeated keys, audio buffering, modifier release and Chrome field classification. UI fixtures inject keyboard states to avoid interference from physical keys during unattended tests, while production still checks that keys have been released. Real-device short dictation was also observed reaching a selected input without changing the clipboard.
- This does not claim improved model accuracy or compatibility with every app. One intermittent retention report remains uncorrelated; an empty recognition result is never inserted. The experimental mixed trigger path remains disabled.

## [Unreleased]

## [1.3.9] - 2026-12-13

Still an **early preview**.

### Changed
- Settings and the menu bar panel share new textured icons, stronger labels and quieter backgrounds. Sidebar labels stay legible in dark mode, including when the window is inactive.
- A plush waveform is the default recording indicator. General settings also offer the simple waveform and, when available, the animated character. Existing explicit choices are preserved.
- After you stop speaking, the waveform gives way to a localized recognition label. It stays readable with Reduce Motion enabled.
- The input page puts the active engine and recent result within reach. The local model list shows how many models are installed and puts the active model first.

### Performance
- Closed settings windows skip level updates. The menu bar panel defers layout while hidden and runs its timer only during a visible recording.
- The waveform reuses textures and handles zero-sized previews when changing styles. Vocabulary searches cancel obsolete work as you type.

## [1.3.8] - 2026-12-12

Still an **early preview**.

### Fixed
- A dictation with many pauses could come back cut into tiny sentences, each ending in a full stop ("预算。一直。算的。时候。"), and the paragraph option then split it into short lines. A run of such pieces is now joined back into one sentence; short answers like "好的。收到。明白。" are left alone. The last stop of the run stays, and pieces in brackets or quotes are never joined.
- With a voice remote paired, the app could crash when Caps Lock changed: a system event was read on the key gate's own thread. It is now read only while the remote could have sent it, and on the main thread.
- Diagnostic log lines that were written at the same moment from different parts of the app are no longer lost.
- Clicking the menu bar icon with the right mouse button, or with Control held, now opens the same panel as a plain click. Only an Option click opens the classic menu; it used to open on a right click, which showed different content behind the same icon.
- The panel's rounded bottom corners no longer show a light ring, and the panel's shadow follows its rounded shape.

### Added
- Eight more interface languages: Traditional Chinese, Japanese, Korean, German, Spanish, French, Brazilian Portuguese and Russian. These translations were produced by machine and have not been reviewed by native speakers. The privacy notice and terms are available in English and Simplified Chinese only.
- A "Recognition language" choice on the speech recognition page, under the Mac's built-in recognition.
- Interfaces without their own privacy notice and terms say next to the links that the English text opens. The Traditional Chinese interface also links the Simplified Chinese text.
- Setup guide: for Accessibility, Input Monitoring and Screen Recording, the button now asks macOS first (so that the app appears in the list), opens the page in System Settings and shows a small panel whose app icon can be dragged into the list. The panel closes once the permission works. The same panel opens from Settings → Privacy.
- When a permission worked for an earlier build and no longer does, the panel says to remove the old entry before adding the app again.
- Screen Recording is listed in the setup guide as an optional permission.
- A copy that runs from a disk image, the Downloads folder or a temporary (translocated) path asks to be moved to Applications before it requests anything.

### Changed
- A new installation starts with the first language of your macOS language list that the Mac's built-in recognition supports, and with English when it supports none. Before, every new installation started with Mandarin. Existing settings are not changed. The setup guide shows the recognition language next to the built-in recognition, and when this Mac cannot recognize it by itself, lists the languages it can.
- Saving the iFLYTEK settings changes the recognition language only when you changed the language there.
- The speech recognition page warns when local models are installed but none that would be taken lists the language in use, whether for local recognition or as the fallback of a cloud service. This includes a local model chosen by hand. The summary of a cloud service mentions a fallback only when one covers that language.
- "Follow system" now picks the first language in your macOS language list that the app has, and English when it has none. Traditional Chinese systems get the Traditional Chinese interface.
- The language choice in the setup guide is a menu.
- The permissions step of the setup guide is regrouped, with an icon for each permission.

The recognition language is a setting of its own: choosing an interface language does not change it.

## [1.3.7] - 2026-12-04

Still an **early preview**.

### Added
- **A panel under the menu bar icon.** Click the icon to see what Cadenza is doing, pause or resume voice input, start or stop speaking, change the engine, microphone or translation language, copy the last result, take a screenshot, check a connected remote and open Settings. The classic menu is still there: right-click the icon, or hold Option or Control while clicking it. The panel normally leaves the keyboard with the app you are typing in, and pressing Esc during a dictation still cancels it while the panel is open.

### Changed
- **Settings is smoother.** The Voice Input page now redraws only what actually changed, and rechecks permissions, saved keys and the recognizer every few seconds instead of twice a second. It still checks at once after you change a setting or come back to Cadenza. Pages that list cloud services and local models do less repeated work.
- The built-in AI vocabulary now corrects two common mishearings of “Codex”.

## [1.3.6] - 2026-11-30

Still an **early preview**.

### Changed
- **Cadenza now lives in the menu bar by default.** After updating, the app icon no longer appears in the Dock. Turn on **Settings → General → Show the app icon in the Dock** if you want it back. Opening Settings, About or an alert from the menu bar still brings the window to the front.
- **Settings has a new look that follows macOS.** The sidebar is grouped (Everyday, AI, Devices & system, Advanced) with coloured icons, pages use native grouped rows with short grey captions, and the window opens larger (900 x 640) while still shrinking to 760 x 520.
- **The menu bar menu has been redesigned.** It opens with a header that shows the app, its state, your shortcut and the recognition engine, and the current values of engine, microphone and translation are aligned to the right of each item.

### Fixed
- **Your settings are no longer lost silently if the settings file becomes unreadable.** The unreadable file is kept next to the original (`config.json.unreadable-<time>`) and built-in defaults are not written over it until you change a setting yourself. Cadenza also keeps the last five backups of the settings file, one per launch (`config.json.bak-auto-<time>`), and an extra copy before any save that would clear several set-up values at once (`...-shrink`).

## [1.3.5] - 2026-11-14

Still an **early preview**.

### Fixed
- **Microphones that report three channels record your voice again.** Some audio interfaces and virtual devices report three or more channels with no channel layout; Cadenza recorded silence from them. It now records the first channel (#62, thanks `@Wenke-D`).
- **Pressing the toggle shortcut again while text is being recognized no longer throws the result away.** Cadenza keeps waiting and inserts the text as usual (#63, thanks `@Wenke-D`).
- Cancelling a local model download no longer leaves a staging folder that a late download step could create again (#61).

### Changed
- While text is recognized, the recording bar shows a spinner over a blurred waveform (#63, thanks `@Wenke-D`).

### Added
- `--data-dir <folder>` starts a Cadenza process that keeps its data and preferences in that folder and its credentials in memory only, never in the Keychain. A new folder starts with the global shortcuts off. This is meant for testing and development (#60, thanks `@Wenke-D`).

## [1.3.4] - 2026-11-06

Still an **early preview**.

### Fixed
- **The keyboard shortcut no longer stops working after you use the voice remote.** After a hold on the Xiaomi remote, the Mac could keep treating one of its keys as held down, so the Left Option shortcut would not start dictation again until Cadenza was restarted. A key release is now always passed on when its press was.
- **Local model downloads show their progress again** (#56, thanks `@Wenke-D`).

### Changed
- The keyboard shortcut listener now writes when it starts and stops, why a start failed, and a heartbeat every 10 minutes to the optional diagnostic log. It records counts only, never which keys you pressed.
- `build.sh` compiles the Swift sources on all CPU cores (#55, thanks `@Wenke-D`).

## [1.3.3] - 2026-11-06

Still an **early preview**.

### Fixed
- **Sentence endings are cut less often with the voice remote.** The remote stops sending sound slightly before you let go of the key, which could clip the last word of a fast sentence. The Mac microphone now listens from the start of the hold and fills that gap, then keeps listening for 0.3 seconds after you release the key. (It is not used with a Bluetooth microphone, and a hold longer than the remote's 21-second stream limit ends as before.)
- **The keyboard shortcut keeps listening for 0.3 seconds after you release it** with the local engine, so the last syllable of a quick sentence is no longer lost.
- **The remote's recording wave no longer freezes after a click at the start.** The click of pressing the key could flatten the bar for the rest of the sentence; it now follows your voice again.

## [1.3.2] - 2026-11-01

Still an **early preview**.

### Fixed
- **Smoother recording bar.** The wave in the recording bar no longer stutters while you speak: its bars are now system-rendered layers that ease to each new level, instead of being redrawn on every sample, so a busy moment on the main thread no longer drops frames.
- **Numbers written half in digits.** With the local engine, a number the model writes half in digits and half in Chinese numerals (for example `十0本` or `二0次`) now uses digits throughout (`10本`, `20次`). Words such as `一个`, `一下`, `第二章` and `百分之百` are never changed. Cloud and Apple recognition are unaffected.

## [1.3.1] - 2026-10-17

Still an **early preview**.

### Added
- **Voice remote: 66 key actions in groups and three presets.** Each non-voice key can now do any of 66 actions (selecting and moving by character, word, line or document, cut, redo, page keys, media and brightness keys, Mission Control, Spotlight, tab and window shortcuts, full-screen and repeated screenshots, and more), grouped in the picker, with three presets: *Voice assistant*, *Select and edit* and *Media and system*. Holding an arrow, page or volume key repeats it at your system's key-repeat speed. The voice key can also *hold to talk and translate*.
- The remote's level bar adapts to its quiet microphone; a remote recording that delivers no audio for 1.5 seconds ends by itself; the key test no longer starts recognition.
- The power key is handled too: its HID interfaces are listed one by one, non-keyboard interfaces are seized where macOS allows it, the system-defined power event is dropped when the key is set to *Ignore*, and the display is woken in that case.

## [1.3.0] - 2026-10-16

Still an **early preview**.

### Added
- **Xiaomi Bluetooth voice remote (Remote 2 and Remote 2 Pro).** Settings → Hardware connects the remote over Bluetooth: hold its voice key to dictate (or switch the key to press-to-start and press-to-stop), and remap the other keys to arrows, Return, Esc, copy, paste, undo, system volume, screenshot, OCR or your own shortcut. A key test shows which key arrives without running any action. The remote's own keys no longer type into the front window; the menu bar shows its state in a *Hardware* row. This was measured on one Remote 2; the Pro is recognised by name and has not been measured on a physical device. The app now asks for the Bluetooth permission when you set a remote up.
- **More vocabulary.** The packs grew by about 350 terms, and a new *Apps and software* pack covers common products. Chinese transliterations listed as aliases now also match other characters of the same sound, and a string of letters that is no English word is corrected when it is one easily confused letter away from a single-word term (`gbt` becomes `GPT`). Ordinary English words, addresses and paths are not touched. When AI polish is on and a Chinese sentence contains an English word that is in none of your vocabularies, a short list of pack terms is given to the model as spelling hints only.
- **Vocabulary term issue form** and contribution notes: we collect words and spellings, never sentences or recordings.

### Changed
- The menu bar menu puts *Pause*, the connected remote and *Settings* together in the last group.

### Fixed
- **A saved alias could rewrite ordinary sentences.** An alias that is a single Chinese character, a phrase of only the commonest characters, a one- or two-letter string, or a single everyday English word is now ignored when matching and refused when you add it in Vocabulary (an alias "他" had turned every "他" into a term).

## [1.2.1] - 2026-10-11

Still an **early preview**.

### Fixed
- **Local recognition keeps more context.** Ordinary speech is decoded without automatic noise subtraction or strong gain; faint recordings receive limited gain. Recordings up to 25 seconds stay together, and longer recordings use padded, overlapping speech ranges. Invalid, silent or very short audio is rejected. This changes audio preparation, not model weights or vocabulary.
- **Long dictation has less work left after release.** Complete chunks are prepared during recording, preview work is bounded, and identical audio decoded by the same recognizer can reuse an in-memory result for that recording only. The final result still includes the full recording; cancellation discards pending results. Individual recognition mistakes and AI rewriting mistakes remain possible.
- **Shortcut rules were too strict.** Control+Option is now refused only while VoiceOver is on, Command+Shift with a key that is not an editing or app command is allowed, only two identical shortcuts conflict (a combination that contains Left Option is fine), and a shortcut that is switched off never conflicts. A refusal now also suggests combinations that work.
- **AI polishing often came back empty.** DeepSeek's newer models think first by default and used up the whole answer budget; thinking is now switched off for DeepSeek. Polishing is skipped for very short text, and the text is inserted without waiting beyond four seconds, so it no longer arrives after you have moved on.
- **Alibaba NLS speech recognition never worked:** request ids must be lower case. If the free trial has ended, the message now says so.
- **Whisper-style services (Groq, OpenAI, compatible)** are told the language and to answer in Simplified Characters when the app is set to Chinese, and an answer in Traditional characters is converted. Groq now defaults to the more accurate whisper-large-v3.

### Changed
- **Model lists show how each model ranks** for casual Chinese (measured on real recordings) and for English (synthesized speech only, a rough guide), best first, and the cloud services show the error rate they scored. Model descriptions no longer call the synthesized-speech winner the most accurate.
- Comparing a recording with streaming cloud services feeds it at real time, so recordings longer than about ten seconds no longer fail.
- `--accuracy-benchmark --bench-lang=en` measures English.

## [1.2.0] - 2026-10-09

Still an **early preview**.

### Changed
- **"My AI models" has its own page in the sidebar.** The list of AI models (add, key, permission, test) used to sit at the bottom of the Input page although AI polish, voice translation and the shared keys all use it. It now has an *AI Models* page, with a note on which local model to pick for the memory of this Mac (measured sentences in [LOCAL-MODELS.md](docs/LOCAL-MODELS.md)). The Input page keeps the polish switch; the Translation page links to the new page.
- **Voice translation has its own shortcut and its own page.** Translation used to apply to all dictation once a language was chosen. Now ordinary dictation never translates; hold the *translate shortcut* (Settings → Translation) and what you say is recognized, translated into the chosen language and typed as the translation. The page holds the language, the AI model, the shortcut and a link to add models. Right Option works well next to Left Option for dictation; a translation shortcut that equals, or contains, another shortcut is refused. Without a chosen language the key says so instead of recording. The menu bar still picks the language. **If you had a language chosen, set a translate shortcut to keep translating.**
- **Two shortcuts, no "trigger mode" to pick.** Settings → Shortcuts used to have a Hold / Tap switch on top of two shortcut rows, and choosing Tap before a tap shortcut was set silently went back to Hold, which looked like the click did nothing. Now there are two rows, *Hold to talk* and *Tap to start and stop*, each with its own switch and key; setting a key turns it on, Remove clears it, and both can work at the same time. The menu bar's "Trigger Method" submenu is gone for the same reason, and its header names every shortcut that is on. Existing settings carry over: a tap shortcut that was on and a hold shortcut that was off stays that way.

### Compatibility
- CI now runs the package on Apple silicon with macOS 14, 15 and 26 and on Intel with macOS 15 and 26, so the claims about Intel and older systems are checked on real systems at every change. That run found that Vision's QR code detector finds nothing on macOS 14 in that environment; QR codes now fall back to Core Image's detector when Vision finds none.

### Fixed
- **A Keychain prompt that showed a code like "ui.5b50196b3cb3" instead of a name.** Saved speech-service credentials carried the raw text key as their name, so macOS asked to open "ui.5b50196b3cb3". Such names are now recognized as old and rewritten to the app's name at launch (the name only; secrets and permissions are untouched), and new items always get a readable name. After you press Always Allow once for an item, macOS stops asking for it.
- Self-test suites other than `--selftest` read the person's real settings and Keychain, so a developer's own AI polish setting could make a test wait on a system prompt nobody sees. Every `--selftest*` run now uses a scratch config and an in-memory Keychain.
- **Dictated text "kept for you" instead of typed into the text field, after reinstalling or running tests.** macOS keeps one permission record per app identifier, tied to the code signature that was granted. Any other copy with the same identifier but a different signature (a test build, a release candidate) that only asked "am I allowed?" made macOS distrust the record, and the installed app silently lost its Accessibility grant while still believing it had it. Now every permission question goes through one place, and self-tests, previews, benchmarks and resource checks never ask the system. The app also notices a grant that no longer answers, and says so ("Accessibility permission is off … grant the permission again") instead of a generic failure. A source check (`tools/check-tcc-calls.sh`, run by the build and by CI) fails if code asks for a permission directly. If the app already lost the grant, turn Accessibility off and on again for it once in System Settings → Privacy & Security, then restart it.

### Added
- **Two more online text recognition services, and one key for the same company everywhere.** Microsoft Azure AI Vision (Read: lines with positions, so text can be selected on the screenshot) and Mistral OCR (Markdown answer, picture placeholders removed). Their keys are shared with what you already saved: an Azure key saved for speech recognition also serves Azure text recognition when the resource is a multi-service one (a resource made only for speech does not read pictures); an OpenAI, Groq or Mistral key saved for speech recognition, text recognition or *My AI models* serves the others of the same company, in both directions, so a company is registered once. A key saved in one place and replaced in another changes only that place. Tested with scripted answers; neither new service was reached (no accounts here).
- **AssemblyAI and ElevenLabs Scribe speech recognition.** AssemblyAI's short-clip service (one call, up to two minutes, a limited set of languages; the language must be named, English is assumed otherwise) and ElevenLabs Scribe (language detected unless named, up to five minutes, sound descriptions such as laughter are not added). Both take your vocabulary as key terms. Their key checks send no audio (AssemblyAI lists transcripts, ElevenLabs lists models). Not tested against the real services (no accounts here): the request shapes follow the vendors' documentation, with scripted answers for a wrong key, a limit and a message that echoes the key. AssemblyAI's documentation names two addresses for the short-clip call; the one from its API reference is used.
- **Google Cloud Speech-to-Text and Microsoft Azure Speech.** Two more international services. Both take the language you name (one per recording, up to a minute); Google also takes your vocabulary as phrases to favour and a model choice, Azure takes the region of your Speech resource or the address of the resource and no list of terms. A Google API key is the same one text recognition uses, so it is entered once. The key checks send no audio: Google is asked an empty question that only a valid key answers with "invalid argument", Azure is asked for a token. Not tested against the real services (no accounts here): the request shapes follow the vendors' documentation and are tested with scripted answers, including a wrong key, a project without the API turned on, a limit and nothing recognized. Azure keeps words as spoken (no masking of profanity).
- **Any OpenAI-compatible speech-to-text service.** "Other OpenAI-compatible service" takes an address, a model and a key, so Together AI, Mistral (Voxtral), SiliconFlow, a Whisper server on this Mac or anything else that copies the OpenAI transcription API works without waiting for a release. Together, Mistral and SiliconFlow are offered as presets (address and model as their documentation gives them). The same rules as for AI services apply to the address: https, or http for this Mac only, no credentials or query in it; the key goes only to that address, and the permission sheet names the address. Tested end to end over the real network stack against a local server that parses the upload independently (model, language, the term list and a valid WAV arrived as sent); not tested against the cloud services themselves.
- **OpenAI and Groq speech recognition.** Two international services for people who already have an account there: OpenAI speech to text (`gpt-4o-mini-transcribe`, `gpt-4o-transcribe`, `whisper-1`) and Groq's Whisper models. The recording is sent once when you release the key (up to five minutes), the language is detected or chosen, your vocabulary goes along as a short list of terms to favour, and a rejected key, a missing model, a limit or a dead network each say so in words. The key check uses the service's model list and sends no audio. Only after you allow the service to receive recordings. Not tested against the real services (no keys here): the request shape, the answers and the failures are tested with scripted replies.
- **One account, entered once.** Speech recognition and text recognition from the same company sign in with the same secret, so a Tencent Cloud or Baidu key saved for one is now used by the other, in both directions, with no second registration and no second copy in the Keychain. The settings sheet says when a key is in use from the other feature, and a key typed in either place replaces it for that feature only. Tencent needs only the account ID in addition for speech recognition. Baidu keys belong to an application in the console, so text recognition must also be switched on for that application; the service's message says so when it is not.
- **A measurement of translating with a model on this Mac, and stricter checks on the answer.** `Cadenza --bench-translate` runs twelve dictated sentences through any chat service and counts what the app would use and what it would refuse. It found answers the old check let through: a Japanese answer with English and Chinese words left in it, and an English answer with a Chinese word left in the middle. Both are now refused (the dictation is inserted untranslated, with the reason), and the translation prompt now states that 万 is ten thousand. Results for Qwen2.5 3B and 7B, and what they get wrong, are in [LOCAL-MODELS.md](docs/LOCAL-MODELS.md).
- **Soft speech and noisy rooms.** Local models now read recordings after a gentle high-pass and, when a steady room noise sits close to the speech level, a noise reduction step (`SpeechEnhancer`); clean recordings are left alone. Measured with `Cadenza --bench-quiet` on synthetic speech: with the speech at −50 dBFS under a fan's rumble the character error rate fell from 100% to about 33% (SenseVoice) and 36% (FireRed ASR2); at −50 under white noise at −45 from 100% to 11% and 16%; at −58 under white noise at −55 from 100% to 6% and 11%; quiet rooms and normal speech did not change (2–3%). When the noise is as loud as the speech or louder, nothing helps. Cloud services and Apple's recognizer no longer lose a whisper: a recording is judged "speech or only the room" against its own quiet part instead of against a fixed level (the audio they receive is unchanged). The tables, the method and the limits (dBFS is not dB SPL; synthetic noise, not real microphones) are in [LOCAL-MODELS.md](docs/LOCAL-MODELS.md).
- **My AI models.** Add any number of AI services (a name, an address, a model, a key and its own permission to receive text) under Settings → Voice input → "My AI models", and pick one for AI polish and one for voice translation, so translation can use a different model than polish, a stronger or a local one, or a model added only for it. The single service of earlier versions is carried over as the first model, with its key, so nothing has to be set up again. Deleting a model deletes its key; each model has its own key.
- **Voice translation.** Choose a language in Settings → Voice input ("Translate dictation into", 37 languages or any language you type) or in the menu bar ("Translate into", with the common ones), and what you say is recognized, translated, and the translation is inserted. It uses the AI service you set up for AI polish (any of the listed services, including Ollama and LM Studio on this Mac), so any language the model knows works, and no new key is needed. The answer is checked before use: it must be in the chosen language's script, keep every number and any glossary term, and not be a refusal; on any failure, the spoken text is inserted and the result line says why. Only text is sent, and the same permission, Keychain and "Only on this Mac" rules apply as for AI polish. Engines to come: Apple's translation and the cloud translation services of Tencent, Volcengine, Baidu and Aliyun.
- `Cadenza --bench-fillers` measures whether the installed local models already leave out hesitation sounds and stutters (they do not: SenseVoice, FireRed ASR2 and Parakeet all keep most of them), so the tidy step has work to do for each; see [LOCAL-MODELS.md](docs/LOCAL-MODELS.md). Each dictation also logs what the tidy step did as counts only (`polish engine=… hesitations=… repeats=… changed=…`, never the text), so the need for it can be read off real use for Apple's recognizer and the cloud services.
- Tidy the text: a 嗯 written between two words with no mark around it ("方案的话嗯成本") now goes too, and three repeats in a row in English ("I I I think") collapse to one. A 嗯 that is a whole answer, and 嗯哼, stay.
- **The vocabulary now reaches the cloud recognizers that accept hot words**: Tencent (word|weight, your own terms heavier), Volcengine (up to 50) and Deepgram (key terms, English and multilingual only, up to 100), added to whatever you typed in the provider's own hot-word field and kept within each provider's own rules; if the result would be refused, the recording uses your options as they were. Only the service you already allowed to receive recordings gets them, and "Also give the terms to cloud recognition services" in Settings → Vocabulary switches it off. Other engines have no hot-word field here: the correction after recognition covers them.
- **Vocabulary** (Settings → Vocabulary). Fixes names and jargon that speech recognition gets wrong, for every engine, after recognition and on this Mac: your own terms (with the spellings recognizers actually write for them), plus shared packs shipped with the app and open to contributions on GitHub (`cadenza/vocab`). Three kinds of fix, all exact: an alias you listed (吉特哈勃 → GitHub), an English term written apart or in the wrong case (git hub, github → GitHub; node js → Node.js), and a Chinese term written with characters that sound the same (糖尿饼 → 糖尿病). A plain English word such as React or Swift is never re-cased from a shared pack, and links, addresses and `code` are left alone. Packs: developer, AI and machine learning, cloud and DevOps, Apple platforms (on by default), medicine (Chinese) and business (off by default). Import a JSON pack, a JSON list or plain lines, and export your terms as a pack file to share. When AI polish is on, the terms found in the text are given to the model as a glossary.
- **AI polish** (Settings → Voice input, off by default). After recognition, a language model removes fillers, fixes punctuation and obvious recognition mistakes. One chat-completions interface covers DeepSeek, Qwen, Zhipu, Kimi, SiliconFlow, OpenAI and any compatible address, including Ollama and LM Studio on this Mac (no key, no upload). Two styles: keep your wording, or written style. Only text is sent, never audio; a service that is not on this Mac needs its own permission, an API key in the Keychain, and an `https://` address, and "Only on this Mac" blocks it. The answer is checked before use: if numbers change, it is translated or refused, it is much longer, or it does not keep your words in order, the text is inserted without polishing, and so it is on any error or time-out. A Test button tries your settings. Checked against a real local model (qwen2.5 on Ollama) through the app's own client; small models (about 1B–3B) sometimes rewrite, so prefer 7B or larger, or a cloud model.
- **Tidy the text** (Settings → Voice input). Recognized text can be cleaned before it is inserted: hesitation sounds (呃, 嗯, um, uh), stuttered repeats ("我我我想", "I I think"), stray spaces and doubled marks. *Standard* is on by default; *Thorough* also drops spoken fillers that only fill a pause ("那个，", "然后，", "you know,"); *Off* inserts exactly what the recognizer wrote. Long text can optionally be split into paragraphs (off by default, because a line break typed into a chat box can send the message). It is a fixed set of rules on this Mac, with no model and no network. Words that belong to a sentence are kept: 额度, 呃逆, "err on the side", a 嗯 that is a whole answer, links, e-mail addresses and `code`.

### Changed
- "Compare models with my voice" now compares every way of recognizing that is actually set up: downloaded local models, cloud services with saved credentials and upload consent, and the Mac's built-in recognition when it runs on the device. Nothing that is not downloaded or not configured is listed. Each way has a tick box, cloud services are marked "Uploads recording" with a notice naming where the recordings go, and a service that fails (no network, rejected credentials) shows why instead of a score. The recordings still exist only in memory. When the app is locked to local recognition no cloud service is offered.
- Speech settings: "Recognition settings" is no longer a separate tab. Its options (language, number formatting, voice-detection sensitivity, CPU use, update source and import) now sit under the model list on the Local models page.

### Speech recognition
- The model list now says how fast each local model is, how much memory it needs and whether its text comes with punctuation, from measurements on one Mac (a footnote says so). Speech models show how long 10 seconds of speech takes; text recognition models show the time for one line.
- Two more on-device speech models, both experimental: **Paraformer** (Chinese with English words, int8, about 244 MB, the fastest, writes no punctuation) and **Qwen3-ASR 0.6B** (multilingual, int8, about 879 MB, writes punctuation). On the same 105 synthesized clips Qwen3-ASR made 0.8% character errors against 2.0–2.2% for SenseVoice and 1.8% for Paraformer, and was the only one to read Chinese with English words correctly; it is also the slowest. SenseVoice stays the recommended default. `--bench-model=<kind>:<folder>` compares models that are not installed.

## [1.1.0] - 2026-10-07

Still an **early preview**.

### Compatibility
- One package for Apple silicon **and Intel** Macs, and the minimum system is now **macOS 14** (it was macOS 26). Where an interface exists only on newer systems, the app uses a plain alternative: the round trial button has an ordinary disc instead of Liquid Glass before macOS 26, and menu subtitles are appended to the item title before macOS 14.4.
- Verified: the whole self-test suite on Apple silicon with macOS 26, and the Intel half of the package under Rosetta (except Apple Vision text recognition, which Rosetta cannot run). **Not yet verified on a real Intel Mac or on macOS 14 and 15.**

### Recording bar
- The bar is see-through glass in light mode, and matches the Settings preview in dark mode.
- An optional character style (Settings) shows a short animation for writing, thinking, alerts and errors instead of the waveform. The animations were made with Dots Lab by Guillaume and are used with the author's permission; they are not covered by the MIT license (see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)).

### Text recognition
- On-device recognition models: download, select and delete a PP-OCR model set in Settings → Text Recognition, like the speech models. It runs through the onnxruntime library that is already linked, reads Chinese and English text lines, and falls back to Apple Vision when it cannot run. Two sets are built in: PP-OCRv5 mobile (about 21.5 MB, recommended) and the earlier PP-OCRv4 mobile (about 15.6 MB), which can miss the spaces between English words.

### Fixed
- Cancelling a model download no longer leaves an empty staging folder behind.

## [1.0.0] - 2026-10-06

The first public build, released as an **early preview**: it is used every day on the maintainer's Mac but has not been tested on
many setups yet.

### Voice input

- Hold a shortcut, speak, and let go: the text is typed at the cursor in the app you are using. If it cannot be typed, it is kept
  so you can copy it.
- Left Option is the default hold key. Right Option, another shortcut (a key with at least two modifiers, or a function key),
  or "tap to start, tap to stop" can be chosen instead.
- Local recognition with SenseVoice (recommended), FireRedASR2 (experimental) and Parakeet (experimental), run by
  sherpa-onnx. Models are downloaded inside the app and checked against their SHA-256 before use.
- "Compare models with my voice": record a sentence and see how each downloaded model transcribes it.
- Apple's built-in speech recognition.
- Optional cloud recognition with your own account: iFLYTEK, Volcengine, Tencent Cloud, Alibaba Cloud, Baidu and Deepgram.
  Audio is sent only after you agree for that provider; if the network fails, a local model can take over.

### Screenshots and text recognition (new, still being tested)

- Capture an area or a window, mark it up with ten editable tools, pin it on screen, save or copy it.
- Recognize the text and QR codes in the picture. Apple Vision, locally, by default; Baidu, Tencent Cloud and Google Cloud
  Vision are optional, with your own keys and per-provider consent.

### For developers and hardware

- An optional local API on `127.0.0.1`, off by default: start and stop recordings, send audio from your own device, receive text,
  and, if you allow it, type the result into the front app. Each device gets its own revocable token and permissions.

### Privacy

- No account, no server, no analytics, no crash reports. Recordings and transcripts are not written to disk or to logs. Keys
  live in the macOS Keychain. A "never go online" switch hides everything that could connect.
- Update check: only when you press "Check for updates", or once a week if you agree to it. It reads GitHub's public release
  information and never downloads or installs anything by itself.

### Known limitations

- Not notarized. A downloaded copy needs System Settings → Privacy & Security → **Open Anyway** the first time, and macOS asks
  for its permissions again after each update.
- macOS 26 or later on Apple silicon only.
- Compatibility with every app is not verified. Of the cloud providers, only iFLYTEK and Deepgram were tested online, with
  synthesized speech; the others were tested against recorded request shapes. Screenshot capture has not yet been checked by a
  person on more than one Mac and display setup.
- Interface languages: English and Simplified Chinese.

### If you used a development build

- The internal identifiers changed from the old name to Cadenza (Bundle ID `local.cadenza.app`, Keychain service and support
  folder `Cadenza`). The first launch moves your settings, models and saved keys across; macOS may ask once to read the old
  keys, and the permissions must be granted again.

[Unreleased]: https://github.com/DragonKingIO/Cadenza-voice/compare/v1.2.1...HEAD
[1.2.1]: https://github.com/DragonKingIO/Cadenza-voice/compare/v1.2.0...v1.2.1
[1.2.0]: https://github.com/DragonKingIO/Cadenza-voice/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/DragonKingIO/Cadenza-voice/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/DragonKingIO/Cadenza-voice/releases/tag/v1.0.0
