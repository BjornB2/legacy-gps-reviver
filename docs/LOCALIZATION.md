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

Public screenshots must use `/tmp/reviver-public-demo`, English and the Lisbon
fixture. The offscreen `REVIVER_PUBLIC_DEMO` render does not activate or order
windows and cannot read the normal app store. Its MapKit/SwiftUI bitmap output
currently has missing layer-backed content and **is not suitable for publication**.
No screenshot from that render is committed. A reliable background compositor
capture remains necessary before adding public app images.
