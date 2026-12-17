import Darwin
import Foundation
import SwiftFTR

protocol GatewayProbeProviding: Sendable {
    func probe(host: String, attemptID: UUID) async -> GatewayProbeOutcome
    func probe(target: DiagnosticGatewayTarget, attemptID: UUID) async -> GatewayProbeOutcome
}

struct GatewayPingSample: Equatable, Sendable {
    let outcome: GatewayProbeOutcome
    var replyTTL: UInt8? = nil
}

actor GatewayPinger {
    private static let totalTimeout: Duration = .milliseconds(1500)
    private let performPing: @Sendable (String, PingConfig) async throws -> PingResult
    private let interfaceIndex: @Sendable (String) -> UInt32

    public init() {
        let swiftFTR = SwiftFTR()
        self.performPing = { host, config in
            try await swiftFTR.ping(to: host, config: config)
        }
        self.interfaceIndex = { if_nametoindex($0) }
    }

    init(
        performPing: @escaping @Sendable (String, PingConfig) async throws -> PingResult,
        interfaceIndex: @escaping @Sendable (String) -> UInt32 = { if_nametoindex($0) }
    ) {
        self.performPing = performPing
        self.interfaceIndex = interfaceIndex
    }

    func ping(host: String) async -> Double? {
        guard case .replied(let milliseconds) = await probe(host: host, attemptID: UUID()) else { return nil }
        return milliseconds
    }

    func ping(target: DiagnosticGatewayTarget) async -> Double? {
        guard case .replied(let milliseconds) = await probe(target: target, attemptID: UUID()) else { return nil }
        return milliseconds
    }

    func probe(host: String, attemptID: UUID) async -> GatewayProbeOutcome {
        await sample(host: host, interface: nil).outcome
    }

    func probe(target: DiagnosticGatewayTarget, attemptID: UUID) async -> GatewayProbeOutcome {
        await sample(target: target).outcome
    }

    func sample(target: DiagnosticGatewayTarget) async -> GatewayPingSample {
        guard interfaceIndex(target.interfaceName) == target.interfaceIndex else {
            return GatewayPingSample(outcome: .executionFailed)
        }
        return await sample(host: target.address, interface: target.interfaceName)
    }

    private func sample(host: String, interface: String?) async -> GatewayPingSample {
        guard !Task.isCancelled else { return GatewayPingSample(outcome: .cancelled) }
        let config = PingConfig(
            count: 1,
            interval: 0,
            timeout: 1,
            interface: interface
        )
        let performPing = self.performPing
        return await withTaskGroup(of: GatewayPingSample.self) { group in
            group.addTask {
                do {
                    let result = try await performPing(host, config)
                    guard let response = result.responses.first else { return GatewayPingSample(outcome: .executionFailed) }
                    guard let seconds = response.rtt else {
                        // MiniFTR also returns an empty RTT for a packet it could not send.
                        let outcome: GatewayProbeOutcome = result.statistics.sent > 0 ? .noReply : .executionFailed
                        return GatewayPingSample(outcome: outcome)
                    }
                    guard seconds.isFinite, seconds >= 0 else { return GatewayPingSample(outcome: .executionFailed) }
                    let ttl = response.ttl.flatMap { UInt8(exactly: $0) }.flatMap { $0 > 0 ? $0 : nil }
                    return GatewayPingSample(outcome: .replied(milliseconds: seconds * 1000), replyTTL: ttl)
                } catch {
                    return GatewayPingSample(outcome: Task.isCancelled ? .cancelled : .executionFailed)
                }
            }
            group.addTask {
                do {
                    try await Task.sleep(for: Self.totalTimeout)
                    return GatewayPingSample(outcome: .localTimeout)
                } catch {
                    return GatewayPingSample(outcome: .cancelled)
                }
            }
            let outcome = await group.next() ?? GatewayPingSample(outcome: .executionFailed)
            group.cancelAll()
            return outcome
        }
    }
}
