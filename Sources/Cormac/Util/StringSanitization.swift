import Foundation

extension String {
    /// Sanitize a terminal-originated string for use in AppKit text measurement
    /// paths (`NSWindow.title`, `NSTextField.stringValue`, etc.). AppKit's
    /// `NSStringMeasurementCache` hashes the string via Swift's UTF16 bridge,
    /// which fatal-errors on C0/C1 control chars, unpaired surrogates, and
    /// Unicode non-characters. Returns a string that is safe to hand to AppKit
    /// and readable for a user.
    ///
    /// Rules:
    /// - C0 controls (0x00–0x1F) except TAB, DEL (0x7F), C1 controls
    ///   (0x80–0x9F) are dropped.
    /// - Unpaired surrogates (0xD800–0xDFFF) are dropped (defensive — they
    ///   cannot appear in a valid `Unicode.Scalar`).
    /// - Non-characters (U+FDD0..U+FDEF, U+xxFFFE, U+xxFFFF) are dropped.
    /// - `U+FFFD REPLACEMENT CHARACTER` is dropped — the app sees these when
    ///   Ghostty hands us malformed UTF-8, and rendering them as black
    ///   diamonds is worse than omitting them.
    /// - Truncates to `maxScalars` to bound the measurement-cache cost.
    static func sanitizedForAppKit(_ raw: String, maxScalars: Int = 256) -> String {
        var out = String.UnicodeScalarView()
        out.reserveCapacity(Swift.min(raw.unicodeScalars.count, maxScalars))
        var count = 0
        for scalar in raw.unicodeScalars {
            if count >= maxScalars { break }
            let v = scalar.value
            if v == 0x09 {
                out.append(scalar)
                count += 1
                continue
            }
            if v < 0x20 || v == 0x7F { continue }
            if v >= 0x80 && v <= 0x9F { continue }
            if v >= 0xD800 && v <= 0xDFFF { continue }
            if v == 0xFFFD { continue }
            if v >= 0xFDD0 && v <= 0xFDEF { continue }
            if (v & 0xFFFF) == 0xFFFE || (v & 0xFFFF) == 0xFFFF { continue }
            out.append(scalar)
            count += 1
        }
        return String(out)
    }

    /// Return `true` when `raw` contains enough garbage to justify rejecting
    /// the title outright (callers fall back to the previous title). A raw
    /// title qualifies as "mostly garbage" if more than `threshold` of its
    /// scalars are replacement characters or controls that the sanitizer
    /// would strip. Empty strings are treated as garbage.
    static func isMostlyGarbage(_ raw: String, threshold: Double = 0.3) -> Bool {
        guard !raw.isEmpty else { return true }
        var bad = 0
        var total = 0
        for scalar in raw.unicodeScalars {
            total += 1
            let v = scalar.value
            if v == 0x09 { continue }
            if v < 0x20 || v == 0x7F { bad += 1; continue }
            if v >= 0x80 && v <= 0x9F { bad += 1; continue }
            if v == 0xFFFD { bad += 1; continue }
            if v >= 0xFDD0 && v <= 0xFDEF { bad += 1; continue }
            if (v & 0xFFFF) == 0xFFFE || (v & 0xFFFF) == 0xFFFF { bad += 1 }
        }
        return Double(bad) / Double(total) > threshold
    }
}
