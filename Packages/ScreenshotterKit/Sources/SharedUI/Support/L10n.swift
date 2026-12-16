import Foundation

/// Looks up a localized string in the SharedUI string catalog.
///
/// Keys are the English source strings. Strings containing format specifiers (`%@`, `%lld`) are formatted by callers
/// with `String(format:)` so that the catalog keys stay stable.
@inline(__always)
func L(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: .module)
}

/// Localized, formatted string (`String(format:)` applied to the localized template).
func LF(_ key: String.LocalizationValue, _ arguments: CVarArg...) -> String {
    String(format: String(localized: key, bundle: .module), locale: Locale.current, arguments: arguments)
}
