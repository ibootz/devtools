import SwiftUI

enum SVGToCSSTool {
    static let tool = Tool(
        id: "svg2css",
        name: "SVG 转 CSS",
        subtitle: "将 SVG 转换为 CSS 代码",
        icon: "square.on.square",
        category: .converter,
        keywords: ["SVG", "CSS", "转换"]
    ) {
        SVGToCSSView()
    }
}

struct SVGToCSSView: View {
    @State private var encoding: SVGToCSSOptions.Encoding = .urlEncoded
    @State private var includeRepeat = true
    @State private var includeSize = true
    @State private var selector = ""

    private var options: SVGToCSSOptions {
        SVGToCSSOptions(
            encoding: encoding,
            includeBackgroundRepeat: includeRepeat,
            includeBackgroundSize: includeSize,
            selector: selector
        )
    }

    var body: some View {
        TextConversionView(
            inputTitle: "Input SVG",
            inputPlaceholder: "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\"><path d=\"...\"/></svg>",
            inputMinHeight: 180,
            outputTitle: "Output CSS",
            outputPlaceholder: "CSS 输出",
            outputMinHeight: 180
        ) { input in
            try SVGToCSSLogic.convert(input, options: options)
        } options: {
            HStack(spacing: 12) {
                Picker("编码", selection: $encoding) {
                    ForEach(SVGToCSSOptions.Encoding.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)

                Toggle("background-repeat", isOn: $includeRepeat)
                    .toggleStyle(.checkbox)
                Toggle("background-size", isOn: $includeSize)
                    .toggleStyle(.checkbox)
            }

            TextField("CSS 选择器（可选，如 .icon）", text: $selector)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
        }
    }
}
