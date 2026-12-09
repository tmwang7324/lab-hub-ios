import Testing
@testable import LabHubCore

// Ticket #30: what the what-happened form sends as the Failed event's note. Placeholder text only.

@Suite("WhatHappenedNote")
struct WhatHappenedNoteTests {
    @Test("an empty or whitespace-only note is no note")
    func emptyIsNil() {
        #expect(WhatHappenedNote.normalized("") == nil)
        #expect(WhatHappenedNote.normalized("   \n\t ") == nil)
    }

    @Test("a note is sent word for word, with its own spacing and line breaks")
    func keptWordForWord() {
        let text = "Example one.\n  Example two."
        #expect(WhatHappenedNote.normalized(text) == text)
    }
}
