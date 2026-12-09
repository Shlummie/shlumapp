import Testing
@testable import MathCore

@Suite struct AnswerParserTests {
    @Test(arguments: [
        ("1,692", 1692),
        ("1 692", 1692),
        ("01692", 1692),
        ("1692.0", 1692),
        (" 1692 ", 1692),
        ("+1692", 1692),
        ("1\u{00A0}692", 1692),
        ("١٦٩٢", 1692),
        ("675,072", 675072),
        ("1\u{2009}692", 1692),
    ])
    func parsesValidEnglishAnswers(text: String, expected: Int) {
        let result = AnswerParser.parse(text, culture: en)
        #expect(result.isValid, "\(result.error)")
        #expect(result.value == expected)
    }

    @Test(arguments: [
        ("16,92", AnswerParseError.badGrouping),
        ("1,6920", .badGrouping),
        ("12.5", .decimal),
        ("-5", .negative),
        ("\u{2212}5", .negative),
        ("abc", .notANumber),
        ("12a", .notANumber),
        ("", .empty),
        ("   ", .empty),
        ("1234567890123", .tooLong),
    ])
    func rejectsInvalidEnglishAnswers(text: String, error: AnswerParseError) {
        let result = AnswerParser.parse(text, culture: en)
        #expect(!result.isValid)
        #expect(result.error == error)
    }

    @Test func germanUsesDotForGroupsAndCommaForDecimals() {
        #expect(AnswerParser.parse("1.692", culture: .deDE) == .ok(1692))
        #expect(AnswerParser.parse("1,5", culture: .deDE).error == .decimal)
        #expect(AnswerParser.parse("1692,00", culture: .deDE) == .ok(1692))
    }

    @Test(arguments: [
        (NumberCulture.enIN, "9,98,001", 998_001),
        (NumberCulture.enIN, "998,001", 998_001),
        (NumberCulture.arSA, "998\u{066C}001", 998_001),
        (NumberCulture.frFR, "998\u{00A0}001", 998_001),
    ])
    func acceptsTheCulturesOwnGrouping(culture: NumberCulture, text: String, expected: Int) {
        #expect(AnswerParser.parse(text, culture: culture) == .ok(expected))
        let formatted = culture.n0(expected)
        #expect(AnswerParser.parse(formatted, culture: culture) == .ok(expected))
        for ch in formatted {
            #expect(AnswerParser.isInputChar(ch, culture: culture), "\(ch.unicodeScalars.map { String($0.value, radix: 16) })")
        }
    }

    @Test func indianGroupingStillRejectsMisplacedSeparators() {
        #expect(AnswerParser.parse("99,8001", culture: .enIN).error == .badGrouping)
    }

    @Test func indianFormatGroupsByTwoAfterTheFirstThree() {
        #expect(NumberCulture.enIN.n0(998_001) == "9,98,001")
        #expect(NumberCulture.enUS.n0(1_234_567) == "1,234,567")
        #expect(NumberCulture.enUS.n0(0) == "0")
    }
}

@Suite struct MistakeClassifierTests {
    static let p = Problem.multiply(47, 36)

    @Test(arguments: [
        (16920, ErrorKind.placeValue),
        (169, .other),
        (1629, .digitSwap),
        (1410, .missedPartial),
        (1792, .carry),
        (1697, .singleColumn),
        (1234, .other),
    ])
    func classifies47x36(given: Int, expected: ErrorKind) {
        #expect(Self.p.answer == 1692)
        #expect(MistakeClassifier.classify(Self.p, given: given) == expected)
    }

    @Test func placeValueIncludesAnswersThatAreTooSmall() {
        #expect(MistakeClassifier.classify(Problem.multiply(40, 70), given: 280) == .placeValue)
    }

    @Test(arguments: [0, 564])
    func wholeAnswerDifferenceIsNotAMissedPartial(given: Int) {
        // 47 × 6 has one row, 282: typing 0 or 564 is not "one missed part".
        #expect(MistakeClassifier.classify(Problem.multiply(47, 6), given: given) != .missedPartial)
    }
}
