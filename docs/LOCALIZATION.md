# Localization

The app offers Dutch, English, French, German and Spanish. Settings → General
selects a language or follows macOS preferences. Unsupported system languages
fall back to English. A language change keeps the current map and saved data.
Native system dialogs may need an app restart to follow a manual override.

Canonical message keys and positional placeholders live in
`Sources/LegacyGPSReviverKit/Resources/LocalizationKeys.json`; each language has
a `Localizable.strings` catalog. Translate display strings, preserving every
`{0}`, `{1}`, etc. Source feature names, map names, files and device data stay
unchanged. Backend status and errors are translated when displayed, including
individual log lines. Protocol field names and JSON storage keys stay stable.

`L10n` resolves preferences and packaged resources. The build script copies the
SwiftPM resource bundle and localized location-permission descriptions inside
the app. Tests cover catalog completeness, placeholder integrity and language
fallback. `REVIVER_LOCALIZATION_CHECK=1` checks packaged resources without a
window, GPS access or location request; use a separate `REVIVER_STORE` directory.

Public screenshots use `/tmp/reviver-public-demo`, English and the Lisbon
fixture. `REVIVER_PUBLIC_DEMO=/path/compose.png` captures the real app and history;
`REVIVER_DEMO_FOREGROUND=1` is an explicit requirement, because MapKit needs the
normal app event loop and a visible window to render reliably. No desktop capture
is performed: screencapture targets only the dedicated demo window ID. The demo
requires actual local builds with Lisbon-only geometry and no GPS transfer state.
It never requests location or connects to GPS hardware. Run foreground capture
only after the user permits focus changes. Public assets retain map attribution.
