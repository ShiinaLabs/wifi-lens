import Foundation

public enum TrendDirection { case up, down, stable }

/// Retains recent RSSI readings and full network snapshots per BSSID
/// for live trend indication and chart history. This is not an event log.
/// All access is on @MainActor so no locking is needed.
@MainActor
public final class SignalHistoryStore {
    private var history: [String: [Int]] = [:]
    private var snapshots: [String: [NetworkSnapshot]] = [:]
    private var lastSeen: [String: UInt64] = [:]
    private var recordSequence: UInt64 = 0
    private let maxCount: Int
    private let maxBSSIDs: Int

    public init(maxCount: Int = 20, maxBSSIDs: Int = 512) {
        self.maxCount = max(0, maxCount)
        self.maxBSSIDs = max(0, maxBSSIDs)
    }

    public func record(bssid: String, rssi: Int, snapshot: NetworkSnapshot? = nil) {
        append(bssid: bssid, rssi: rssi, snapshot: snapshot)
        evictOldestNetworks()
    }

    /// Apply the whole scan before eviction so that a returning network's
    /// history survives even if a new network appeared earlier in this scan.
    func recordScan(_ scan: [NetworkSnapshot]) {
        for snapshot in scan {
            append(bssid: snapshot.bssid, rssi: snapshot.rssi, snapshot: snapshot)
        }
        evictOldestNetworks()
    }

    private func append(bssid: String, rssi: Int, snapshot: NetworkSnapshot?) {
        guard maxCount > 0, maxBSSIDs > 0 else { return }
        recordSequence += 1
        lastSeen[bssid] = recordSequence
        // RSSI
        var entries = history[bssid] ?? []
        entries.append(rssi)
        if entries.count > maxCount {
            entries.removeFirst(entries.count - maxCount)
        }
        history[bssid] = entries

        // Snapshot
        if let snap = snapshot {
            var snaps = snapshots[bssid] ?? []
            snaps.append(snap)
            if snaps.count > maxCount {
                snaps.removeFirst(snaps.count - maxCount)
            }
            snapshots[bssid] = snaps
        }
    }

    private func evictOldestNetworks() {
        let excess = lastSeen.count - maxBSSIDs
        guard excess > 0 else { return }
        let oldest = lastSeen.sorted { $0.value < $1.value }.prefix(excess)
        for (bssid, _) in oldest {
            history.removeValue(forKey: bssid)
            snapshots.removeValue(forKey: bssid)
            lastSeen.removeValue(forKey: bssid)
        }
    }

    /// Compare latest reading against the one before it.
    public func trend(for bssid: String) -> (direction: TrendDirection, delta: Int)? {
        guard let entries = history[bssid], entries.count >= 2 else { return nil }
        let prev = entries[entries.count - 2]
        let curr = entries[entries.count - 1]
        let delta = curr - prev
        switch delta {
        case 2...: return (.up, delta)
        case ...(-2): return (.down, delta)
        default: return (.stable, delta)
        }
    }

    /// Raw RSSI history (oldest first) for chart rendering.
    public func rssiHistory(for bssid: String) -> [Int]? {
        guard let entries = history[bssid], entries.count >= 2 else { return nil }
        return entries
    }

    /// Full snapshots (oldest first) for the trend time-series chart and export.
    public func snapshotHistory(for bssid: String) -> [NetworkSnapshot]? {
        guard let snaps = snapshots[bssid], snaps.count >= 2 else { return nil }
        return snaps
    }

    /// All RSSI history currently retained by the trend cache.
    public var allHistory: [String: [Int]] { history }

    /// All snapshots currently retained by the trend cache.
    public var allSnapshots: [String: [NetworkSnapshot]] { snapshots }
}
