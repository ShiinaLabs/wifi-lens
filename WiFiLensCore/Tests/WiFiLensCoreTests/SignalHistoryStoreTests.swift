import Foundation
import Testing

@testable import WiFiLensCore

@Suite @MainActor struct SignalHistoryStoreTests {
    private func makeSnapshot(bssid: String = "aa:bb:cc:dd:ee:01", timestamp: Date, rssi: Int) -> NetworkSnapshot {
        NetworkSnapshot(
            timestamp: timestamp,
            bssid: bssid,
            ssid: "TestNet",
            rssi: rssi,
            channel: 6,
            band: "24",
            phyMode: "ax",
            channelWidth: "20",
            mcs: "",
            nss: "",
            security: "",
            country: "",
            supportsK: false,
            supportsR: false,
            supportsV: false,
            supportsWPA3: false,
            isHiddenSSID: false
        )
    }

    @Test func perBSSIDRSSIHistoryRemainsBounded() {
        let store = SignalHistoryStore(maxCount: 2)
        store.record(bssid: "aa:bb:cc:dd:ee:01", rssi: -80)
        store.record(bssid: "aa:bb:cc:dd:ee:01", rssi: -70)
        store.record(bssid: "aa:bb:cc:dd:ee:01", rssi: -60)

        #expect(store.rssiHistory(for: "aa:bb:cc:dd:ee:01") == [-70, -60])
    }

    @Test func perBSSIDSnapshotsRemainAvailableForTrendHistory() {
        let store = SignalHistoryStore(maxCount: 2)
        let first = Date(timeIntervalSince1970: 100)
        let second = Date(timeIntervalSince1970: 101)
        store.record(bssid: "aa:bb:cc:dd:ee:01", rssi: -70, snapshot: makeSnapshot(timestamp: first, rssi: -70))
        store.record(bssid: "aa:bb:cc:dd:ee:01", rssi: -60, snapshot: makeSnapshot(timestamp: second, rssi: -60))

        #expect(store.snapshotHistory(for: "aa:bb:cc:dd:ee:01")?.map(\.timestamp) == [first, second])
        #expect(store.allSnapshots["aa:bb:cc:dd:ee:01"]?.map(\.rssi) == [-70, -60])
    }

    @Test func scanEvictsAbsentNetworkWithoutLosingReturningNetworkHistory() {
        let store = SignalHistoryStore(maxCount: 2, maxBSSIDs: 2)
        let time = Date(timeIntervalSince1970: 100)
        let returning = "aa:bb:cc:dd:ee:01"
        let absent = "aa:bb:cc:dd:ee:02"
        let newcomer = "aa:bb:cc:dd:ee:03"
        store.recordScan([
            makeSnapshot(bssid: returning, timestamp: time, rssi: -80),
            makeSnapshot(bssid: absent, timestamp: time, rssi: -70),
        ])
        store.recordScan([
            makeSnapshot(bssid: newcomer, timestamp: time, rssi: -65),
            makeSnapshot(bssid: returning, timestamp: time, rssi: -60),
        ])

        #expect(store.rssiHistory(for: returning) == [-80, -60])
        #expect(store.snapshotHistory(for: returning)?.map(\.rssi) == [-80, -60])
        #expect(Set(store.allHistory.keys) == [returning, newcomer])
        #expect(Set(store.allSnapshots.keys) == [returning, newcomer])

        store.record(bssid: absent, rssi: -77)
        #expect(store.rssiHistory(for: absent) == nil)
        #expect(store.allSnapshots[absent] == nil)
        #expect(store.allHistory[absent] == [-77])
    }
}
