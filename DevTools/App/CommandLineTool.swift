import AppKit

/// 命令行入口：以 `devtools` 这个名字启动时不开窗口，直接转换内容，与界面共用同一份逻辑。
/// 只收录系统没有现成命令的转换；哈希、Base64、时间戳等用系统自带命令即可。
@MainActor
enum CommandLineTool {
    /// 命令行里的名字。应用自身的可执行文件叫 `DevTools`，靠大小写区分。
    static let name = "devtools"

    struct Result: Equatable {
        var output = Data()
        var error = ""
        /// 0 成功，1 内容有误，2 用法有误。
        var status: Int32 = 0
    }

    /// 执行一次命令。`standardInput` 只在没有给出文件和文字时读取；没有可读内容时返回 nil。
    static func run(_ arguments: [String], standardInput: () -> Data?) -> Result {
        do {
            guard let first = arguments.first, !["help", "--help", "-h"].contains(first) else {
                return Result(output: Data(help.utf8))
            }
            guard let command = commands.first(where: { $0.name == first }) else {
                throw UsageError("没有 \(first) 这个命令")
            }
            if arguments.contains("--help") || arguments.contains("-h") {
                return Result(output: Data((command.usage + "\n").utf8))
            }
            let request = try Request(arguments.dropFirst(), for: command, standardInput: standardInput)
            return Result(output: try command.convert(request))
        } catch let error as UsageError {
            return Result(error: "\(error.message)。运行 \(name) --help 查看用法。\n", status: 2)
        } catch {
            return Result(error: error.localizedDescription + "\n", status: 1)
        }
    }

    static func main() -> Never {
        let result = run(Array(CommandLine.arguments.dropFirst())) {
            isatty(STDIN_FILENO) == 1 ? nil : try? FileHandle.standardInput.readToEnd() ?? Data()
        }
        try? FileHandle.standardOutput.write(contentsOf: result.output)
        try? FileHandle.standardError.write(contentsOf: Data(result.error.utf8))
        exit(result.status)
    }

    // MARK: - 命令

    struct Command {
        let name: String
        let summary: String
        let options: [Option]
        let convert: @MainActor (Request) throws -> Data

        init(_ name: String, _ summary: String, options: [Option] = [], text convert: @escaping @MainActor (Request) throws -> String) {
            self.init(name, summary, options: options, data: { Data((try convert($0) + "\n").utf8) })
        }

        init(_ name: String, _ summary: String, options: [Option] = [], data convert: @escaping @MainActor (Request) throws -> Data) {
            self.name = name
            self.summary = summary
            self.options = options
            self.convert = convert
        }

        var usage: String {
            let head = "  " + name.padding(toLength: 17, withPad: " ", startingAt: 0) + summary
            return ([head] + options.map { "      \($0.flag)\($0.value.map { " <\($0)>" } ?? "")  \($0.summary)" }).joined(separator: "\n")
        }
    }

    struct Option {
        let flag: String
        /// 值的说明；开关没有值。
        var value: String?
        let summary: String
    }

    static let commands: [Command] = [
        formatter("html", "HTML", HTMLLogic.beautify, HTMLLogic.minify),
        formatter("css", "CSS", CSSLogic.beautify, CSSLogic.minify),
        formatter("scss", "SCSS", SCSSLogic.beautify, SCSSLogic.minify),
        formatter("less", "LESS", LESSLogic.beautify, LESSLogic.minify),
        formatter("js", "JavaScript", JSLogic.beautify, JSLogic.minify),
        formatter("erb", "ERB", ERBLogic.beautify, ERBLogic.minify),
        formatter("xml", "XML", XMLLogic.beautify, XMLLogic.minify),
        formatter("sql", "SQL", SQLLogic.beautify, SQLLogic.minify),
        Command("html2jsx", "HTML 转 JSX", options: [indent]) {
            try HTMLToJSXLogic.convert($0.text, options: HTMLToJSXOptions(indent: $0.indentation().unit))
        },
        Command("svg2css", "SVG 转 CSS background-image") { try SVGToCSSLogic.convert($0.text) },
        Command("json2php", "JSON 转 PHP 数组") { try JSON2PHPLogic.convert($0.text) },
        Command("php2json", "PHP 数组转 JSON") { try PHP2JSONLogic.convert($0.text) },
        Command("php-serialize", "JSON 转 PHP serialize 字符串") { try PHPSerializerLogic.serialize($0.text) },
        Command("php-unserialize", "PHP serialize 字符串转 JSON") { try PHPUnserializerLogic.convert($0.text) },
        Command("json2csv", "JSON 转 CSV", options: [delimiter]) {
            try JSON2CSVLogic.convert($0.text, delimiter: $0.separator)
        },
        Command("csv2json", "CSV 转 JSON，首行为表头", options: [
            delimiter, Option(flag: "--infer-types", summary: "把数字、true、false 转成对应类型，默认全部是字符串"),
        ]) {
            try CSV2JSONLogic.convert(
                $0.text, options: .init(delimiter: $0.separator, inferTypes: $0.has("--infer-types")))
        },
        Command("json2yaml", "JSON 转 YAML") { try JSONToYAMLLogic.convert($0.text) },
        Command("yaml2json", "YAML 转 JSON") { try YAMLToJSONLogic.convert($0.text) },
        Command("json2code", "由 JSON 生成类型定义", options: [
            language(QuickTypeLanguage.self), Option(flag: "--name", value: "名称", summary: "根类型名，默认 Root"),
        ]) {
            try QuickTypeLogic.convert(
                $0.text, language: $0.choice("--lang", default: .typescript), rootName: $0["--name"] ?? "Root")
        },
        Command("curl2code", "cURL 命令转请求代码", options: [language(CurlTargetLanguage.self)]) {
            try CurlToCodeLogic.convert($0.text, to: $0.choice("--lang", default: .swift))
        },
        Command("jwt", "解码 JWT，不校验签名") { try decodeJWT($0.text) },
        Command("cron", "列出 Cron 表达式接下来的触发时间（本机时区）", options: [
            Option(flag: "--count", value: "次数", summary: "1～100，默认 5"),
        ], text: nextOccurrences),
        Command("qrcode", "生成二维码 PNG", options: [
            Option(flag: "--output", value: "文件", summary: "必填，已存在时覆盖"),
            Option(flag: "--size", value: "像素", summary: "64～4096，默认 512"),
        ], data: writeQRCode),
    ]

    private static let indent = Option(flag: "--indent", value: "2|4|tab", summary: "缩进，默认 2")
    private static let delimiter = Option(flag: "--delimiter", value: "字符", summary: "分隔符，默认逗号；制表符写 tab")

    private static func language<T: CaseIterable & RawRepresentable>(_ type: T.Type) -> Option where T.RawValue == String {
        let names = T.allCases.map(\.rawValue)
        return Option(flag: "--lang", value: names.joined(separator: "|"), summary: "默认 \(names[0])")
    }

    private static func formatter(
        _ name: String, _ title: String,
        _ beautify: @escaping (String, FormatterOptions) throws -> String,
        _ minify: @escaping (String) throws -> String
    ) -> Command {
        Command(name, "美化 \(title)", options: [indent, Option(flag: "--minify", summary: "改为压缩")]) {
            let indentation = try $0.indentation()
            return $0.has("--minify") ? try minify($0.text) : try beautify($0.text, FormatterOptions(indent: indentation))
        }
    }

    private static func decodeJWT(_ token: String) throws -> String {
        let decoded = try JWTLogic.decode(token)
        return try DeepStack.run {
            var members = [
                JSONMember(key: "header", value: try JSONDocument.parse(decoded.headerJSON, duplicateKeys: .keepAll)),
                JSONMember(key: "payload", value: try JSONDocument.parse(decoded.payloadJSON, duplicateKeys: .keepAll)),
            ]
            let claims = decoded.claims
            for (key, time) in [("issuedAt", claims.iatISO8601), ("notBefore", claims.nbfISO8601), ("expiresAt", claims.expISO8601)] {
                if let time { members.append(JSONMember(key: key, value: .string(time))) }
            }
            if claims.exp != nil { members.append(JSONMember(key: "expired", value: .bool(claims.isExpired))) }
            return JSONDocument.serialize(.object(members))
        }
    }

    private static func nextOccurrences(_ request: Request) throws -> String {
        let count = try request.number("--count", in: 1...100, default: 5)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss ZZZZZ"
        let dates = try CronParserLogic.nextOccurrences(
            request.text, from: Date(), count: count, calendar: Calendar(identifier: .gregorian))
        guard !dates.isEmpty else { throw ContentError(errorDescription: "这个表达式不会触发") }
        return dates.map(formatter.string).joined(separator: "\n")
    }

    private static func writeQRCode(_ request: Request) throws -> Data {
        guard let path = request["--output"] else { throw UsageError("缺少 --output") }
        let size = try request.number("--size", in: Int(QRCodeLogic.minSize)...Int(QRCodeLogic.maxSize), default: 512)
        // 从管道读入时末尾的换行不是内容
        let text = request.text.hasSuffix("\n") ? String(request.text.dropLast()) : request.text
        let image = try QRCodeLogic.generateCGImage(text, options: QRCodeOptions(size: CGFloat(size)))
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw ContentError(errorDescription: "无法生成 PNG")
        }
        try png.write(to: URL(fileURLWithPath: path), options: .atomic)
        return Data((path + "\n").utf8)
    }

    // MARK: - 参数

    struct UsageError: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    private struct ContentError: LocalizedError {
        let errorDescription: String?
    }

    /// 一次命令的输入内容与选项。
    struct Request {
        let text: String
        private var values: [String: String] = [:]

        init(_ arguments: ArraySlice<String>, for command: Command, standardInput: () -> Data?) throws {
            var path: String?
            var literal: String?
            var rest = arguments
            while let argument = rest.popFirst() {
                func value() throws -> String {
                    guard let value = rest.popFirst() else { throw UsageError("\(argument) 后面缺少值") }
                    return value
                }
                if argument == "--text" {
                    literal = try value()
                } else if let option = command.options.first(where: { $0.flag == argument }) {
                    values[argument] = option.value == nil ? "" : try value()
                } else if argument.hasPrefix("-"), argument != "-" {
                    throw UsageError("\(command.name) 不支持 \(argument)")
                } else if path == nil {
                    path = argument
                } else {
                    throw UsageError("一次只能处理一个文件，多出了 \(argument)")
                }
            }
            if let literal {
                guard path == nil else { throw UsageError("文件和 --text 只能给一个") }
                text = literal
                return
            }
            let data: Data
            if let path, path != "-" {
                guard let contents = FileManager.default.contents(atPath: path) else {
                    throw UsageError("读不到文件 \(path)；要直接传内容请用 --text")
                }
                data = contents
            } else if let input = standardInput() {
                data = input
            } else {
                throw UsageError("没有输入内容")
            }
            guard let decoded = String(strictUTF8: data) else { throw ContentError(errorDescription: "输入不是 UTF-8 文本") }
            text = decoded
        }

        subscript(flag: String) -> String? { values[flag] }

        func has(_ flag: String) -> Bool { values[flag] != nil }

        func choice<T: CaseIterable & RawRepresentable>(_ flag: String, default fallback: T) throws -> T where T.RawValue == String {
            guard let raw = values[flag] else { return fallback }
            guard let value = T(rawValue: raw) else {
                throw UsageError("\(flag) 只能是 \(T.allCases.map(\.rawValue).joined(separator: "、"))")
            }
            return value
        }

        func number(_ flag: String, in range: ClosedRange<Int>, default fallback: Int) throws -> Int {
            guard let raw = values[flag] else { return fallback }
            guard let value = Int(raw), range.contains(value) else {
                throw UsageError("\(flag) 只能是 \(range.lowerBound)～\(range.upperBound) 的整数")
            }
            return value
        }

        func indentation() throws -> FormatterIndent {
            switch values["--indent"] {
            case nil, "2": return .twoSpaces
            case "4": return .fourSpaces
            case "tab": return .tab
            default: throw UsageError("--indent 只能是 2、4、tab")
            }
        }

        var separator: String {
            let raw = values["--delimiter"] ?? ","
            return raw == "tab" ? "\t" : raw
        }
    }

    // MARK: - 帮助

    static var help: String {
        """
        用法：\(name) <命令> [文件] [选项]

        内容来自文件、标准输入或 --text '内容'；结果写到标准输出，错误写到标准错误。
        退出码：0 成功，1 内容有误，2 用法有误。

        \(commands.map(\.usage).joined(separator: "\n"))

        """
    }
}
