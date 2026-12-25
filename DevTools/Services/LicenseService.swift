import Foundation

/// 授权接口：预留给后续的付费与激活功能。
protocol LicenseService {
    var isActivated: Bool { get }
    func activate(key: String) async throws
}

/// 首发实现：永远激活，所有功能可用。
final class FreeLicenseService: LicenseService {
    var isActivated: Bool { true }
    func activate(key: String) async throws { }
}
