# MobileTranscribe

Flutter app for voice notes using **system** speech recognition (iOS Speech / Android SpeechRecognizer). Export Markdown with YAML frontmatter for **Obsidian**; sync via your own Git on desktop.

## Requirements

- Flutter SDK 3.3+
- Xcode (iOS) / Android Studio (Android)

## Setup

```bash
cd /path/to/MobileTranscribe
flutter pub get
flutter run
```

## Features

- Capture tab: dictation with partial results, locale from Settings (English default; Chinese when installed on device).
- Notes: list, edit body/tags/source, auto session date/time in export.
- Lexicon: manual terms, CSV import (`correct,wrong` or single column), import display names from Contacts.
- Export: share `.md` or save via system file picker.

## Permissions

Microphone and speech recognition are required for capture. Contacts is optional (lexicon import only).

## Desktop helper (optional)

See [tools/README.md](tools/README.md) for a small local summarizer script.
