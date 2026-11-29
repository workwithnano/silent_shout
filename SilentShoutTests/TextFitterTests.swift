import CoreGraphics
import Testing
import UIKit
@testable import SilentShout

@Suite("Text fitter")
struct TextFitterTests {
    static let fontNames = ShoutFont.allCases.map(\.fontName)

    // MARK: The rule, with a fake measurer

    @Test func triesMaxDownToMinByStep() {
        let sizes = TextFitter.shout.candidateSizes
        #expect(sizes.first == 360)
        #expect(sizes.last == 12)
        #expect(sizes.count == 175)
        #expect(zip(sizes, sizes.dropFirst()).allSatisfy { $0 - $1 == 2 })
    }

    @Test func stopsAtTheFirstSizeThatFits() {
        // Height grows linearly with size; 280 / 1.5 = 186.7, so 186 is the first even size that fits.
        let size = TextFitter.shout.fontSize { $0 * 1.5 }
        #expect(size == 186)
        // Exactly at the limit counts as fitting (<=).
        #expect(TextFitter.shout.fontSize { $0 == 150 ? 280 : 1000 } == 150)
    }

    @Test func floorsAtTheMinimumWhenNothingFits() {
        #expect(TextFitter.shout.fontSize { _ in .infinity } == 12)
        #expect(TextFitter.shout.fontSize { _ in 10_000 } == 12)
    }

    @Test func maxWhenEverythingFits() {
        #expect(TextFitter.shout.fontSize { _ in 0 } == 360)
        #expect(TextFitter.shout.fontSize { _ in 280 } == 360)
    }

    @Test func parametersAreUsed() {
        let fitter = TextFitter(boxWidth: 100, boxHeight: 50, maxSize: 40, minSize: 20, step: 5)
        #expect(fitter.candidateSizes == [40, 35, 30, 25, 20])
        #expect(fitter.fontSize { $0 * 2 } == 25)
        #expect(fitter.fontSize { _ in 51 } == 20)
    }

    // MARK: Real measurement, in the app's fonts

    @Test(arguments: fontNames)
    func emptyTextGetsTheMaximum(fontName: String) {
        #expect(TextFitter.shout.fontSize(for: "", fontName: fontName) == 360)
    }

    @Test(arguments: fontNames)
    func longerTextNeverGetsABiggerSize(fontName: String) {
        let message = "Happy birthday Grandma, we love you very much and we are sorry we missed the party, see you at the lake next summer with the whole family"
        var previous = CGFloat.infinity
        var text = ""
        for character in message {
            text.append(character)
            let size = TextFitter.shout.fontSize(for: text, fontName: fontName)
            #expect(size <= previous, "\"\(text)\" got \(size) after \(previous)")
            previous = size
        }
        #expect(previous < 90, "the whole message should be well below the maximum")
    }

    @Test(arguments: fontNames)
    func resultFitsAndTheNextSizeUpDoesNot(fontName: String) {
        for text in ["Hi", "Go team!", "Can you pick up milk on the way home", "Supercalifragilisticexpialidocious"] {
            let fitter = TextFitter.shout
            let size = fitter.fontSize(for: text, fontName: fontName)
            #expect(size > fitter.minSize, "\(text)")
            #expect(height(text, fontName, size, fitter) <= fitter.boxHeight, "\(text) at \(size)")
            if size < fitter.maxSize {
                #expect(height(text, fontName, size + fitter.step, fitter) > fitter.boxHeight, "\(text) at \(size + 2)")
            }
        }
    }

    @Test(arguments: fontNames)
    func aSingleLongWordShrinksAndBreaksInsideTheBox(fontName: String) {
        let word = "Antidisestablishmentarianism"
        let size = TextFitter.shout.fontSize(for: word, fontName: fontName)
        #expect(size < TextFitter.shout.fontSize(for: "Anti", fontName: fontName))
        #expect(size > TextFitter.shout.minSize)
        #expect(height(word, fontName, size, .shout) <= 280)
    }

    @Test(arguments: fontNames)
    func veryLongTextFloorsAtTheMinimum(fontName: String) {
        let text = String(repeating: "This message is far too long to fit. ", count: 60)
        #expect(TextFitter.shout.fontSize(for: text, fontName: fontName) == 12)
    }

    @Test func unknownFontFallsBackToTheSystemFont() {
        let size = TextFitter.shout.fontSize(for: "Hello", fontName: "NoSuchFont")
        #expect(size > 12 && size <= 360)
    }

    // MARK: The binary search is the rule

    /// Messages of every shape: short, long, one long word, emoji, several lines, punctuation,
    /// numbers, mixed scripts, and a deterministic spread of generated messages of every length.
    static var corpus: [String] {
        var texts = [
            "Hi", "Go", "!", "A", "OK", "Hi Mom!", "Over here!", "Gate B12", "See you at noon",
            "Happy birthday Sam! We are over here by the cake",
            "Can you pick up milk, eggs and bread on the way home?",
            "Antidisestablishmentarianism", "Supercalifragilisticexpialidocious",
            "Pneumonoultramicroscopicsilicovolcanoconiosis is a word",
            "🎉", "🎉🎂🎈", "Happy birthday 🎂🎉 from all of us 💛", "👋🏽 hello", "🇳🇿🇳🇿🇳🇿🇳🇿🇳🇿🇳🇿🇳🇿🇳🇿🇳🇿🇳🇿",
            "Line one\nLine two", "A\nB\nC\nD\nE\nF", "Welcome\nhome\nDad", "\n\nGap\n\n",
            "WE LOVE YOU", "we love you", "www.example.com/a-very-long-path/that-keeps-going",
            "1234567890 0987654321", "$$$ ??? !!! ...", "Café crème brûlée", "Ελπίδα", "日本語のテキスト", "שלום עולם",
            "   spaced   out   ", "a b c d e f g h i j k l m n o p q r s t u v w x y z",
            String(repeating: "Go team! ", count: 12),
            String(repeating: "x", count: 60), String(repeating: "W", count: 40),
            String(repeating: "This message is far too long to fit. ", count: 20),
        ]
        let words = ["a", "go", "the", "team", "over", "here", "birthday", "congratulations", "I", "we",
                     "love", "you", "airport", "pickup", "Mississippi", "extraordinarily", "OK", "🎉", "!", "12"]
        var seed: UInt64 = 0x5EED
        func next() -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int(seed >> 33)
        }
        for length in 1...60 {
            texts.append((0..<length).map { _ in words[next() % words.count] }.joined(separator: next() % 9 == 0 ? "\n" : " "))
        }
        return texts
    }

    /// The step-by-step search, as the original ran it: the reference the binary search must
    /// match exactly.
    private func linearFontSize(_ text: String, _ fontName: String, _ fitter: TextFitter) -> CGFloat {
        guard !text.isEmpty else { return fitter.maxSize }
        return fitter.fontSize { size in height(text, fontName, size, fitter) }
    }

    @Test(arguments: fontNames)
    func binarySearchGivesTheStepBySizeAnswer(fontName: String) {
        for text in Self.corpus {
            let expected = linearFontSize(text, fontName, .shout)
            #expect(TextFitter.shout.fontSize(for: text, fontName: fontName) == expected, "\"\(text)\" in \(fontName)")
        }
    }

    private func height(_ text: String, _ fontName: String, _ size: CGFloat, _ fitter: TextFitter) -> CGFloat {
        let font = UIFont(name: fontName, size: size) ?? .systemFont(ofSize: size)
        return TextFitter.wrappedHeight(of: text, font: font, width: fitter.boxWidth)
    }
}
