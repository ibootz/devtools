import XCTest
@testable import DevTools

final class RandomStringGeneratorTests: XCTestCase {

    func testDefaultOptionsDeterministic() throws {
        let options = RandomStringOptions(
            length: 16,
            count: 1,
            categories: [.uppercase, .lowercase, .digits],
            seed: 42
        )
        let result = try RandomStringGeneratorLogic.generate(options)
        XCTAssertEqual(result.strings, ["2ymsNdWn7ocZ8y7U"])
        XCTAssertEqual(result.poolSize, 62)
        XCTAssertEqual(result.entropyBits, 16 * log2(62), accuracy: 1e-9)
        XCTAssertEqual(result.strings[0].count, 16)
        XCTAssertTrue(result.strings[0].allSatisfy { $0.isUppercase || $0.isLowercase || $0.isNumber })
    }

    func testSeededDeterminism() throws {
        var options1 = RandomStringOptions()
        options1.length = 8
        options1.count = 3
        options1.seed = 1
        let result1 = try RandomStringGeneratorLogic.generate(options1)
        XCTAssertEqual(result1.strings, ["ygXXhpXz", "xkqQDzLi", "vsKXZreI"])
        XCTAssertEqual(try RandomStringGeneratorLogic.generate(options1).strings, result1.strings)
        XCTAssertEqual(result1.poolSize, 62)
        XCTAssertEqual(result1.entropyBits, 8 * log2(62), accuracy: 1e-9)

        var options2 = options1
        options2.seed = 2
        let result2 = try RandomStringGeneratorLogic.generate(options2)
        XCTAssertEqual(result2.strings, ["rGrYanCL", "enU9N0Hx", "Y15kTtFz"])
        XCTAssertNotEqual(result1.strings, result2.strings)
    }

    func testInvalidLengthAndCount() {
        var options = RandomStringOptions()
        options.seed = 1
        options.length = 0
        XCTAssertThrowsError(try RandomStringGeneratorLogic.generate(options)) { error in
            XCTAssertEqual(error as? RandomStringGeneratorError, .invalidLength(length: 0))
            XCTAssertTrue(error.localizedDescription.contains("长度 0"))
        }

        options.length = 257
        XCTAssertThrowsError(try RandomStringGeneratorLogic.generate(options)) { error in
            XCTAssertEqual(error as? RandomStringGeneratorError, .invalidLength(length: 257))
        }

        options.length = 16
        options.count = 0
        XCTAssertThrowsError(try RandomStringGeneratorLogic.generate(options)) { error in
            XCTAssertEqual(error as? RandomStringGeneratorError, .invalidCount(count: 0))
            XCTAssertTrue(error.localizedDescription.contains("数量 0"))
        }

        options.count = 1001
        XCTAssertThrowsError(try RandomStringGeneratorLogic.generate(options)) { error in
            XCTAssertEqual(error as? RandomStringGeneratorError, .invalidCount(count: 1001))
        }
    }

    func testCustomCharactersAndEmptyPool() throws {
        var options = RandomStringOptions()
        options.seed = 3
        options.categories = []
        XCTAssertThrowsError(try RandomStringGeneratorLogic.generate(options)) { error in
            XCTAssertEqual(error as? RandomStringGeneratorError, .noCharacterPool)
        }

        options.includeCustomCharacters = true
        options.customCharacters = ""
        XCTAssertThrowsError(try RandomStringGeneratorLogic.generate(options)) { error in
            XCTAssertEqual(error as? RandomStringGeneratorError, .customCharactersEmpty)
        }

        options.customCharacters = "AABBC"
        options.length = 6
        options.count = 2
        let result = try RandomStringGeneratorLogic.generate(options)
        XCTAssertEqual(result.strings, ["ACAABA", "AABBBB"])
        XCTAssertEqual(result.poolSize, 3)
        XCTAssertEqual(result.entropyBits, 6 * log2(3), accuracy: 1e-9)
        XCTAssertTrue(result.strings.allSatisfy { $0.allSatisfy { "ABC".contains($0) } })
    }

    func testExcludeConfusingCharacters() throws {
        var digits = RandomStringOptions()
        digits.length = 16
        digits.count = 1
        digits.categories = [.digits]
        digits.excludeConfusingCharacters = true
        digits.seed = 42
        let digitResult = try RandomStringGeneratorLogic.generate(digits)
        XCTAssertEqual(digitResult.poolSize, 8)
        XCTAssertEqual(digitResult.strings, ["4466978954678878"])
        XCTAssertEqual(digitResult.entropyBits, 16 * log2(8), accuracy: 1e-9)
        XCTAssertTrue(digitResult.strings[0].allSatisfy { "23456789".contains($0) })

        var all = RandomStringOptions()
        all.length = 20
        all.count = 3
        all.categories = Set(RandomCharacterCategory.allCases)
        all.excludeConfusingCharacters = true
        all.seed = 7
        let result = try RandomStringGeneratorLogic.generate(all)
        XCTAssertEqual(result.strings, [
            "AJa2kK%R/L(2iq2}RtaU",
            "#)?9<]y&<J<=zuM.7>=n",
            "P]77J:=#5NK)gvEj$96p",
        ])
        XCTAssertEqual(result.poolSize, 83) // 大写 24 + 小写 24 + 数字 8 + 符号 27
        XCTAssertEqual(result.entropyBits, 20 * log2(83), accuracy: 1e-9)
        let confusing = Set("0Oo1lI|")
        XCTAssertTrue(result.strings.allSatisfy { $0.allSatisfy { !confusing.contains($0) } })

        XCTAssertEqual(String(RandomStringGeneratorLogic.sanitize("AABBC", excludeConfusing: false)), "ABC")
        XCTAssertEqual(String(RandomStringGeneratorLogic.sanitize("0Oo1lI|AB", excludeConfusing: true)), "AB")
        XCTAssertEqual(RandomCharacterCategory.symbols.characters.count, 28)
        XCTAssertEqual(
            RandomStringGeneratorLogic.sanitize(RandomCharacterCategory.symbols.characters, excludeConfusing: true).count,
            27
        )
    }

    func testRequireAtLeastOnePerCategory() throws {
        var options = RandomStringOptions()
        options.length = 4
        options.count = 5
        options.categories = Set(RandomCharacterCategory.allCases)
        options.requireAtLeastOnePerCategory = true
        options.seed = 1
        let result = try RandomStringGeneratorLogic.generate(options)
        XCTAssertEqual(result.strings, ["T*0t", "yL@0", "l^I5", "I6b*", "H-6q"])
        let symbolCharacters = RandomCharacterCategory.symbols.characters
        for string in result.strings {
            XCTAssertEqual(string.count, 4)
            XCTAssertTrue(string.contains { $0.isUppercase })
            XCTAssertTrue(string.contains { $0.isLowercase })
            XCTAssertTrue(string.contains { $0.isNumber })
            XCTAssertTrue(string.contains { symbolCharacters.contains($0) })
        }

        var loop = RandomStringOptions()
        loop.length = 6
        loop.count = 1
        loop.categories = Set(RandomCharacterCategory.allCases)
        loop.requireAtLeastOnePerCategory = true
        for seed in UInt64(0)..<20 {
            loop.seed = seed
            let string = try RandomStringGeneratorLogic.generate(loop).strings[0]
            XCTAssertEqual(string.count, 6)
            XCTAssertTrue(string.contains { $0.isUppercase }, "seed \(seed) 缺少大写字母")
            XCTAssertTrue(string.contains { $0.isLowercase }, "seed \(seed) 缺少小写字母")
            XCTAssertTrue(string.contains { $0.isNumber }, "seed \(seed) 缺少数字")
            XCTAssertTrue(string.contains { symbolCharacters.contains($0) }, "seed \(seed) 缺少符号")
        }

        options.length = 3
        XCTAssertThrowsError(try RandomStringGeneratorLogic.generate(options)) { error in
            XCTAssertEqual(error as? RandomStringGeneratorError, .lengthTooShort(length: 3, minimum: 4))
            XCTAssertTrue(error.localizedDescription.contains("至少需要 4"))
        }

        // 自定义字符池也作为一个类别参与「每类至少一个」
        var custom = RandomStringOptions()
        custom.length = 2
        custom.count = 1
        custom.categories = [.digits]
        custom.includeCustomCharacters = true
        custom.customCharacters = "XY"
        custom.requireAtLeastOnePerCategory = true
        custom.seed = 4
        XCTAssertEqual(try RandomStringGeneratorLogic.generate(custom).strings, ["8X"])
    }

    func testEntropyConstantsAndFilteredCustomPool() {
        XCTAssertEqual(RandomStringGeneratorLogic.entropyBits(length: 16, poolSize: 62), 16 * log2(62), accuracy: 1e-12)
        XCTAssertEqual(RandomStringGeneratorLogic.entropyBits(length: 8, poolSize: 2), 8, accuracy: 1e-12)
        XCTAssertEqual(RandomStringGeneratorLogic.entropyBits(length: 10, poolSize: 1), 0)
        XCTAssertEqual(RandomStringGeneratorLogic.entropyBits(length: 0, poolSize: 62), 0)
        XCTAssertEqual(RandomStringGeneratorLogic.minLength, 1)
        XCTAssertEqual(RandomStringGeneratorLogic.maxLength, 256)
        XCTAssertEqual(RandomStringGeneratorLogic.minCount, 1)
        XCTAssertEqual(RandomStringGeneratorLogic.maxCount, 1000)

        // 空字符池 + 自定义字符全是易混淆字符（被排除后池为空）→ noCharacterPool
        var options = RandomStringOptions()
        options.seed = 1
        options.categories = []
        options.includeCustomCharacters = true
        options.customCharacters = "0Oo1lI|"
        options.excludeConfusingCharacters = true
        XCTAssertThrowsError(try RandomStringGeneratorLogic.generate(options)) { error in
            XCTAssertEqual(error as? RandomStringGeneratorError, .noCharacterPool)
        }
    }

    func testSplitMix64ReferenceVector() {
        // 种子 1234567 的公开参考序列
        var rng = RandomStringRNG(seed: 1_234_567)
        let expected: [UInt64] = [
            6_457_827_717_110_365_317, 3_203_168_211_198_807_973, 9_817_491_932_198_370_423,
            4_593_380_528_125_082_431, 16_408_922_859_458_223_821,
        ]
        XCTAssertEqual((0..<5).map { _ in rng.next() }, expected)
    }
}
