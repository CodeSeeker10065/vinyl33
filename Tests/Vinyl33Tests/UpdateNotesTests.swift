import Foundation
import Testing
@testable import Vinyl33

/// A release's notes as GitHub has them.
func releaseBody(_ version: String) throws -> String {
    let url = try #require(Bundle.module.url(forResource: "release-\(version)", withExtension: "md", subdirectory: "Fixtures"))
    return try String(contentsOf: url, encoding: .utf8)
}

// MARK: - What's in the notes

@Suite struct UpdateNotesTests {
    private func read(_ version: String) throws -> [UpdateNote] { UpdateNotes.read(try releaseBody(version)) }

    @Test func the116Notes() throws {
        #expect(try read("1.1.6") == [
            UpdateNote(title: "Album wall", line: "When nothing has been playing for a minute, a wall of covers fades in, its columns drifting slowly…"),
            UpdateNote(title: "A new shuffle", line: "Pressing SHUFFLE deals the records from the Up next crate onto the counter, turns them face down…"),
            UpdateNote(title: "Faster new order", line: "The app now picks up YouTube Music's shuffled queue the moment it arrives…"),
        ])
    }

    @Test func the117Notes() throws {
        // "Builds on Swift 6.2 (Xcode 26.3)." has no title and text of its own.
        #expect(try read("1.1.7") == [
            UpdateNote(title: "Update in place", line: "Clicking the Update pill or Vinyl 33⅓ → Check for Updates… now offers Install and Relaunch."),
        ])
    }

    @Test func the118NotesHaveNone() throws {
        #expect(try read("1.1.8").isEmpty)
    }

    @Test func the119Notes() throws {
        let notes = try read("1.1.9")
        #expect(notes.map(\.title) == ["Smooth Up next crate again", "Covers stay loaded"])
        #expect(notes[0].line == "The crate is drawn as two flat pictures over the spinning record…")
    }

    @Test func the1110Notes() throws {
        #expect(try read("1.1.10") == [
            UpdateNote(title: "See an update's progress",
                       line: "After Install and Relaunch, the Update pill fills as the new version downloads (Downloading 42%)…"),
            UpdateNote(title: "Export and import your shelf", line: "File → Export Shelf… saves the records you've kept…"),
            UpdateNote(title: "Your shelf is safer",
                       line: "If the shelf file is ever damaged, it's kept aside instead of being written over."),
            UpdateNote(title: "A heads-up when YouTube Music changes",
                       line: "If YouTube Music changes its page so that some controls can't be found…"),
            UpdateNote(title: "A clearer first launch", line: "The disk image window now shows the three steps."),
        ])
    }

    @Test(arguments: ["1.1.6", "1.1.7", "1.1.8", "1.1.9", "1.1.10"])
    func neverTheInstallParagraphsOrMarkdown(version: String) throws {
        for note in try read(version) {
            for text in [note.title, note.line] {
                for word in ["*", "`", "#", "](", "notarized", "Applications", ".dmg"] {
                    #expect(!text.contains(word), "\(text)")
                }
            }
            #expect(note.line.count <= UpdateNotes.longestLine && note.title.count <= UpdateNotes.longestTitle)
        }
    }

    // MARK: Nothing to read

    @Test func emptyOrOddBodiesGiveNothing() {
        for body in [nil, "", "   \n\n\t", "Bug fixes.", "- ", "-", "- **", "- ****", "- ****: text", "- **Title", "- **Title**",
                     "- **Title** text", "- **Title**:", "- **Title**: ", "- **Title**: ...", "- **!!**: text", "* plain item",
                     "**Title**: not in a list", "1. **Title**: numbered", "```\n- **Title**: in code\n```",
                     "<!-- - **Title**: in a comment -->", "<!--\n- **Title**: never closed", "- item\n  - **Title**: under another",
                     "\u{0}\u{1}\u{FFFD}", "- **\u{202E}\u{200B}**: \u{200B}"] {
            #expect(UpdateNotes.read(body).isEmpty, "\(body ?? "nil")")
        }
    }

    @Test func otherWaysToWriteTheSameList() {
        let wanted = [UpdateNote(title: "One", line: "First thing."), UpdateNote(title: "Two", line: "Second thing.")]
        #expect(UpdateNotes.read("- **One**: first thing.\n- **Two**: second thing.") == wanted)
        #expect(UpdateNotes.read("- **One**: first thing.\r\n- **Two**: second thing.\r\n") == wanted)
        #expect(UpdateNotes.read("* __One__ : first thing. More.\n+ **Two:** second\n  thing. And more.") == wanted)
        #expect(UpdateNotes.read("Intro\n\n- **One**: first thing.\nnot part of it\n\n- **Two**: second thing.\n\n  a paragraph") == wanted)
    }

    // MARK: Only ever plain text

    @Test func htmlLinksAndPicturesAreLeftOut() {
        func line(_ text: String) -> String? { UpdateNotes.read("- **Title**: \(text)").first?.line }
        #expect(line("see [the guide](https://evil.example/x) now.") == "See the guide now.")
        #expect(line("a [trick](javascript:alert(1)) here.") == "A trick here.")
        #expect(line("a ![shot](https://evil.example/x.png) picture.") == "A picture.")
        #expect(line("a [![badge](a.png)](https://evil.example) badge.") == "A badge.")
        #expect(line("by [name][ref] today.") == "By name today.")
        #expect(line("go to https://evil.example/a?b=c now.") == "Go to now.")
        #expect(line("go to <https://evil.example> now.") == "Go to now.")
        #expect(line("some <b>bold</b> and <a href=\"https://evil.example\">linked</a> words.") == "Some bold and linked words.")
        #expect(line("before <script>alert('x')</script> after.") == "Before after.")
        #expect(line("before <img src=x onerror=alert(1)> after.") == "Before after.")
        #expect(line("cut off <img src=x onerror=") == "Cut off")
        #expect(line("**bold**, *slanted*, `code`, ~~gone~~, _under_ and snake_case.") == "Bold, slanted, code, gone, under and snake_case.")
        #expect(line("escaped \\*stars\\* &amp; &lt;tags&gt;.") == "Escaped stars & <tags>.")
        #expect(line("fixed (#16, #17) and #21.") == "Fixed and.")
        #expect(UpdateNotes.read("- **[A link](https://evil.example)** (#3): text.").isEmpty)
        #expect(UpdateNotes.read("- **[A link](https://evil.example)**: text.").first?.title == "A link")
    }

    @Test func charactersThatHideOrTurnTextAreDropped() {
        let note = UpdateNotes.read("- **Safe\u{202E}evil\u{200B}**: a\u{0}b\u{2066}c\u{7}. Next.").first
        #expect(note == UpdateNote(title: "Safeevil", line: "A bc."))
        let piled = UpdateNotes.read("- **T**: z" + String(repeating: "\u{0301}", count: 1_000) + " end.").first
        #expect((piled?.line.unicodeScalars.count ?? 99) < 12)
        #expect(UpdateNotes.read("- **Café**: naïve crème. Next.").first == UpdateNote(title: "Café", line: "Naïve crème."))
    }

    // MARK: Short

    @Test func theFirstSentenceOnly() {
        #expect(UpdateNotes.firstSentence("Runs on Swift 6.2 now. And more.") == "Runs on Swift 6.2 now.")
        #expect(UpdateNotes.firstSentence("Says “Done.” Then stops.") == "Says “Done.”")
        #expect(UpdateNotes.firstSentence("Reads Installing… until it opens. Then plays.") == "Reads Installing… until it opens.")
        #expect(UpdateNotes.firstSentence("Any browser, e.g. Safari, works. Yes.") == "Any browser, e.g. Safari, works.")
        #expect(UpdateNotes.firstSentence("No stop at all") == "No stop at all")
        #expect(UpdateNotes.read("- **T**: macOS does it.").first?.line == "macOS does it.")
    }

    @Test func longLinesAreCutCleanly() {
        let words = UpdateNotes.cut(String(repeating: "word ", count: 60), 100)
        #expect(words.count <= 100 && words.hasSuffix("word…"))
        #expect(UpdateNotes.cut("abcdefghij", 5) == "abcd…")
        #expect(UpdateNotes.cut("one two (three four five)", 18) == "one two…")
        #expect(UpdateNotes.cut("short", 5) == "short")
    }

    /// (The limit is for one that never ends, not for how fast the machine is.)
    @Test(.timeLimit(.minutes(1))) func hugeBodiesStaySmallAndQuick() {
        let many = UpdateNotes.read((0..<50_000).map { "- **Feature \($0)**: does something." }.joined(separator: "\n"))
        #expect(many.count == UpdateNotes.most)
        for piece in ["<", "[", "(", "*", "![", "**a", "&", "\\", "(#1", "<script>", "[a](", "- **a**: b ", "\u{0301}", " ", "\n"] {
            let body = "- **Title**: " + String(repeating: piece, count: 200_000)
            for note in UpdateNotes.read(body) {
                #expect(note.line.count <= UpdateNotes.longestLine)
            }
        }
    }
}
