import SwiftUI
import AppKit

struct UnixTimeView: View {
    @State private var model = UnixTimeModel()
    @State private var showingSettings = false
    @State private var timezoneSelection = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            inputSection

            if let message = model.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .font(.callout)
            }

            if let result = model.result {
                outputSection(result)
            }

            Divider()
            timezoneSection
        }
    }

    // MARK: - 输入区

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Input:")
                .font(.headline)
            TextField("输入 Unix 时间戳、ISO 8601 日期或算式", text: $model.input)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))

            HStack(spacing: 8) {
                Picker("输入格式", selection: $model.format) {
                    ForEach(UnixInputFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 300)

                Button("Clipboard") { model.readFromClipboard() }
                Button("Set input to current time") { model.setNow() }
                Button("Clear") { model.clear() }

                Spacer()

                Button {
                    showingSettings.toggle()
                } label: {
                    Image(systemName: "gearshape")
                }
                .help("自动识别设置")
                .popover(isPresented: $showingSettings, arrowEdge: .bottom) {
                    UnixTimeSettingsView(model: model)
                }
            }

            Text("Tips: Mathematical operators + - * / are supported")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 输出区

    private func outputSection(_ result: UnixTimeResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                row("UTC (ISO 8601):", result.utc)
                row("Local:", result.local)
                GridRow(alignment: .firstTextBaseline) {
                    fieldLabel("Relative:")
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let text = UnixTimeParser.relativeString(from: result.date, to: context.date)
                        HStack(spacing: 4) {
                            fieldValue(text)
                            if text.contains("mo") {
                                Image(systemName: "info.circle")
                                    .foregroundStyle(.secondary)
                                    .help("Estimated using 365 days per year and 30 days per month")
                            }
                        }
                    }
                }
                row("Day of year", "\(result.dayOfYear)")
                row("Week of year", "\(result.weekOfYear)")
                row("Is leap year?", result.isLeapYear ? "true" : "false")
                row("Unix time:", "\(result.unixSeconds)")
            }
            .textSelection(.enabled)

            Text("Other formats (local)")
                .font(.headline)
                .padding(.top, 6)

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                ForEach(Array(result.otherFormats.enumerated()), id: \.offset) { index, text in
                    row(UnixTimeParser.otherFormatStrings[index], text)
                }
            }
            .textSelection(.enabled)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            fieldLabel(label)
            fieldValue(value)
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .gridColumnAlignment(.trailing)
    }

    private func fieldValue(_ text: String) -> some View {
        Text(text)
            .font(.system(.body, design: .monospaced))
    }

    // MARK: - 时区列表

    private var timezoneSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Other timezones:")
                .font(.headline)

            Picker("Add timezone...", selection: $timezoneSelection) {
                Text("Add timezone...").tag("")
                ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { identifier in
                    Text(identifier).tag(identifier)
                }
            }
            .labelsHidden()
            .frame(maxWidth: 320)
            .onChange(of: timezoneSelection) { _, newValue in
                guard !newValue.isEmpty else { return }
                model.addTimezone(newValue)
                timezoneSelection = ""
            }

            if model.timezones.isEmpty {
                Text("(Pick a timezone to get started...)")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            } else {
                ForEach(model.timezones, id: \.self) { identifier in
                    HStack {
                        Text(displayString(for: identifier))
                            .font(.system(.body, design: .monospaced))
                        Spacer()
                        Button("Remove") { model.removeTimezone(identifier) }
                    }
                }
            }
        }
    }

    private func displayString(for identifier: String) -> String {
        let zone = TimeZone(identifier: identifier) ?? .current
        let date = model.parsedDate ?? Date()
        return UnixTimeParser.format(date: date, in: zone)
    }
}

// MARK: - 自动识别设置面板

struct UnixTimeSettingsView: View {
    @Bindable var model: UnixTimeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("自动识别")
                .font(.headline)

            Toggle("Auto detect when input is a number within range:", isOn: $model.autoDetectEnabled)
                .toggleStyle(.checkbox)

            HStack(spacing: 8) {
                Text("Start")
                TextField("946684800", text: $model.autoDetectStart)
                    .frame(width: 130)
                Text("End")
                TextField("32503593600", text: $model.autoDetectEnd)
                    .frame(width: 130)
            }
            .font(.callout)

            Text("默认范围：946684800（2000-01-01T00:00:00Z）～ 32503593600（2999-12-31T00:00:00Z）")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("Reset to defaults") { model.resetDetectDefaults() }
            }
        }
        .padding(16)
        .frame(width: 420)
    }
}
