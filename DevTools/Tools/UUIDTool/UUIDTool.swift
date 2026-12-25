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

/// 可生成的标识符类型。
enum UUIDGenerateKind: String, CaseIterable, Identifiable {
    case uuidV1
    case uuidV3
    case uuidV4
    case uuidV5
    case ulid
    case nanoID
    case objectID

    var id: String { rawValue }

    var title: String {
        switch self {
        case .uuidV1: return "UUID v1"
        case .uuidV3: return "UUID v3 (MD5)"
        case .uuidV4: return "UUID v4"
        case .uuidV5: return "UUID v5 (SHA-1)"
        case .ulid: return "ULID"
        case .nanoID: return "Nano ID"
        case .objectID: return "MongoDB ObjectID"
        }
    }

    var isUUID: Bool {
        switch self {
        case .uuidV1, .uuidV3, .uuidV4, .uuidV5: return true
        default: return false
        }
    }
}

private struct UUIDNamespacePreset: Identifiable {
    let id: String
    let value: String
}

struct UUIDToolView: View {
    @State private var kind: UUIDGenerateKind = .uuidV4
    @State private var count = 1
    @State private var uppercase = false
    @State private var namespace = UUIDToolLogic.Namespace.dns
    @State private var name = ""
    @State private var generated = ""
    @State private var generateError: String?

    @State private var decodeInput = ""
    @State private var decoded: DecodedIdentifier?
    @State private var decodeError: String?

    private static let namespacePresets: [UUIDNamespacePreset] = [
        UUIDNamespacePreset(id: "DNS", value: UUIDToolLogic.Namespace.dns),
        UUIDNamespacePreset(id: "URL", value: UUIDToolLogic.Namespace.url),
        UUIDNamespacePreset(id: "OID", value: UUIDToolLogic.Namespace.oid),
        UUIDNamespacePreset(id: "X500", value: UUIDToolLogic.Namespace.x500),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            generateSection
            Divider()
            decodeSection
        }
    }

    // MARK: - 生成区

    private var generateSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ToolSectionTitle("Generate")

            HStack(spacing: 12) {
                Picker("Type", selection: $kind) {
                    ForEach(UUIDGenerateKind.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 220)

                Stepper("Count: \(count)", value: $count, in: 1...100)
                Toggle("Uppercase UUID", isOn: $uppercase)
                    .toggleStyle(.checkbox)
                    .disabled(!kind.isUUID)
            }

            if kind == .uuidV3 || kind == .uuidV5 {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        TextField("Namespace UUID", text: $namespace)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.body, design: .monospaced))
                        ForEach(Self.namespacePresets) { preset in
                            Button(preset.id) { namespace = preset.value }
                        }
                    }
                    TextField("Name", text: $name)
                        .textFieldStyle(.roundedBorder)
                }
            }

            if kind == .nanoID {
                Text("Nano ID 长度固定 21，使用 64 字符 URL 安全字母表。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Button("Generate") { generate() }
                Button("Clear") {
                    generated = ""
                    generateError = nil
                }
                Spacer()
                CopyButton(text: generated)
            }

            if let generateError {
                ErrorBanner(message: generateError)
            }
            OutputBox(text: generated, minHeight: 100, placeholder: "生成结果")
        }
    }

    private func generate() {
        generateError = nil
        let total = max(1, min(count, 100))
        do {
            var lines: [String] = []
            lines.reserveCapacity(total)
            for _ in 0..<total {
                let value: String
                switch kind {
                case .uuidV1:
                    value = try UUIDToolLogic.uuidV1()
                case .uuidV3:
                    value = try UUIDToolLogic.uuidV3(namespace: namespace, name: name)
                case .uuidV4:
                    value = UUIDToolLogic.uuidV4()
                case .uuidV5:
                    value = try UUIDToolLogic.uuidV5(namespace: namespace, name: name)
                case .ulid:
                    value = try UUIDToolLogic.ulid()
                case .nanoID:
                    value = try UUIDToolLogic.nanoID()
                case .objectID:
                    value = try UUIDToolLogic.objectID()
                }
                lines.append(kind.isUUID && uppercase ? value.uppercased() : value)
            }
            generated = lines.joined(separator: "\n")
        } catch {
            generated = ""
            generateError = error.localizedDescription
        }
    }

    // MARK: - 解码区

    private var decodeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ToolSectionTitle("Decode")

            HStack(spacing: 8) {
                TextField("输入 UUID、ULID 或 ObjectID", text: $decodeInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                PasteButton(text: $decodeInput)
                Button("Clear") { decodeInput = "" }
            }

            if let decodeError, !decodeInput.isEmpty {
                ErrorBanner(message: decodeError)
            } else if decodeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("自动识别 UUID v1/v3/v4/v5、ULID 与 MongoDB ObjectID。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let decoded {
                decodedFields(decoded)
            }
        }
        .onChange(of: decodeInput) { _, newValue in
            decode(newValue)
        }
    }

    @ViewBuilder
    private func decodedFields(_ identifier: DecodedIdentifier) -> some View {
        switch identifier {
        case .uuid(let uuid):
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                row("Type", "UUID v\(uuid.version)")
                row("Normalized", uuid.normalized)
                row("Raw", uuid.raw)
                row("Version", uuid.versionDescription)
                row("Variant", uuid.variant)
                if let milliseconds = uuid.timestampMilliseconds {
                    row("Timestamp (ms)", String(milliseconds))
                    row("Timestamp", formatTimestamp(uuid.timestamp))
                }
                if let clockSequence = uuid.clockSequence {
                    row("Clock sequence", String(clockSequence))
                }
                if let node = uuid.node {
                    row("Node", node)
                }
            }
            .textSelection(.enabled)
        case .ulid(let ulid):
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                row("Type", "ULID")
                row("Normalized", ulid.normalized)
                row("Timestamp (ms)", String(ulid.timestampMilliseconds))
                row("Timestamp", formatTimestamp(ulid.timestamp))
                row("Randomness", ulid.randomness)
                row("Random bytes (hex)", ulid.randomBytesHex)
            }
            .textSelection(.enabled)
        case .objectID(let objectID):
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                row("Type", "MongoDB ObjectID")
                row("Normalized", objectID.normalized)
                row("Timestamp (s)", String(objectID.timestampSeconds))
                row("Timestamp", formatTimestamp(objectID.timestamp))
                row("Random (hex)", objectID.randomHex)
                row("Counter", String(objectID.counter))
            }
            .textSelection(.enabled)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            Text(value)
                .font(.system(.body, design: .monospaced))
        }
    }

    private func formatTimestamp(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.ISO8601Format()
    }

    private func decode(_ input: String) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            decoded = nil
            decodeError = nil
            return
        }
        do {
            decoded = try UUIDToolLogic.decode(trimmed)
            decodeError = nil
        } catch {
            decoded = nil
            decodeError = error.localizedDescription
        }
    }
}
