import XCTest
@testable import DevTools

final class LoremIpsumTests: XCTestCase {

    func testSeededWordsWithAndWithoutPrefix() throws {
        let withPrefix = try LoremIpsumLogic.words(count: 10, seed: 123, startWithLoremIpsum: true)
        XCTAssertEqual(withPrefix, [
            "Lorem", "ipsum", "dolor", "sit", "amet",
            "eget", "arcu", "nam", "arcu", "accumsan",
        ])
        // 相同 seed 必须完全复现
        XCTAssertEqual(try LoremIpsumLogic.words(count: 10, seed: 123, startWithLoremIpsum: true), withPrefix)

        let plain = try LoremIpsumLogic.words(count: 10, seed: 123, startWithLoremIpsum: false)
        XCTAssertEqual(plain, [
            "eget", "arcu", "nam", "arcu", "accumsan",
            "ultrices", "felis", "feugiat", "consectetur", "at",
        ])
        XCTAssertNotEqual(plain, withPrefix)
        XCTAssertEqual(String(withPrefix.prefix(5).joined(separator: " ")), "Lorem ipsum dolor sit amet")
    }

    func testWordsPrefixTruncationAndBank() throws {
        XCTAssertEqual(try LoremIpsumLogic.words(count: 3, seed: 1, startWithLoremIpsum: true), ["Lorem", "ipsum", "dolor"])
        XCTAssertEqual(try LoremIpsumLogic.words(count: 5, seed: 1, startWithLoremIpsum: true), LoremIpsumLogic.openingWords)

        let bank = Set(LoremIpsumLogic.latinWords)
        XCTAssertEqual(LoremIpsumLogic.latinWords.count, bank.count, "内置词库不应有重复词")
        XCTAssertEqual(LoremIpsumLogic.latinWords.count, 121)
        XCTAssertTrue(bank.contains("lorem"))
        XCTAssertTrue(bank.contains("ipsum"))
        XCTAssertTrue(bank.contains("consectetur"))

        let random = try LoremIpsumLogic.words(count: 30, seed: 999, startWithLoremIpsum: false)
        XCTAssertEqual(random.count, 30)
        XCTAssertTrue(random.allSatisfy { bank.contains($0) })
        XCTAssertTrue(random.allSatisfy { $0 == $0.lowercased() })
    }

    func testSeededSentences() throws {
        let withPrefix = try LoremIpsumLogic.sentences(count: 2, seed: 7, startWithLoremIpsum: true)
        XCTAssertEqual(withPrefix, [
            "Lorem ipsum dolor sit amet, consectetur adipiscing elit.",
            "Consequat faucibus tempor sagittis integer quis cillum nostrud curabitur potenti.",
        ])
        XCTAssertEqual(withPrefix[0], LoremIpsumLogic.firstSentence)
        XCTAssertEqual(try LoremIpsumLogic.sentences(count: 2, seed: 7, startWithLoremIpsum: true), withPrefix)

        let plain = try LoremIpsumLogic.sentences(count: 2, seed: 7, startWithLoremIpsum: false)
        XCTAssertEqual(plain, [
            "Consequat faucibus tempor sagittis integer quis cillum nostrud curabitur potenti.",
            "Ea vitae risus adipiscing gravida mi sunt ultrices excepteur.",
        ])

        for sentence in plain + withPrefix {
            XCTAssertTrue(sentence.hasSuffix("."))
            XCTAssertEqual(String(sentence.prefix(1)), String(sentence.prefix(1)).uppercased())
            let wordCount = sentence.dropLast().split(separator: " ").count
            XCTAssertTrue((6...14).contains(wordCount), "句子词数越界：\(wordCount)")
        }

        let single = try LoremIpsumLogic.sentences(count: 1, seed: 5, startWithLoremIpsum: true)
        XCTAssertEqual(single, [LoremIpsumLogic.firstSentence])
    }

    func testParagraphs() throws {
        let paragraphs = try LoremIpsumLogic.paragraphs(count: 3, seed: 99, startWithLoremIpsum: true)
        XCTAssertEqual(paragraphs.count, 3)
        XCTAssertTrue(paragraphs[0].hasPrefix(LoremIpsumLogic.firstSentence + " "))
        XCTAssertEqual(try LoremIpsumLogic.paragraphs(count: 3, seed: 99, startWithLoremIpsum: true), paragraphs)

        // 第一段：1 句固定开头 + 3～5 句随机；其余每段 3～5 句
        let firstPeriods = paragraphs[0].filter { $0 == "." }.count
        XCTAssertTrue((4...6).contains(firstPeriods), "第一段句数越界：\(firstPeriods)")
        for paragraph in paragraphs.dropFirst() {
            let periods = paragraph.filter { $0 == "." }.count
            XCTAssertTrue((3...5).contains(periods), "段落句数越界：\(periods)")
        }

        let plain = try LoremIpsumLogic.paragraphs(count: 2, seed: 42, startWithLoremIpsum: false)
        XCTAssertEqual(plain.count, 2)
        XCTAssertEqual(try LoremIpsumLogic.paragraphs(count: 2, seed: 42, startWithLoremIpsum: false), plain)
    }

    func testEmailAndNameGeneration() throws {
        XCTAssertEqual(LoremIpsumLogic.email(seed: 5), "vero.cillum@mail.example.com")
        XCTAssertEqual(LoremIpsumLogic.name(seed: 5), "Vero Cillum")

        let emails = try LoremIpsumLogic.emails(count: 3, seed: 5)
        XCTAssertEqual(emails, [
            "vero.cillum@mail.example.com",
            "leo.aliqua@example.com",
            "leo.nostrud@example.com",
        ])
        let names = try LoremIpsumLogic.names(count: 3, seed: 5)
        XCTAssertEqual(names, [
            "Vero Cillum",
            "Clara Duis",
            "Aurelia Nulla",
        ])

        let generatedEmails = try LoremIpsumLogic.generate(
            LoremOptions(kind: .emails, count: 3, startWithLoremIpsum: false, seed: 5)
        )
        XCTAssertEqual(generatedEmails, emails.joined(separator: "\n"))

        let manyNames = try LoremIpsumLogic.names(count: 20, seed: 11)
        XCTAssertEqual(manyNames.count, 20)
        let firstSet = Set(LoremIpsumLogic.firstNames)
        let lastSet = Set(LoremIpsumLogic.lastNames)
        for name in manyNames {
            let parts = name.split(separator: " ").map(String.init)
            XCTAssertEqual(parts.count, 2)
            XCTAssertTrue(firstSet.contains(parts[0]))
            XCTAssertTrue(lastSet.contains(parts[1]))
        }
        for email in emails {
            XCTAssertTrue(email.contains("@"))
            let parts = email.split(separator: "@").map(String.init)
            XCTAssertEqual(parts.count, 2)
            XCTAssertTrue(LoremIpsumLogic.emailDomains.contains(parts[1]))
        }
    }

    func testGenerateMatchesUnitFunctions() throws {
        let words = try LoremIpsumLogic.generate(
            LoremOptions(kind: .words, count: 8, startWithLoremIpsum: false, seed: 123)
        )
        XCTAssertEqual(words, try LoremIpsumLogic.words(count: 8, seed: 123, startWithLoremIpsum: false).joined(separator: " "))

        let sentences = try LoremIpsumLogic.generate(
            LoremOptions(kind: .sentences, count: 2, startWithLoremIpsum: true, seed: 7)
        )
        XCTAssertEqual(sentences, try LoremIpsumLogic.sentences(count: 2, seed: 7, startWithLoremIpsum: true).joined(separator: " "))

        let names = try LoremIpsumLogic.generate(
            LoremOptions(kind: .names, count: 3, seed: 5)
        )
        XCTAssertEqual(names, try LoremIpsumLogic.names(count: 3, seed: 5).joined(separator: "\n"))

        let paragraphsOptions = LoremOptions(kind: .paragraphs, count: 3, startWithLoremIpsum: true, seed: 42)
        let output = try LoremIpsumLogic.generate(paragraphsOptions)
        XCTAssertTrue(output.hasPrefix(LoremIpsumLogic.openingPrefix))
        XCTAssertEqual(output.components(separatedBy: "\n\n").count, 3)
        XCTAssertEqual(try LoremIpsumLogic.generate(paragraphsOptions), output)
    }

    func testInvalidCountThrows() {
        for count in [0, -1, 1001, 5000] {
            XCTAssertThrowsError(try LoremIpsumLogic.words(count: count, seed: 1)) { error in
                guard case let LoremIpsumError.invalidCount(value, allowed) = error else {
                    return XCTFail("错误类型应为 LoremIpsumError.invalidCount，实际：\(error)")
                }
                XCTAssertEqual(value, count)
                XCTAssertEqual(allowed, 1...1000)
                XCTAssertTrue(error.localizedDescription.contains("数量 \(count)"))
            }
            XCTAssertThrowsError(try LoremIpsumLogic.sentences(count: count, seed: 1))
            XCTAssertThrowsError(try LoremIpsumLogic.paragraphs(count: count, seed: 1))
            XCTAssertThrowsError(try LoremIpsumLogic.emails(count: count, seed: 1))
            XCTAssertThrowsError(try LoremIpsumLogic.names(count: count, seed: 1))
            XCTAssertThrowsError(
                try LoremIpsumLogic.generate(LoremOptions(kind: .paragraphs, count: count, startWithLoremIpsum: true, seed: 1))
            )
        }
    }

    func testRNGIsDeterministic() {
        var a = LoremIpsumRNG(seed: 0)
        var b = LoremIpsumRNG(seed: 0)
        var c = LoremIpsumRNG(seed: 1)
        let seqA = (0..<5).map { _ in a.next() }
        let seqB = (0..<5).map { _ in b.next() }
        let seqC = (0..<5).map { _ in c.next() }
        XCTAssertEqual(seqA, seqB)
        XCTAssertNotEqual(seqA, seqC)
        XCTAssertEqual(seqA[0], 0xE220_A839_7B1D_CDAF)
    }

    /// 固定种子可复现，不传种子则每次重新取随机种子。
    func testOmittedSeedProducesDifferentOutput() throws {
        for kind in LoremUnit.allCases {
            let options = LoremOptions(kind: kind, count: 50, startWithLoremIpsum: false)
            XCTAssertNotEqual(try LoremIpsumLogic.generate(options), try LoremIpsumLogic.generate(options), kind.rawValue)
        }
    }
}
