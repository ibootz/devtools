import SwiftUI

enum ColorToolsTool {
    static let tool = Tool(
        id: "colortools",
        name: "颜色转换器",
        subtitle: "在 HEX、RGB、HSL、HSV、CMYK 之间转换颜色",
        icon: "paintpalette",
        category: .inspector,
        keywords: ["Color", "HEX", "RGB", "HSL", "颜色"]
    ) {
        ColorToolsView()
    }
}

struct ColorToolsView: View {
    @State private var input: String = ""

    private let examples = ["#336699", "#FF000080", "rgb(51, 102, 153)", "hsl(210, 50%, 40%)", "hsv(210, 66.7%, 60%)"]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ToolSectionTitle("Color Input")
            TextField("输入 #HEX、rgb()/rgba()、hsl()/hsla() 或 hsv()", text: $input)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Clear") { input = "" }
                Spacer()
                CopyButton(text: input, title: "Copy input")
            }
            HStack(spacing: 8) {
                Text("示例：")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(examples, id: \.self) { example in
                    Button(example) { input = example }
                        .font(.system(.caption, design: .monospaced))
                }
            }

            if let message = errorMessage {
                ErrorBanner(message: message)
            }

            if let color = parsedColor {
                colorSwatch(color)
                descriptionsSection(ColorToolsLogic.describe(color))
            }
        }
    }

    // MARK: - 计算结果

    private var parseResult: Result<ColorValue, ColorToolsError>? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        do {
            return .success(try ColorToolsLogic.parse(trimmed))
        } catch let error as ColorToolsError {
            return .failure(error)
        } catch {
            return .failure(.invalidValue(error.localizedDescription))
        }
    }

    private var parsedColor: ColorValue? {
        if case .success(let value)? = parseResult { return value }
        return nil
    }

    private var errorMessage: String? {
        if case .failure(let error)? = parseResult {
            return error.errorDescription ?? "颜色解析失败"
        }
        return nil
    }

    // MARK: - 输出区

    private func colorSwatch(_ color: ColorValue) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 6)
                .fill(
                    Color(
                        red: color.red / 255,
                        green: color.green / 255,
                        blue: color.blue / 255,
                        opacity: color.alpha
                    )
                )
                .frame(width: 96, height: 44)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.35)))
            Text("Preview")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func descriptionsSection(_ descriptions: ColorDescriptions) -> some View {
        let rows: [(String, String)] = [
            ("HEX", descriptions.hex),
            ("HEX (alpha)", descriptions.hexWithAlpha),
            ("RGB", descriptions.rgb),
            ("RGBA", descriptions.rgba),
            ("HSL", descriptions.hsl),
            ("HSV", descriptions.hsv),
            ("CMYK", descriptions.cmyk),
        ]
        return VStack(alignment: .leading, spacing: 10) {
            ToolSectionTitle("Conversions")
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                ForEach(Array(rows.enumerated()), id: \.offset) { item in
                    let row = item.element
                    GridRow(alignment: .firstTextBaseline) {
                        Text(row.0)
                            .foregroundStyle(.secondary)
                            .gridColumnAlignment(.trailing)
                        Text(row.1)
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                        CopyButton(text: row.1, title: "Copy")
                    }
                }
            }
        }
    }
}
