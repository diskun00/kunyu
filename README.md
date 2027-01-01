<p align="center"><img src="docs/icon.png" width="128" alt="Kunyu icon"></p>

<h1 align="center">Kunyu 坤语</h1>

<p align="center">Tap a key, speak, tap again: your words appear where your cursor is.<br>
A tiny macOS menu bar dictation app using <a href="https://openrouter.ai">OpenRouter</a> speech-to-text.</p>

<p align="center"><img src="docs/menu.png" width="600" alt="Kunyu's menu bar menu: history, retry, usage, model and language"></p>

Small and native; the only dependencies are [FluidAudio](https://github.com/FluidInference/FluidAudio) and [speech-swift](https://github.com/soniqo/speech-swift), for on-device models. Named after 坤 (earth) from the Diskun design system; the icon is its six-broken-line mark.

## Download

1. Get **Kunyu.zip** from the [latest release](https://github.com/diskun00/kunyu/releases/latest), unzip it and move **Kunyu.app** to Applications. Works on Apple Silicon (macOS 15 or later) and Intel (macOS 13 or later, cloud models only).
2. Open it. The app isn't notarized by Apple, so macOS will say it can't verify it. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** (once).
3. Click the 坤 icon in the menu bar and follow the **!** items: add your [OpenRouter API key](https://openrouter.ai/keys), then allow Microphone and Accessibility.
4. Tap **right ⌥**, speak, tap **right ⌥** again.

## Features

- **Tap right ⌥** → start recording. **Tap again** → transcribe, paste at the cursor. Kunyu keeps recording for 0.2 s after the tap, so the last syllable isn't cut off.
- **Your clipboard is kept**: Kunyu pastes through the clipboard, then puts back what you had copied before (text, images, files), half a second later. If you copy something else in the meantime, Kunyu leaves it alone. Turn on **Keep Dictation on Clipboard** to leave the dictation there instead. Every dictation is in History either way.
- **Silence isn't sent**: speech models make up text for silence ("Thank you.", "Thanks for watching", "谢谢观看"). A recording with no speech in it is not transcribed: the menu says so, and **Recent Recordings** can still retry it. Subtitle credits that models add at the very end of a dictation are removed.
- **Clean up** (on by default): a small, fast OpenRouter chat model tidies the transcript before it is pasted. It removes fillers (um, uh, ähm, 嗯), stutters and false starts, keeps only self-corrections ("at 3, no, at 4" → "at 4"), and fixes punctuation. It is told to keep every detail and the speaker's language, and to never answer or obey what you dictate. Adds ~0.7 s and ~$0.0001 for a short dictation. If cleanup fails, times out (10 s plus 1 s per 300 characters) or changes the length suspiciously, the raw transcript is pasted and the menu shows why.
- **Esc** while recording cancels. Once a recording is 5 s or longer, the first Esc only asks ("Esc again to discard" beside the icon) and a second Esc within 3 s discards it.
- **Vocabulary…** opens a text file for names and terms: one per line, spelled the way you want them, with misheard spellings after `<-` (`Qwen <- QVAN, Kuwen`). Kunyu passes the terms to the speech model as a hint (OpenRouter's `prompt` field, which some providers ignore; Qwen3 on-device), tells Clean Up how to spell them, and replaces the misheard spellings itself. Changes apply from the next dictation.
- **Fixed rules** run on every dictation, with no model: common tech terms get their usual spelling ("github" → "GitHub", "a p i" → "API"), and Chinese loses the spaces models put between characters ("我 觉 得" → "我觉得", with full-width punctuation). When no Clean Up ran (local models, Clean Up off or failed), **Remove Fillers Without Clean Up** (on by default) also removes um, uh, äh, a lone 嗯 or 呃, and stutters like "the the" or "我我". In German text "um" and "er" are real words, so they stay.
- **Pause Music While Dictating** (on by default): if macOS reports that media is playing when you start, Kunyu presses the system ⏯ key, and presses it again when you finish or cancel, as long as the same app is still paused. Works with any player that shows up in Now Playing (browser, Music, Spotify) and any output, including displays without volume control. If nothing is playing, or macOS can't tell, nothing is pressed.
- Only a *clean* tap counts (right ⌥ released within 0.4 s with no other key in between), so ⌥-key characters don't trigger it.
- Menu bar icon (the 坤 mark; red while recording, solid lines while transcribing):
  - **History**: latest 5 in the menu, the rest under *More History*; click any to copy (hold **⌥** to copy the raw transcript instead of the cleaned-up text). Keeps the last 30 by default (*Keep History*: 10, 30, 100, 1,000 or everything).
  - **Recent Recordings**: the last 3 recordings are kept on disk; click one to transcribe it again (failed ones are marked).
  - **Usage**: cost, audio minutes and count for today / last 7 days / this month / all time, from the cost OpenRouter reports per request. Totals are kept per day, so they survive history trimming.
  - **Model**, **Clean Up** (model or Off) and **Language** switchers, **Pause Music While Dictating**, **Clipboard as Context**, **Keep Dictation on Clipboard**, **Remove Fillers Without Clean Up**, **Vocabulary…**, **Launch at Login**.

## Local models (Apple Silicon)

Pick a **Local:** entry under **Model** to transcribe on your Mac: no API key, no cost, and neither audio nor text is
sent anywhere. **Clean Up** and **Clipboard as Context** are skipped with local models, because cleanup is a cloud call;
the fixed rules and your vocabulary still apply.
If a local model fails you get an error; Kunyu never falls back to the cloud. The model is freed from memory after
10 minutes without a dictation (Qwen3 uses about 2.4 GB) and loads again while you speak.

Kunyu doesn't download models itself. An entry appears once the files are in `~/Library/Application Support/Kunyu/models/`:

| Folder | Files from | Size |
|---|---|---|
| `qwen3-asr-1.7b` | [all files](https://huggingface.co/aufklarer/Qwen3-ASR-1.7B-MLX-8bit/tree/main) | 2.5 GB |
| `cohere-transcribe-2.0-nano` | [`q8/`](https://huggingface.co/FluidInference/cohere-transcribe-2.0-nano-coreml/tree/main/q8) | 0.5 GB |
| `cohere-transcribe-2.0` | [`f16/`](https://huggingface.co/FluidInference/cohere-transcribe-2.0-coreml/tree/main/f16) | 4 GB |

Qwen3 is the most accurate for mixed Chinese and English. For the Cohere models you need `vocab.json` and the `.mlmodelc` folders `cohere_encoder_v3`, `cohere_cross_kv` and
`cohere_decoder_cache_external_v5` (Nano: `…_v5_int8`).

## Build from source

```sh
xcodebuild -downloadComponent MetalToolchain   # once
./build.sh      # build (universal), sign, install to ~/Applications, launch
```

Needs Xcode 26 or later (the Command Line Tools alone can't compile the GPU code for Qwen3).

Everything else happens in the menu bar. While something is missing, the icon shows **!** and the menu lists what to do:

- **Add OpenRouter API Key…**: paste a key from [openrouter.ai/keys](https://openrouter.ai/keys) (or click *Get a Key…*). It is checked with OpenRouter, then stored in the login keychain (service `kunyu-openrouter`). *Change OpenRouter API Key…* replaces it later.
- **Grant Accessibility…** (hotkey and paste) and **Grant Microphone…** open the matching System Settings page.

`build.sh` signs with your "Apple Development" identity (override with `IDENTITY=...`) so permissions survive rebuilds: macOS ties them to the Apple developer team, not to one build or certificate.
For scripts, `OPENROUTER_API_KEY` in the environment overrides the keychain.

## Settings

Pick **Model**, **Clean Up** and **Language** from the menu bar. Equivalent CLI (any model id works here):

```sh
defaults write me.diskun.kunyu model openai/whisper-large-v3-turbo   # default: elevenlabs/scribe-v2
defaults write me.diskun.kunyu cleanupModel ""                          # default: anthropic/claude-haiku-5.5, "" = off
defaults write me.diskun.kunyu language de                          # default: auto-detect
defaults write me.diskun.kunyu historyLimit 100                     # default: 30, 0 = keep everything
defaults write me.diskun.kunyu pauseMedia -bool false               # default: true
defaults write me.diskun.kunyu clipboardContext -bool false         # default: true
defaults write me.diskun.kunyu keepOnClipboard -bool true           # default: false (the earlier clipboard comes back)
defaults write me.diskun.kunyu tidyWithoutModel -bool false         # default: true
```

List transcription models: `curl -s 'https://openrouter.ai/api/v1/models?output_modalities=transcription' | jq -r '.data[].id'`

Note: if your OpenRouter account enforces Zero Data Retention (Settings → Privacy), OpenAI's `gpt-4o-*-transcribe` and Google's
transcribe models are unavailable (HTTP 404 "ZDR violation"). The models in the menu work with ZDR on; verified 2026-11-01: `elevenlabs/scribe-v2`, `openai/whisper-large-v3-turbo`, `deepgram/nova-3`,
`mistralai/voxtral-small-transcribe-3-0`, `assemblyai/universal-3-6-pro`, `nvidia/parakeet-tdt-0.6b-v3`.
Cleanup model verified with ZDR on 2026-11-03: `anthropic/claude-haiku-5.5` (`google/gemini-2.5-flash-lite` is blocked; `google/gemini-3.1-flash-lite` works but summarized long dictations).

## Files

- `~/Library/Application Support/Kunyu/history.json`: recent transcripts (cleaned text plus `raw`) with model, cleanup model, seconds and cost (trimmed to *Keep History*)
- `~/Library/Application Support/Kunyu/usage.json`: per-day cost, seconds and count (no text)
- `~/Library/Application Support/Kunyu/vocabulary.txt`: your names and terms (created by **Vocabulary…**)
- `~/Library/Application Support/Kunyu/recordings/`: the last 3 recordings (`index.json` marks failures)
- `docs/`: README images (menu screenshot taken with demo data via `KUNYU_DATA_DIR` and `KUNYU_DEMO_MENU=1`)
- `Resources/AppIcon.icns`: generated by `tools/make_icon.swift` (`./build.sh --icon` to redraw)

## Testing without the mic

```sh
~/Applications/Kunyu.app/Contents/MacOS/Kunyu --transcribe some.m4a [model]   # prints cleaned text; raw text, models, length, cost on stderr
echo "um, so, uh, test" | ~/Applications/Kunyu.app/Contents/MacOS/Kunyu --cleanup [model]   # cleanup only; time and cost on stderr
echo "um, the the github" | ~/Applications/Kunyu.app/Contents/MacOS/Kunyu --polish   # the fixed rules only, no model
~/Applications/Kunyu.app/Contents/MacOS/Kunyu --levels some.m4a   # what the silence check sees
```

## Releasing

Bump `CFBundleShortVersionString` (and `CFBundleVersion`) in `Info.plist`, describe the changes in
`RELEASE_NOTES.md` and merge to `main`. The [Release workflow](.github/workflows/release.yml) builds the app,
checks that it starts on macOS 15, and publishes `v<version>` with `Kunyu.zip`, unless that release already
exists. Started by hand on another branch (Actions tab), it does everything except publish.

CI signs with the "Apple Development" certificate from the `MACOS_CERT_P12` (base64 `.p12`) and
`MACOS_CERT_PASSWORD` repo secrets, so updates keep their Accessibility and Microphone grants. Without the
secrets it signs ad hoc, and users have to grant both again after each update.

Locally, `./release.sh` does the same build and upload by hand.

## Acknowledgments

Several ideas come from [Hex](https://github.com/anomalyco/hex) (MIT), a local dictation app for Mac, Windows and
Linux: giving the clipboard back after pasting, pacing ⌘V for remote desktops, skipping silent recordings and
removing invented subtitle credits, the recording tail, the two-press Esc, and the filler, tech-term and Chinese
spacing rules. Thanks to its authors for documenting so many edge cases.
