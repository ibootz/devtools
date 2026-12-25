import Foundation
import Observation
import AppKit

@MainActor
@Observable
final class UnixTimeModel {

    enum Keys {
        static let autoDetectEnabled = "values.unix-time-auto-detect-enabled"
        static let autoDetectStart = "values.unix-auto-detect-start-time"
        static let autoDetectEnd = "values.unix-auto-detect-end-time"
    }

    static let defaultStart = "946684800"     // 2000-01-01T00:00:00Z
    static let defaultEnd = "32503593600"     // 2999-12-31T00:00:00Z

    var input: String = "" {
        didSet { inputChanged() }
    }

    var format: UnixInputFormat = .seconds {
        didSet {
            if format != oldValue { recompute() }
        }
    }

    var autoDetectEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoDetectEnabled, forKey: Keys.autoDetectEnabled)
            recompute()
        }
    }

    var autoDetectStart: String {
        didSet {
            UserDefaults.standard.set(autoDetectStart, forKey: Keys.autoDetectStart)
            recompute()
        }
    }

    var autoDetectEnd: String {
        didSet {
            UserDefaults.standard.set(autoDetectEnd, forKey: Keys.autoDetectEnd)
            recompute()
        }
    }

    var timezones: [String] = []

    private(set) var parsedDate: Date?
    private(set) var result: UnixTimeResult?
    private(set) var errorMessage: String?

    init() {
        let defaults = UserDefaults.standard
        autoDetectEnabled = defaults.object(forKey: Keys.autoDetectEnabled) as? Bool ?? true
        autoDetectStart = defaults.string(forKey: Keys.autoDetectStart) ?? Self.defaultStart
        autoDetectEnd = defaults.string(forKey: Keys.autoDetectEnd) ?? Self.defaultEnd
    }

    // MARK: - 操作

    func setNow() {
        format = .seconds
        input = String(Int64(Date().timeIntervalSince1970))
    }

    func readFromClipboard() {
        guard let raw = NSPasteboard.general.string(forType: .string) else { return }
        input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func clear() {
        input = ""
    }

    func addTimezone(_ identifier: String) {
        guard !timezones.contains(identifier) else { return }
        timezones.append(identifier)
    }

    func removeTimezone(_ identifier: String) {
        timezones.removeAll { $0 == identifier }
    }

    func resetDetectDefaults() {
        autoDetectEnabled = true
        autoDetectStart = Self.defaultStart
        autoDetectEnd = Self.defaultEnd
    }

    // MARK: - 计算

    private func inputChanged() {
        if autoDetectEnabled {
            let start = Double(autoDetectStart) ?? 946_684_800
            let end = Double(autoDetectEnd) ?? 32_503_593_600
            if let detected = UnixTimeParser.detectFormat(input: input, start: start, end: end),
               format != detected {
                format = detected   // didSet 里会 recompute
                return
            }
        }
        recompute()
    }

    func recompute() {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            parsedDate = nil
            result = nil
            errorMessage = nil
            return
        }
        guard let date = UnixTimeParser.parse(input: trimmed, format: format) else {
            parsedDate = nil
            result = nil
            errorMessage = format.errorMessage
            return
        }
        parsedDate = date
        result = UnixTimeParser.makeResult(date: date)
        errorMessage = nil
    }
}
