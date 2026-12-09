import AppKit
import CoreBluetooth
import Logging

@MainActor
@Observable
public final class BluetoothPermissionManager {
    private static let logger = Logger(label: "ble")
    @ObservationIgnored private var authorizationRequest: CBCentralManager?

    public private(set) var authorizationStatus: CBManagerAuthorization = .notDetermined
    var showDeniedAlert = false

    var isAuthorized: Bool {
        switch authorizationStatus {
        case .allowedAlways:
            return true
        default:
            return false
        }
    }

    public init() {
        refreshStatus()
    }

    public func refreshStatus() {
        authorizationStatus = CBCentralManager.authorization
        showDeniedAlert = authorizationStatus == .denied || authorizationStatus == .restricted
        if authorizationStatus != .notDetermined { authorizationRequest = nil }
        Self.logger.debug("Bluetooth auth status: \(authorizationStatus.rawValue)")
    }

    /// Creating a CBCentralManager triggers the system permission dialog
    /// when status is .notDetermined. We create a temporary one just for
    /// authorization — BLEScanner creates its own for actual scanning.
    public func requestPermissionIfNeeded() {
        refreshStatus()
        guard authorizationStatus == .notDetermined, authorizationRequest == nil else { return }
        authorizationRequest = CBCentralManager(delegate: nil, queue: nil)
    }

    public func openBluetoothPreferences() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") {
            NSWorkspace.shared.open(url)
        }
    }
}
