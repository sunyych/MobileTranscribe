# System Transcription Research

Date: 2026-05-06

## Goal

Build an all-day transcription mode that:

- Runs against a chosen microphone when the platform exposes input routing.
- Saves durable transcript text throughout the day.
- Groups transcript content by time.
- Lets users add recognition languages.
- Uses the newest system speech recognition APIs instead of a bundled ASR model when possible.

## Current App State

- Flutter app currently uses `speech_to_text` for desktop/web-style system recognition.
- iOS and Android capture currently route through local Whisper/Sherpa because `speech_to_text` is aimed at shorter recognition sessions.
- `record` 6.2.0 already supports listing input devices and passing an `InputDevice` in `RecordConfig`, so microphone selection is practical for audio streams we own.

## Findings

### Flutter `speech_to_text`

The plugin README says its target use cases are commands and short phrases, not continuous spoken conversation. It supports locale selection via `locales()` and `listen(localeId: ...)`, but it wraps older platform recognizers and does not expose the newest Apple `SpeechAnalyzer` pipeline.

Source: https://pub.dev/packages/speech_to_text

### Apple Platforms

The newest Apple direction is the Speech framework's iOS/macOS 26 API family:

- `SpeechAnalyzer` analyzes an async sequence of `AnalyzerInput` audio buffers.
- `SpeechTranscriber` exposes progressive/time-indexed transcription presets.
- `DictationTranscriber` exposes long-dictation presets.
- `AssetInventory` manages downloadable/reserved speech assets per locale.
- `LocaleDependentSpeechModule` exposes supported and installed locales.

Local SDK verification: Xcode 26.4.1 includes these APIs with `@available(macOS 26.0, iOS 26.0, visionOS 26.0, tvOS 26.0, *)`.

Primary docs:

- https://developer.apple.com/documentation/speech/speechanalyzer
- https://developer.apple.com/documentation/speech/speechtranscriber
- https://developer.apple.com/documentation/speech/dictationtranscriber
- https://developer.apple.com/documentation/speech/assetinventory

Recommended Apple implementation:

1. Add a Swift MethodChannel/EventChannel bridge for iOS and macOS 26+.
2. Use `AVAudioEngine` to capture from the selected/default input.
3. Feed `AVAudioPCMBuffer` values to `SpeechAnalyzer` as `AnalyzerInput`.
4. Use `SpeechTranscriber(locale:preset: .timeIndexedProgressiveTranscription)` for transcript content with time ranges.
5. Use `AssetInventory.status` and `assetInstallationRequest` to install missing language assets before starting.
6. Fall back to the existing recognizer path on older OS versions.

Important limitation: arbitrary microphone selection is strongest on macOS. On iOS, the app can prefer available audio routes such as built-in/Bluetooth, but routing is constrained by `AVAudioSession` and connected hardware.

### Android

Android's system API remains `SpeechRecognizer` plus `RecognizerIntent`. Newer platform support includes segmented sessions and listener callbacks for partial/final/segment results, but the recognizer still depends on installed services and device behavior.

Primary docs:

- https://developer.android.com/reference/android/speech/SpeechRecognizer
- https://developer.android.com/reference/android/speech/RecognitionListener
- https://developer.android.com/reference/android/speech/RecognizerIntent

Recommended Android implementation:

1. Add a Kotlin MethodChannel/EventChannel bridge.
2. Start `SpeechRecognizer` with `RecognizerIntent.ACTION_RECOGNIZE_SPEECH`.
3. Set language with `RecognizerIntent.EXTRA_LANGUAGE`.
4. Request partial results and segmented sessions on API levels that support them.
5. Restart sessions defensively when the recognizer stops or errors.
6. Use Android foreground service behavior for long-running microphone work.

Important limitation: `SpeechRecognizer` does not provide the same direct raw-audio/microphone routing control as `record`. If strict microphone choice is required, the app must own capture with `AudioRecord`, then use a recognizer that accepts injected audio. Android's public system recognizer support for injected audio is not uniformly available across devices/services.

### `record` Microphone Selection

`record` exposes `listInputDevices()` and `RecordConfig.device`. The package notes device selection support varies by platform. This is still useful because it lets this app remember a preferred mic and apply it to owned capture streams.

Source: https://pub.dev/packages/record

## Implemented Groundwork

- Added microphone preference storage and Settings UI.
- Added all-day capture mode.
- Added time-bucketed transcript formatting with `yyyy-MM-dd HH:00` headings and per-segment timestamps.
- Added automatic note creation/update for all-day sessions.

## Next Native Step

Build a `SystemContinuousTranscriber` platform bridge:

- Dart interface: `isSupported`, `locales`, `start(localeId, inputDeviceId)`, event stream, `stop`.
- Apple implementation: `SpeechAnalyzer`/`SpeechTranscriber` on iOS/macOS 26+.
- Android implementation: `SpeechRecognizer` segmented session plus foreground service.
- Fallback: current Flutter/plugin path on unsupported OS versions.
