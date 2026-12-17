import Darwin
import Foundation
import dnssd
import os
import SwiftUI
import SystemConfiguration
import WiFiLensCoreRust

/// IPv4 probe ranges are deliberately bounded to private user-controlled networks.
struct LANDiscoverySubnet: Equatable, Sendable {
    let network: UInt32
    let prefix: Int

    init?(_ cidr: String) {
        let components = cidr.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "/", omittingEmptySubsequences: false)
        guard components.count == 2, let address = Self.address(String(components[0])),
            let prefix = Int(components[1]), (22...32).contains(prefix)
        else { return nil }
        let mask = UInt32.max << (32 - prefix)
        let network = address & mask
        let end = network | ~mask
        guard case .local = IPv4NetworkBoundary.AddressScope(Self.string(network)),
            case .local = IPv4NetworkBoundary.AddressScope(Self.string(end))
        else { return nil }
        self.network = network
        self.prefix = prefix
    }

    init?(address: String, mask: String) {
        guard let mask = Self.address(mask) else { return nil }
        let prefix = (~mask).leadingZeroBitCount
        guard prefix > 0, mask == UInt32.max << (32 - prefix) else { return nil }
        self.init("\(address)/\(prefix)")
    }

    var label: String { "\(Self.string(network))/\(prefix)" }

    func contains(_ value: UInt32) -> Bool { value >> (32 - prefix) == network >> (32 - prefix) }

    var hosts: ClosedRange<UInt32> {
        let end = network | ~(UInt32.max << (32 - prefix))
        return prefix < 31 ? (network + 1)...(end - 1) : network...end
    }

    static func address(_ ip: String) -> UInt32? {
        let parts = ip.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var value: UInt32 = 0
        for part in parts {
            guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }),
                let octet = UInt8(part), String(octet) == part
            else { return nil }
            value = (value << 8) | UInt32(octet)
        }
        return value
    }

    static func string(_ value: UInt32) -> String {
        [24, 16, 8, 0].map { String((value >> $0) & 255) }.joined(separator: ".")
    }
}

struct LANDiscoveryLinkLocalIPv6: Hashable, Sendable {
    let address: String

    init?(_ address: String) {
        var numericAddress = in6_addr()
        guard inet_pton(AF_INET6, address, &numericAddress) == 1 else { return nil }
        self.init(numericAddress)
    }

    init?(_ socketAddress: sockaddr_in6, on interfaceIndex: UInt32) {
        guard socketAddress.sin6_scope_id == 0 || socketAddress.sin6_scope_id == interfaceIndex else { return nil }
        self.init(socketAddress.sin6_addr, embeddedScope: UInt16(exactly: interfaceIndex))
    }

    private init?(_ address: in6_addr, embeddedScope: UInt16? = nil) {
        var numericAddress = address
        let isLinkLocal = withUnsafeMutableBytes(of: &numericAddress) { bytes in
            guard bytes[0] == 0xfe, (bytes[1] & 0xc0) == 0x80 else { return false }
            // Darwin may embed the interface scope in the second 16-bit word.
            if let embeddedScope, (UInt16(bytes[2]) << 8 | UInt16(bytes[3])) == embeddedScope {
                bytes[2] = 0
                bytes[3] = 0
            }
            return true
        }
        guard isLinkLocal else { return nil }
        var output = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        guard inet_ntop(AF_INET6, &numericAddress, &output, socklen_t(INET6_ADDRSTRLEN)) != nil else { return nil }
        self.address = String(decoding: output.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    func scoped(to interfaceName: String) -> String { "\(address)%\(interfaceName)" }
}

enum LANDiscoveryEndpoint: Hashable, Sendable {
    case ipv4(UInt32)
    case ipv6(LANDiscoveryLinkLocalIPv6)

    var ipv4: UInt32? {
        guard case .ipv4(let address) = self else { return nil }
        return address
    }
}

/// Use the address and netmask from the same getifaddrs node. General-purpose
/// interface display snapshots may fill those arrays separately.
struct LANDiscoveryInterfaceSnapshot: Equatable, Sendable {
    struct IPv4Record: Hashable, Sendable {
        let address: String
        let mask: String?
    }

    let name: String
    let index: UInt32
    let ipv4: Set<IPv4Record>
    var ownIPv6: Set<LANDiscoveryLinkLocalIPv6> = []

    static func capture(on route: DiagnosticGatewayTarget) -> Self? {
        guard route.interfaceIndex > 0, if_nametoindex(route.interfaceName) == route.interfaceIndex else { return nil }
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(first) }

        var pairs = Set<IPv4Record>()
        var linkLocal = Set<LANDiscoveryLinkLocalIPv6>()
        var found = false
        for item in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = item.pointee
            guard let name = entry.ifa_name, String(validatingCString: name) == route.interfaceName else { continue }
            guard let address = entry.ifa_addr else { continue }
            found = true
            switch Int32(address.pointee.sa_family) {
            case AF_INET:
                guard let ip = numericIPv4(address) else { return nil }
                pairs.insert(.init(address: ip, mask: entry.ifa_netmask.flatMap { numericIPv4($0) }))
            case AF_INET6:
                guard Int(address.pointee.sa_len) >= MemoryLayout<sockaddr_in6>.size else { continue }
                if let ownAddress = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1, {
                    LANDiscoveryLinkLocalIPv6($0.pointee, on: route.interfaceIndex)
                }) {
                    linkLocal.insert(ownAddress)
                }
            default: continue
            }
        }
        guard found, if_nametoindex(route.interfaceName) == route.interfaceIndex else { return nil }
        return Self(name: route.interfaceName, index: route.interfaceIndex, ipv4: pairs, ownIPv6: linkLocal)
    }

    private static func numericIPv4(_ address: UnsafePointer<sockaddr>) -> String? {
        guard address.pointee.sa_family == AF_INET else { return nil }
        var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count),
            nil, 0, NI_NUMERICHOST) == 0 else { return nil }
        return String(decoding: text.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

struct LANDiscoveryConnection: Equatable, Sendable {
    let route: DiagnosticGatewayTarget
    let interfaceAddresses: [UInt32]
    let subnet: LANDiscoverySubnet?
    var ownIPv6: Set<LANDiscoveryLinkLocalIPv6>? = nil
    var ipv4Records: Set<LANDiscoveryInterfaceSnapshot.IPv4Record>? = nil
    var networkIdentity: LANDiscoveryNetworkIdentity? = nil

    static func resolve(route: DiagnosticRouteSelection, snapshot: LANDiscoveryInterfaceSnapshot) -> Self? {
        guard case .selected(let gateway) = route,
            let router = LANDiscoverySubnet.address(gateway.address),
            snapshot.name == gateway.interfaceName, snapshot.index == gateway.interfaceIndex
        else { return nil }
        let ownAddresses = Set(snapshot.ipv4.compactMap { LANDiscoverySubnet.address($0.address) }).sorted()
        guard !ownAddresses.isEmpty else { return nil }
        var verified = true
        var labels = Set<String>()
        for record in snapshot.ipv4 {
            // A missing or noncontiguous mask could hide a conflicting route.
            guard let address = LANDiscoverySubnet.address(record.address), let maskText = record.mask,
                let mask = LANDiscoverySubnet.address(maskText)
            else { verified = false; continue }
            let hostBits = ~mask
            guard hostBits & (hostBits &+ 1) == 0 else { verified = false; continue }
            guard (address & mask) == (router & mask) else { continue }
            guard let subnet = LANDiscoverySubnet(address: record.address, mask: maskText),
                subnet.hosts.contains(router)
            else { verified = false; continue }
            labels.insert(subnet.label)
        }
        let subnet = verified && labels.count == 1 ? labels.first.flatMap(LANDiscoverySubnet.init) : nil
        return Self(route: gateway, interfaceAddresses: ownAddresses, subnet: subnet,
            ownIPv6: snapshot.ownIPv6, ipv4Records: snapshot.ipv4)
    }

    static func current() async -> Self? {
        let routeSource = SystemDiagnosticRouteSource()
        let before = await routeSource.currentRoute(timeout: .milliseconds(800))
        guard case .selected(let route) = before else { return nil }
        let identity = await LANDiscoveryNetworkIdentity.current(on: route)
        guard let snapshot = LANDiscoveryInterfaceSnapshot.capture(on: route),
            var connection = resolve(route: before, snapshot: snapshot)
        else { return nil }
        let after = await routeSource.currentRoute(timeout: .milliseconds(800))
        guard before == after, identity == (await LANDiscoveryNetworkIdentity.current(on: route)) else { return nil }
        connection.networkIdentity = identity
        return connection
    }
}

/// Local association evidence only. It is never displayed, logged or used to
/// widen the resolver's IPv4 scope.
struct LANDiscoveryNetworkIdentity: Equatable, Sendable {
    let primaryService: String?
    let wireless: Wireless?

    struct Wireless: Equatable, Sendable {
        enum Association: Equatable, Sendable {
            case network(String)
            case accessPoint(String)
        }

        let interfaceName: String?
        let interfaceIndex: UInt32?
        let session: UUID
        let epoch: UInt64
        let state: VerifiedWiFiLinkState
        let association: Association?

        init(_ snapshot: WiFiLinkStateSnapshot) {
            interfaceName = snapshot.interfaceName
            interfaceIndex = snapshot.interfaceIndex
            session = snapshot.runSessionID
            epoch = snapshot.linkEpoch
            state = snapshot.state
            // A mesh roam can change only the AP. A known SSID and link epoch
            // identify the association; BSSID is a conservative fallback.
            association = snapshot.networkIdentity?.ssid.map(Association.network)
                ?? snapshot.networkIdentity?.bssid.map(Association.accessPoint)
        }
    }

    static func current(on route: DiagnosticGatewayTarget) async -> Self {
        let wireless = await Wireless(WiFiLinkStateCenter.shared.snapshot())
        let primary = SCDynamicStoreCopyValue(nil, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        let primaryService = primary?["PrimaryInterface"] as? String == route.interfaceName
            ? primary?["PrimaryService"] as? String : nil
        return Self(primaryService: primaryService,
            wireless: wireless.interfaceName == route.interfaceName && wireless.interfaceIndex == route.interfaceIndex
                ? wireless : nil)
    }
}

private enum LANDiscoveryNetworkNotifications {
    static func changes() -> AsyncStream<Void> {
        let (events, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let configuration = ConfigurationNotification(continuation)
        let wireless = Task {
            // Reuse the process-wide CoreWLAN observation, not a second delegate or scan.
            let states = await WiFiLinkStateCenter.shared.currentStates()
            var previous: LANDiscoveryNetworkIdentity.Wireless?
            for await state in states {
                guard !Task.isCancelled else { break }
                let current = LANDiscoveryNetworkIdentity.Wireless(state)
                guard current != previous else { continue }
                previous = current
                continuation.yield(())
            }
        }
        continuation.onTermination = { _ in
            configuration?.stop()
            wireless.cancel()
        }
        // Cover changes between the scan's initial snapshot and registration.
        continuation.yield(())
        return events
    }

    private final class ConfigurationNotification: @unchecked Sendable {
        private final class Sink {
            let continuation: AsyncStream<Void>.Continuation

            init(_ continuation: AsyncStream<Void>.Continuation) { self.continuation = continuation }
        }

        private let store: SCDynamicStore

        init?(_ continuation: AsyncStream<Void>.Continuation) {
            let sink = Sink(continuation)
            var context = SCDynamicStoreContext(
                version: 0, info: Unmanaged.passUnretained(sink).toOpaque(),
                retain: { _ = Unmanaged<Sink>.fromOpaque($0).retain(); return $0 },
                release: { Unmanaged<Sink>.fromOpaque($0).release() },
                copyDescription: nil
            )
            let callback: SCDynamicStoreCallBack = { _, _, info in
                guard let info else { return }
                Unmanaged<Sink>.fromOpaque(info).takeUnretainedValue().continuation.yield(())
            }
            guard let store = SCDynamicStoreCreate(nil, "WiFiLens.LANDiscovery" as CFString, callback, &context),
                SCDynamicStoreSetNotificationKeys(store, ["State:/Network/Global/IPv4"] as CFArray,
                    ["State:/Network/Interface/[^/]+/(IPv4|Link)"] as CFArray),
                SCDynamicStoreSetDispatchQueue(store, .main)
            else { return nil }
            self.store = store
        }

        func stop() { SCDynamicStoreSetDispatchQueue(store, nil) }
    }
}

struct LANDiscoveryReply: Equatable, Sendable, Identifiable {
    let address: String
    let latency: Double?
    var replyTTL: UInt8? = nil
    var sources: Set<LANDiscoverySource> = []
    var ipv6: LANDiscoveryLinkLocalIPv6? = nil
    var additionalIPv6Address: String? = nil
    var isOwnBonjourAddress = false

    var id: String { address }
}

enum LANDiscoverySource: String, Hashable, Sendable {
    case bonjour = "Bonjour"
    case ssdp = "SSDP"
    case wsDiscovery = "WS-Discovery"
}

enum LANDiscoveryService: String, CaseIterable, Hashable, Sendable {
    case securePrinting = "_ipps._tcp"
    case printing = "_ipp._tcp"
    case airPlay = "_airplay._tcp"
    case airPlayAudio = "_raop._tcp"
    case cast = "_googlecast._tcp"
    case appleCompanion = "_companion-link._tcp"
    case appleMobile = "_apple-mobdev2._tcp"
    case appleRemote = "_remotepairing._tcp"
    case androidTVRemote = "_androidtvremote2._tcp"
    case airKan = "_airkan._tcp"
    case homeKit = "_hap._tcp"
    case shelly = "_shelly._tcp"
    case espHome = "_esphomelib._tcp"
    case fileSharing = "_smb._tcp"
    case mediaPlayback = "urn:schemas-upnp-org:device:MediaRenderer"
    case mediaServer = "urn:schemas-upnp-org:device:MediaServer"
    case internetGateway = "urn:schemas-upnp-org:device:InternetGatewayDevice"
    case upnpDevice = "upnp:rootdevice"
    case onvifVideo
    case wsdPrinter
    case wsdScanner

    static var bonjour: [Self] {
        [.securePrinting, .printing, .airPlay, .airPlayAudio, .cast, .fileSharing,
            .appleCompanion, .appleMobile, .appleRemote, .androidTVRemote, .airKan, .homeKit, .shelly, .espHome]
    }

    var fingerprintOnly: Bool {
        switch self {
        case .appleCompanion, .appleMobile, .appleRemote, .androidTVRemote, .airKan, .homeKit, .shelly, .espHome: true
        default: false
        }
    }

    var isPrinting: Bool { self == .printing || self == .securePrinting }

    static func ssdp(_ type: String) -> Self? {
        if type.caseInsensitiveCompare(Self.upnpDevice.rawValue) == .orderedSame { return .upnpDevice }
        guard let colon = type.lastIndex(of: ":"), let version = UInt16(type[type.index(after: colon)...]),
            version > 0 else { return nil }
        let kind = type[..<colon]
        return [Self.mediaPlayback, .mediaServer, .internetGateway].first {
            kind.caseInsensitiveCompare($0.rawValue) == .orderedSame
        }
    }

    var priority: Int { Self.allCases.firstIndex(of: self) ?? Self.allCases.count }

    var label: String {
        switch self {
        case .securePrinting, .printing: "lan_discovery.service_printing"
        case .airPlay, .airPlayAudio: "lan_discovery.service_airplay"
        case .cast: "lan_discovery.service_cast"
        case .appleCompanion, .appleMobile, .appleRemote: "lan_discovery.service_apple_discovery"
        case .androidTVRemote: "lan_discovery.service_android_tv_remote"
        case .airKan: "lan_discovery.service_airkan"
        case .homeKit: "lan_discovery.service_homekit"
        case .shelly: "lan_discovery.service_shelly"
        case .espHome: "lan_discovery.service_esphome"
        case .fileSharing: "lan_discovery.service_file_sharing"
        case .mediaPlayback: "lan_discovery.service_media_player"
        case .mediaServer: "lan_discovery.service_media_server"
        case .internetGateway: "lan_discovery.service_upnp_router"
        case .upnpDevice: "lan_discovery.service_upnp_device"
        case .onvifVideo: "lan_discovery.service_onvif_video"
        case .wsdPrinter: "lan_discovery.service_wsd_printer"
        case .wsdScanner: "lan_discovery.service_wsd_scanner"
        }
    }
}

struct LANDiscoveryBonjourKey: Hashable, Sendable {
    struct Host: Hashable, Sendable {
        let target: String
        let interface: UInt32

        init(target: String, interface: UInt32) {
            self.target = target.lowercased()
            self.interface = interface
        }
    }
    let host: Host
    let instance: String
    let service: LANDiscoveryService
}

enum LANDiscoveryBonjourEvent: Sendable {
    case advertisement(LANDiscoveryAdvertisement)
    case correlationIncomplete
}

struct LANDiscoveryAdvertisement: Equatable, Sendable {
    let endpoint: LANDiscoveryEndpoint
    let service: LANDiscoveryService
    let name: String?
    let manufacturer: String?
    var model: String? = nil
    var hostname: String? = nil
    var reportsLinuxKernel: Bool = false
    // Keep at most two distinct declarations; two means the value is ambiguous.
    var reportedWindowsVersions: Set<String> = []
    var homeKitCategory: UInt8? = nil
    var printingFeatures: Set<LANPrintingFeature> = []
    var serviceMetadata: [LANServiceField: String] = [:]
    var bonjourKey: LANDiscoveryBonjourKey? = nil
    // A matching UPnP root description, not the advertised service or default route.
    var upnpRootDeviceType: LANDiscoveryService? = nil

    var detailsCount: Int { [manufacturer, model, hostname].compactMap { $0 }.count + (reportsLinuxKernel ? 1 : 0) + (homeKitCategory == nil ? 0 : 1) + printingFeatures.count }

    static func homeKitCategory(from value: String?) -> UInt8? {
        guard let value, (1...3).contains(value.utf8.count),
            value.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return UInt8(value)
    }

    static func displayText(_ value: String) -> String? {
        let safe = value.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) &&
            !CharacterSet.newlines.contains($0) &&
            $0.properties.generalCategory != .format
        }
        let result = String(String.UnicodeScalarView(safe).prefix(96))
            .trimmingCharacters(in: .whitespaces)
        return result.isEmpty ? nil : result
    }
}

struct LANDiscoveryObservationSink: Sendable {
    let emit: @Sendable (LANDiscoveryAdvertisement) -> Void
    let isCurrent: @Sendable () async -> Bool
}

typealias LANDiscoveryServiceCollector =
    @Sendable (UInt32, LANDiscoverySSDP.Scope, LANDiscoveryObservationSink) async -> Void

extension LANDiscoveryAdvertisement {
    init(
        address: UInt32,
        service: LANDiscoveryService,
        name: String?,
        manufacturer: String?,
        model: String? = nil,
        hostname: String? = nil,
        reportsLinuxKernel: Bool = false,
        reportedWindowsVersions: Set<String> = [],
        homeKitCategory: UInt8? = nil,
        printingFeatures: Set<LANPrintingFeature> = [],
        serviceMetadata: [LANServiceField: String] = [:],
        bonjourKey: LANDiscoveryBonjourKey? = nil
    ) {
        self.init(endpoint: .ipv4(address), service: service, name: name, manufacturer: manufacturer, model: model,
            hostname: hostname, reportsLinuxKernel: reportsLinuxKernel, reportedWindowsVersions: reportedWindowsVersions,
            homeKitCategory: homeKitCategory,
            printingFeatures: printingFeatures, serviceMetadata: serviceMetadata, bonjourKey: bonjourKey)
    }
}

enum LANServiceField: String, CaseIterable, Hashable, Sendable {
    case printerQueue = "lan_discovery.service_detail_print_queue"
    case printerManufacturer = "lan_discovery.service_detail_print_manufacturer"
    case printerModel = "lan_discovery.service_detail_print_model"
    case documentFormats = "lan_discovery.service_detail_document_formats"
    case airPlayModel = "lan_discovery.service_detail_airplay_model"
    case airPlayAudioModel = "lan_discovery.service_detail_airplay_audio_model"
    case castModel = "lan_discovery.service_detail_cast_model"
    case homeKitModel = "lan_discovery.service_detail_homekit_model"
    case shellyApp = "lan_discovery.service_detail_shelly_application"
    case shellyGeneration = "lan_discovery.service_detail_shelly_generation"
    case shellyFirmware = "lan_discovery.service_detail_shelly_firmware"
    case espHomeName = "lan_discovery.service_detail_esphome_name"
    case espHomePlatform = "lan_discovery.service_detail_esphome_platform"
    case espHomeNetwork = "lan_discovery.service_detail_esphome_network"
    case espHomeBoard = "lan_discovery.service_detail_esphome_board"
    case espHomeVersion = "lan_discovery.service_detail_esphome_version"
    case espHomeProject = "lan_discovery.service_detail_esphome_project"
    case espHomeProjectVersion = "lan_discovery.service_detail_esphome_project_version"
    case windowsNTVersion = "lan_discovery.service_detail_windows_nt_version"

    // These details must not be assembled from different advertised service instances.
    var singleInstanceService: LANDiscoveryService? {
        switch self {
        case .homeKitModel: .homeKit
        case .espHomeName, .espHomePlatform, .espHomeNetwork, .espHomeBoard, .espHomeVersion,
            .espHomeProject, .espHomeProjectVersion: .espHome
        default: nil
        }
    }

    static func advertised(by service: LANDiscoveryService, instance: String, txt: (String) -> String?) -> [Self: String] {
        func safe(_ key: String) -> String? { txt(key).flatMap(LANDiscoveryAdvertisement.displayText) }
        let candidates: [(Self, String?)]
        switch service {
        case .securePrinting, .printing:
            candidates = [(.printerQueue, LANDiscoveryAdvertisement.displayText(instance)),
                (.printerManufacturer, safe("usb_MFG")), (.printerModel, safe("usb_MDL") ?? safe("ty")),
                (.documentFormats, txt("pdl").flatMap(documentFormats))]
        case .homeKit:
            // Apple HomeKit ADK discovery contract: md is the accessory model, not the host model.
            candidates = [(.homeKitModel, safe("md"))]
        case .shelly:
            candidates = [(.shellyApp, safe("app")), (.shellyGeneration, safe("gen")),
                (.shellyFirmware, safe("ver"))]
        case .espHome:
            // ESPHome mDNS discovery reports the node's hardware platform and configured link type.
            let network: String? = switch txt("network") {
            case "wifi": "Wi-Fi"
            case "ethernet": "Ethernet"
            case "thread": "Thread"
            default: nil
            }
            candidates = [(.espHomeName, safe("friendly_name")), (.espHomePlatform, safe("platform")),
                (.espHomeNetwork, network), (.espHomeBoard, safe("board")), (.espHomeVersion, safe("version")),
                (.espHomeProject, safe("project_name")), (.espHomeProjectVersion, safe("project_version"))]
        default: return [:]
        }
        return Dictionary(uniqueKeysWithValues: candidates.compactMap { field, text in text.map { (field, $0) } })
    }

    // Keep only complete MIME types from the comma-separated list. A raw string
    // prefix can turn a truncated token into a different document format.
    private static func documentFormats(_ value: String) -> String? {
        var shown: [String] = []
        var length = 0
        let punctuation = Set("!#$%&'+-.^_`|~".utf8)
        for item in value.split(separator: ",") {
            let mime = item.trimmingCharacters(in: .whitespaces)
            let parts = mime.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 2, parts.allSatisfy({ part in
                !part.isEmpty && part.utf8.allSatisfy { byte in
                    (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
                        || punctuation.contains(byte)
                }
            }) else { continue }
            let size = mime.utf8.count + (shown.isEmpty ? 0 : 2)
            guard length + size <= 96, !shown.contains(mime) else { continue }
            shown.append(mime)
            length += size
        }
        return shown.isEmpty ? nil : LANDiscoveryAdvertisement.displayText(shown.joined(separator: ", "))
    }
}

enum LANPrintingFeature: String, CaseIterable, Hashable, Sendable {
    case color = "lan_discovery.print_color"
    case duplex = "lan_discovery.print_duplex"
    case scan = "lan_discovery.print_scan"

    static func advertised(color: String?, duplex: String?, scan: String?) -> Set<Self> {
        Set([(Self.color, color), (.duplex, duplex), (.scan, scan)].compactMap {
            $0.1?.caseInsensitiveCompare("T") == .orderedSame ? $0.0 : nil
        })
    }
}

private enum LANDiscoveryAppleHandheld: String {
    case phone = "iphone"
    case tablet = "ipad"

    var typeLabel: String { self == .phone ? "lan_discovery.fp_phone" : "lan_discovery.fp_tablet" }
    var platformLabel: String { self == .phone ? "lan_discovery.fp_ios" : "lan_discovery.fp_ipados" }

    init?(hostname: String) {
        let labels = hostname.lowercased().split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count == 2, labels[1] == "local", labels[0].utf8.count <= 63 else { return nil }
        let words = labels[0].split(separator: "-", omittingEmptySubsequences: false)
        guard let last = words.last, let family = Self(rawValue: String(last)),
            words.allSatisfy({ !$0.isEmpty && $0.unicodeScalars.allSatisfy(CharacterSet.alphanumerics.contains) }),
            words.dropLast().allSatisfy({ !Self.contradictoryHostWords.contains($0) })
        else { return nil }
        self = family
    }

    private static let contradictoryHostWords: Set<Substring> = [
        "iphone", "ipad", "macbook", "imac", "appletv", "android", "windows", "linux",
        "gateway", "router", "proxy", "server", "simulator", "emulator", "mock", "fake", "not"
    ]
}

/// AirPlay compatibility strings are not hardware declarations. Only an exact
/// model with a separate Apple Companion service for the same target can be a clue.
private struct LANDiscoveryMacBookEvidence {
    // https://support.apple.com/en-us/102869
    static let modelCode = "Mac16,12"
    private var airPlayHosts = Set<LANDiscoveryBonjourKey.Host>()
    private var companionHosts = Set<LANDiscoveryBonjourKey.Host>()
    private var observedModel = false
    private var conflictingModel = false

    var corroborated: Bool {
        observedModel && !conflictingModel && airPlayHosts.count == 1 && airPlayHosts == companionHosts
    }

    mutating func record(_ advertisement: LANDiscoveryAdvertisement) {
        guard let key = advertisement.bonjourKey, key.service == advertisement.service,
            key.host.interface > 0, key.host.target.hasSuffix(".local.") else { return }
        switch advertisement.service {
        case .airPlay:
            if airPlayHosts.count < 2 { airPlayHosts.insert(key.host) }
            if let value = advertisement.model {
                if value == Self.modelCode { observedModel = true } else { conflictingModel = true }
            }
        case .appleCompanion:
            if companionHosts.count < 2 { companionHosts.insert(key.host) }
        default:
            break
        }
    }

    mutating func absorb(_ other: Self) {
        for host in other.airPlayHosts where airPlayHosts.count < 2 { airPlayHosts.insert(host) }
        for host in other.companionHosts where companionHosts.count < 2 { companionHosts.insert(host) }
        observedModel = observedModel || other.observedModel
        conflictingModel = conflictingModel || other.conflictingModel
    }
}

struct LANDiscoveryIdentity {
    private(set) var advertisements: [LANDiscoveryService: LANDiscoveryAdvertisement] = [:]
    private var upnpRootDeviceTypes = Set<LANDiscoveryService>()
    private var homeKitCategories = Set<UInt8>()
    // At most two keys per service type; the second means the subject is ambiguous.
    private var homeAutomationInstances: [LANDiscoveryService: Set<LANDiscoveryBonjourKey>] = [:]
    private var appleModelCodes = Set<String>()
    private var appleMobileModelCodes = Set<String>()
    private var macBookEvidence = LANDiscoveryMacBookEvidence()
    private var conflictsWithAppleManufacturer = false
    private var printFeatureSet = Set<LANPrintingFeature>()
    // A second distinct value makes a host-wide service field ambiguous.
    private var metadata: [LANServiceField: [String]] = [:]

    struct ServiceDetail: Identifiable {
        let field: LANServiceField
        let value: String
        var id: LANServiceField { field }
    }

    struct Fingerprint {
        let platform: String?
        let device: String?
        var inferredBrand: String? = nil
        var inferredModel: String? = nil
    }

    var serviceDetails: [ServiceDetail] {
        LANServiceField.allCases.compactMap { field in
            if let service = field.singleInstanceService, homeAutomationInstances[service, default: []].count != 1 {
                return nil
            }
            if field == .homeKitModel && homeKitCategories.count > 1 { return nil }
            if metadata[.printerQueue]?.count == 2 && (field == .printerManufacturer || field == .printerModel) {
                return nil
            }
            guard let values = metadata[field], values.count == 1, let value = values.first else { return nil }
            return .init(field: field, value: value)
        }
    }

    var appleModelCode: String? { appleModelCodes.count == 1 ? appleModelCodes.first : nil }

    private var upnpRootDeviceType: LANDiscoveryService? {
        upnpRootDeviceTypes.count == 1 ? upnpRootDeviceTypes.first : nil
    }

    private var appleProduct: (name: String, type: String)? {
        guard let appleModelCode, upnpRootDeviceType != .internetGateway, declaredType == nil,
            explicitProtocolType == nil else { return nil }
        let utf8 = Array(appleModelCode.utf8)
        let model = utf8.withUnsafeBufferPointer { wifi_lens_lan_apple_companion_model($0.baseAddress, $0.count) }
        guard let name = model.name else { return nil }
        switch model.kind {
        case UInt32(WIFI_LENS_LAN_KIND_DESKTOP): return (String(cString: name), "lan_discovery.type_desktop")
        case UInt32(WIFI_LENS_LAN_KIND_LAPTOP): return (String(cString: name), "lan_discovery.type_laptop")
        default: return nil
        }
    }

    var appleProductName: String? { appleProduct?.name }

    mutating func record(_ advertisement: LANDiscoveryAdvertisement) {
        macBookEvidence.record(advertisement)
        if let type = advertisement.upnpRootDeviceType { upnpRootDeviceTypes.insert(type) }
        let homeAutomationKey: LANDiscoveryBonjourKey?
        if let key = advertisement.bonjourKey, key.service == advertisement.service,
            key.host.interface > 0, key.host.target.hasSuffix(".local."),
            key.service == .homeKit || key.service == .espHome {
            homeAutomationKey = key
            recordHomeAutomationInstance(key)
        } else {
            homeAutomationKey = nil
        }
        if advertisement.service == .homeKit, let category = advertisement.homeKitCategory {
            homeKitCategories.insert(category)
        }
        if let model = advertisement.model, Self.appleModel(model) {
            if advertisement.service == .appleCompanion { appleModelCodes.insert(model) }
            if advertisement.service == .appleMobile, appleMobileModelCodes.count < 2 {
                appleMobileModelCodes.insert(model)
            }
        }
        if let manufacturer = advertisement.manufacturer?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            !manufacturer.isEmpty, !["apple", "apple inc", "apple inc."].contains(manufacturer) {
            conflictsWithAppleManufacturer = true
        }
        if advertisement.service.isPrinting {
            printFeatureSet.formUnion(advertisement.printingFeatures)
        }
        for (field, value) in advertisement.serviceMetadata {
            if let service = field.singleInstanceService, service != homeAutomationKey?.service { continue }
            recordMetadata(value, for: field)
        }
        for version in advertisement.reportedWindowsVersions { recordMetadata(version, for: .windowsNTVersion) }
        // An advertised receiver model can be a compatibility alias, not the host model.
        if let model = advertisement.model.flatMap(LANDiscoveryAdvertisement.displayText) {
            let field: LANServiceField? = switch advertisement.service {
            case .airPlay: .airPlayModel
            case .airPlayAudio: .airPlayAudioModel
            case .cast: .castModel
            default: nil
            }
            if let field { recordMetadata(model, for: field) }
        }
        if let old = advertisements[advertisement.service] {
            if old.name != advertisement.name {
                if let oldName = old.name {
                    guard let name = advertisement.name, name < oldName else { return }
                }
            } else {
                guard old.detailsCount < advertisement.detailsCount else { return }
            }
        }
        advertisements[advertisement.service] = advertisement
    }

    private mutating func recordHomeAutomationInstance(_ key: LANDiscoveryBonjourKey) {
        if homeAutomationInstances[key.service, default: []].count < 2 {
            homeAutomationInstances[key.service, default: []].insert(key)
        }
    }

    private mutating func recordMetadata(_ value: String, for field: LANServiceField) {
        if metadata[field, default: []].count < 2 && !metadata[field, default: []].contains(value) {
            metadata[field, default: []].append(value)
        }
    }

    mutating func absorb(_ other: LANDiscoveryIdentity) {
        for advertisement in other.advertisements.values { record(advertisement) }
        upnpRootDeviceTypes.formUnion(other.upnpRootDeviceTypes)
        macBookEvidence.absorb(other.macBookEvidence)
        homeKitCategories.formUnion(other.homeKitCategories)
        for keys in other.homeAutomationInstances.values {
            for key in keys { recordHomeAutomationInstance(key) }
        }
        appleModelCodes.formUnion(other.appleModelCodes)
        for model in other.appleMobileModelCodes where appleMobileModelCodes.count < 2 {
            appleMobileModelCodes.insert(model)
        }
        conflictsWithAppleManufacturer = conflictsWithAppleManufacturer || other.conflictsWithAppleManufacturer
        printFeatureSet.formUnion(other.printFeatureSet)
        for (field, values) in other.metadata {
            for value in values { recordMetadata(value, for: field) }
        }
    }

    private var ordered: [LANDiscoveryAdvertisement] {
        advertisements.values.sorted { $0.service.priority < $1.service.priority }
    }
    var name: String? {
        let explicit: [LANDiscoveryService] = [.internetGateway, .mediaPlayback, .mediaServer, .upnpDevice, .cast]
        return explicit.compactMap { advertisements[$0]?.name }.first
    }
    private var hardware: LANDiscoveryAdvertisement? {
        let preferred: [LANDiscoveryService] = [
            .internetGateway, .mediaPlayback, .mediaServer, .upnpDevice
        ]
        return preferred.compactMap { advertisements[$0] }.first { $0.manufacturer != nil || $0.model != nil }
    }
    var manufacturer: String? { hardware?.manufacturer }
    var model: String? { hardware?.model }
    // A PTR record describes the address, not the device name or a service.
    var reverseHostname: String?
    private var serviceHostname: String? { ordered.compactMap(\.hostname).first }
    var hostname: String? { serviceHostname ?? reverseHostname }
    var reportsLinuxKernel: Bool { ordered.contains(where: \.reportsLinuxKernel) }
    var typeLabel: String? { declaredType ?? appleProduct?.type }

    private var declaredType: String? {
        let maker = Array((manufacturer ?? "").utf8)
        let model = Array((model ?? "").utf8)
        let gateway: UInt8 = upnpRootDeviceType == .internetGateway ? 1 : 0
        let kind = maker.withUnsafeBufferPointer { maker in
            model.withUnsafeBufferPointer { model in
                wifi_lens_lan_device_kind(maker.baseAddress, maker.count, model.baseAddress, model.count, gateway)
            }
        }
        switch kind {
        case UInt32(WIFI_LENS_LAN_KIND_TELEVISION): return "lan_discovery.type_television"
        case UInt32(WIFI_LENS_LAN_KIND_NETWORK_GATEWAY): return "lan_discovery.type_gateway"
        default: return nil
        }
    }
    private static func appleModel(_ model: String) -> Bool {
        let families = ["iPhone", "iPad", "MacBookPro", "MacBookAir", "MacBook", "iMac", "Macmini",
            "MacPro", "Mac", "AppleTV", "AudioAccessory"]
        return families.contains { family in
            guard model.hasPrefix(family) else { return false }
            let parts = model.dropFirst(family.count).split(separator: ",", omittingEmptySubsequences: false)
            return parts.count == 2 && parts.allSatisfy {
                (1...3).contains($0.utf8.count) && $0.utf8.allSatisfy { (48...57).contains($0) }
            }
        }
    }

    var homeKitAccessoryLabel: String? {
        if homeKitCategories.contains(2) { return "lan_discovery.hap_bridge" }
        guard homeKitCategories.count == 1 else { return nil }
        // Accessory category identifiers are defined by Apple, not inferred device classes.
        return switch homeKitCategories.first {
        case 3: "lan_discovery.hap_fan"
        case 5: "lan_discovery.hap_light"
        case 6: "lan_discovery.hap_lock"
        case 7: "lan_discovery.hap_outlet"
        case 8: "lan_discovery.hap_switch"
        case 9: "lan_discovery.hap_thermostat"
        case 10: "lan_discovery.hap_sensor"
        case 17: "lan_discovery.hap_camera"
        default: nil
        }
    }

    private var hasAppleSignal: Bool {
        if advertisements[.appleMobile] != nil
            || (advertisements[.appleRemote] != nil && advertisements[.appleCompanion] != nil) { return true }
        if let model = advertisements[.appleCompanion]?.model, Self.appleModel(model) { return true }
        return false
    }

    private var corroboratedAppleHandheld: LANDiscoveryAppleHandheld? {
        // Require the separate, same-address local PTR, not a service name or
        // an SRV target from the very advertisement providing the Apple signal.
        guard let reverseHostname, let family = LANDiscoveryAppleHandheld(hostname: reverseHostname),
            !conflictsWithAppleManufacturer, typeLabel == nil, explicitProtocolType == nil else { return nil }
        let codes = appleModelCodes.union(appleMobileModelCodes)
        guard codes.count <= 1,
            codes.first.map({ $0.lowercased().hasPrefix(family.rawValue) }) ?? true else { return nil }
        return family
    }

    private var corroboratedMacBookAir: Bool {
        guard macBookEvidence.corroborated, !conflictsWithAppleManufacturer, typeLabel == nil,
            explicitProtocolType == nil else { return false }
        return appleModelCodes.union(appleMobileModelCodes).allSatisfy { $0 == LANDiscoveryMacBookEvidence.modelCode }
    }

    private var hasXiaomiStreamingSignal: Bool {
        guard advertisements[.airKan] != nil, upnpRootDeviceType == .mediaPlayback,
            let manufacturer, manufacturer.lowercased().hasPrefix("xiaomi"),
            let serviceHostname, serviceHostname.lowercased().hasPrefix("mibox")
        else { return false }
        return true
    }

    var printingFeatures: [LANPrintingFeature] {
        LANPrintingFeature.allCases.filter { printFeatureSet.contains($0) }
    }

    var explicitProtocolType: String? {
        if advertisements[.onvifVideo] != nil { return "lan_discovery.type_onvif_video" }
        if advertisements[.wsdPrinter] != nil && advertisements[.wsdScanner] != nil {
            return "lan_discovery.type_print_scan_endpoint"
        }
        if advertisements[.wsdScanner] != nil { return "lan_discovery.type_scan_endpoint" }
        if advertisements[.wsdPrinter] != nil { return "lan_discovery.type_print_endpoint" }
        return nil
    }

    func fingerprint(ttl: UInt8?) -> Fingerprint {
        var observed: UInt8 = 0
        if reportsLinuxKernel { observed |= UInt8(WIFI_LENS_LAN_FP_LINUX_CLAIM) }
        if advertisements[.airPlay] != nil || advertisements[.airPlayAudio] != nil || advertisements[.cast] != nil
            || upnpRootDeviceType == .mediaPlayback { observed |= UInt8(WIFI_LENS_LAN_FP_MEDIA) }
        if advertisements[.printing] != nil || advertisements[.securePrinting] != nil {
            observed |= UInt8(WIFI_LENS_LAN_FP_PRINT)
        }
        let macBookAir = corroboratedMacBookAir
        if hasAppleSignal || macBookAir { observed |= UInt8(WIFI_LENS_LAN_FP_APPLE_SIGNAL) }
        if advertisements[.androidTVRemote] != nil { observed |= UInt8(WIFI_LENS_LAN_FP_ANDROID_TV_SIGNAL) }
        if hasXiaomiStreamingSignal { observed |= UInt8(WIFI_LENS_LAN_FP_XIAOMI_MEDIA_SIGNAL) }
        let guess = wifi_lens_lan_fingerprint(ttl ?? 0, observed)
        let platform: String?
        switch guess & 0x0F {
        case UInt8(WIFI_LENS_LAN_FP_UNIX_STACK): platform = "lan_discovery.fp_unix"
        case UInt8(WIFI_LENS_LAN_FP_WINDOWS_STACK): platform = "lan_discovery.fp_windows"
        case UInt8(WIFI_LENS_LAN_FP_LINUX_STACK): platform = "lan_discovery.fp_linux"
        case UInt8(WIFI_LENS_LAN_FP_APPLE_STACK): platform = "lan_discovery.fp_apple"
        case UInt8(WIFI_LENS_LAN_FP_ANDROID_STACK): platform = "lan_discovery.fp_android"
        default: platform = nil
        }
        // The existing platform rule already declines contradictory Apple,
        // Android, Linux and reply-TTL evidence. Never promote those rows.
        if platform == "lan_discovery.fp_apple" {
            if macBookAir {
                return .init(platform: "lan_discovery.fp_macos", device: "lan_discovery.fp_laptop",
                    inferredBrand: "Apple", inferredModel: "MacBook Air (13-inch, M4, 2025)")
            }
            if let handheld = corroboratedAppleHandheld {
                return .init(platform: handheld.platformLabel, device: handheld.typeLabel, inferredBrand: "Apple")
            }
        }
        let device: String?
        switch guess >> 4 {
        case UInt8(WIFI_LENS_LAN_FP_MEDIA_DEVICE): device = "lan_discovery.fp_media"
        case UInt8(WIFI_LENS_LAN_FP_PRINT_DEVICE): device = "lan_discovery.fp_print"
        case UInt8(WIFI_LENS_LAN_FP_STREAMING_DEVICE): device = "lan_discovery.fp_streaming"
        default: device = nil
        }
        return .init(platform: platform, device: device)
    }
    var hardwareLabel: String? {
        let parts = [manufacturer, model].compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        if let manufacturer, let model, model.lowercased().hasPrefix(manufacturer.lowercased() + " ") {
            return model
        }
        return parts.joined(separator: " · ")
    }
    var serviceLabels: [String] {
        var seen = Set<String>()
        let hasSpecificUPnP = advertisements[.internetGateway] != nil || advertisements[.mediaPlayback] != nil
            || advertisements[.mediaServer] != nil
        return ordered.filter { !hasSpecificUPnP || $0.service != .upnpDevice }
            .map(\.service.label).filter { seen.insert($0).inserted }
    }
}

/// A short, interface-bound Bonjour observation, not a device/OS fingerprint.
/// The private serial queue owns the DNS-SD references and all callback state.
private final class LANDiscoveryBonjour: @unchecked Sendable {
    private struct Service: Hashable {
        let rawName: String
        let type: LANDiscoveryService
    }
    private struct Resolved {
        let key: LANDiscoveryBonjourKey
        let service: Service
        let deviceName: String?
        let manufacturer: String?
        let model: String?
        let hostname: String?
        let homeKitCategory: UInt8?
        let printingFeatures: Set<LANPrintingFeature>
        let serviceMetadata: [LANServiceField: String]
    }
    private let queue = DispatchQueue(label: "WiFiLens.LANDiscoveryBonjour")
    private let interface: UInt32
    private let includeIPv6: Bool
    private let continuation: AsyncStream<LANDiscoveryBonjourEvent>.Continuation
    private var seen: [LANDiscoveryBonjourKey: Set<LANDiscoveryEndpoint>] = [:]
    private var emitted = 0
    private var correlationIncomplete = false
    private var references = Set<DNSServiceRef>()
    private var resolving: [DNSServiceRef: Service] = [:]
    private var addressing: [DNSServiceRef: Resolved] = [:]
    private var services = Set<Service>()
    private var stopped = false

    private init(
        interface: UInt32, includeIPv6: Bool, continuation: AsyncStream<LANDiscoveryBonjourEvent>.Continuation
    ) {
        self.interface = interface
        self.includeIPv6 = includeIPv6
        self.continuation = continuation
    }

    static func advertisements(interface: UInt32, includeIPv6: Bool) -> AsyncStream<LANDiscoveryBonjourEvent> {
        // Each observation is bounded at the producer. Do not drop an earlier address that would make a match ambiguous.
        let (stream, continuation) = AsyncStream<LANDiscoveryBonjourEvent>.makeStream()
        guard interface > 0 else {
            continuation.finish()
            return stream
        }
        let browser = LANDiscoveryBonjour(interface: interface, includeIPv6: includeIPv6, continuation: continuation)
        continuation.onTermination = { [weak browser] _ in
            guard let browser else { return }
            browser.queue.async { browser.stop() }
        }
        browser.queue.async { browser.start() }
        return stream
    }

    private var context: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }

    private func start() {
        guard !stopped else { return }
        for type in LANDiscoveryService.bonjour {
            var reference: DNSServiceRef?
            let error = DNSServiceBrowse(&reference, 0, interface, type.rawValue, "local.", {
                _, flags, index, error, name, type, domain, context in
                guard error == kDNSServiceErr_NoError, flags & kDNSServiceFlagsAdd != 0,
                    let context, let name, let type, let domain,
                    let rawName = String(validatingCString: name),
                    let rawType = String(validatingCString: type),
                    let serviceType = LANDiscoveryService(rawValue: rawType.trimmingCharacters(in: CharacterSet(charactersIn: "."))),
                    String(validatingCString: domain)?.lowercased() == "local."
                else { return }
                let browser = Unmanaged<LANDiscoveryBonjour>.fromOpaque(context).takeUnretainedValue()
                guard index == browser.interface else { return }
                browser.resolve(Service(rawName: rawName, type: serviceType), rawName: rawName)
            }, context)
            _ = install(reference, error: error)
        }
        guard !references.isEmpty else { stop(); return }
        // Retain this owner for the observation window; callbacks use an unretained C context.
        queue.asyncAfter(deadline: .now() + .seconds(2)) { self.stop() }
    }

    private func resolve(_ service: Service, rawName: String) {
        guard !stopped, !services.contains(service) else { return }
        guard services.count < 48 else { markCorrelationIncomplete(); return }
        services.insert(service)
        var reference: DNSServiceRef?
        let error = DNSServiceResolve(&reference, DNSServiceFlags(kDNSServiceFlagsForceMulticast), interface, rawName, service.type.rawValue, "local.", {
            reference, _, index, error, _, host, _, txtLength, txt, context in
            guard let context, let reference else { return }
            let browser = Unmanaged<LANDiscoveryBonjour>.fromOpaque(context).takeUnretainedValue()
            guard let service = browser.resolving.removeValue(forKey: reference) else { return }
            defer { browser.release(reference) }
            guard error == kDNSServiceErr_NoError, index == browser.interface,
                let host, let target = String(validatingCString: host),
                target.lowercased().hasSuffix(".local.")
            else { return }

            func rawTXT(_ key: String) -> String? {
                var size: UInt8 = 0
                guard let txt, let bytes = TXTRecordGetValuePtr(txtLength, txt, key, &size),
                    let raw = String(bytes: UnsafeRawBufferPointer(start: bytes, count: Int(size)), encoding: .utf8)
                else { return nil }
                return raw
            }
            func txtText(_ key: String) -> String? { rawTXT(key).flatMap(LANDiscoveryAdvertisement.displayText) }
            // A DNS-SD instance names an app, receiver, or share. Only an
            // explicit name field from an understood protocol supplies Name.
            let deviceName = service.type == .cast ? txtText("fn") : nil
            let model: String?
            switch service.type {
            case .airPlay: model = rawTXT("model")
            case .airPlayAudio: model = txtText("am")
            case .appleCompanion: model = rawTXT("rpMD")?.trimmingCharacters(in: .whitespaces)
            case .appleMobile: model = txtText("model")
            case .cast: model = txtText("md")
            default: model = nil
            }
            // Pairing services are browsed only for Type/model evidence. Never show pairing tokens or their host names.
            let hostname = service.type.fingerprintOnly ? nil
                : LANDiscoveryAdvertisement.displayText(String(target.dropLast()))
            let homeKitCategory = service.type == .homeKit
                ? LANDiscoveryAdvertisement.homeKitCategory(from: rawTXT("ci")) : nil
            let printingFeatures: Set<LANPrintingFeature>
            if service.type.isPrinting {
                printingFeatures = LANPrintingFeature.advertised(color: txtText("Color"), duplex: txtText("Duplex"), scan: txtText("Scan"))
            } else { printingFeatures = [] }
            browser.lookup(target, resolved: Resolved(
                key: .init(host: .init(target: target, interface: index), instance: service.rawName, service: service.type),
                service: service, deviceName: deviceName, manufacturer: nil, model: model, hostname: hostname,
                homeKitCategory: homeKitCategory, printingFeatures: printingFeatures,
                serviceMetadata: LANServiceField.advertised(by: service.type, instance: service.rawName, txt: rawTXT)
            ))
        }, context)
        if let reference = install(reference, error: error) { resolving[reference] = service }
    }

    private func lookup(_ target: String, resolved: Resolved) {
        var reference: DNSServiceRef?
        let protocols = kDNSServiceProtocol_IPv4 | (includeIPv6 ? kDNSServiceProtocol_IPv6 : 0)
        let error = DNSServiceGetAddrInfo(
            &reference, DNSServiceFlags(kDNSServiceFlagsForceMulticast), interface,
            DNSServiceProtocol(protocols), target,
            { reference, flags, index, error, hostname, address, _, context in
                guard let context, let reference else { return }
                let browser = Unmanaged<LANDiscoveryBonjour>.fromOpaque(context).takeUnretainedValue()
                guard error == kDNSServiceErr_NoError, index == browser.interface,
                    let resolved = browser.addressing[reference], let hostname,
                    String(validatingCString: hostname)?.lowercased() == resolved.key.host.target,
                    let address
                else { return }
                let endpoint: LANDiscoveryEndpoint
                switch Int32(address.pointee.sa_family) {
                case AF_INET:
                    endpoint = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                        .ipv4(UInt32(bigEndian: $0.pointee.sin_addr.s_addr))
                    }
                case AF_INET6 where browser.includeIPv6:
                    guard let ipv6 = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1, {
                        LANDiscoveryLinkLocalIPv6($0.pointee, on: index)
                    }) else { return }
                    endpoint = .ipv6(ipv6)
                default: return
                }
                browser.record(endpoint, resolved: resolved, added: flags & kDNSServiceFlagsAdd != 0)
            }, context
        )
        if let reference = install(reference, error: error) { addressing[reference] = resolved }
    }

    private func record(_ endpoint: LANDiscoveryEndpoint, resolved: Resolved, added: Bool) {
        guard added else {
            if seen[resolved.key]?.contains(endpoint) == true { markCorrelationIncomplete() }
            return
        }
        guard seen[resolved.key]?.contains(endpoint) != true else { return }
        guard emitted < 384 else { markCorrelationIncomplete(); return }
        seen[resolved.key, default: []].insert(endpoint)
        emitted += 1
        continuation.yield(.advertisement(.init(
            endpoint: endpoint, service: resolved.service.type,
            name: resolved.deviceName, manufacturer: resolved.manufacturer,
            model: resolved.model, hostname: resolved.hostname, homeKitCategory: resolved.homeKitCategory,
            printingFeatures: resolved.printingFeatures, serviceMetadata: resolved.serviceMetadata, bonjourKey: resolved.key
        )))
    }

    private func markCorrelationIncomplete() {
        guard !correlationIncomplete else { return }
        correlationIncomplete = true
        continuation.yield(.correlationIncomplete)
    }

    private func install(_ reference: DNSServiceRef?, error: DNSServiceErrorType) -> DNSServiceRef? {
        guard error == kDNSServiceErr_NoError, let reference else { return nil }
        guard DNSServiceSetDispatchQueue(reference, queue) == kDNSServiceErr_NoError else {
            DNSServiceRefDeallocate(reference)
            return nil
        }
        references.insert(reference)
        return reference
    }

    private func release(_ reference: DNSServiceRef) {
        if references.remove(reference) != nil { DNSServiceRefDeallocate(reference) }
    }

    private func stop() {
        guard !stopped else { return }
        stopped = true
        for reference in references { DNSServiceRefDeallocate(reference) }
        references.removeAll()
        resolving.removeAll()
        addressing.removeAll()
        continuation.finish()
    }
}

/// A link-local PTR is supplemental display evidence only. DNS-SD delivers
/// expanded RDATA, not the original DNS message (RFC 1035, sections 3.1 and 3.3.12).
struct LANDiscoveryLocalPTR {
    let address: UInt32
    private(set) var hostname: String?
    private var ambiguous = false

    init(address: UInt32) { self.address = address }

    var owner: String {
        LANDiscoverySubnet.string(address).split(separator: ".").reversed().joined(separator: ".") + ".in-addr.arpa."
    }

    mutating func record(owner: String, data: Data, added: Bool) {
        guard !ambiguous, owner.lowercased() == self.owner, let name = Self.decode(data) else { return }
        // Discard withdrawn or conflicting bindings for the entire observation.
        guard added, hostname == nil || hostname?.lowercased() == name.lowercased() else {
            hostname = nil
            ambiguous = true
            return
        }
        hostname = name
    }

    static func decode(_ data: Data) -> String? {
        // Accept exactly one host label and the local suffix. Reject compressed
        // pointers, service instances, display controls and truncated labels.
        guard let size = data.first, (1...63).contains(size),
            data.count == Int(size) + 8, data.last == 0,
            data.suffix(7).first == 5,
            String(data: data.suffix(6).dropLast(), encoding: .ascii)?.lowercased() == "local",
            let label = String(data: data.dropFirst().prefix(Int(size)), encoding: .utf8),
            !label.hasPrefix("-"), !label.hasSuffix("-"), !label.hasPrefix("_"),
            label.unicodeScalars.allSatisfy({ $0 == "-" || $0 == "_" || CharacterSet.alphanumerics.contains($0) })
        else { return nil }
        return label + ".local"
    }
}

/// One bounded observation for the missing hostnames of already-discovered
/// IPv4 rows. No calls to a unicast resolver, including on empty/error replies.
private final class LANDiscoveryHostnameLookup: @unchecked Sendable {
    static let limit = 24
    private let queue = DispatchQueue(label: "WiFiLens.LANDiscoveryHostnames")
    private let interface: UInt32
    // This queue owns the callbacks, references and completion, including cancellation before start.
    private var records: [DNSServiceRef: LANDiscoveryLocalPTR] = [:]
    private var completion: CheckedContinuation<[UInt32: String], Never>?
    private var stopped = false

    private init(interface: UInt32) { self.interface = interface }

    static func resolve(interface: UInt32, addresses: [UInt32]) async -> [UInt32: String] {
        guard !Task.isCancelled, interface > 0, !addresses.isEmpty else { return [:] }
        let lookup = LANDiscoveryHostnameLookup(interface: interface)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { completion in
                lookup.queue.async { lookup.start(addresses, completion: completion) }
            }
        } onCancel: {
            lookup.queue.async { lookup.stop(cancelled: true) }
        }
    }

    private func start(_ addresses: [UInt32], completion: CheckedContinuation<[UInt32: String], Never>) {
        guard !stopped else { completion.resume(returning: [:]); return }
        self.completion = completion
        let deadline = DispatchTime.now() + .milliseconds(700)
        for address in addresses.prefix(Self.limit) {
            let record = LANDiscoveryLocalPTR(address: address)
            var reference: DNSServiceRef?
            let error = DNSServiceQueryRecord(
                &reference, DNSServiceFlags(kDNSServiceFlagsForceMulticast), interface, record.owner,
                UInt16(kDNSServiceType_PTR), UInt16(kDNSServiceClass_IN),
                { reference, flags, index, error, name, type, rrclass, length, bytes, ttl, context in
                    guard let reference, let context else { return }
                    let lookup = Unmanaged<LANDiscoveryHostnameLookup>.fromOpaque(context).takeUnretainedValue()
                    guard error == kDNSServiceErr_NoError else {
                        if lookup.records.removeValue(forKey: reference) != nil { DNSServiceRefDeallocate(reference) }
                        return
                    }
                    guard index == lookup.interface, type == kDNSServiceType_PTR, rrclass == kDNSServiceClass_IN,
                        let name, let owner = String(validatingCString: name), let bytes, (9...71).contains(length)
                    else { return }
                    lookup.records[reference]?.record(
                        owner: owner, data: Data(bytes: bytes, count: Int(length)),
                        added: flags & kDNSServiceFlagsAdd != 0 && ttl > 0
                    )
                }, Unmanaged.passUnretained(self).toOpaque()
            )
            guard error == kDNSServiceErr_NoError, let reference else { continue }
            guard DNSServiceSetDispatchQueue(reference, queue) == kDNSServiceErr_NoError else {
                DNSServiceRefDeallocate(reference)
                continue
            }
            records[reference] = record
        }
        guard !records.isEmpty else { stop(); return }
        // Strong ownership for the lifetime of all unretained C callbacks.
        queue.asyncAfter(deadline: deadline) { self.stop() }
    }

    private func stop(cancelled: Bool = false) {
        guard !stopped else { return }
        stopped = true
        var results: [UInt32: String] = [:]
        for (reference, record) in records {
            DNSServiceRefDeallocate(reference)
            if !cancelled, let hostname = record.hostname { results[record.address] = hostname }
        }
        records.removeAll()
        completion?.resume(returning: results)
        completion = nil
    }
}

/// Direct on-link SSDP replies carry types and can advertise a root description.
enum LANDiscoverySSDP {
    struct Scope: Sendable {
        let onLink: LANDiscoverySubnet
        let requested: [LANDiscoverySubnet]
        let own: [UInt32]

        init(onLink: LANDiscoverySubnet, requested: LANDiscoverySubnet, own: [UInt32]) {
            self.init(onLink: onLink, requested: [requested], own: own)
        }

        init(onLink: LANDiscoverySubnet, requested: [LANDiscoverySubnet], own: [UInt32]) {
            self.onLink = onLink
            self.requested = requested
            self.own = own
        }

        func contains(_ address: UInt32) -> Bool {
            onLink.hosts.contains(address) && requested.contains { $0.hosts.contains(address) }
        }
        func allows(_ address: UInt32) -> Bool { contains(address) && !own.contains(address) }
    }

    fileprivate enum DeviceID: Hashable, Sendable {
        case uuid(UUID)
        // Older responders sometimes use an opaque non-UUID token. This is
        // a case-sensitive binder within one sender and description URL,
        // never a persistent identity or an identifier across addresses.
        case scopedToken(String)
    }

    struct Description: Equatable, Sendable {
        let name: String?
        let manufacturer: String?
        let modelName: String?
        let modelNumber: String?
        fileprivate let udn: DeviceID?
        fileprivate let deviceType: String?

        var model: String? { modelName ?? modelNumber }
    }

    struct DescriptionDocument: Sendable {
        let root: Description
        fileprivate let embedded: [Description]
    }

    struct DescriptionRequest: Hashable, Sendable {
        let address: UInt32
        let location: URL
    }

    fileprivate struct Claim: Sendable {
        let request: DescriptionRequest
        let udn: DeviceID
        let target: String
    }

    struct Response: Sendable {
        fileprivate let advertisement: LANDiscoveryAdvertisement
        fileprivate let address: UInt32
        fileprivate let claim: Claim?
    }

    /// The scan is already scoped to a single interface. Within that scan
    /// the literal sender, exact description location and announced identity
    /// must all match before supplying any address-row fields.
    struct DescriptionPlan: Sendable {
        private let responses: [Response]
        let requests: [DescriptionRequest]

        init(_ responses: [Response]) {
            self.responses = responses
            let claims = Dictionary(grouping: responses.compactMap(\.claim), by: { $0.request.address })
            requests = Array(claims.keys.sorted().lazy.compactMap { address -> DescriptionRequest? in
                guard let atAddress = claims[address], let request = atAddress.first?.request,
                    atAddress.allSatisfy({ $0.request == request })
                else { return nil }
                return request
            }.prefix(4))
        }

        func advertisements(with documents: [DescriptionRequest: DescriptionDocument]) -> [LANDiscoveryAdvertisement] {
            let claims = Dictionary(grouping: responses.compactMap(\.claim), by: \.request)
            let roots = Dictionary(uniqueKeysWithValues: requests.compactMap { request -> (DescriptionRequest, Description)? in
                guard let document = documents[request], let atLocation = claims[request],
                    let rootID = document.root.udn,
                    !document.embedded.contains(where: { $0.udn == rootID })
                else { return nil }

                // Different advertised identities can share a document, but
                // only a matched root can describe an IP row. An unrelated
                // root or a conflicting device type must not give this address
                // the name or hardware of an arbitrary child or sibling.
                guard atLocation.allSatisfy({ claim in
                    if claim.udn == rootID {
                        return claim.target == LANDiscoveryService.upnpDevice.rawValue
                            || claim.target == document.root.deviceType
                    }
                    guard claim.target != LANDiscoveryService.upnpDevice.rawValue else { return false }
                    let embedded = document.embedded.filter { $0.udn == claim.udn }
                    return embedded.count == 1 && embedded.first?.deviceType == claim.target
                }) else { return nil }
                return (request, document.root)
            })

            struct AddressService: Hashable {
                let address: UInt32
                let service: LANDiscoveryService
            }
            var advertisements: [AddressService: LANDiscoveryAdvertisement] = [:]
            for reply in responses {
                let observation = reply.advertisement
                let key = AddressService(address: reply.address, service: observation.service)
                let root: Description? = reply.claim.flatMap { claim in
                    guard let root = roots[claim.request], root.udn == claim.udn else { return nil }
                    return root
                }
                let previous = advertisements[key]
                var windows = previous?.reportedWindowsVersions ?? []
                if windows.count < 2 { windows.formUnion(observation.reportedWindowsVersions) }
                var advertisement = LANDiscoveryAdvertisement(address: reply.address, service: observation.service,
                    name: root?.name ?? previous?.name, manufacturer: root?.manufacturer ?? previous?.manufacturer,
                    model: root?.model ?? previous?.model,
                    reportsLinuxKernel: (root != nil && observation.reportsLinuxKernel) || previous?.reportsLinuxKernel == true,
                    reportedWindowsVersions: windows)
                advertisement.upnpRootDeviceType = root?.deviceType.flatMap(LANDiscoveryService.ssdp) ?? previous?.upnpRootDeviceType
                advertisements[key] = advertisement
            }
            return advertisements.keys.sorted { left, right in
                if left.address == right.address { return left.service.priority < right.service.priority }
                return left.address < right.address
            }.compactMap { advertisements[$0] }
        }
    }

    static func discover(
        interface: UInt32, scope: Scope, sink: LANDiscoveryObservationSink
    ) async {
        guard await sink.isCurrent() else { return }
        let worker = Task.detached(priority: .utility) { query(interface: interface, scope: scope, emit: sink.emit) }
        let responses = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled else { return }
        let plan = DescriptionPlan(responses)
        let documents = await withTaskGroup(of: (DescriptionRequest, DescriptionDocument?).self) { group in
            for request in plan.requests {
                group.addTask {
                    guard scope.allows(request.address), await sink.isCurrent() else { return (request, nil) }
                    let fetch = Task.detached(priority: .utility) {
                        LANDiscoveryDescriptionHTTP.fetch(request, interface: interface).flatMap(readDescription)
                    }
                    return await withTaskCancellationHandler {
                        (request, await fetch.value)
                    } onCancel: {
                        fetch.cancel()
                    }
                }
            }
            var result: [DescriptionRequest: DescriptionDocument] = [:]
            for await (request, document) in group { result[request] = document }
            return result
        }
        guard await sink.isCurrent(), !Task.isCancelled else { return }
        for item in plan.advertisements(with: documents) { sink.emit(item) }
    }

    static func validatedLocation(_ value: String, sender: UInt32) -> URL? {
        guard value.utf8.count <= 1_024, let url = URLComponents(string: value),
            url.scheme?.lowercased() == "http", url.host == LANDiscoverySubnet.string(sender),
            url.user == nil, url.password == nil, url.fragment == nil,
            (1...65_535).contains(url.port ?? 80), url.path.hasPrefix("/")
        else { return nil }
        return url.url
    }

    static func readDescription(_ data: Data) -> DescriptionDocument? {
        guard data.count <= 64 * 1024, !data.contains(0), let source = String(data: data, encoding: .utf8),
            !source.localizedCaseInsensitiveContains("<!DOCTYPE"),
            !source.localizedCaseInsensitiveContains("<!ENTITY")
        else { return nil }
        let delegate = DescriptionReader()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), let root = delegate.root else { return nil }
        return DescriptionDocument(root: root, embedded: delegate.embedded)
    }

    private final class DescriptionReader: NSObject, XMLParserDelegate {
        private struct Device {
            let depth: Int
            var fields: [String: String] = [:]
            var seen = Set<String>()
            var ambiguous = Set<String>()

            mutating func reject(_ field: String) {
                ambiguous.insert(field)
                fields[field] = nil
            }

            var description: Description {
                func value(_ field: String) -> String? {
                    fields[field].flatMap(LANDiscoveryAdvertisement.displayText)
                }
                return Description(name: value("friendlyName"), manufacturer: value("manufacturer"),
                    modelName: value("modelName"), modelNumber: value("modelNumber"),
                    udn: fields["UDN"].flatMap { LANDiscoverySSDP.deviceID($0.trimmingCharacters(in: .whitespacesAndNewlines)) },
                    deviceType: fields["deviceType"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
            }
        }

        private(set) var root: Description?
        private(set) var embedded: [Description] = []
        private var path: [String] = []
        private var devices: [Device] = []
        private var documentNamespace: String?
        private let allowed: Set<String> = ["UDN", "deviceType", "friendlyName", "manufacturer", "modelName", "modelNumber"]

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
            qualifiedName: String?, attributes attributeDict: [String: String]
        ) {
            let namespace = namespaceURI ?? ""
            if path.isEmpty {
                guard elementName == "root", namespace.isEmpty || namespace == "urn:schemas-upnp-org:device-1-0"
                else { parser.abortParsing(); return }
                documentNamespace = namespace
            }
            let element = namespace == documentNamespace ? elementName : ""
            path.append(element)
            let depth = path.count
            guard depth <= 24 else { parser.abortParsing(); return }
            if depth == 2 && element == "device" {
                guard root == nil else { parser.abortParsing(); return }
                devices.append(Device(depth: depth))
                return
            }
            guard let index = devices.indices.last else { return }
            let parentDepth = devices[index].depth
            if depth == parentDepth + 2, path[depth - 2] == "deviceList", element == "device" {
                devices.append(Device(depth: depth))
            } else if depth == parentDepth + 1, allowed.contains(element) {
                if !devices[index].seen.insert(element).inserted { devices[index].reject(element) }
            } else if depth == parentDepth + 2, allowed.contains(path[depth - 2]) {
                devices[index].reject(path[depth - 2])
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
            qualifiedName: String?
        ) {
            if let device = devices.last, device.depth == path.count {
                devices.removeLast()
                if device.depth == 2 { root = device.description } else { embedded.append(device.description) }
            }
            _ = path.popLast()
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            appendText(string)
        }

        func parser(_ parser: XMLParser, foundCDATA data: Data) {
            if let text = String(data: data, encoding: .utf8) { appendText(text) }
        }

        private func appendText(_ string: String) {
            guard let index = devices.indices.last, devices[index].depth + 1 == path.count,
                let field = path.last, allowed.contains(field), !devices[index].ambiguous.contains(field)
            else { return }
            devices[index].fields[field, default: ""] += string
        }
    }

    private static func query(
        interface: UInt32, scope: Scope, emit: (LANDiscoveryAdvertisement) -> Void
    ) -> [Response] {
        let payload = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\n"
            + "MAN: \"ssdp:discover\"\r\nMX: 1\r\nST: ssdp:all\r\n\r\n"
        var items: [Response] = []
        var seen: [UInt32: Set<LANDiscoveryService>] = [:]
        LANDiscoveryMulticast.query(interface: interface, port: 1900, payloads: [payload], scope: scope) { address, data in
            if let reply = readResponse(String(decoding: data, as: UTF8.self), sender: address, scope: scope) {
                items.append(reply)
                let service = reply.advertisement.service
                if seen[address, default: []].insert(service).inserted {
                    emit(.init(address: address, service: service, name: nil, manufacturer: nil))
                }
            }
        }
        return items
    }

    static func readResponse(_ response: String, sender: UInt32, scope: Scope) -> Response? {
        guard scope.allows(sender), let service = responseService(response) else { return nil }
        let headers = response.components(separatedBy: "\r\n").dropFirst().prefix(while: { !$0.isEmpty })
        func header(_ key: String) -> String? {
            let matches = headers.filter { $0.lowercased().hasPrefix(key + ":") }
            guard matches.count == 1, let match = matches.first else { return nil }
            return match.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
        }
        let claim: Claim?
        if !headers.contains(where: { $0.first == " " || $0.first == "\t" }),
            let target = header("st")?.lowercased(), let originalUSN = header("usn"), originalUSN.utf8.count <= 256,
            let locationValue = header("location"), let location = validatedLocation(locationValue, sender: sender) {
            let usn = originalUSN.components(separatedBy: "::")
            if usn.count == 2, usn[1].lowercased() == target, let udn = deviceID(usn[0]) {
                claim = Claim(request: DescriptionRequest(address: sender, location: location), udn: udn, target: target)
            } else {
                claim = nil
            }
        } else {
            claim = nil
        }
        let windowsVersion = responseReportsWindowsVersion(response)
        let observed = LANDiscoveryAdvertisement(address: sender, service: service, name: nil, manufacturer: nil,
            reportsLinuxKernel: responseReportsLinuxKernel(response), reportedWindowsVersions: Set(windowsVersion.map { [$0] } ?? []))
        return Response(advertisement: observed, address: sender, claim: claim)
    }

    private static func deviceID(_ value: String) -> DeviceID? {
        guard value.prefix(5).lowercased() == "uuid:" else { return nil }
        let token = String(value.dropFirst(5))
        if token.utf8.count == 36, let uuid = UUID(uuidString: token) { return .uuid(uuid) }

        func asciiAlphanumeric(_ byte: UInt8) -> Bool {
            (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
        }
        let bytes = token.utf8
        guard (8...64).contains(bytes.count),
            let first = bytes.first, let last = bytes.last, asciiAlphanumeric(first), asciiAlphanumeric(last),
            bytes.allSatisfy({ asciiAlphanumeric($0) || $0 == 45 || $0 == 95 })
        else { return nil }
        return .scopedToken(token)
    }

    static func responseReportsLinuxKernel(_ response: String) -> Bool {
        let headers = response.components(separatedBy: "\r\n").dropFirst().prefix(while: { !$0.isEmpty })
        let server = headers.filter { $0.lowercased().hasPrefix("server:") }
        guard server.count == 1, let value = server.first else { return false }
        let bytes = Array(value.dropFirst(7).utf8)
        return bytes.withUnsafeBufferPointer {
            wifi_lens_lan_claims_linux_kernel($0.baseAddress, $0.count) != 0
        }
    }

    /// The UPnP SERVER header separates the declared OS version from the
    /// UPnP protocol version and from the advertised service's product version.
    static func responseReportsWindowsVersion(_ response: String) -> String? {
        let lines = response.components(separatedBy: "\r\n")
        guard lines.first?.hasPrefix("HTTP/1.1 200 ") == true else { return nil }
        let headers = lines.dropFirst().prefix(while: { !$0.isEmpty })
        // Reject line folding rather than treating an ambiguous declaration as canonical.
        guard !headers.contains(where: { $0.first == " " || $0.first == "\t" }) else { return nil }
        let server = headers.filter { $0.lowercased().hasPrefix("server:") }
        guard server.count == 1, let header = server.first, header.utf8.count <= 256 else { return nil }
        let tokens = header.dropFirst(7).split(whereSeparator: { $0 == " " || $0 == "\t" })
        guard tokens.count >= 3, ["upnp/1.0", "upnp/1.1", "upnp/2.0"].contains(tokens[1].lowercased()),
            let separator = tokens[0].firstIndex(of: "/") else { return nil }
        let family = tokens[0][..<separator].lowercased()
        guard family == "windows" || family == "microsoft-windows" else { return nil }
        let value = tokens[0][tokens[0].index(after: separator)...]
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...4).contains(parts.count), parts.allSatisfy({
            (1...6).contains($0.utf8.count) && $0.utf8.allSatisfy { (48...57).contains($0) }
                && ($0.count == 1 || $0.first != "0")
        }) else { return nil }
        return String(value)
    }

    static func responseService(_ response: String) -> LANDiscoveryService? {
        let lines = response.components(separatedBy: "\r\n")
        guard lines.first?.hasPrefix("HTTP/1.1 200 ") == true else { return nil }
        let headers = lines.dropFirst().prefix(while: { !$0.isEmpty })
        var service: LANDiscoveryService?
        var sawType = false
        for header in headers {
            guard let colon = header.firstIndex(of: ":"), header[..<colon].lowercased() == "st" else { continue }
            guard !sawType else { return nil }
            sawType = true
            service = LANDiscoveryService.ssdp(header[header.index(after: colon)...].trimmingCharacters(in: .whitespaces))
        }
        return service
    }
}

/// A description fetch is only for the scanner's same-address UPnP reply. Use
/// the originating interface, not an HTTP client whose system route can change.
enum LANDiscoveryDescriptionHTTP {
    private static let headerLimit = 8 * 1024
    private static let bodyLimit = 64 * 1024
    private static let wireLimit = 96 * 1024
    private static let newline = Data([13, 10])
    private static let headerEnd = Data([13, 10, 13, 10])

    enum Frame: Equatable {
        case more
        case body(Data)
        case invalid
    }

    static func fetch(_ request: LANDiscoverySSDP.DescriptionRequest, interface: UInt32) -> Data? {
        guard interface > 0, !Task.isCancelled,
            let url = LANDiscoverySSDP.validatedLocation(request.location.absoluteString, sender: request.address),
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            let port = UInt16(exactly: components.port ?? 80), let host = components.host
        else { return nil }
        let path = components.percentEncodedPath + (components.percentEncodedQuery.map { "?" + $0 } ?? "")
        guard path.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }

        let fd = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var index = interface
        var noSignal: Int32 = 1
        guard setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &index, socklen_t(MemoryLayout.size(ofValue: index))) == 0,
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout.size(ofValue: noSignal))) == 0,
            fcntl(fd, F_SETFL, O_NONBLOCK) != -1, !Task.isCancelled
        else { return nil }

        let deadline = ContinuousClock.now + .milliseconds(1_250)
        var idleDeadline = ContinuousClock.now + .seconds(1)
        var address = sockaddr_in()
        let length = socklen_t(MemoryLayout<sockaddr_in>.size)
        address.sin_len = UInt8(length)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = request.address.bigEndian
        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, length) }
        }
        if connected != 0 {
            guard errno == EINPROGRESS || errno == EINTR,
                ready(fd, events: Int16(POLLOUT), deadline: min(deadline, idleDeadline))
            else { return nil }
            var error: Int32 = 0
            var errorLength = socklen_t(MemoryLayout.size(ofValue: error))
            guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &errorLength) == 0, error == 0 else { return nil }
            idleDeadline = ContinuousClock.now + .seconds(1)
        }

        let authority = port == 80 ? host : "\(host):\(port)"
        let bytes = Data("GET \(path) HTTP/1.1\r\nHost: \(authority)\r\nAccept-Encoding: identity\r\nConnection: close\r\n\r\n".utf8)
        var offset = 0
        while offset < bytes.count {
            guard ready(fd, events: Int16(POLLOUT), deadline: min(deadline, idleDeadline)) else { return nil }
            let sent = bytes.withUnsafeBytes { data in
                Darwin.send(fd, data.baseAddress?.advanced(by: offset), data.count - offset, 0)
            }
            if sent < 0, errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR { continue }
            guard sent > 0 else { return nil }
            offset += sent
            idleDeadline = ContinuousClock.now + .seconds(1)
        }

        var wire = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while ready(fd, events: Int16(POLLIN), deadline: min(deadline, idleDeadline)) {
            let count = buffer.withUnsafeMutableBytes { Darwin.recv(fd, $0.baseAddress, $0.count, 0) }
            if count < 0, errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR { continue }
            guard count >= 0, wire.count + count <= wireLimit else { return nil }
            if count > 0 { idleDeadline = ContinuousClock.now + .seconds(1) }
            wire.append(contentsOf: buffer.prefix(count))
            switch frame(wire, atEOF: count == 0) {
            case .body(let body): return body
            case .invalid: return nil
            case .more: break
            }
        }
        return nil
    }

    private static func ready(_ fd: Int32, events: Int16, deadline: ContinuousClock.Instant) -> Bool {
        var descriptor = pollfd(fd: fd, events: events, revents: 0)
        while !Task.isCancelled, ContinuousClock.now < deadline {
            descriptor.revents = 0
            let result = poll(&descriptor, 1, 50)
            if result < 0 && errno == EINTR { continue }
            if result == 0 { continue }
            guard result > 0, !Task.isCancelled, ContinuousClock.now < deadline else { return false }
            return descriptor.revents & events != 0
                || (events == Int16(POLLIN) && descriptor.revents & Int16(POLLHUP) != 0)
        }
        return false
    }

    static func frame(_ wire: Data, atEOF: Bool) -> Frame {
        guard wire.count <= wireLimit else { return .invalid }
        guard let split = wire.range(of: headerEnd) else {
            return atEOF || wire.count > headerLimit ? .invalid : .more
        }
        guard split.upperBound <= headerLimit else { return .invalid }
        let lines = String(decoding: wire[..<split.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let status = lines.first?.split(separator: " ", maxSplits: 2) ?? []
        guard status.count >= 2, status[0] == "HTTP/1.1" || status[0] == "HTTP/1.0", status[1] == "200"
        else { return .invalid }
        var framing: [String: String] = [:]
        let tokenPunctuation: Set<UInt8> = [33, 35, 36, 37, 38, 39, 42, 43, 45, 46, 94, 95, 96, 124, 126]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { return .invalid }
            let name = line[..<colon]
            guard !name.isEmpty, name.utf8.allSatisfy({
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || tokenPunctuation.contains($0)
            }) else { return .invalid }
            let value = line[line.index(after: colon)...]
            guard value.utf8.allSatisfy({ $0 == 9 || ($0 >= 32 && $0 != 127) }) else { return .invalid }
            let key = name.lowercased()
            guard ["content-length", "transfer-encoding", "content-encoding"].contains(key) else { continue }
            guard framing[key] == nil else { return .invalid }
            framing[key] = value.trimmingCharacters(in: .whitespaces).lowercased()
        }
        guard framing["content-encoding"] == nil || framing["content-encoding"] == "identity" else { return .invalid }
        let body = wire[split.upperBound...]
        if let encoding = framing["transfer-encoding"] {
            guard encoding == "chunked", framing["content-length"] == nil else { return .invalid }
            return chunked(body, atEOF: atEOF)
        }
        if let value = framing["content-length"] {
            guard !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }), let expected = Int(value),
                expected <= bodyLimit, body.count <= expected else { return .invalid }
            if body.count == expected { return .body(Data(body)) }
            return atEOF ? .invalid : .more
        }
        guard body.count <= bodyLimit else { return .invalid }
        return atEOF ? .body(Data(body)) : .more
    }

    private static func chunked(_ wire: Data, atEOF: Bool) -> Frame {
        var cursor = wire.startIndex
        var result = Data()
        while cursor <= wire.endIndex {
            guard let line = wire.range(of: newline, in: cursor..<wire.endIndex) else {
                return atEOF || wire.endIndex - cursor > 128 ? .invalid : .more
            }
            guard line.lowerBound - cursor <= 128,
                let token = wire[cursor..<line.lowerBound].split(separator: 59, omittingEmptySubsequences: false).first,
                !token.isEmpty, token.utf8Hex,
                let count = Int(String(decoding: token, as: UTF8.self), radix: 16),
                count <= bodyLimit - result.count
            else { return .invalid }
            cursor = line.upperBound
            if count == 0 {
                let remainder = wire[cursor...]
                if remainder == newline { return .body(result) }
                if remainder.count < newline.count, newline.starts(with: remainder), !atEOF { return .more }
                return .invalid
            }
            guard wire.endIndex - cursor >= count + newline.count else { return atEOF ? .invalid : .more }
            let end = cursor + count
            guard wire[end..<(end + newline.count)] == newline else { return .invalid }
            result.append(contentsOf: wire[cursor..<end])
            cursor = end + newline.count
        }
        return .invalid
    }
}

private extension Collection where Element == UInt8 {
    var utf8Hex: Bool {
        allSatisfy { (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }
    }
}

/// Receive replies to bounded standard discovery messages; no endpoint URL is followed here.
private enum LANDiscoveryMulticast {
    static func query(
        interface: UInt32, port: UInt16, payloads: [String], scope: LANDiscoverySSDP.Scope,
        onReply: (UInt32, Data) -> Void
    ) {
        guard interface > 0, !Task.isCancelled else { return }
        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return }
        defer { close(fd) }

        var index = interface
        var ttl: UInt8 = 1
        guard setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &index, socklen_t(MemoryLayout.size(ofValue: index))) == 0,
            setsockopt(fd, IPPROTO_IP, IP_MULTICAST_IFINDEX, &index, socklen_t(MemoryLayout.size(ofValue: index))) == 0,
            setsockopt(fd, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, socklen_t(MemoryLayout.size(ofValue: ttl))) == 0,
            fcntl(fd, F_SETFL, O_NONBLOCK) != -1
        else { return }

        let length = socklen_t(MemoryLayout<sockaddr_in>.size)
        var destination = sockaddr_in()
        destination.sin_len = UInt8(length)
        destination.sin_family = sa_family_t(AF_INET)
        destination.sin_port = port.bigEndian
        destination.sin_addr.s_addr = UInt32(0xEFFFFFFA).bigEndian // 239.255.255.250
        var sentAny = false
        for payload in payloads {
            let bytes = Array(payload.utf8)
            let sent = withUnsafePointer(to: &destination) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { target in
                    bytes.withUnsafeBytes { sendto(fd, $0.baseAddress, $0.count, 0, target, length) }
                }
            }
            sentAny = sentAny || sent == bytes.count
        }
        guard sentAny else { return }

        var events = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let deadline = ContinuousClock.now + .milliseconds(1_650)
        var packet = [UInt8](repeating: 0, count: 8_192)
        var packets = 0
        while !Task.isCancelled, ContinuousClock.now < deadline, packets < 128 {
            let ready = poll(&events, 1, 75)
            if ready < 0 && errno == EINTR { continue }
            if ready < 0 || (ready > 0 && events.revents & Int16(POLLIN) == 0) { break }
            guard ready > 0 else { continue }
            var from = sockaddr_in()
            var size = length
            let count = withUnsafeMutablePointer(to: &from) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sender in
                    packet.withUnsafeMutableBytes { recvfrom(fd, $0.baseAddress, $0.count, 0, sender, &size) }
                }
            }
            guard count > 0 else { continue }
            packets += 1
            let address = UInt32(bigEndian: from.sin_addr.s_addr)
            guard from.sin_family == AF_INET, count < packet.count, scope.allows(address) else { continue }
            onReply(address, Data(packet.prefix(count)))
        }
    }
}

enum LANDiscoveryWSD {
    private static let soap = "http://www.w3.org/2003/05/soap-envelope"
    private static let discovery = "http://schemas.xmlsoap.org/ws/2005/04/discovery"
    private static let addressing = "http://schemas.xmlsoap.org/ws/2004/08/addressing"
    private static let modern = "http://docs.oasis-open.org/ws-dd/ns/discovery/2009/01"
    private static let modernAddressing = "http://www.w3.org/2005/08/addressing"

    static func discover(interface: UInt32, scope: LANDiscoverySSDP.Scope, sink: LANDiscoveryObservationSink) async {
        guard await sink.isCurrent() else { return }
        let worker = Task.detached(priority: .utility) {
            var items = [LANDiscoveryAdvertisement]()
            let legacyID = "urn:uuid:" + UUID().uuidString.lowercased()
            let modernID = "urn:uuid:" + UUID().uuidString.lowercased()
            func probe(id: String, discovery: String, addressing: String, to: String, replyTo: String) -> String {
                """
                <s:Envelope xmlns:s="\(soap)" xmlns:a="\(addressing)" xmlns:d="\(discovery)">
                <s:Header><a:Action>\(discovery)/Probe</a:Action><a:MessageID>\(id)</a:MessageID>
                <a:To>\(to)</a:To><a:ReplyTo><a:Address>\(replyTo)</a:Address></a:ReplyTo></s:Header>
                <s:Body><d:Probe/></s:Body></s:Envelope>
                """
            }
            let probes = [
                probe(id: legacyID, discovery: discovery, addressing: addressing,
                    to: "urn:schemas-xmlsoap-org:ws:2005:04:discovery", replyTo: addressing + "/role/anonymous"),
                probe(id: modernID, discovery: modern, addressing: modernAddressing,
                    to: "urn:docs-oasis-open-org:ws-dd:ns:discovery:2009:01", replyTo: modernAddressing + "/anonymous"),
            ]
            LANDiscoveryMulticast.query(interface: interface, port: 3702, payloads: probes, scope: scope) { host, data in
                for service in types(in: data, matchingAny: [legacyID, modernID]) {
                    let item = LANDiscoveryAdvertisement(address: host, service: service, name: nil, manufacturer: nil)
                    if !items.contains(item) {
                        items.append(item)
                        sink.emit(item)
                    }
                }
            }
        }
        await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
    }

    static func types(in data: Data, matching id: String) -> Set<LANDiscoveryService> {
        types(in: data, matchingAny: [id])
    }

    private static func types(in data: Data, matchingAny ids: Set<String>) -> Set<LANDiscoveryService> {
        guard data.count <= 8192, !data.contains(0), let source = String(data: data, encoding: .utf8),
            !source.localizedCaseInsensitiveContains("<!DOCTYPE"), !source.localizedCaseInsensitiveContains("<!ENTITY")
        else { return [] }
        let delegate = Reader()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = true
        parser.shouldReportNamespacePrefixes = true
        parser.delegate = delegate
        guard parser.parse(), let reply = delegate.replyTo, ids.contains(reply) else { return [] }
        return delegate.recognized
    }

    private final class Reader: NSObject, XMLParserDelegate {
        private struct Element: Equatable {
            let name: String
            let namespace: String
        }
        private var path: [Element] = []
        private var mappings: [String: [String]] = [:]
        private var text = ""
        private var relations = 0
        var replyTo: String?
        var recognized = Set<LANDiscoveryService>()

        func parser(_ parser: XMLParser, didStartMappingPrefix prefix: String, toURI namespaceURI: String) {
            mappings[prefix, default: []].append(namespaceURI)
        }

        func parser(_ parser: XMLParser, didEndMappingPrefix prefix: String) { _ = mappings[prefix]?.popLast() }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
            qualifiedName qName: String?, attributes attributeDict: [String: String]
        ) {
            path.append(.init(name: elementName, namespace: namespaceURI ?? ""))
            text = ""
            if path.count > 16 { parser.abortParsing() }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            defer { _ = path.popLast(); text = "" }
            guard path.first == .init(name: "Envelope", namespace: soap) else { return }
            if path.count == 3, path[1] == .init(name: "Header", namespace: soap), elementName == "RelatesTo",
                namespaceURI == addressing || namespaceURI == modernAddressing {
                relations += 1
                replyTo = relations == 1 ? text.trimmingCharacters(in: .whitespacesAndNewlines) : nil
                return
            }
            guard path.count == 5, path[1] == .init(name: "Body", namespace: soap),
                let ns = namespaceURI, ns == discovery || ns == modern,
                path[2] == .init(name: "ProbeMatches", namespace: ns),
                path[3] == .init(name: "ProbeMatch", namespace: ns), elementName == "Types"
            else { return }

            for item in text.split(whereSeparator: \.isWhitespace) {
                let parts = item.split(separator: ":", omittingEmptySubsequences: false)
                guard parts.count == 2, let declared = mappings[String(parts[0])]?.last else { continue }
                switch (declared, parts[1]) {
                case ("http://www.onvif.org/ver10/network/wsdl", "NetworkVideoTransmitter"):
                    recognized.insert(.onvifVideo)
                case ("http://schemas.microsoft.com/windows/2006/08/wdp/print", "PrintDevice"):
                    recognized.insert(.wsdPrinter)
                case ("http://schemas.microsoft.com/windows/2006/08/wdp/scan", "ScanDevice"):
                    recognized.insert(.wsdScanner)
                default: break
                }
            }
        }
    }
}

struct LANDiscoveryProgress: Equatable, Sendable {
    struct AddressCheck: Equatable, Sendable {
        let address: UInt32
        let completed: Bool
    }

    let attempted: Int
    let total: Int
    let reply: LANDiscoveryReply?
    let check: AddressCheck?

    init(attempted: Int, total: Int, reply: LANDiscoveryReply?, check: AddressCheck? = nil) {
        self.attempted = attempted
        self.total = total
        self.reply = reply
        self.check = check
    }
}

struct LANDiscoveryScanner: Sendable {
    enum Outcome: Equatable, Sendable {
        case completed(replies: [String], incomplete: Bool)
        case noEligibleAddresses
        case unavailable
        case permissionDenied
        case networkChanged
        case cancelled
    }

    let connection: @Sendable () async -> LANDiscoveryConnection?
    let probe: @Sendable (DiagnosticGatewayTarget) async -> GatewayPingSample

    init() {
        let pinger = GatewayPinger()
        self.init(connection: { await LANDiscoveryConnection.current() }, probeSample: {
            await pinger.sample(target: $0)
        })
    }

    init(
        connection: @escaping @Sendable () async -> LANDiscoveryConnection?,
        probe: @escaping @Sendable (DiagnosticGatewayTarget) async -> GatewayProbeOutcome
    ) {
        self.init(connection: connection, probeSample: { GatewayPingSample(outcome: await probe($0)) })
    }

    init(
        connection: @escaping @Sendable () async -> LANDiscoveryConnection?,
        probeSample: @escaping @Sendable (DiagnosticGatewayTarget) async -> GatewayPingSample
    ) {
        self.connection = connection
        self.probe = probeSample
    }

    func scan(
        _ subnet: LANDiscoverySubnet,
        on initial: LANDiscoveryConnection,
        onProgress: @MainActor @Sendable (LANDiscoveryProgress) -> Void = { _ in }
    ) async -> Outcome {
        await scan(addressGroups: [Array(subnet.hosts)], on: initial, onProgress: onProgress)
    }

    fileprivate func scan(
        addressGroups: [[UInt32]],
        on initial: LANDiscoveryConnection,
        onProgress: @MainActor @Sendable (LANDiscoveryProgress) -> Void
    ) async -> Outcome {
        guard !Task.isCancelled else { return .cancelled }
        let localAddresses = Set(initial.interfaceAddresses)
        let groups = addressGroups.map { $0.filter { !localAddresses.contains($0) } }
        let total = groups.reduce(0) { $0 + $1.count }
        guard total > 0 else { return .noEligibleAddresses }
        await onProgress(.init(attempted: 0, total: total, reply: nil))
        var replies: [UInt32] = []
        var completed = 0
        var attempted = 0
        let batchSize = 24
        // Drain every group before moving to the next entered subnet.
        for addresses in groups {
            for start in stride(from: 0, to: addresses.count, by: batchSize) {
                guard !Task.isCancelled else { return .cancelled }
                let current = await connection()
                guard !Task.isCancelled else { return .cancelled }
                guard current == initial else { return .networkChanged }

                let end = min(start + batchSize, addresses.count)
                await withTaskGroup(of: (UInt32, GatewayPingSample).self) { group in
                    for value in addresses[start..<end] {
                        group.addTask {
                            guard !Task.isCancelled else { return (value, GatewayPingSample(outcome: .cancelled)) }
                            let target = DiagnosticGatewayTarget(
                                interfaceName: initial.route.interfaceName,
                                interfaceIndex: initial.route.interfaceIndex,
                                address: LANDiscoverySubnet.string(value)
                            )
                            return (value, await probe(target))
                        }
                    }
                    for await (value, result) in group {
                        guard !Task.isCancelled else {
                            group.cancelAll()
                            break
                        }
                        attempted += 1
                        let reply: LANDiscoveryReply?
                        let didComplete: Bool
                        switch result.outcome {
                        case .replied(let milliseconds):
                            replies.append(value)
                            completed += 1
                            didComplete = true
                            reply = LANDiscoveryReply(
                                address: LANDiscoverySubnet.string(value), latency: milliseconds,
                                replyTTL: initial.subnet?.hosts.contains(value) == true ? result.replyTTL : nil
                            )
                        case .noReply:
                            completed += 1
                            didComplete = true
                            reply = nil
                        case .localTimeout, .executionFailed, .notTested, .cancelled:
                            didComplete = false
                            reply = nil
                        }
                        await onProgress(.init(attempted: attempted, total: total, reply: reply,
                            check: .init(address: value, completed: didComplete)))
                    }
                }
            }
        }
        guard !Task.isCancelled else { return .cancelled }
        let current = await connection()
        guard !Task.isCancelled else { return .cancelled }
        guard current == initial else { return .networkChanged }
        guard completed > 0 else { return .unavailable }
        return .completed(
            replies: replies.sorted().map(LANDiscoverySubnet.string),
            incomplete: completed != total
        )
    }
}

enum LANDiscoveryMode: Hashable, Sendable {
    case current
    case custom
}

/// Keep raw host and service-instance keys private to the observation. A user-facing name is never a join key.
struct LANDiscoveryBonjourAffinity: Sendable {
    var incomplete = false
    private var endpointsByService: [LANDiscoveryBonjourKey: Set<LANDiscoveryEndpoint>] = [:]

    mutating func record(_ endpoint: LANDiscoveryEndpoint, key: LANDiscoveryBonjourKey) {
        endpointsByService[key, default: []].insert(endpoint)
    }

    var pairs: [LANDiscoveryLinkLocalIPv6: UInt32] {
        guard !incomplete else { return [:] }
        var endpointsByHost: [LANDiscoveryBonjourKey.Host: Set<LANDiscoveryEndpoint>] = [:]
        var hostsByEndpoint: [LANDiscoveryEndpoint: Set<LANDiscoveryBonjourKey.Host>] = [:]
        for (service, endpoints) in endpointsByService {
            endpointsByHost[service.host, default: []].formUnion(endpoints)
            for endpoint in endpoints { hostsByEndpoint[endpoint, default: []].insert(service.host) }
        }

        var result: [LANDiscoveryLinkLocalIPv6: UInt32] = [:]
        for (service, endpoints) in endpointsByService {
            // Both families must have been returned for one service, and no other observation may contradict this pair.
            guard endpoints.count == 2, endpointsByHost[service.host] == endpoints,
                endpoints.allSatisfy({ hostsByEndpoint[$0]?.count == 1 })
            else { continue }
            var ipv4: UInt32?
            var ipv6: LANDiscoveryLinkLocalIPv6?
            for endpoint in endpoints {
                switch endpoint {
                case .ipv4(let address): ipv4 = address
                case .ipv6(let address): ipv6 = address
                }
            }
            if let ipv4, let ipv6 { result[ipv6] = ipv4 }
        }
        return result
    }
}

struct LANDiscoveryRunScope: Equatable, Sendable {
    let id: UUID
    let connection: LANDiscoveryConnection
}

@MainActor @Observable
final class LANDiscoverySession {
    var scannedSubnet: String?
    var outcome: LANDiscoveryScanner.Outcome?
    var rows: [LANDiscoveryReply] = []
    var selectedRowID: LANDiscoveryReply.ID?
    var identities: [UInt32: LANDiscoveryIdentity] = [:]
    var ipv6Identities: [LANDiscoveryLinkLocalIPv6: LANDiscoveryIdentity] = [:]
    var identifying = false
    var attempted = 0
    var total = 0
    var rangeProgress: [LANDiscoveryRangeProgress] = []
    var networkScope: LANDiscoveryRunScope?

    func recordRangeCheck(_ check: LANDiscoveryProgress.AddressCheck) {
        for index in rangeProgress.indices {
            rangeProgress[index].record(address: check.address, completed: check.completed)
        }
    }

    func deviceCount(in subnet: LANDiscoverySubnet) -> Int {
        rows.count { row in
            !row.isOwnBonjourAddress && LANDiscoverySubnet.address(row.address).map(subnet.hosts.contains) == true
        }
    }

    var hasPresentedRun: Bool {
        outcome != nil || total > 0 || scannedSubnet != nil || !rangeProgress.isEmpty || !rows.isEmpty
    }

    var includesOwnBonjourAddress: Bool { rows.contains(where: \.isOwnBonjourAddress) }
    var remoteRowCount: Int { rows.count - (includesOwnBonjourAddress ? 1 : 0) }

    var selectedRow: LANDiscoveryReply? {
        guard let selectedRowID else { return nil }
        return rows.first { $0.id == selectedRowID }
    }

    func record(
        _ item: LANDiscoveryAdvertisement, source: LANDiscoverySource, interfaceName: String, isOwnBonjourAddress: Bool = false
    ) {
        let row: LANDiscoveryReply
        switch item.endpoint {
        case .ipv4(let ipv4):
            let address = LANDiscoverySubnet.string(ipv4)
            if isOwnBonjourAddress, let existing = rows.first(where: \.isOwnBonjourAddress), existing.address != address { return }
            identities[ipv4, default: LANDiscoveryIdentity()].record(item)
            row = .init(address: address, latency: nil, sources: [source], isOwnBonjourAddress: isOwnBonjourAddress)
        case .ipv6(let ipv6):
            ipv6Identities[ipv6, default: LANDiscoveryIdentity()].record(item)
            row = .init(address: ipv6.scoped(to: interfaceName), latency: nil, sources: [source], ipv6: ipv6)
        }
        if let index = rows.firstIndex(where: { $0.id == row.id }) {
            rows[index].sources.insert(source)
        } else {
            rows.append(row)
        }
    }

    func recordPing(_ reply: LANDiscoveryReply) {
        if let index = rows.firstIndex(where: { $0.id == reply.id }) {
            guard !rows[index].isOwnBonjourAddress else { return }
            var result = reply
            result.sources.formUnion(rows[index].sources)
            result.additionalIPv6Address = rows[index].additionalIPv6Address
            rows[index] = result
        } else {
            rows.append(reply)
        }
    }

    func correlate(_ affinity: LANDiscoveryBonjourAffinity, interfaceName: String) {
        for (ipv6, ipv4) in affinity.pairs {
            let ipv4Address = LANDiscoverySubnet.string(ipv4)
            guard let ipv4Row = rows.firstIndex(where: {
                $0.address == ipv4Address && $0.sources.contains(.bonjour) && !$0.isOwnBonjourAddress
            }),
                let ipv6Row = rows.firstIndex(where: { $0.ipv6 == ipv6 }),
                let ipv6Identity = ipv6Identities[ipv6]
            else { continue }

            if selectedRowID == rows[ipv6Row].id { selectedRowID = rows[ipv4Row].id }
            rows[ipv4Row].additionalIPv6Address = ipv6.scoped(to: interfaceName)
            identities[ipv4, default: LANDiscoveryIdentity()].absorb(ipv6Identity)
            rows.remove(at: ipv6Row)
            ipv6Identities[ipv6] = nil
        }
    }

    func identity(for row: LANDiscoveryReply) -> LANDiscoveryIdentity? {
        if let ipv6 = row.ipv6 { return ipv6Identities[ipv6] }
        return LANDiscoverySubnet.address(row.address).flatMap { identities[$0] }
    }

    func missingHostnames(in scope: LANDiscoverySSDP.Scope) -> [UInt32] {
        let addresses = rows.compactMap { row -> UInt32? in
            guard row.ipv6 == nil, let address = LANDiscoverySubnet.address(row.address),
                scope.allows(address), identities[address]?.hostname == nil else { return nil }
            return address
        }
        return Array(addresses.sorted().prefix(LANDiscoveryHostnameLookup.limit))
    }

}

/// One in-memory owner per main window. A view can be removed by the shell's
/// permission gates without ending the window or discarding its sessions.
@MainActor @Observable
public final class LANDeviceDiscoveryWindowState {
    var mode: LANDiscoveryMode = .current
    var inspectorSizing = LANDiscoveryInspectorSizing()
    var customSubnets: [LANDiscoverySubnetDraft] = [.init()]
    private var customEditingDraft: [LANDiscoverySubnetDraft]?

    var isEditingCustomSubnets: Bool { customEditingDraft != nil }

    var customEditorRows: [LANDiscoverySubnetDraft] {
        get { customEditingDraft ?? customSubnets }
        set {
            if customEditingDraft != nil {
                customEditingDraft = newValue
            } else {
                customSubnets = newValue
            }
        }
    }

    func beginCustomSubnetEditing() {
        guard mode == .custom, activeMode == nil, customSession.hasPresentedRun, customEditingDraft == nil else { return }
        customEditingDraft = customSubnets
    }

    func cancelCustomSubnetEditing() {
        customEditingDraft = nil
    }


    public var toolbarSelection: SecondaryToolbarItemID {
        get { mode == .current ? .lanDiscoveryCurrent : .lanDiscoveryCustom }
        set {
            switch newValue {
            case .lanDiscoveryCurrent: mode = .current
            case .lanDiscoveryCustom: mode = .custom
            default: break
            }
        }
    }
    private let currentSession = LANDiscoverySession()
    private let customSession = LANDiscoverySession()
    private let makeScanner: @MainActor () -> LANDiscoveryScanner
    private let checkPermission: @Sendable () async -> LocalNetworkPermissionEvidence
    private let advertisements: @Sendable (UInt32, Bool) -> AsyncStream<LANDiscoveryBonjourEvent>
    private let discoverSSDP: LANDiscoveryServiceCollector
    private let discoverWSD: LANDiscoveryServiceCollector
    private let lookupHostnames: (@Sendable (UInt32, [UInt32]) async -> [UInt32: String])?
    private let networkChanges: (@Sendable () -> AsyncStream<Void>)?
    @ObservationIgnored private var networkObservationTask: Task<Void, Never>?
    private(set) var activeMode: LANDiscoveryMode?
    private(set) var scanTask: Task<Void, Never>?
    private var runID: UUID?
    private var mcpInFlight = false
    private var mcpCancelled = false

    func cancelMCPScan() {
        guard mcpInFlight else { return }
        mcpCancelled = true
        cancelScan()
    }

    func scanFromMCP(timeoutDuration: Duration = .seconds(45)) async -> MCPInventoryResult {
        guard !mcpInFlight, scanTask == nil else { return .failure("busy") }
        guard !Task.isCancelled else { return .failure("cancelled") }
        mcpInFlight = true
        mcpCancelled = false
        defer { mcpInFlight = false }

        let id = UUID()
        startRun(id: id, mode: .current, requested: nil)
        guard let task = scanTask else { return .failure("unavailable") }
        let timeout = Task { [weak self] in
            do { try await Task.sleep(for: timeoutDuration) } catch { return false }
            guard let self, self.acceptsResults(for: id) else { return false }
            self.cancelScan()
            return true
        }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        timeout.cancel()
        if await timeout.value { return .failure("timedOut", id: id) }
        guard !Task.isCancelled, !mcpCancelled else { return .failure("cancelled", id: id) }
        if task.isCancelled, currentSession.outcome != .networkChanged { return .failure("cancelled", id: id) }
        return mcpResult(for: currentSession, id: id)
    }

    private func mcpResult(for session: LANDiscoverySession, id: UUID) -> MCPInventoryResult {
        let status: String
        switch session.outcome {
        case .completed(_, let incomplete): status = incomplete ? "incomplete" : "completed"
        case .noEligibleAddresses: status = "completed"
        case .permissionDenied: return .failure("permissionDenied", id: id)
        case .networkChanged: return .failure("networkChanged", id: id)
        case .cancelled: return .failure("cancelled", id: id)
        default: return .failure("unavailable", id: id)
        }
        let rows = session.rows.prefix(256).map { row in
            // Like the table, keep the row's own observation when no identity was advertised.
            let identity = session.identity(for: row) ?? LANDiscoveryIdentity()
            let guess = identity.fingerprint(ttl: row.replyTTL)
            var evidence = row.sources.map(\.rawValue).sorted()
            if row.latency != nil { evidence.append("ICMP") }
            if identity.reverseHostname != nil { evidence.append("mDNS PTR") }
            return MCPInventoryResult.Row(
                address: row.address, declaredType: identity.typeLabel ?? identity.explicitProtocolType,
                inferredType: guess.device, inferredSystem: guess.platform,
                inferredBrand: guess.inferredBrand, evidence: evidence
            )
        }
        return .init(status: status, runID: id, observedCount: session.rows.count, rows: rows)
    }

    public convenience init() {
        self.init(
            makeScanner: { LANDiscoveryScanner() },
            checkPermission: { await LocalNetworkPermissionEvidence.check() },
            advertisements: { LANDiscoveryBonjour.advertisements(interface: $0, includeIPv6: $1) },
            discoverSSDP: { await LANDiscoverySSDP.discover(interface: $0, scope: $1, sink: $2) },
            discoverWSD: { await LANDiscoveryWSD.discover(interface: $0, scope: $1, sink: $2) },
            lookupHostnames: { await LANDiscoveryHostnameLookup.resolve(interface: $0, addresses: $1) },
            networkChanges: { LANDiscoveryNetworkNotifications.changes() }
        )
    }

    init(
        makeScanner: @escaping @MainActor () -> LANDiscoveryScanner,
        checkPermission: @escaping @Sendable () async -> LocalNetworkPermissionEvidence,
        advertisements: @escaping @Sendable (UInt32, Bool) -> AsyncStream<LANDiscoveryBonjourEvent> = { _, _ in
            AsyncStream { $0.finish() }
        },
        discoverSSDP: @escaping LANDiscoveryServiceCollector = { _, _, _ in },
        discoverWSD: @escaping LANDiscoveryServiceCollector = { _, _, _ in },
        lookupHostnames: (@Sendable (UInt32, [UInt32]) async -> [UInt32: String])? = nil,
        networkChanges: (@Sendable () -> AsyncStream<Void>)? = nil
    ) {
        self.makeScanner = makeScanner
        self.checkPermission = checkPermission
        self.advertisements = advertisements
        self.discoverSSDP = discoverSSDP
        self.discoverWSD = discoverWSD
        self.lookupHostnames = lookupHostnames
        self.networkChanges = networkChanges
    }

    deinit { networkObservationTask?.cancel() }

    var visibleSession: LANDiscoverySession { session(for: mode) }

    func session(for mode: LANDiscoveryMode) -> LANDiscoverySession {
        mode == .current ? currentSession : customSession
    }

    public func cancelScan() {
        guard let activeMode, let scanTask, !scanTask.isCancelled else { return }
        scanTask.cancel()
        session(for: activeMode).identifying = false
        session(for: activeMode).outcome = .cancelled
    }

    public func endWindowSession() {
        networkObservationTask?.cancel()
        networkObservationTask = nil
        cancelScan()
    }

    private func acceptsResults(for id: UUID) -> Bool {
        runID == id && scanTask?.isCancelled == false
    }

    func start(allowsCustomSubnet: Bool, useEditingDraft: Bool = false) {
        guard scanTask == nil, !mcpInFlight else { return }
        let scanMode = mode
        let requested: LANDiscoveryCustomPlan?
        if scanMode == .custom {
            let draft = useEditingDraft ? customEditorRows : customSubnets
            guard allowsCustomSubnet, let plan = LANDiscoveryCustomPlan.evaluate(draft).plan else { return }
            if useEditingDraft && customEditingDraft != nil {
                customSubnets = draft
                customEditingDraft = nil
            }
            requested = plan
        } else {
            requested = nil
        }
        startRun(id: UUID(), mode: scanMode, requested: requested)
    }

    private func startRun(id: UUID, mode scanMode: LANDiscoveryMode, requested: LANDiscoveryCustomPlan?) {
        let session = session(for: scanMode)
        session.scannedSubnet = nil
        session.outcome = nil
        session.selectedRowID = nil
        session.rows = []
        session.identities = [:]
        session.ipv6Identities = [:]
        session.identifying = false
        session.attempted = 0
        session.total = 0
        session.rangeProgress = []
        session.networkScope = nil
        runID = id
        activeMode = scanMode
        let scanner = makeScanner()
        let checkPermission = checkPermission
        let advertisements = advertisements
        let discoverSSDP = discoverSSDP
        let discoverWSD = discoverWSD
        let lookupHostnames = lookupHostnames
        let retainedScopes = recordedNetworkScopes()
        scanTask = Task { [weak self, weak session] in
            defer {
                if let self, self.runID == id {
                    if Task.isCancelled, session?.outcome == nil {
                        session?.identifying = false
                        session?.outcome = .cancelled
                    }
                    self.runID = nil
                    self.activeMode = nil
                    self.scanTask = nil
                }
            }
            let connection = await scanner.connection()
            guard self?.acceptsResults(for: id) == true else { return }
            self?.invalidateChangedScopes(retainedScopes, current: connection)
            guard let initial = connection,
                let subnets = requested?.subnets ?? initial.subnet.map({ [$0] }),
                let firstSubnet = subnets.first
            else {
                session?.outcome = .unavailable
                return
            }
            if initial.route.interfaceIndex == 0 || initial.route.interfaceName == "lo0" {
                session?.outcome = .unavailable
                return
            }
            session?.networkScope = .init(id: id, connection: initial)
            self?.observeNetwork(using: scanner.connection)
            session?.scannedSubnet = subnets.count == 1 ? firstSubnet.label : nil
            if requested != nil {
                let own = Set(initial.interfaceAddresses)
                session?.rangeProgress = subnets.map { subnet in
                    LANDiscoveryRangeProgress(subnet: subnet, total: subnet.hosts.count - own.count(where: subnet.hosts.contains))
                }
            }
            let permission = await checkPermission()
            guard self?.acceptsResults(for: id) == true else { return }
            guard permission != .blocked else {
                session?.outcome = .permissionDenied
                return
            }
            let authorizedConnection = await scanner.connection()
            guard self?.acceptsResults(for: id) == true else { return }
            guard authorizedConnection == initial else {
                self?.invalidateChangedScopes(current: authorizedConnection)
                return
            }
            let scopeIsCurrent: @Sendable () async -> Bool = { [weak self] in
                guard !Task.isCancelled else { return false }
                let current = await scanner.connection()
                guard !Task.isCancelled else { return false }
                if current != initial {
                    await MainActor.run {
                        guard let self, self.acceptsResults(for: id) else { return }
                        self.invalidateChangedScopes(current: current)
                    }
                    return false
                }
                return true
            }
            let discoveryScope = initial.subnet.flatMap { local -> LANDiscoverySSDP.Scope? in
                guard subnets.contains(where: { local.contains($0.network) || $0.contains(local.network) }) else { return nil }
                return .init(onLink: local, requested: subnets, own: initial.interfaceAddresses)
            }
            session?.identifying = discoveryScope != nil
            let record: @MainActor @Sendable (LANDiscoveryAdvertisement, LANDiscoverySource) -> Void = { [weak self, weak session] item, source in
                guard self?.acceptsResults(for: id) == true, let session else { return }
                let isOwnBonjourAddress = source == .bonjour
                    && item.endpoint.ipv4.map(initial.interfaceAddresses.contains) == true
                session.record(item, source: source, interfaceName: initial.route.interfaceName, isOwnBonjourAddress: isOwnBonjourAddress)
            }
            let correlate: @MainActor @Sendable (LANDiscoveryBonjourAffinity) -> Void = { [weak self, weak session] affinity in
                guard self?.acceptsResults(for: id) == true, let session else { return }
                session.correlate(affinity, interfaceName: initial.route.interfaceName)
            }
            let result = await withTaskGroup(of: Void.self, returning: LANDiscoveryScanner.Outcome.self) { group in
                if let scope = discoveryScope {
                    let ownIPv6 = scanMode == .current ? initial.ownIPv6 : nil
                    group.addTask {
                        guard await scopeIsCurrent() else { return }
                        var affinity = LANDiscoveryBonjourAffinity()
                        var ownAdvertisements: [(LANDiscoveryAdvertisement, LANDiscoveryBonjourKey.Host)] = []
                        var hostsWithOtherIPv4Addresses = Set<LANDiscoveryBonjourKey.Host>()
                        for await event in advertisements(initial.route.interfaceIndex, ownIPv6 != nil) {
                            guard !Task.isCancelled else { return }
                            switch event {
                            case .correlationIncomplete:
                                affinity.incomplete = true
                            case .advertisement(let item):
                                if let key = item.bonjourKey {
                                    guard key.host.interface == initial.route.interfaceIndex, key.service == item.service else { continue }
                                    if let address = item.endpoint.ipv4, !scope.own.contains(address) {
                                        hostsWithOtherIPv4Addresses.insert(key.host)
                                    }
                                    if ownIPv6 != nil { affinity.record(item.endpoint, key: key) }
                                }
                                switch item.endpoint {
                                case .ipv4(let address):
                                    if !scope.allows(address) {
                                        // Only a validated same-interface Bonjour address may surface the scanner.
                                        // Its addresses remain excluded from ICMP, SSDP, WSD and PTR lookups.
                                        guard scope.contains(address), scope.own.contains(address), initial.route.interfaceIndex > 0,
                                            initial.route.interfaceName != "lo0", let key = item.bonjourKey,
                                            key.host.target.hasSuffix(".local.") else { continue }
                                        ownAdvertisements.append((item, key.host))
                                        continue
                                    }
                                case .ipv6(let address):
                                    guard item.bonjourKey != nil, let ownIPv6, !ownIPv6.contains(address) else { continue }
                                }
                                await record(item, .bonjour)
                            }
                        }
                        guard await scopeIsCurrent() else { return }
                        // Wait for the existing observation window before making a self claim: the same
                        // target must not also resolve to any non-self IPv4 on the selected interface.
                        if !affinity.incomplete {
                            for (item, host) in ownAdvertisements where !hostsWithOtherIPv4Addresses.contains(host) {
                                guard !Task.isCancelled else { return }
                                await record(item, .bonjour)
                            }
                        }
                        if ownIPv6 != nil { await correlate(affinity) }
                    }
                    group.addTask {
                        await Self.recordServiceDiscovery(discoverSSDP, interface: initial.route.interfaceIndex,
                            scope: scope, scopeIsCurrent: scopeIsCurrent) { await record($0, .ssdp) }
                    }
                    group.addTask {
                        await Self.recordServiceDiscovery(discoverWSD, interface: initial.route.interfaceIndex,
                            scope: scope, scopeIsCurrent: scopeIsCurrent) { await record($0, .wsDiscovery) }
                    }
                }
                let progress: @MainActor @Sendable (LANDiscoveryProgress) -> Void = { [weak self, weak session] update in
                    guard self?.acceptsResults(for: id) == true else { return }
                    session?.attempted = update.attempted
                    session?.total = update.total
                    if let check = update.check, requested != nil { session?.recordRangeCheck(check) }
                    if let reply = update.reply { session?.recordPing(reply) }
                }
                let outcome: LANDiscoveryScanner.Outcome
                if let requested {
                    outcome = await scanner.scan(addressGroups: requested.addressGroups, on: initial, onProgress: progress)
                } else {
                    outcome = await scanner.scan(firstSubnet, on: initial, onProgress: progress)
                }
                switch outcome {
                case .completed, .unavailable, .noEligibleAddresses: await group.waitForAll()
                default: group.cancelAll()
                }
                return outcome
            }
            guard self?.acceptsResults(for: id) == true else { return }
            var current = discoveryScope != nil && result != .networkChanged ? await scanner.connection() : initial
            guard self?.acceptsResults(for: id) == true else { return }
            if let scope = discoveryScope, let session, result != .networkChanged,
                current == initial, initial.route.interfaceIndex > 0 {
                let nameAddresses = lookupHostnames == nil ? [] : session.missingHostnames(in: scope)
                if !nameAddresses.isEmpty, let lookupHostnames {
                    let observedNames = await lookupHostnames(initial.route.interfaceIndex, nameAddresses)
                    guard self?.acceptsResults(for: id) == true else { return }
                    current = await scanner.connection()
                    guard self?.acceptsResults(for: id) == true else { return }
                    if current == initial {
                        for address in nameAddresses {
                            guard let name = observedNames[address] else { continue }
                            session.identities[address, default: LANDiscoveryIdentity()].reverseHostname = name
                        }
                    }
                }
            }
            session?.identifying = false
            let finalResult: LANDiscoveryScanner.Outcome
            if result == .networkChanged || current != initial {
                self?.invalidateChangedScopes(current: result == .networkChanged ? nil : current)
                return
            } else if (session?.remoteRowCount ?? 0) > 0, result == .unavailable || result == .noEligibleAddresses {
                finalResult = .completed(replies: [], incomplete: result == .unavailable)
            } else {
                finalResult = result
            }
            session?.outcome = finalResult
        }
    }

    private typealias RecordedNetworkScope = (session: LANDiscoverySession, scope: LANDiscoveryRunScope)

    private func recordedNetworkScopes() -> [RecordedNetworkScope] {
        [currentSession, customSession].compactMap { session in
            session.networkScope.map { (session, $0) }
        }
    }

    private func observeNetwork(using connection: @escaping @Sendable () async -> LANDiscoveryConnection?) {
        guard networkObservationTask == nil, let networkChanges else { return }
        let changes = networkChanges()
        networkObservationTask = Task { [weak self] in
            for await _ in changes {
                guard !Task.isCancelled else { return }
                await self?.revalidateNetwork(using: connection)
            }
        }
    }

    func revalidateNetwork(using connection: @Sendable () async -> LANDiscoveryConnection?) async {
        let recorded = recordedNetworkScopes()
        guard !recorded.isEmpty else { return }
        let current = await connection()
        guard !Task.isCancelled else { return }
        invalidateChangedScopes(recorded, current: current)
    }

    private func invalidateChangedScopes(current: LANDiscoveryConnection?) {
        invalidateChangedScopes(recordedNetworkScopes(), current: current)
    }

    private func invalidateChangedScopes(_ recorded: [RecordedNetworkScope], current: LANDiscoveryConnection?) {
        for (session, scope) in recorded where session.networkScope == scope && scope.connection != current {
            invalidateNetwork(session)
            if runID == scope.id { scanTask?.cancel() }
        }
    }

    private func invalidateNetwork(_ session: LANDiscoverySession) {
        session.identities = [:]
        session.ipv6Identities = [:]
        session.selectedRowID = nil
        session.rows = []
        session.scannedSubnet = nil
        session.attempted = 0
        session.total = 0
        session.rangeProgress = []
        session.networkScope = nil
        session.identifying = false
        session.outcome = .networkChanged
    }

    nonisolated private static func recordServiceDiscovery(
        _ collector: @escaping LANDiscoveryServiceCollector, interface: UInt32, scope: LANDiscoverySSDP.Scope,
        scopeIsCurrent: @escaping @Sendable () async -> Bool,
        record: @escaping @Sendable (LANDiscoveryAdvertisement) async -> Void
    ) async {
        guard await scopeIsCurrent() else { return }
        let (events, continuation) = AsyncStream<LANDiscoveryAdvertisement>.makeStream()
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                defer { continuation.finish() }
                guard !Task.isCancelled else { return }
                await collector(interface, scope, .init(emit: { _ = continuation.yield($0) }, isCurrent: scopeIsCurrent))
            }
            for await item in events {
                guard !Task.isCancelled else { break }
                if let address = item.endpoint.ipv4, scope.allows(address) { await record(item) }
            }
            if Task.isCancelled { group.cancelAll() }
            await group.waitForAll()
        }
    }
}

struct MCPInventoryResult: Encodable, Sendable {
    struct Row: Encodable, Sendable {
        let address: String
        let declaredType: String?
        let inferredType: String?
        let inferredSystem: String?
        let inferredBrand: String?
        let evidence: [String]
    }

    let status: String
    let runID: UUID?
    let observedCount: Int
    let rows: [Row]
    var succeeded: Bool { status == "completed" || status == "incomplete" }
    var truncated: Bool { observedCount > rows.count }

    enum CodingKeys: String, CodingKey { case status, runID, observedCount, rows, truncated }
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(status, forKey: .status)
        try container.encodeIfPresent(runID, forKey: .runID)
        try container.encode(observedCount, forKey: .observedCount)
        try container.encode(rows, forKey: .rows)
        try container.encode(truncated, forKey: .truncated)
    }

    static func failure(_ status: String, id: UUID? = nil) -> Self {
        .init(status: status, runID: id, observedCount: 0, rows: [])
    }
}

public struct LANDeviceDiscoveryPage: View {
    private let allowsCustomSubnet: Bool
    @Bindable private var state: LANDeviceDiscoveryWindowState
    private let customSubnetPreview: AnyView?
    @State private var headerHeight: CGFloat = 40
    @State private var historyHeight: CGFloat = 0
    @State private var showsSubnetOutcomes = false

    public init(
        state: LANDeviceDiscoveryWindowState,
        allowsCustomSubnet: Bool,
        customSubnetPreview: AnyView? = nil
    ) {
        self.state = state
        self.allowsCustomSubnet = allowsCustomSubnet
        self.customSubnetPreview = customSubnetPreview
    }

    private var custom: Bool { state.mode == .custom }
    private var locked: Bool { custom && !allowsCustomSubnet }
    private var runOwnsMode: Bool { state.activeMode == state.mode }
    private var isScanning: Bool { runOwnsMode && session.outcome == nil }
    private var session: LANDiscoverySession { state.visibleSession }
    private var rows: [LANDiscoveryReply] { session.rows }
    private var hasRun: Bool { runOwnsMode || session.hasPresentedRun }
    private var editingPreviousRun: Bool { custom && state.isEditingCustomSubnets && !runOwnsMode }
    private var showsEditor: Bool { custom && !locked && (!hasRun || editingPreviousRun) }
    private var canScan: Bool {
        !custom || LANDiscoveryCustomPlan.evaluate(state.customEditorRows).plan != nil
    }

    public var body: some View {
        GeometryReader { geometry in
            if locked {
                customSubnetPreview
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    commandBar
                    if showsEditor {
                        let budget = LANDiscoverySubnetEditor.availableHeight(
                            pageHeight: geometry.size.height,
                            commandHeight: headerHeight,
                            summaryHeight: editingPreviousRun ? historyHeight : 0,
                            hasDevices: !rows.isEmpty
                        )
                        LANDiscoverySubnetEditor(drafts: $state.customEditorRows,
                            evaluation: LANDiscoveryCustomPlan.evaluate(state.customEditorRows),
                            availableHeight: budget)
                            .disabled(state.activeMode != nil)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 10)
                    }
                    Divider()
                    if editingPreviousRun && hasRun {
                        HStack(spacing: 6) {
                            Text("lan_discovery.previous_results").fontWeight(.semibold)
                            Text(verbatim: "·").accessibilityHidden(true)
                            scopeLabel
                            Spacer(minLength: 0)
                            if !rows.isEmpty { count }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 6)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { historyHeight = $0 }
                        Divider()
                    }
                    workspace
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onChange(of: state.mode) { _, _ in showsSubnetOutcomes = false }
            }
        }
    }

    private var commandBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                commandContext
                Spacer(minLength: 0)
                commandActions
            }
            VStack(alignment: .leading, spacing: 6) {
                commandContext
                HStack {
                    Spacer(minLength: 0)
                    commandActions
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
    }

    @ViewBuilder
    private var commandContext: some View {
        if hasRun && !showsEditor {
            HStack(spacing: 10) {
                scopeSummary
                    .font(.subheadline.weight(.medium))
                if isScanning {
                    SeparatorDot()
                    runningProgress
                } else if !rows.isEmpty {
                    SeparatorDot()
                    count
                    if let notice {
                        Label(notice.title, systemImage: notice.icon)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .accessibilityIdentifier("lan-discovery-status")
                    }
                }
            }
        } else if !hasRun {
            scopeLabel.font(.subheadline.weight(.medium))
        }
    }

    private var commandActions: some View {
        HStack(spacing: 8) {
            if editingPreviousRun {
                Button("lan_discovery.cancel_edit", action: state.cancelCustomSubnetEditing)
                    .accessibilityIdentifier("lan-discovery-cancel-edit")
            } else if custom && hasRun && !runOwnsMode {
                Button("lan_discovery.edit_subnets") {
                    showsSubnetOutcomes = false
                    state.beginCustomSubnetEditing()
                }
                .disabled(state.activeMode != nil)
                .accessibilityIdentifier("lan-discovery-edit-subnets")
            }
            if isScanning {
                Button("lan_discovery.cancel", action: state.cancelScan)
                    .accessibilityIdentifier("lan-discovery-cancel")
            } else {
                Button {
                    showsSubnetOutcomes = false
                    state.start(allowsCustomSubnet: allowsCustomSubnet, useEditingDraft: true)
                } label: {
                    Label("lan_discovery.scan", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(state.activeMode != nil || !canScan)
                .accessibilityIdentifier("lan-discovery-scan")
            }
        }
        .controlSize(.small)
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private var workspace: some View {
        if rows.isEmpty {
            emptyState
        } else {
            GeometryReader { geometry in
                let layout = LANDiscoveryInspectorLayout(availableHeight: geometry.size.height)
                let current = state.inspectorSizing.height(in: layout)
                let hasInspector = session.selectedRow != nil && current > 0
                VStack(spacing: 0) {
                    results
                        .frame(maxHeight: .infinity)
                    if let row = session.selectedRow, hasInspector {
                        Color.clear
                            .frame(height: LANDiscoveryInspectorLayout.dividerHeight)
                            .accessibilityHidden(true)
                        deviceInspector(row)
                            .frame(height: current)
                            .id(row.id)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if hasInspector {
                        LANDiscoveryInspectorResizeHandle(height: current, enabled: layout.canResize) { delta in
                            state.inspectorSizing.resize(by: delta, in: layout)
                        }
                        .frame(width: geometry.size.width, height: SpectrumDividerAppearance.hitThickness)
                        .position(x: geometry.size.width / 2,
                            y: geometry.size.height - current - LANDiscoveryInspectorLayout.dividerHeight / 2)
                    }
                }
            }
            .id(state.mode)
        }
    }

    @ViewBuilder
    private var scopeSummary: some View {
        if custom && !session.rangeProgress.isEmpty {
            Button {
                showsSubnetOutcomes.toggle()
            } label: {
                HStack(spacing: 5) {
                    scopeLabel
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.borderless)
            .help(Text("lan_discovery.subnet_results"))
            .accessibilityHint(Text("lan_discovery.subnet_results"))
            .accessibilityIdentifier("lan-discovery-subnet-results")
            .popover(isPresented: $showsSubnetOutcomes, arrowEdge: .bottom) {
                rangeResults
            }
        } else {
            scopeLabel
        }
    }

    private var scopeLabel: some View {
        Label {
            if custom && session.rangeProgress.count > 1 {
                Text(String.localizedStringWithFormat(
                    String(localized: "lan_discovery.scope_subnet_count"), session.rangeProgress.count))
            } else if let subnet = session.scannedSubnet ?? session.rangeProgress.first?.subnet.label {
                Text(verbatim: subnet).monospacedDigit()
            } else {
                Text(LocalizedStringKey(custom ? "lan_discovery.custom" : "lan_discovery.current"))
            }
        } icon: {
            Image(systemName: "network")
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }

    var rangeResults: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("lan_discovery.subnet_results")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .vertical) {
                rangeOutcomeRows
                ScrollView { rangeOutcomeRows }
                    .scrollBounceBehavior(.basedOnSize)
            }
            .frame(maxHeight: 246)
        }
        .padding(14)
        .frame(width: 324, alignment: .leading)
    }

    private var rangeOutcomeRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(session.rangeProgress) { range in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(verbatim: range.subnet.label)
                        .monospacedDigit()
                        .fontWeight(.medium)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    rangeStatus(range)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
                .font(.callout)
                .padding(.vertical, 5)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("lan-discovery-range-outcome")
            }
        }
    }

    private func rangeStatus(_ range: LANDiscoveryRangeProgress) -> Text {
        let devices = session.deviceCount(in: range.subnet)
        let count = Text(String.localizedStringWithFormat(
            String(localized: "lan_discovery.responding_count"), devices
        ))
        if session.outcome == .permissionDenied { return Text("lan_discovery.range_unavailable") }
        if range.total == 0 { return Text("lan_discovery.no_eligible") }
        if range.checked == range.total {
            if range.completed == 0 && devices == 0 { return Text("lan_discovery.range_unavailable") }
            if range.completed < range.total {
                return Text("lan_discovery.range_partial") + Text(verbatim: " · ") + count
            }
            return count
        }
        if session.outcome == .cancelled { return Text("lan_discovery.cancelled") }
        if session.outcome == .unavailable { return Text("lan_discovery.range_unavailable") }
        if range.checked == 0 { return Text("lan_discovery.range_waiting") }
        return Text(String.localizedStringWithFormat(
            String(localized: "lan_discovery.checked_progress"), range.checked, range.total
        ))
    }

    private var count: some View {
        let format = session.includesOwnBonjourAddress
            ? String(localized: "lan_discovery.other_device_count")
            : String(localized: "lan_discovery.responding_count")
        return Text(String.localizedStringWithFormat(format, session.remoteRowCount))
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .accessibilityIdentifier("lan-discovery-count")
    }

    private var runningProgress: some View {
        HStack(spacing: 6) {
            if session.total <= 0 || (session.identifying && session.attempted == session.total) {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(session.total > 0 ? "lan_discovery.identifying" : "lan_discovery.preparing"))
            } else {
                let detail = String.localizedStringWithFormat(
                    String(localized: "lan_discovery.checked_progress"), session.attempted, session.total
                )
                ProgressView(value: Double(session.attempted), total: Double(session.total))
                    .controlSize(.small)
                    .frame(width: 58)
                    .accessibilityHidden(true)
                Text(verbatim: detail).monospacedDigit()
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("lan-discovery-progress")
    }

    private struct SeparatorDot: View {
        var body: some View {
            Circle()
                .fill(.tertiary)
                .frame(width: 3, height: 3)
                .accessibilityHidden(true)
        }
    }

    private func identity(for row: LANDiscoveryReply) -> LANDiscoveryIdentity {
        session.identity(for: row) ?? LANDiscoveryIdentity()
    }

    private var results: some View {
        @Bindable var session = self.session
        return Table(rows, selection: $session.selectedRowID) {
            TableColumn("lan_discovery.device_name") { row in
                if let name = session.identity(for: row)?.name {
                    Text(verbatim: name).lineLimit(1).help(name)
                } else {
                    Text("lan_discovery.unknown_metadata").foregroundStyle(.secondary)
                }
            }
            .width(min: 105, ideal: 165)
            TableColumn("lan_discovery.address") { row in
                Text(verbatim: row.address).font(.system(.body, design: .monospaced))
                    .lineLimit(1).help(row.address)
            }
            .width(min: 105, ideal: 170)
            TableColumn("lan_discovery.device_type") { row in
                let identity = identity(for: row)
                if let type = identity.typeLabel ?? identity.explicitProtocolType {
                    Text(LocalizedStringKey(type)).lineLimit(1)
                } else if let guess = identity.fingerprint(ttl: row.replyTTL).device {
                    Text(LocalizedStringKey(guess)).lineLimit(1).foregroundStyle(.secondary)
                } else {
                    Text("lan_discovery.unknown_metadata").foregroundStyle(.secondary)
                }
            }
            .width(min: 80, ideal: 125)
            TableColumn("lan_discovery.fp_title") { row in
                if let platform = identity(for: row).fingerprint(ttl: row.replyTTL).platform {
                    Text(LocalizedStringKey(platform)).lineLimit(1)
                } else {
                    Text("lan_discovery.unknown_metadata").foregroundStyle(.secondary)
                }
            }
            .width(min: 95, ideal: 125)
            TableColumn("lan_discovery.response_time") { row in
                if let latency = row.latency {
                    Text(latency, format: .number.precision(.fractionLength(1))).monospacedDigit()
                } else {
                    Text("lan_discovery.unknown_metadata").foregroundStyle(.secondary)
                }
            }
            .width(min: 73, ideal: 85)
        }
        .alternatingRowBackgrounds(.disabled)
        .accessibilityIdentifier("lan-discovery-devices")
    }

    private func deviceInspector(_ row: LANDiscoveryReply) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("lan_discovery.device_details")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 6)
            ScrollView {
                inspectorContents(row, identity: identity(for: row))
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.visible, axes: .vertical)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("lan-discovery-inspector")
    }

    private func inspectorContents(_ row: LANDiscoveryReply, identity: LANDiscoveryIdentity) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 24) {
                    connectionFields(row).frame(minWidth: 225, maxWidth: .infinity, alignment: .leading)
                    identityFields(row, identity: identity)
                        .frame(minWidth: 250, maxWidth: .infinity, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: 10) {
                    connectionFields(row)
                    identityFields(row, identity: identity)
                }
            }
            if !identity.serviceLabels.isEmpty || identity.homeKitAccessoryLabel != nil || !identity.printingFeatures.isEmpty {
                Divider()
                Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 5) {
                    if !identity.serviceLabels.isEmpty {
                        inspectorField("lan_discovery.advertised_services", value: Text(verbatim: localizedList(identity.serviceLabels)))
                    }
                    if let accessory = identity.homeKitAccessoryLabel {
                        inspectorField("lan_discovery.detail_homekit_category", value: Text(LocalizedStringKey(accessory)))
                    }
                    ForEach(identity.serviceDetails) { detail in
                        inspectorField(LocalizedStringKey(detail.field.rawValue), value: Text(verbatim: detail.value))
                    }
                    if !identity.printingFeatures.isEmpty {
                        inspectorField("lan_discovery.detail_printing_capabilities",
                            value: Text(verbatim: localizedList(identity.printingFeatures.map(\.rawValue))))
                    }
                }
            }
        }
        .textSelection(.enabled)
    }

    private func connectionFields(_ row: LANDiscoveryReply) -> some View {
        var sources = row.sources.map(\.rawValue).sorted()
        if row.latency != nil { sources.insert("ICMP", at: 0) }
        return Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 5) {
            inspectorField("lan_discovery.address", value: Text(verbatim: row.address).monospaced())
            if let address = row.additionalIPv6Address {
                inspectorField("lan_discovery.detail_link_local_ipv6", value: Text(verbatim: address).monospaced())
            }
            inspectorField("lan_discovery.detail_discovery_source", value: Text(verbatim: sources.joined(separator: " · ")))
            if let latency = row.latency {
                inspectorField("lan_discovery.response_time",
                    value: Text(latency, format: .number.precision(.fractionLength(1))).monospacedDigit())
            } else {
                inspectorField("lan_discovery.response_time", value: Text("lan_discovery.detail_not_measured"))
            }
            if let ttl = row.replyTTL {
                inspectorField("lan_discovery.detail_reply_ttl",
                    value: Text(Int(ttl), format: .number.grouping(.never)).monospacedDigit())
            }
        }
    }

    private func identityFields(_ row: LANDiscoveryReply, identity: LANDiscoveryIdentity) -> some View {
        let guesses = identity.fingerprint(ttl: row.replyTTL)
        let type = identity.typeLabel ?? identity.explicitProtocolType ?? guesses.device
        return Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 5) {
            inspectorField("lan_discovery.device_name",
                value: identity.name.map { Text(verbatim: $0) } ?? Text("lan_discovery.detail_name_unadvertised"))
            inspectorField("lan_discovery.device_type",
                value: type.map { Text(LocalizedStringKey($0)) } ?? Text("lan_discovery.unknown_metadata"))
            inspectorField("lan_discovery.fp_title",
                value: guesses.platform.map { Text(LocalizedStringKey($0)) } ?? Text("lan_discovery.unknown_metadata"))
            if let manufacturer = identity.manufacturer {
                inspectorField("lan_discovery.detail_manufacturer", value: Text(verbatim: manufacturer))
            }
            if let brand = guesses.inferredBrand {
                inspectorField("lan_discovery.detail_inferred_brand", value: Text(verbatim: brand).foregroundColor(.secondary))
            }
            if let model = identity.model {
                inspectorField("lan_discovery.detail_model", value: Text(verbatim: model))
            }
            if let model = guesses.inferredModel {
                inspectorField("lan_discovery.detail_inferred_model", value: Text(verbatim: model))
            }
            if let appleProduct = identity.appleProductName {
                inspectorField("lan_discovery.detail_recognized_product", value: Text(verbatim: appleProduct))
            }
            if let code = identity.appleModelCode {
                inspectorField("lan_discovery.detail_apple_model_code", value: Text(verbatim: code))
            }
            if let hostname = identity.hostname {
                inspectorField("lan_discovery.network_hostname", value: Text(verbatim: hostname))
            }
        }
    }

    private func inspectorField(_ label: LocalizedStringKey, value: Text) -> some View {
        GridRow(alignment: .top) {
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: true, vertical: false)
            value.font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func localizedList(_ keys: [String]) -> String {
        keys.map { String(localized: String.LocalizationValue($0)) }.joined(separator: " · ")
    }

    private var emptyState: some View {
        let status = notice
        // Match the idle workspaces in Network Self-Check and Targeted Diagnostics.
        return VStack(spacing: 10) {
            Image(systemName: status?.icon ?? "network")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.secondary.opacity(0.5))
                .accessibilityHidden(true)
            Text(status?.title ?? LocalizedStringKey(isScanning ? "lan_discovery.waiting_title" : "lan_discovery.empty_title"))
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(status == nil ? "lan-discovery-empty-state" : "lan-discovery-status")
    }

    private var notice: (title: LocalizedStringKey, icon: String)? {
        switch session.outcome {
        case .completed(_, true): ("lan_discovery.incomplete", "exclamationmark.circle")
        case .completed(_, false):
            session.remoteRowCount == 0
                ? (session.includesOwnBonjourAddress ? "lan_discovery.no_other_discoveries" : "lan_discovery.no_replies", "info.circle")
                : nil
        case .noEligibleAddresses: ("lan_discovery.no_eligible", "info.circle")
        case .unavailable: ("lan_discovery.unavailable", "exclamationmark.circle")
        case .permissionDenied: ("lan_discovery.permission_denied", "lock.shield")
        case .networkChanged: ("lan_discovery.network_changed", "arrow.clockwise")
        case .cancelled: ("lan_discovery.cancelled", "stop.circle")
        case nil: nil
        }
    }
}

/// Window memory grows only from explicit sizing actions, not layout or selection.
struct LANDiscoveryInspectorSizing {
    static let openingHeight: CGFloat = 156

    private(set) var preferredHeight = Self.openingHeight

    func height(in layout: LANDiscoveryInspectorLayout) -> CGFloat {
        layout.clamped(preferredHeight)
    }

    mutating func resize(by delta: CGFloat, in layout: LANDiscoveryInspectorLayout) {
        let current = height(in: layout)
        let resized = layout.clamped(current + delta)
        // At an edge, this is not a change. In particular, don't replace a
        // larger remembered value with the temporary narrow-window clamp.
        guard resized != current else { return }
        preferredHeight = resized
    }
}

/// Sizes the detail pane within the available workspace; it never grows the window.
struct LANDiscoveryInspectorLayout {
    static let dividerHeight = SpectrumDividerAppearance.visibleThickness
    static let heightLimit: CGFloat = 420

    let availableHeight: CGFloat

    var maximum: CGFloat {
        let usable = max(0, availableHeight - Self.dividerHeight)
        let minimumTable = min(108, (usable / 2).rounded(.down))
        let tableSpace = min(164, max(minimumTable, (usable / 3).rounded(.down)))
        return min(Self.heightLimit, max(0, usable - tableSpace))
    }

    var minimum: CGFloat { min(132, maximum) }
    var canResize: Bool { maximum - minimum > 1 }

    func clamped(_ height: CGFloat) -> CGFloat {
        min(maximum, max(minimum, height))
    }
}

private struct LANDiscoveryInspectorResizeHandle: View {
    let height: CGFloat
    let enabled: Bool
    let resize: (CGFloat) -> Void
    @State private var highlighted = false

    var body: some View {
        ZStack {
            Rectangle()
                .fill(enabled && highlighted ? SpectrumDividerAppearance.highlighted : SpectrumDividerAppearance.idle)
                .frame(height: SpectrumDividerAppearance.visibleThickness)
                .allowsHitTesting(false)
            LANDiscoveryInspectorResizeTarget(height: height, enabled: enabled,
                resize: resize, highlight: { highlighted = $0 })
        }
    }
}

private struct LANDiscoveryInspectorResizeTarget: NSViewRepresentable {
    let height: CGFloat
    let enabled: Bool
    let resize: (CGFloat) -> Void
    let highlight: (Bool) -> Void

    func makeNSView(context: Context) -> LANDiscoveryInspectorResizeControl {
        LANDiscoveryInspectorResizeControl(frame: .zero)
    }

    func updateNSView(_ control: LANDiscoveryInspectorResizeControl, context: Context) {
        control.isEnabled = enabled
        control.resize = resize
        control.highlight = highlight
        control.setAccessibilityValue(Int(height.rounded()) as NSNumber)
        control.window?.invalidateCursorRects(for: control)
    }
}

/// A native, keyboard-focusable hit target for the results/inspector split.
final class LANDiscoveryInspectorResizeControl: NSControl {
    private var previousDragY: CGFloat?
    private var hoverAreas: [NSTrackingArea] = []
    private var hovered = false
    private var focused = false
    private var publishedHighlight = false
    var resize: ((CGFloat) -> Void)?
    var highlight: ((Bool) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        focusRingType = .none
        toolTip = String(localized: "lan_discovery.resize_details_hint")
        setAccessibilityElement(true)
        setAccessibilityRole(.splitter)
        setAccessibilityOrientation(.horizontal)
        setAccessibilityIdentifier("lan-discovery-details-divider")
        setAccessibilityLabel(String(localized: "lan_discovery.resize_details"))
        setAccessibilityHelp(String(localized: "lan_discovery.resize_details_hint"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { isEnabled }

    override func becomeFirstResponder() -> Bool {
        guard isEnabled, super.becomeFirstResponder() else { return false }
        focused = true
        updateHighlight()
        return true
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        focused = false
        updateHighlight()
        return true
    }

    private var dragRects: [NSRect] {
        // Match the spectrum hit thickness at the center. Away from the
        // seam, leave the adjacent table and detail header buttons clickable.
        let centralWidth = min(280, max(80, bounds.width - 320))
        return [
            NSRect(x: bounds.minX, y: bounds.midY - 5, width: bounds.width, height: 10),
            NSRect(x: bounds.midX - centralWidth / 2, y: bounds.minY, width: centralWidth, height: bounds.height)
                .intersection(bounds)
        ]
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isEnabled, dragRects.contains(where: { $0.contains(convert(point, from: superview)) }) else { return nil }
        return super.hitTest(point)
    }

    override func resetCursorRects() {
        if isEnabled {
            for rect in dragRects { addCursorRect(rect, cursor: .resizeUpDown) }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        hoverAreas.forEach { removeTrackingArea($0) }
        hoverAreas = dragRects.map {
            NSTrackingArea(rect: $0, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow],
                owner: self, userInfo: nil)
        }
        hoverAreas.forEach { addTrackingArea($0) }
    }

    override func mouseEntered(with event: NSEvent) { updateHover(event) }
    override func mouseMoved(with event: NSEvent) { updateHover(event) }
    override func mouseExited(with event: NSEvent) { updateHover(event) }

    private func updateHover(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        hovered = dragRects.contains { $0.contains(point) }
        updateHighlight()
    }

    private func updateHighlight() {
        let newValue = isEnabled && (focused || hovered || previousDragY != nil)
        guard newValue != publishedHighlight else { return }
        publishedHighlight = newValue
        highlight?(newValue)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        _ = window?.makeFirstResponder(self)
        previousDragY = event.locationInWindow.y
        updateHighlight()
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled, let previousDragY else { return }
        let nextY = event.locationInWindow.y
        self.previousDragY = nextY
        resize?(nextY - previousDragY)
    }

    override func mouseUp(with event: NSEvent) {
        previousDragY = nil
        updateHighlight()
    }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .upArrow where isEnabled: resize?(24)
        case .downArrow where isEnabled: resize?(-24)
        default: super.keyDown(with: event)
        }
    }

    override func accessibilityPerformIncrement() -> Bool { nudge(24) }
    override func accessibilityPerformDecrement() -> Bool { nudge(-24) }

    private func nudge(_ delta: CGFloat) -> Bool {
        guard isEnabled, let resize else { return false }
        resize(delta)
        return true
    }
}
