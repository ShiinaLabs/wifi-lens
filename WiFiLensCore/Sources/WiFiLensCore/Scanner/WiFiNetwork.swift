import CoreWLAN
import Foundation

public struct WiFiNetwork: Sendable, Identifiable {
    public var id: String { "\(bssid)-\(channel.channelNumber)-\(channel.band.rawValue)" }
    public let ssid: String?
    public let bssid: String
    public let rssi: Int
    public let channel: WiFiChannel
    let isIBSS: Bool
    let ieData: Data?
    private(set) var parsedInformationElements: IEData?

    /// Raw inputs can still be projected by standalone callers. A production
    /// observation prepares one value and passes it to each of its consumers.
    var informationElements: IEData? {
        parsedInformationElements ?? ieData.map { IEParser.parse(data: $0) }
    }

    func preparingInformationElements() -> Self {
        guard parsedInformationElements == nil, let ieData else { return self }
        var prepared = self
        prepared.parsedInformationElements = IEParser.parse(data: ieData)
        return prepared
    }

    public init?(from cwNetwork: CWNetwork) {
        guard let wlanChannel = cwNetwork.wlanChannel else { return nil }
        ssid = cwNetwork.ssid
        bssid = cwNetwork.bssid ?? "unknown"
        rssi = cwNetwork.rssiValue
        channel = WiFiChannel(from: wlanChannel)
        isIBSS = cwNetwork.ibss
        ieData = cwNetwork.informationElementData
    }

    public init(ssid: String?, bssid: String, rssi: Int, channel: WiFiChannel, ieData: Data? = nil) {
        self.ssid = ssid
        self.bssid = bssid
        self.rssi = rssi
        self.channel = channel
        self.isIBSS = false
        self.ieData = ieData
    }
}
