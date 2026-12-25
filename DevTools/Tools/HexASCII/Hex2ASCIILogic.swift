import Foundation

enum Hex2ASCIIError: LocalizedError, Equatable {
    /// offset 按输入 Unicode 标量计（0 起）。
    case invalidCharacter(Character, offset: Int)
    case oddLength(Int)

    var errorDescription: String? {
        switch self {
        case .invalidCharacter(let character, let offset):
            return "偏移 \(offset) 处存在非十六进制字符：\(character)"
        case .oddLength(let count):
            return "十六进制数字个数为奇数（\(count) 个），无法按字节解析"
        }
    }
}

/// 纯函数：十六进制字符串 → 文本。
///
/// 输入支持空格、制表符、换行、逗号分隔以及 `0x` / `0X` 前缀；这些分隔与前缀会被忽略。
/// 字节优先按 UTF-8 解码；若不是合法 UTF-8，则按 Latin-1 逐字节映射，保证不崩溃、不丢字节。
enum Hex2ASCIILogic {

    /// 解析输入为字节数组。非十六进制字符抛 `.invalidCharacter`，十六进制数字总数为奇数抛 `.oddLength`。
    static func parseHexBytes(_ input: String) throws -> [UInt8] {
        let scalars = Array(input.unicodeScalars)
        var digits: [UInt8] = []
        digits.reserveCapacity(scalars.count)

        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]

            if scalar == "," || scalar.properties.isWhitespace {
                index += 1
                continue
            }
            if scalar == "0", index + 1 < scalars.count,
               (scalars[index + 1] == "x" || scalars[index + 1] == "X") {
                index += 2
                continue
            }
            guard let nibble = hexNibble(scalar) else {
                throw Hex2ASCIIError.invalidCharacter(Character(scalar), offset: index)
            }
            digits.append(nibble)
            index += 1
        }

        guard digits.count % 2 == 0 else {
            throw Hex2ASCIIError.oddLength(digits.count)
        }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(digits.count / 2)
        var i = 0
        while i < digits.count {
            bytes.append((digits[i] << 4) | digits[i + 1])
            i += 2
        }
        return bytes
    }

    /// 十六进制字符串 → 文本。
    static func decode(_ input: String) throws -> String {
        let bytes = try parseHexBytes(input)
        if bytes.isEmpty { return "" }
        if let text = String(bytes: bytes, encoding: .utf8) {
            return text
        }
        // 非合法 UTF-8：按 Latin-1 映射到 Unicode 标量
        var fallback = ""
        for byte in bytes {
            fallback.unicodeScalars.append(Unicode.Scalar(byte))
        }
        return fallback
    }

    private static func hexNibble(_ scalar: Unicode.Scalar) -> UInt8? {
        switch scalar.value {
        case 0x30...0x39: return UInt8(scalar.value - 0x30)
        case 0x41...0x46: return UInt8(scalar.value - 0x41 + 10)
        case 0x61...0x66: return UInt8(scalar.value - 0x61 + 10)
        default: return nil
        }
    }
}
