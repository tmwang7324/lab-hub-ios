// What the what-happened form sends as a Failed event's note (ticket #30). The note is the person's own
// words, so it is kept word for word; the only rule is that a note with nothing in it is no note.

import Foundation

public enum WhatHappenedNote {
    /// `nil` when `text` is empty or only whitespace; otherwise `text` unchanged.
    public static func normalized(_ text: String) -> String? {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }
}
