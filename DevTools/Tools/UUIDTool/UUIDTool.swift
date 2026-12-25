import SwiftUI

enum UUIDTool {
    static let tool = Tool(
        id: "uuidtool",
        name: "UUID/ULID 生成/解码",
        subtitle: "生成 UUID、ULID、Nano ID、ObjectID 并解码",
        icon: "number.circle",
        category: .generator,
        keywords: ["UUID", "ULID", "Nano ID", "ObjectID"]
    ) {
        UUIDToolView()
    }
}

private struct UUIDNamespacePreset: Identifiable {
    let id: String
    let value: String
}

struct UUIDToolView: View {
    @State private var isDecoding = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            ModePicker("操作", selection: $isDecoding, options: [(false, "生成"), (true, "解析")])
            // 两页都保留，切换时不丢内容。
            ZStack(alignment: .top) {
                UUIDGenerator().opacity(isDecoding ? 0 : 1).disabled(isDecoding).accessibilityHidden(isDecoding)
                UUIDDecoder().opacity(isDecoding ? 1 : 0).disabled(!isDecoding).accessibilityHidden(!isDecoding)
            }
        }
    }
}

private struct UUIDGenerator: View {
    private struct Request: Equatable {
        var kind = UUIDGenerateKind.uuidV4
        var count = 1
        var uppercase = false
        var namespace = UUIDToolLogic.Namespace.dns
        var name = ""

        var isNameBased: Bool { kind == .uuidV3 || kind == .uuidV5 }
    }

    private static let namespaces: [(value: String, title: String)] = [
        (UUIDToolLogic.Namespace.dns, "DNS"),
        (UUIDToolLogic.Namespace.url, "URL"),
        (UUIDToolLogic.Namespace.oid, "OID"),
        (UUIDToolLogic.Namespace.x500, "X500"),
    ]

    @State private var request = Request()
    @State private var output = ""
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            OptionBar {
                OptionField("类型") {
                    Picker("类型", selection: $request.kind) {
                        ForEach(UUIDGenerateKind.allCases) { Text($0.title).tag($0) }
                    }
                }
                NumberField("数量", value: $request.count, range: UUIDToolLogic.batchCountRange)
                if request.kind.isUUID { Toggle("大写", isOn: $request.uppercase) }
                Button { generate() } label: { Label("重新生成", systemImage: "arrow.clockwise") }
                    .keyboardShortcut("r")
                    .help("重新生成（⌘R）")
                if request.kind == .nanoID { HintText("长度固定 21，使用 64 字符 URL 安全字母表") }
            }
            if request.isNameBased {
                LineInput("名称", text: $request.name, placeholder: "example.com")
                HStack(spacing: Theme.Spacing.small) {
                    LineInput("命名空间", text: $request.namespace, placeholder: "UUID", isPrimary: false)
                    ForEach(Self.namespaces, id: \.title) { preset in
                        Button(preset.title) { request.namespace = preset.value }
                    }
                }
            }
            CodeOutput("结果", text: output, error: errorMessage)
        }
        .onAppear { if output.isEmpty { generate() } }
        .onChange(of: request) { generate() }
    }

    private func generate() {
        do {
            output = try UUIDToolLogic.generate(
                request.kind,
                count: request.count,
                uppercase: request.uppercase,
                namespace: request.namespace,
                name: request.name
            )
            .joined(separator: "\n")
            errorMessage = nil
        } catch {
            output = ""
            errorMessage = error.localizedDescription
        }
    }
}

private struct UUIDDecoder: View {
    @State private var input = ""

    private func evaluate() -> (items: [ResultItem], error: String?) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], nil) }
        do {
            return (Self.items(of: try UUIDToolLogic.decode(trimmed)), nil)
        } catch {
            return ([], error.localizedDescription)
        }
    }

    var body: some View {
        let result = evaluate()
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            LineInput("标识符", text: $input, placeholder: "UUID、ULID 或 ObjectID")
            ResultPanel(
                title: "解析结果",
                items: result.items,
                emptyText: "自动识别 UUID、ULID 与 MongoDB ObjectID",
                emptyImage: "number.square",
                error: result.error
            )
        }
    }

    private static func items(of identifier: DecodedIdentifier) -> [ResultItem] {
        switch identifier {
        case .uuid(let uuid):
            var items = [
                ResultItem("类型", "UUID v\(uuid.version)"),
                ResultItem("标准写法", uuid.normalized),
                ResultItem("十六进制", uuid.raw),
                ResultItem("版本说明", uuid.versionDescription),
                ResultItem("变体", uuid.variant),
            ]
            if let milliseconds = uuid.timestampMilliseconds {
                items.append(ResultItem("时间戳（毫秒）", String(milliseconds)))
                items.append(ResultItem("时间", uuid.timestamp?.ISO8601Format() ?? ""))
            }
            if let clockSequence = uuid.clockSequence { items.append(ResultItem("时钟序列", String(clockSequence))) }
            if let node = uuid.node { items.append(ResultItem("节点", node)) }
            return items
        case .ulid(let ulid):
            return [
                ResultItem("类型", "ULID"),
                ResultItem("标准写法", ulid.normalized),
                ResultItem("时间戳（毫秒）", String(ulid.timestampMilliseconds)),
                ResultItem("时间", ulid.timestamp.ISO8601Format()),
                ResultItem("随机部分", ulid.randomness),
                ResultItem("随机字节", ulid.randomBytesHex),
            ]
        case .objectID(let objectID):
            return [
                ResultItem("类型", "MongoDB ObjectID"),
                ResultItem("标准写法", objectID.normalized),
                ResultItem("时间戳（秒）", String(objectID.timestampSeconds)),
                ResultItem("时间", objectID.timestamp.ISO8601Format()),
                ResultItem("随机值", objectID.randomHex),
                ResultItem("计数器", String(objectID.counter)),
            ]
        }
    }
}
