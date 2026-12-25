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
    @State private var options = SVGToCSSOptions(
        encoding: .urlEncoded,
        includeBackgroundRepeat: true,
        includeBackgroundSize: true,
        selector: ""
    )

    var body: some View {
        TextConversionView(
            inputTitle: "SVG",
            inputPlaceholder: "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\"><path d=\"...\"/></svg>",
            outputTitle: "CSS",
            settings: options
        ) { input, options in
            try SVGToCSSLogic.convert(input, options: options)
        } options: {
            ModePicker("编码", selection: $options.encoding, options: SVGToCSSOptions.Encoding.allCases.map { ($0, $0.title) })
            Toggle("background-repeat", isOn: $options.includeBackgroundRepeat)
            Toggle("background-size", isOn: $options.includeBackgroundSize)
            OptionField("CSS 选择器") {
                TextField("可选，如 .icon", text: $options.selector)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
            }
        }
    }
}
