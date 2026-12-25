import SwiftUI

struct UnixTimeView: View {
    @State private var model = UnixTimeModel()
    @State private var showingSettings = false
    @State private var newTimezone = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            LineInput("时间", text: $model.input, placeholder: "时间戳、日期（如 2024-02-29 12:00:00）或算式")
            OptionBar {
                OptionField("输入格式") {
                    Picker("输入格式", selection: $model.format) {
                        ForEach(UnixInputFormat.allCases) { Text($0.title).tag($0) }
                    }
                }
                Button { model.setNow() } label: { Label("当前时间", systemImage: "clock") }
                    .keyboardShortcut("r")
                    .help("填入当前时间（⌘R）")
                Button { showingSettings.toggle() } label: { Label("自动识别", systemImage: "gearshape") }
                    .popover(isPresented: $showingSettings, arrowEdge: .bottom) {
                        UnixTimeSettingsView(model: model)
                    }
                HintText("支持 + - * / 运算，例如 1700000000 + 3600")
            }
            if let message = model.errorMessage { ErrorBanner(message: message) }
            ToolSplit {
                // 相对时间每秒刷新。
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    ResultPanel(
                        title: "结果",
                        items: model.result.map { items(of: $0, now: context.date) } ?? [],
                        labelWidth: 100,
                        emptyText: "输入时间后显示换算结果",
                        emptyImage: "clock"
                    )
                }
                VStack(spacing: Theme.Spacing.regular) {
                    ResultPanel(
                        title: "其他格式（本地时区）",
                        items: model.result.map(Self.otherFormats) ?? [],
                        labelWidth: 210,
                        emptyImage: "calendar"
                    )
                    timezonePanel
                }
            }
        }
        .onAppear { if model.input.isEmpty, model.result == nil { model.setNow() } }
    }

    private func items(of result: UnixTimeResult, now: Date) -> [ResultItem] {
        [
            ResultItem("Unix 时间戳", String(result.unixSeconds)),
            ResultItem("UTC", result.utc),
            ResultItem("本地", result.local),
            ResultItem("相对现在", UnixTimeParser.relativeString(from: result.date, to: now)),
            ResultItem("一年第几天", String(result.dayOfYear)),
            ResultItem("一年第几周", String(result.weekOfYear)),
            ResultItem("闰年", result.isLeapYear ? "是" : "否"),
        ]
    }

    private static func otherFormats(of result: UnixTimeResult) -> [ResultItem] {
        zip(UnixTimeParser.otherFormatStrings, result.otherFormats).map { ResultItem($0, $1) }
    }

    private var timezonePanel: some View {
        Panel("其他时区") {
            VStack(spacing: 0) {
                if model.timezones.isEmpty {
                    EmptyHint("从右上角添加时区，对照同一时刻", systemImage: "globe").frame(minHeight: 100)
                }
                ForEach(model.timezones, id: \.self) { identifier in
                    HStack(spacing: 0) {
                        ResultRow(label: identifier, value: displayString(for: identifier), labelWidth: 150)
                        Button { model.removeTimezone(identifier) } label: { Label("移除", systemImage: "minus.circle") }
                            .buttonStyle(.panel)
                            .labelStyle(.iconOnly)
                            .help("移除")
                    }
                }
            }
        } accessory: {
            Picker("添加时区", selection: $newTimezone) {
                Text("添加时区…").tag("")
                ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 150)
            .onChange(of: newTimezone) { _, identifier in
                guard !identifier.isEmpty else { return }
                model.addTimezone(identifier)
                newTimezone = ""
            }
        }
    }

    private func displayString(for identifier: String) -> String {
        UnixTimeParser.format(date: model.parsedDate ?? Date(), in: TimeZone(identifier: identifier) ?? .current)
    }
}

/// 自动识别设置。
struct UnixTimeSettingsView: View {
    @Bindable var model: UnixTimeModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            Toggle("数字落在此范围内时自动识别为秒级时间戳", isOn: $model.autoDetectEnabled)
                .toggleStyle(.checkbox)
            HStack(spacing: Theme.Spacing.small) {
                Text("从")
                TextField(UnixTimeModel.defaultStart, text: $model.autoDetectStart).frame(width: 130)
                Text("到")
                TextField(UnixTimeModel.defaultEnd, text: $model.autoDetectEnd).frame(width: 130)
                Button("恢复默认") { model.resetDetectDefaults() }
            }
            .textFieldStyle(.roundedBorder)
            HintText("默认范围：946684800（2000-01-01）～ 32503593600（2999-12-31）")
        }
        .padding(Theme.Spacing.page)
    }
}
