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
    @State private var input = "#336699"

    private let examples = ["#336699", "#FF000080", "rgb(51, 102, 153)", "hsl(210, 50%, 40%)", "hsv(210, 66.7%, 60%)"]

    private func evaluate() -> (color: ColorValue?, error: String?) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, nil) }
        do {
            return (try ColorToolsLogic.parse(trimmed), nil)
        } catch {
            return (nil, error.localizedDescription)
        }
    }

    var body: some View {
        let result = evaluate()
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            HStack(spacing: Theme.Spacing.small) {
                LineInput("颜色", text: $input, placeholder: "#HEX、rgb()/rgba()、hsl()/hsla() 或 hsv()")
                ColorPicker("取色", selection: pickerSelection(result.color))
                    .labelsHidden()
                    .help("打开取色器")
            }
            ExampleChips(examples: examples) { input = $0 }
            ToolSplit {
                Panel("预览") {
                    ZStack {
                        Checkerboard()
                        if let color = result.color { Self.swiftUIColor(color) }
                    }
                    .frame(minHeight: 160)
                }
                ResultPanel(
                    title: "各格式写法",
                    items: result.color.map(Self.items) ?? [],
                    labelWidth: 100,
                    emptyText: "输入颜色后显示各种写法",
                    emptyImage: "paintpalette",
                    error: result.error
                )
            }
        }
    }

    private static func items(for color: ColorValue) -> [ResultItem] {
        let text = ColorToolsLogic.describe(color)
        return [
            ResultItem("HEX", text.hex),
            ResultItem("HEX（含透明）", text.hexWithAlpha),
            ResultItem("RGB", text.rgb),
            ResultItem("RGBA", text.rgba),
            ResultItem("HSL", text.hsl),
            ResultItem("HSV", text.hsv),
            ResultItem("CMYK", text.cmyk),
        ]
    }

    private static func swiftUIColor(_ color: ColorValue) -> Color {
        Color(.sRGB, red: color.red / 255, green: color.green / 255, blue: color.blue / 255, opacity: color.alpha)
    }

    /// 取色器改动写回输入框，保持输入框是唯一的数据来源。
    private func pickerSelection(_ color: ColorValue?) -> Binding<Color> {
        Binding(
            get: { color.map(Self.swiftUIColor) ?? .black },
            set: { picked in
                guard let srgb = NSColor(picked).usingColorSpace(.sRGB) else { return }
                func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
                let rgb = String(format: "#%02X%02X%02X", byte(srgb.redComponent), byte(srgb.greenComponent), byte(srgb.blueComponent))
                input = srgb.alphaComponent < 1 ? rgb + String(format: "%02X", byte(srgb.alphaComponent)) : rgb
            }
        )
    }
}

/// 透明度底纹。
private struct Checkerboard: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 10
            for row in 0..<Int((size.height / cell).rounded(.up)) {
                for column in 0..<Int((size.width / cell).rounded(.up)) where (row + column).isMultiple(of: 2) {
                    let rect = CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
                    context.fill(Path(rect), with: .color(.gray.opacity(0.18)))
                }
            }
        }
    }
}
