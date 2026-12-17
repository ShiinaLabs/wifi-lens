import AppKit
import CFNetwork
import Darwin
import Foundation
import Network
import Observation
import Testing
import os

@testable import WiFiLensCore
@testable import WiFi_Lens

extension NetworkDiagnosticsTests {
    @Test("IPv6 route parser recognizes an active default route")
    func ipv6RouteParserRecognizesActiveDefaultRoute() {
        let output = """
            route to: ::
            destination: ::
            mask: default
            gateway: fdfe:dcba:9876::
            interface: utun6
            flags: <UP,GATEWAY,DONE,PRCLONING,GLOBAL>
            """

        #expect(
            DiagnosticIPv6RouteParser.parse(
                output: output,
                interfaceIndices: ["utun6": 22]
            ) == .init(interfaceName: "utun6", interfaceIndex: 22)
        )
    }

    @Test("route selection follows the kernel-selected interface")
    func routeSelectionUsesKernelInterface() {
        let output = """
               route to: default
            destination: default
                   mask: default
                gateway: 192.0.2.1
              interface: en7
                  flags: <UP,GATEWAY,DONE,STATIC,PRCLONING,GLOBAL>
            """

        let result = DiagnosticRouteParser.parse(
            output: output,
            interfaceIndices: ["en0": 4, "en7": 12]
        )

        #expect(
            result
                == .selected(
                    .init(
                        interfaceName: "en7",
                        interfaceIndex: 12,
                        address: "192.0.2.1"
                    )))

        let firstOrder = DiagnosticRouteParser.parse(
            output: output,
            interfaceIndices: ["en0": 4, "en7": 12]
        )
        let reversedOrder = DiagnosticRouteParser.parse(
            output: output,
            interfaceIndices: ["en7": 12, "en0": 4]
        )

        #expect(firstOrder == reversedOrder)
        #expect(
            firstOrder
                == .selected(
                    .init(
                        interfaceName: "en7",
                        interfaceIndex: 12,
                        address: "192.0.2.1"
                    )))
        #expect(
            DiagnosticRouteParser.parse(
                output: output,
                interfaceIndices: ["en0": 4, "en7": 12]
            )
                == .selected(
                    .init(
                        interfaceName: "en7",
                        interfaceIndex: 12,
                        address: "192.0.2.1"
                    )))
    }

    @Test("route parser recognizes an active tunnel default without a gateway")
    func routeParserRecognizesTunnelDefaultWithoutGateway() {
        let output = """
            destination: default
            interface: utun6
            flags: <UP,DONE,CLONING,STATIC,GLOBAL>
            """

        let result = DiagnosticRouteParser.parse(
            output: output,
            interfaceIndices: ["utun6": 22]
        )

        #expect(result == .tunneled(.init(interfaceName: "utun6", interfaceIndex: 22)))
    }

    @Test("route parser rejects invalid, ambiguous, and unsupported default routes")
    func routeParserRejectsInvalidDefaultRoutes() {
        let ambiguousOutput = """
            destination: default
            gateway: 192.0.2.1
            gateway: 192.0.2.254
            interface: en7
            flags: <UP,GATEWAY>
            """

        #expect(
            DiagnosticRouteParser.parse(
                output: ambiguousOutput,
                interfaceIndices: ["en7": 12]
            ) == .ambiguous)

        let addresses = ["0.0.0.0", "224.0.0.1", "255.255.255.255", "not-an-ip"]

        for address in addresses {
            let output = "destination: default\ngateway: \(address)\ninterface: en7\nflags: <UP,GATEWAY>"
            let result = DiagnosticRouteParser.parse(
                output: output,
                interfaceIndices: ["en7": 12]
            )
            #expect(result == .unavailable)
        }

        let linkLayer = "destination: default\ngateway: link#4\ninterface: en7\nflags: <UP,GATEWAY>"
        let tunnel = "destination: default\ngateway: 192.0.2.1\ninterface: utun3\nflags: <UP,GATEWAY>"

        #expect(
            DiagnosticRouteParser.parse(
                output: linkLayer,
                interfaceIndices: ["en7": 12]
            ) == .unsupported)
        #expect(
            DiagnosticRouteParser.parse(
                output: tunnel,
                interfaceIndices: ["utun3": 20]
            ) == .tunneled(.init(interfaceName: "utun3", interfaceIndex: 20)))

        let missingRouteOutput = "gateway: 192.0.2.1\ninterface: en7\nflags: <UP,GATEWAY>"

        #expect(
            DiagnosticRouteParser.parse(
                output: missingRouteOutput,
                interfaceIndices: ["en7": 12]
            ) == .unavailable)

        let records = [
            "destination: default\ngateway: 192.0.2.1\ninterface: en7\nflags: <GATEWAY>",
            "destination: default\ngateway: 192.0.2.1\ninterface: en7\nflags: <UP>",
            "destination: default\ngateway: 192.0.2.1\ninterface: en7\nflags: <>",
        ]

        for output in records {
            #expect(
                DiagnosticRouteParser.parse(
                    output: output,
                    interfaceIndices: ["en7": 12]
                ) == .unavailable)
        }

        #expect(
            DiagnosticRouteParser.parse(
                output: "destination: default\ngateway: 192.0.2.1\ninterface: en7\nflags: <UP,GATEWAY>",
                interfaceIndices: ["en0": 4]
            ) == .unavailable)
    }

    @Test("route command timeout terminates the child without waiting for EOF")
    func routeCommandTimeoutDoesNotWaitForChild() async {
        let pidFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("route-timeout-\(UUID().uuidString)")
        defer {
            if let contents = try? String(contentsOf: pidFile, encoding: .utf8) {
                for pid in contents.split(whereSeparator: \.isNewline).compactMap({ pid_t(String($0)) }) {
                    _ = Darwin.kill(pid, SIGKILL)
                }
            }
            try? FileManager.default.removeItem(at: pidFile)
        }
        let execution = DiagnosticRouteProcessExecution(
            executablePath: "/bin/sh",
            arguments: [
                "-c",
                "printf '%s\\n' $$ > \"$1\"; /usr/bin/perl -MPOSIX -e 'POSIX::setsid() or die; open my $file, \">>\", $ARGV[0] or die; print {$file} \"$$\\n\"; close $file; sleep 45' \"$1\" & wait \"$!\"",
                "route-timeout",
                pidFile.path,
            ],
            environment: [:],
            outputLimit: 1024
        )
        let run = Task { await execution.run(timeout: .seconds(20)) }

        var processIDs: [pid_t] = []
        for _ in 0..<2_500 {
            if let contents = try? String(contentsOf: pidFile, encoding: .utf8) {
                processIDs = contents.split(whereSeparator: \.isNewline).compactMap { pid_t(String($0)) }
            }
            if processIDs.count == 2 {
                break
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        guard processIDs.count == 2 else {
            _ = await run.value
            Issue.record("Route command and pipe-holding child did not signal readiness")
            return
        }
        let childPID = processIDs[1]
        #expect(Darwin.kill(childPID, SIGSTOP) == 0)
        let releaseChildIfTestStalls = Task {
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }
            _ = Darwin.kill(childPID, SIGCONT)
            _ = Darwin.kill(childPID, SIGTERM)
        }
        defer { releaseChildIfTestStalls.cancel() }

        let result = await run.value

        #expect(result.timedOut)
        #expect(Darwin.kill(childPID, 0) == 0)
    }

    @Test("contextual path and gateway checks use one selected interface")
    func contextualChecksShareSelectedRouteTarget() async {
        let context = makeDiagnosticContext(
            pathState: .satisfied,
            route: .selected(
                .init(
                    interfaceName: "en7",
                    interfaceIndex: 12,
                    address: "192.0.2.1"
                )),
            interfaces: [
                makeNetworkInterface(name: "en0", router: "192.0.2.1"),
                makeNetworkInterface(name: "en7", router: "192.0.2.1"),
            ]
        )
        let gateway = RecordingDiagnosticGatewayMeasurer()

        let pathResult = await NetworkConnectivityCheck(context: context).run()
        let gatewayResult = await GatewayReachabilityCheck(
            context: context,
            gatewayMeasuring: gateway,
            routeSource: nil
        ).run()

        #expect(pathResult.evidence.contains(.init(code: "path.interface", value: "en7")))
        #expect(pathResult.evidence.contains(.init(code: "path.gateway", value: "192.0.2.1")))
        #expect(gatewayResult.evidence.contains(.init(code: "gateway.interface", value: "en7")))
        #expect(
            await gateway.targets == [
                .init(interfaceName: "en7", interfaceIndex: 12, address: "192.0.2.1")
            ])
    }

    @Test("VPN route probes the uniquely identified physical underlay gateway")
    func vpnRouteProbesPhysicalUnderlayGateway() async {
        let context = makeDiagnosticContext(
            pathState: .satisfied,
            route: .tunneled(.init(interfaceName: "utun6", interfaceIndex: 22)),
            interfaces: [makeNetworkInterface(name: "en0", router: "192.0.2.1")]
        )
        let gateway = RecordingDiagnosticGatewayMeasurer()

        let result = await GatewayReachabilityCheck(
            context: context,
            gatewayMeasuring: gateway,
            routeSource: nil,
            interfaceIndexProvider: { name in name == "en0" ? 4 : 0 }
        ).run()

        #expect(result.status == .normal)
        #expect(result.evidence.contains(.init(code: "gateway.route-selection", value: "tunneled")))
        #expect(result.evidence.contains(.init(code: "gateway.probe-scope", value: "underlying-lan")))
        #expect(result.evidence.contains(.init(code: "gateway.interface", value: "en0")))
        #expect(result.evidence.contains(.init(code: "gateway.address", value: "192.0.2.1")))
        #expect(
            await gateway.targets == [
                .init(interfaceName: "en0", interfaceIndex: 4, address: "192.0.2.1")
            ])
    }

    @Test("VPN route skips gateway probing when no physical underlay gateway is identifiable")
    func vpnRouteSkipsGatewayProbeWithoutPhysicalUnderlay() async {
        let context = makeDiagnosticContext(
            pathState: .satisfied,
            route: .tunneled(.init(interfaceName: "utun6", interfaceIndex: 22))
        )
        let gateway = RecordingDiagnosticGatewayMeasurer()

        let result = await GatewayReachabilityCheck(
            context: context,
            gatewayMeasuring: gateway,
            routeSource: nil,
            interfaceIndexProvider: { _ in 0 }
        ).run()

        #expect(result.status == .skipped)
        #expect(result.evidence.contains(.init(code: "gateway.route-selection", value: "tunneled")))
        #expect(await gateway.targets.isEmpty)
    }

    @Test("context capture accepts a stable route")
    func diagnosticContextCaptureAcceptsStableRoute() async {
        let route = DiagnosticRouteSelection.selected(
            .init(
                interfaceName: "en7",
                interfaceIndex: 12,
                address: "192.0.2.1"
            ))
        let routeSource = SequencedDiagnosticRouteSource(values: [route, route])
        let source = SystemDiagnosticNetworkContextSource(
            routeSource: routeSource,
            pathSource: StubPathSource(.satisfied),
            interfaceSource: StubNetworkInterfaceSnapshotSource(interfaces: [])
        )

        let context = await source.capture(runID: UUID(), timeout: .seconds(1))

        #expect(context?.route == route)
        #expect(context?.pathState == .satisfied)
        #expect(await routeSource.invocationCount == 2)
    }

    @Test("context capture does not publish a conflicting route")
    func diagnosticContextCaptureRejectsChangingRoute() async {
        let first = DiagnosticRouteSelection.selected(
            .init(
                interfaceName: "en0",
                interfaceIndex: 4,
                address: "192.0.2.1"
            ))
        let second = DiagnosticRouteSelection.selected(
            .init(
                interfaceName: "en7",
                interfaceIndex: 12,
                address: "192.0.2.1"
            ))
        let routeSource = SequencedDiagnosticRouteSource(values: [first, second, first, second])
        let source = SystemDiagnosticNetworkContextSource(
            routeSource: routeSource,
            pathSource: StubPathSource(.satisfied),
            interfaceSource: StubNetworkInterfaceSnapshotSource(interfaces: [])
        )

        let context = await source.capture(runID: UUID(), timeout: .seconds(1))

        #expect(context?.route == .ambiguous)
        #expect(await routeSource.invocationCount == 4)
    }

    @Test("route change during gateway ping suppresses the old result")
    func gatewayRouteChangeSuppressesStaleResult() async {
        let target = DiagnosticGatewayTarget(
            interfaceName: "en0",
            interfaceIndex: 4,
            address: "192.0.2.1"
        )
        let context = makeDiagnosticContext(
            pathState: .satisfied,
            route: .selected(target)
        )
        let gateway = RecordingDiagnosticGatewayMeasurer()
        let routeSource = SequencedDiagnosticRouteSource(values: [.unavailable])

        let result = await GatewayReachabilityCheck(
            context: context,
            gatewayMeasuring: gateway,
            routeSource: routeSource
        ).run()

        #expect(result.status == .indeterminate)
        #expect(result.evidence.contains(.init(code: "gateway.route-changed", value: nil)))
    }

    @Test("missing diagnostic route never starts a gateway ping")
    func missingDiagnosticRouteDoesNotPing() async {
        let context = makeDiagnosticContext(pathState: .satisfied, route: .unavailable)
        let gateway = RecordingDiagnosticGatewayMeasurer()

        let result = await GatewayReachabilityCheck(
            context: context,
            gatewayMeasuring: gateway
        ).run()

        #expect(result.status == .indeterminate)
        #expect(await gateway.targets.isEmpty)
    }

    @Test("system path check maps path states")
    func pathMapping() async {
        let satisfied = await NetworkConnectivityCheck(pathSource: StubPathSource(.satisfied)).run()
        #expect(satisfied.id == .path)
        #expect(satisfied.status == .normal)
        #expect(await NetworkConnectivityCheck(pathSource: StubPathSource(.unsatisfied)).run().status == .abnormal)
        #expect(
            await NetworkConnectivityCheck(pathSource: StubPathSource(.requiresConnection)).run().status
                == .indeterminate)
        #expect(await NetworkConnectivityCheck(pathSource: StubPathSource(nil)).run().status == .indeterminate)
    }

    @Test("gateway probe interpretation keeps address-only nonresponse unverified")
    func gatewayReachabilityOutcomeMatrix() async {
        let replied = await GatewayReachabilityCheck(
            interfaceSource: StubNetworkInterfaceSource(interface: makeNetworkInterface(router: "192.0.2.1")),
            gatewayLatency: StubGatewayLatencyProvider(
                result: GatewayLatencyResult(
                    timestamp: Date(),
                    routerIP: "192.0.2.1",
                    latencyMs: 2.5,
                    probeOutcome: .replied(milliseconds: 2.5)
                ))
        ).run()

        #expect(replied.id == .gatewayReachability)
        #expect(replied.status == .normal)
        #expect(replied.detail == nil)
        #expect(replied.evidence.contains(.init(code: "gateway.latency-ms", value: "2.5")))

        let unverifiedNoReply = await GatewayReachabilityCheck(
            interfaceSource: StubNetworkInterfaceSource(interface: makeNetworkInterface(router: "192.0.2.1")),
            gatewayLatency: StubGatewayLatencyProvider(
                result: GatewayLatencyResult(
                    timestamp: Date(),
                    routerIP: "192.0.2.1",
                    error: .gatewayPingFailed("192.0.2.1"),
                    probeOutcome: .noReply
                ))
        ).run()

        #expect(unverifiedNoReply.status == .indeterminate)
        #expect(unverifiedNoReply.detail == nil)
        #expect(unverifiedNoReply.evidence.contains(.init(code: "gateway.probe.unverified", value: nil)))
        #expect(!unverifiedNoReply.evidence.contains { $0.code == "gateway.no-response" })

        let missingRouter = await GatewayReachabilityCheck(
            interfaceSource: StubNetworkInterfaceSource(interface: makeNetworkInterface(router: nil)),
            gatewayLatency: StubGatewayLatencyProvider(
                result: GatewayLatencyResult(
                    timestamp: Date(),
                    error: .missingRouterIP,
                    probeOutcome: .notTested
                ))
        ).run()

        #expect(missingRouter.status == .indeterminate)
        #expect(missingRouter.detail == nil)
        #expect(missingRouter.evidence.contains(.init(code: "gateway.probe.not-tested", value: nil)))
    }

    @Test("typed gateway outcomes map to diagnostic status, detail, and evidence")
    func contextualGatewayOutcomeMapping() async {
        let cases: [(GatewayProbeOutcome?, Double?, String, NetworkDiagnosticStatus, String?)] = [
            (.replied(milliseconds: 12.5), 12.5, "gateway.latency-ms", .normal, nil),
            (.noReply, nil, "gateway.no-response", .indeterminate, "network_diagnostics.gateway.no_response"),
            (.executionFailed, nil, "gateway.probe.execution-failed", .indeterminate, nil),
            (.cancelled, nil, "gateway.probe.cancelled", .indeterminate, nil),
            (.localTimeout, nil, "gateway.probe.local-timeout", .indeterminate, nil),
            (.notTested, nil, "gateway.probe.not-tested", .indeterminate, nil),
            (nil, nil, "gateway.probe.unverified", .indeterminate, nil),
        ]

        for (outcome, latency, code, expectedStatus, detailKey) in cases {
            let result = await makeContextualGatewayCheck(
                outcome: outcome,
                latencyMs: latency
            ).run()
            #expect(result.status == expectedStatus)
            if detailKey != nil {
                #expect(
                    result.detail
                        == String(
                            localized: "network_diagnostics.gateway.no_response",
                            comment: "Expected explicit no-response detail"
                        ))
            } else {
                #expect(result.detail == nil)
            }
            #expect(result.evidence.contains { $0.code == code })
            #expect(!result.evidence.contains { $0.code == "gateway.unreachable" })
        }
    }

    @Test("inconsistent gateway probe outcomes remain unverified")
    func inconsistentGatewayProbeResultsAreUnverified() async {
        let target = DiagnosticGatewayTarget(interfaceName: "en0", interfaceIndex: 4, address: "192.0.2.1")
        let cases: [FixedDiagnosticGatewayMeasurer] = [
            FixedDiagnosticGatewayMeasurer(
                outcome: .replied(milliseconds: 12.5), latencyMs: 12.6,
                interfaceName: nil, routerIP: nil, interfaceBound: true, attemptID: UUID()
            ),
            FixedDiagnosticGatewayMeasurer(
                outcome: .noReply, latencyMs: 1.0,
                interfaceName: nil, routerIP: nil, interfaceBound: true, attemptID: UUID()
            ),
            FixedDiagnosticGatewayMeasurer(
                outcome: .executionFailed, latencyMs: 12.5,
                interfaceName: nil, routerIP: nil, interfaceBound: true, attemptID: UUID()
            ),
        ]

        for measurer in cases {
            let result = await GatewayReachabilityCheck(
                context: makeDiagnosticContext(pathState: .satisfied, route: .selected(target)),
                gatewayMeasuring: measurer,
                routeSource: nil
            ).run()
            #expect(result.status == .indeterminate)
            #expect(result.detail == nil)
            #expect(result.evidence.contains(.init(code: "gateway.probe.unverified", value: nil)))
            #expect(!result.evidence.contains { $0.code == "gateway.no-response" })
        }
    }

    @Test("gateway noresponse requires the exact selected interface and target")
    func contextualNoReplyRequiresMatchingTargetProvenance() async {
        let target = DiagnosticGatewayTarget(interfaceName: "en0", interfaceIndex: 4, address: "192.0.2.1")
        let cases: [FixedDiagnosticGatewayMeasurer] = [
            FixedDiagnosticGatewayMeasurer(
                outcome: .noReply, latencyMs: nil, interfaceName: "en7",
                routerIP: nil, interfaceBound: true, attemptID: UUID()
            ),
            FixedDiagnosticGatewayMeasurer(
                outcome: .noReply, latencyMs: nil, interfaceName: nil,
                routerIP: "192.0.2.254", interfaceBound: true, attemptID: UUID()
            ),
            FixedDiagnosticGatewayMeasurer(
                outcome: .noReply, latencyMs: nil, interfaceName: nil,
                routerIP: nil, interfaceBound: true, attemptID: UUID(), usesTargetInterface: false
            ),
            FixedDiagnosticGatewayMeasurer(
                outcome: .noReply, latencyMs: nil, interfaceName: nil,
                routerIP: nil, interfaceBound: true, attemptID: UUID(), usesTargetAddress: false
            ),
            FixedDiagnosticGatewayMeasurer(
                outcome: .noReply, latencyMs: nil, interfaceName: nil,
                routerIP: nil, interfaceBound: false, attemptID: UUID()
            ),
            FixedDiagnosticGatewayMeasurer(
                outcome: .noReply, latencyMs: nil, interfaceName: nil,
                routerIP: nil, interfaceBound: true, attemptID: nil
            ),
        ]

        for measurer in cases {
            let result = await GatewayReachabilityCheck(
                context: makeDiagnosticContext(pathState: .satisfied, route: .selected(target)),
                gatewayMeasuring: measurer,
                routeSource: nil
            ).run()
            #expect(result.status == .indeterminate)
            #expect(result.detail == nil)
            #expect(result.evidence.contains(.init(code: "gateway.probe.unverified", value: nil)))
            #expect(!result.evidence.contains { $0.code == "gateway.no-response" })
        }

        let confirmed = await GatewayReachabilityCheck(
            context: makeDiagnosticContext(pathState: .satisfied, route: .selected(target)),
            gatewayMeasuring: FixedDiagnosticGatewayMeasurer(
                outcome: .noReply, latencyMs: nil, interfaceName: "en0",
                routerIP: "192.0.2.1", interfaceBound: true, attemptID: UUID()
            ),
            routeSource: nil
        ).run()
        #expect(confirmed.status == .indeterminate)
        #expect(
            confirmed.detail
                == String(
                    localized: "network_diagnostics.gateway.no_response",
                    comment: "Expected explicit no-response detail"
                ))
        #expect(confirmed.evidence.contains(.init(code: "gateway.no-response", value: "192.0.2.1")))
    }

    @Test("legacy gateway error does not override a typed local execution failure")
    func typedExecutionFailureOverridesLegacyGatewayError() async {
        let result = await GatewayReachabilityCheck(
            interfaceSource: StubNetworkInterfaceSource(interface: makeNetworkInterface(router: "192.0.2.1")),
            gatewayLatency: StubGatewayLatencyProvider(
                result: GatewayLatencyResult(
                    timestamp: Date(),
                    routerIP: "192.0.2.1",
                    error: .gatewayPingFailed("192.0.2.1"),
                    probeOutcome: .executionFailed
                ))
        ).run()

        #expect(result.status == .indeterminate)
        #expect(result.detail == nil)
        #expect(result.evidence.contains(.init(code: "gateway.probe.execution-failed", value: nil)))
        #expect(!result.evidence.contains { $0.code == "gateway.no-response" })
        #expect(!result.evidence.contains { $0.code == "gateway.unreachable" })
    }

    func makeContextualGatewayCheck(
        outcome: GatewayProbeOutcome?,
        latencyMs: Double?
    ) -> GatewayReachabilityCheck {
        let target = DiagnosticGatewayTarget(interfaceName: "en0", interfaceIndex: 4, address: "192.0.2.1")
        return GatewayReachabilityCheck(
            context: makeDiagnosticContext(pathState: .satisfied, route: .selected(target)),
            gatewayMeasuring: FixedDiagnosticGatewayMeasurer(
                outcome: outcome, latencyMs: latencyMs, interfaceName: nil,
                routerIP: nil, interfaceBound: true, attemptID: UUID()
            ),
            routeSource: nil
        )
    }

    @Test("successful HTTPS access neutralizes gateway ICMP nonresponse")
    func gatewayNonresponseDoesNotDowngradeSuccessfulHTTPS() {
        var results = makeResults(
            path: .normal,
            gateway: .indeterminate,
            dns: .normal,
            internet: .normal,
            proxy: .normal
        )
        results[1] = NetworkDiagnosticResult(
            id: .gatewayReachability,
            status: .indeterminate,
            summary: "gateway did not answer ICMP",
            evidence: [.init(code: "gateway.no-response", value: "192.0.2.1")]
        )
        results[6] = NetworkDiagnosticResult(
            id: .gatewayTCPReachability,
            status: .indeterminate,
            summary: "gateway TCP response could not be determined"
        )
        results[3] = NetworkDiagnosticResult(
            id: .internet,
            status: .normal,
            summary: "HTTPS available",
            evidence: [.init(code: "https.available", value: "200")]
        )

        let assessment = NetworkDiagnosticAssessmentResolver().resolve(
            results: Dictionary(uniqueKeysWithValues: results.map { ($0.id, $0) }),
            complete: true
        )

        #expect(assessment.conclusion == .networkNormal)
        #expect(assessment.primaryIssue == nil)
        #expect(assessment.stages.first { $0.stage == .lan }?.status == .indeterminate)
    }

    @Test("skipped VPN gateway does not make a healthy assessment actionable")
    func skippedVPNGatewayDoesNotMakeHealthyAssessmentActionable() {
        var results = makeResults(
            path: .normal,
            gateway: .skipped,
            dns: .normal,
            internet: .normal,
            ipv6: .indeterminate,
            proxy: .normal
        )
        results[1] = NetworkDiagnosticResult(
            id: .gatewayReachability,
            status: .skipped,
            summary: "Gateway check not applicable",
            evidence: [.init(code: "gateway.route-selection", value: "tunneled")]
        )
        results[6] = NetworkDiagnosticResult(
            id: .gatewayTCPReachability,
            status: .skipped,
            summary: "Gateway TCP check not applicable"
        )

        let assessment = NetworkDiagnosticAssessmentResolver().resolve(
            results: Dictionary(uniqueKeysWithValues: results.map { ($0.id, $0) }),
            complete: true
        )

        #expect(assessment.conclusion == .networkNormal)
        #expect(assessment.primaryIssue == nil)
        #expect(assessment.stages.first { $0.stage == .lan }?.status == .skipped)
    }

    @Test("path check keeps interface evidence without gateway latency")
    func pathCheckKeepsInterfaceEvidence() async {
        let result = await NetworkConnectivityCheck(
            pathSource: StubPathSource(.satisfied),
            interfaceSource: StubNetworkInterfaceSource(interface: makeNetworkInterface(router: "192.0.2.1"))
        ).run()

        #expect(result.status == .normal)
        #expect(result.evidence.contains(.init(code: "path.interface", value: "en0")))
        #expect(result.evidence.contains(.init(code: "path.local-ip", value: "192.0.2.10")))
        #expect(result.evidence.contains(.init(code: "path.router", value: "192.0.2.1")))
        #expect(!result.evidence.contains { $0.code.hasPrefix("gateway.") })
    }
}

struct LANDeviceDiscoveryTests {
    @Test func inspectorUsesOneOpeningHeightAndKeepsRoomForBothPanesAtDragLimits() {
        let layout = LANDiscoveryInspectorLayout(availableHeight: 479)
        var sizing = LANDiscoveryInspectorSizing()
        #expect(sizing.height(in: layout) == 156)
        sizing.resize(by: -1_000, in: layout)
        #expect(sizing.height(in: layout) == 132)
        sizing.resize(by: 1_000, in: layout)
        #expect(sizing.height(in: layout) == 319)
        #expect(479 - sizing.height(in: layout) - LANDiscoveryInspectorLayout.dividerHeight == 159)
    }

    @MainActor @Test func inspectorHeightSurvivesDeviceSwitchAndTemporaryClamps() {
        let state = LANDeviceDiscoveryWindowState(
            makeScanner: { preconditionFailure("A presentation test must not start a scan") },
            checkPermission: { .blocked }
        )
        let wide = LANDiscoveryInspectorLayout(availableHeight: 479)
        let narrow = LANDiscoveryInspectorLayout(availableHeight: 240)
        let compact = LANDiscoveryInspectorLayout(availableHeight: 256)
        let tiny = LANDiscoveryInspectorLayout(availableHeight: 180)
        let first = LANDiscoveryReply(address: "192.168.3.7", latency: 3)
        let second = LANDiscoveryReply(address: "192.168.3.8", latency: 2)
        let session = state.visibleSession
        session.rows = [first, second]
        session.selectedRowID = first.id
        state.inspectorSizing.resize(by: 98, in: wide)
        #expect(state.inspectorSizing.preferredHeight == 254)
        session.selectedRowID = second.id
        #expect(state.inspectorSizing.height(in: wide) == 254)
        #expect(state.inspectorSizing.height(in: narrow) == 131)
        state.inspectorSizing.resize(by: 50, in: narrow)
        state.inspectorSizing.resize(by: -50, in: narrow)
        #expect(state.inspectorSizing.preferredHeight == 254)
        #expect(state.inspectorSizing.height(in: tiny) == 90)
        session.selectedRowID = first.id
        #expect(state.inspectorSizing.height(in: wide) == 254)
        #expect(state.inspectorSizing.height(in: compact) == 147)
        state.inspectorSizing.resize(by: -10, in: compact)
        #expect(state.inspectorSizing.preferredHeight == 137)
        #expect(state.inspectorSizing.height(in: wide) == 137)
    }

    @MainActor @Test func nativeInspectorSplitterHandlesDragKeyboardAndAccessibility() throws {
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 240, height: 100),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let handle = LANDiscoveryInspectorResizeControl(frame: .init(x: 0, y: 40, width: 240, height: 36))
        try #require(window.contentView).addSubview(handle)
        #expect(handle.hitTest(.init(x: 120, y: 72)) === handle)
        #expect(handle.hitTest(.init(x: 222, y: 58)) === handle)
        #expect(handle.hitTest(.init(x: 222, y: 72)) == nil)
        var changes: [CGFloat] = []
        handle.resize = { changes.append($0) }
        func pointer(_ type: NSEvent.EventType, y: CGFloat) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: .init(x: 120, y: y), modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1,
                clickCount: 1, pressure: 1))
        }
        handle.mouseDown(with: try pointer(.leftMouseDown, y: 48))
        #expect(window.firstResponder === handle)
        handle.mouseDragged(with: try pointer(.leftMouseDragged, y: 60))
        handle.mouseDragged(with: try pointer(.leftMouseDragged, y: 74))
        handle.mouseUp(with: try pointer(.leftMouseUp, y: 74))
        handle.mouseDragged(with: try pointer(.leftMouseDragged, y: 81))
        #expect(changes == [12, 14])
        func arrow(_ character: String, _ key: UInt16) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: character,
                charactersIgnoringModifiers: character, isARepeat: false, keyCode: key))
        }
        handle.keyDown(with: try arrow("\u{f700}", 126))
        handle.keyDown(with: try arrow("\u{f701}", 125))
        #expect(handle.accessibilityPerformIncrement())
        #expect(handle.accessibilityPerformDecrement())
        #expect(handle.accessibilityRole() == .splitter)
        #expect(changes == [12, 14, 24, -24, 24, -24])
        handle.isEnabled = false
        #expect(!handle.accessibilityPerformIncrement())
    }

    @MainActor @Test func customEditingKeepsThePreviousScopeSelectionAndResultsUntilExplicitScan() async throws {
        let old = LANDiscoverySubnetDraft(address: try #require(LANDiscoveryIPv4Input(address: "192.168.3.8")), prefix: "32")
        let accepted = LANDiscoverySubnetDraft(address: try #require(LANDiscoveryIPv4Input(address: "192.168.3.9")), prefix: "32")
        let rejected = LANDiscoverySubnetDraft(address: try #require(LANDiscoveryIPv4Input(address: "198.51.100.9")), prefix: "32")
        let subnet = try #require(LANDiscoverySubnet("192.168.3.0/24"))
        let connection = LANDiscoveryConnection(route: gateway, interfaceAddresses: [], subnet: subnet)
        var starts = 0
        let state = LANDeviceDiscoveryWindowState(makeScanner: {
            starts += 1
            return LANDiscoveryScanner(connection: { connection }, probe: { target in
                #expect(target.address == "192.168.3.9")
                return .replied(milliseconds: 3)
            })
        }, checkPermission: { .reachable })
        state.mode = .custom
        state.customEditorRows = [old]
        state.beginCustomSubnetEditing()
        #expect(!state.isEditingCustomSubnets)
        let oldSession = state.visibleSession
        oldSession.scannedSubnet = "192.168.3.8/32"
        let oldReply = LANDiscoveryReply(address: "192.168.3.8", latency: 2)
        oldSession.rows = [oldReply]
        oldSession.selectedRowID = oldReply.id
        oldSession.outcome = .completed(replies: [oldReply.address], incomplete: false)

        state.beginCustomSubnetEditing()
        state.customEditorRows = [rejected]
        state.mode = .current
        state.mode = .custom
        state.start(allowsCustomSubnet: true, useEditingDraft: true)
        #expect(starts == 0)
        #expect(state.customSubnets == [old])
        #expect(state.customEditorRows == [rejected])
        #expect(state.isEditingCustomSubnets)
        #expect(state.visibleSession === oldSession)
        #expect(state.visibleSession.scannedSubnet == "192.168.3.8/32")
        #expect(state.visibleSession.selectedRowID == oldReply.id)

        state.cancelCustomSubnetEditing()
        #expect(!state.isEditingCustomSubnets)
        #expect(state.customEditorRows == [old])
        #expect(state.visibleSession.rows == [oldReply])

        state.beginCustomSubnetEditing()
        state.customEditorRows = [accepted]
        state.start(allowsCustomSubnet: false, useEditingDraft: true)
        #expect(starts == 0 && state.isEditingCustomSubnets)
        state.start(allowsCustomSubnet: true, useEditingDraft: true)
        #expect(starts == 1)
        #expect(!state.isEditingCustomSubnets)
        #expect(state.activeMode == .custom)
        #expect(state.customSubnets == [accepted])
        #expect(state.visibleSession.rows.isEmpty)
        #expect(state.visibleSession.selectedRowID == nil)
        await state.scanTask?.value
        #expect(state.visibleSession.scannedSubnet == "192.168.3.9/32")
        #expect(state.visibleSession.rows.map(\.address) == ["192.168.3.9"])
    }

    @MainActor @Test func subnetFooterKeepsTheFirstBlockingFieldReachableWithoutChangingValidation() throws {
        let valid = LANDiscoverySubnetDraft(address: try #require(LANDiscoveryIPv4Input(address: "192.168.3.7")), prefix: "24")
        let invalid = LANDiscoverySubnetDraft(address: try #require(LANDiscoveryIPv4Input(address: "198.51.100.7")), prefix: "24")
        let missingPrefix = LANDiscoverySubnetDraft(address: valid.address)
        let first = try #require(LANDiscoverySubnetEditor.footerIssue(in: [invalid, valid, missingPrefix]))
        #expect(first.index == 0 && first.id == invalid.id && first.field == .address)
        let prefix = try #require(LANDiscoverySubnetEditor.footerIssue(in: [valid, missingPrefix, invalid]))
        #expect(prefix.index == 1 && prefix.id == missingPrefix.id && prefix.field == .prefix)
        #expect(LANDiscoverySubnetEditor.footerIssue(in: [invalid]) == nil)
        #expect(LANDiscoverySubnetEditor.footerIssue(in: [valid, .init(address: valid.address, prefix: "28")]) == nil)
        #expect(LANDiscoveryCustomPlan.evaluate([valid, invalid]).plan == nil)
    }

    @MainActor @Test func customSubnetEditorCapsVisibleRowsAndReservesResultsSpace() {
        let compact = LANDiscoverySubnetEditor.availableHeight(
            pageHeight: 515, commandHeight: 42, summaryHeight: 96, hasDevices: true
        )
        let standard = LANDiscoverySubnetEditor.availableHeight(
            pageHeight: 700, commandHeight: 42, summaryHeight: 96, hasDevices: true
        )
        let idle = LANDiscoverySubnetEditor.availableHeight(
            pageHeight: 515, commandHeight: 42, summaryHeight: 0, hasDevices: false
        )
        let viewport = LANDiscoverySubnetEditor.rowsViewportHeight
        #expect(viewport(1, standard, 56) == 34)
        #expect(viewport(5, standard, 56) == 96)
        #expect(viewport(8, standard, 56) == 96)
        #expect(viewport(8, idle, 56) == 96)
        #expect(viewport(8, compact, 56) == 65)
        #expect(viewport(8, 60, 56) == 34)
        #expect(viewport(0, compact, 56) == 0)
    }

    @MainActor @Test func customPrefixRejectsCharactersBeforeTheyAppearInTheAppKitEditor() throws {
        let (window, control) = try prefixFixture()
        defer { window.close() }
        control.update(value: "", enabled: true)
        var value = ""
        control.onChange = { value = $0 }
        let editor = try #require(control.currentEditor() as? NSTextView)
        let caret = NSRange(location: NSNotFound, length: 0)

        editor.insertText("9", replacementRange: caret)
        editor.insertText("9", replacementRange: caret)
        #expect(editor.string == "9" && value == "9")

        editor.insertText("3", replacementRange: .init(location: 0, length: 1))
        #expect(editor.string == "3" && value == "3")
        editor.insertText("3", replacementRange: caret)
        #expect(editor.string == "3" && value == "3")
        editor.insertText("2", replacementRange: caret)
        #expect(editor.string == "32" && value == "32")
        editor.insertText("x", replacementRange: .init(location: 0, length: 1))
        #expect(editor.string == "32" && value == "32")

        editor.setSelectedRange(.init(location: 0, length: 2))
        editor.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        #expect(editor.string.isEmpty && value.isEmpty)
        editor.insertText("0", replacementRange: caret)
        #expect(editor.string == "0" && value == "0")
    }

    @MainActor @Test func customPrefixPasteIsAcceptedOrRejectedAsAWhole() throws {
        let (window, control) = try prefixFixture()
        defer { window.close() }
        var value = "24"
        control.onChange = { value = $0 }
        let editor = try #require(control.currentEditor() as? NSTextView)
        let clipboard = NSPasteboard.withUniqueName()
        for invalid in ["99", "/24", "-1", "٣٢", "250"] {
            clipboard.clearContents()
            #expect(clipboard.setString(invalid, forType: .string))
            let selection = NSRange(location: 0, length: 2)
            editor.setSelectedRange(selection)
            _ = editor.readSelection(from: clipboard, type: .string)
            #expect(editor.string == "24" && value == "24")
            #expect(editor.selectedRange() == selection)
        }
        clipboard.clearContents()
        #expect(clipboard.setString("22", forType: .string))
        editor.setSelectedRange(.init(location: 0, length: 2))
        _ = editor.readSelection(from: clipboard, type: .string)
        #expect(editor.string == "22" && value == "22")
    }

    @MainActor @Test(arguments: [false, true])
    func ipv4CaretIsClearWhenFocusingOrDeletingTheLastDigit(useDarkAppearance: Bool) throws {
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 200, height: 66),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: useDarkAppearance ? .darkAqua : .aqua)
        defer { window.close() }
        let control = LANDiscoveryIPv4Control(frame: .init(x: 12, y: 20, width: 151, height: 24))
        try #require(window.contentView).addSubview(control)
        control.layoutSubtreeIfNeeded()
        let fields = control.subviews.flatMap(\.subviews).compactMap { $0 as? NSTextField }.filter(\.isEditable)
        try #require(fields.count == 4)
        var value = LANDiscoveryIPv4Input()
        control.onChange = { value = $0 }

        fields[0].selectText(nil)
        let first = try #require(fields[0].currentEditor() as? NSTextView)
        let caret = NSRange(location: NSNotFound, length: 0)
        #expect(fields[0].placeholderAttributedString == nil)
        #expect(!control.showsPlaceholder(at: 0))
        #expect(fields[0].accessibilityPlaceholderValue() == "0")
        #expect(control.showsPlaceholder(at: 1))

        first.insertText("0", replacementRange: caret)
        #expect(first.string == "0" && value.octets[0] == "0")
        first.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        #expect(first.string.isEmpty && value.octets[0].isEmpty)
        #expect(!control.showsPlaceholder(at: 0))
        first.doCommand(by: #selector(NSResponder.moveRight(_:)))
        #expect(control.showsPlaceholder(at: 0))
        #expect(!control.showsPlaceholder(at: 1))
        fields[0].selectText(nil)
        try #require(fields[0].currentEditor() === first)

        first.insertText("9", replacementRange: caret)
        first.insertText("8", replacementRange: caret)
        let second = try #require(fields[1].currentEditor() as? NSTextView)
        #expect(value.octets[0] == "98")
        #expect(!control.showsPlaceholder(at: 0))
        #expect(!control.showsPlaceholder(at: 1))
        #expect(control.showsPlaceholder(at: 2))
        for digit in ["2", "5", "6"] { second.insertText(digit, replacementRange: caret) }
        let third = try #require(fields[2].currentEditor() as? NSTextView)
        #expect(value.octets == ["98", "25", "6", ""])

        let clipboard = NSPasteboard.withUniqueName()
        clipboard.clearContents()
        #expect(clipboard.setString("192.168.22.9", forType: .string))
        #expect(third.readSelection(from: clipboard, type: .string))
        #expect(value.address == "192.168.22.9")

        let fourth = try #require(fields[3].currentEditor() as? NSTextView)
        fourth.setSelectedRange(.init(location: 0, length: 0))
        fourth.doCommand(by: #selector(NSResponder.moveLeft(_:)))
        #expect(control.focusedIndex == 2)
        #expect(!control.showsPlaceholder(at: 3))
        #expect(window.makeFirstResponder(nil))
        #expect(control.focusedIndex == nil)
        #expect(fields.allSatisfy { $0.placeholderAttributedString == nil && $0.accessibilityPlaceholderValue() == "0" })
    }

    @MainActor private func prefixFixture() throws -> (NSWindow, LANDiscoveryPrefixControl) {
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 180, height: 66),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let control = LANDiscoveryPrefixControl(frame: .init(x: 12, y: 20, width: 56, height: 24))
        control.update(value: "24", enabled: true)
        try #require(window.contentView).addSubview(control)
        control.selectText(nil)
        return (window, control)
    }

    private let gateway = DiagnosticGatewayTarget(interfaceName: "en5", interfaceIndex: 5, address: "192.168.3.1")

    enum WirelessBoundary: CaseIterable, Sendable {
        case differentSSID, differentEpoch, differentAPWithoutSSID
    }

    @MainActor @Test(arguments: WirelessBoundary.allCases)
    func changedWirelessAssociationClearsBothCompletedModesEvenWhenTheirIPScopeMatches(boundary: WirelessBoundary) async throws {
        let subnet = try #require(LANDiscoverySubnet("192.168.3.0/30"))
        let sameSSID = boundary == .differentAPWithoutSSID ? nil : "Network A"
        let a = wirelessLAN(subnet, ssid: sameSSID, accessPoint: "first")
        let b = wirelessLAN(subnet, ssid: boundary == .differentSSID ? "Network B" : sameSSID,
            accessPoint: "second", epoch: boundary == .differentEpoch ? 2 : 1)
        #expect(a.route == b.route && a.interfaceAddresses == b.interfaceAddresses && a.subnet == b.subnet)
        let link = OSAllocatedUnfairLock(initialState: a)
        let (updates, notify) = AsyncStream<Void>.makeStream()
        let state = LANDeviceDiscoveryWindowState(makeScanner: {
            LANDiscoveryScanner(connection: { link.withLock { $0 } }, probe: { _ in .replied(milliseconds: 1) })
        }, checkPermission: { .reachable }, networkChanges: { updates })
        defer { state.endWindowSession(); notify.finish() }
        let simple = state.session(for: .current)
        let custom = state.session(for: .custom)
        let draft = LANDiscoverySubnetDraft(address: try #require(LANDiscoveryIPv4Input(address: "192.168.3.7")), prefix: "32")

        state.start(allowsCustomSubnet: true)
        await state.scanTask?.value
        simple.selectedRowID = try #require(simple.rows.first).id
        state.mode = .custom
        state.customEditorRows = [draft]
        state.start(allowsCustomSubnet: true)
        await state.scanTask?.value
        custom.selectedRowID = try #require(custom.rows.first).id
        state.mode = .current
        await state.revalidateNetwork(using: { a })
        #expect(simple.selectedRow != nil && custom.selectedRow != nil)
        #expect(!custom.rangeProgress.isEmpty)

        let (changed, finish) = AsyncStream<Void>.makeStream()
        withObservationTracking { _ = simple.outcome } onChange: { finish.finish() }
        let watchdog = Task {
            try? await Task.sleep(for: .seconds(2))
            finish.finish()
        }
        defer { watchdog.cancel() }
        link.withLock { $0 = b }
        notify.yield(())
        for await _ in changed {}

        #expect(simple.outcome == .networkChanged && custom.outcome == .networkChanged)
        #expect(simple.rows.isEmpty && custom.rows.isEmpty && custom.rangeProgress.isEmpty)
        #expect(simple.selectedRow == nil && custom.selectedRow == nil)
        #expect(state.customEditorRows == [draft])
    }

    @MainActor @Test func roamingBetweenAccessPointsOnTheSameWiFiKeepsCompletedResults() async throws {
        let subnet = try #require(LANDiscoverySubnet("192.168.3.0/30"))
        let a = wirelessLAN(subnet, ssid: "Network A", accessPoint: "first")
        let b = wirelessLAN(subnet, ssid: "Network A", accessPoint: "second")
        let state = LANDeviceDiscoveryWindowState(makeScanner: {
            LANDiscoveryScanner(connection: { a }, probe: { _ in .replied(milliseconds: 1) })
        }, checkPermission: { .reachable })
        state.start(allowsCustomSubnet: true)
        await state.scanTask?.value
        let row = try #require(state.visibleSession.rows.first)
        let outcome = try #require(state.visibleSession.outcome)
        state.visibleSession.selectedRowID = row.id

        await state.revalidateNetwork(using: { b })

        #expect(state.visibleSession.outcome == outcome)
        #expect(state.visibleSession.selectedRow?.id == row.id)
    }

    @MainActor @Test func anOldNetworkCheckCannotEraseASubsequentScan() async throws {
        let subnet = try #require(LANDiscoverySubnet("192.168.3.0/30"))
        let a = wirelessLAN(subnet, ssid: "Network A", accessPoint: "first")
        let b = wirelessLAN(subnet, ssid: "Network B", accessPoint: "second")
        let link = OSAllocatedUnfairLock(initialState: a)
        let state = LANDeviceDiscoveryWindowState(makeScanner: {
            LANDiscoveryScanner(connection: { link.withLock { $0 } }, probe: { _ in .replied(milliseconds: 1) })
        }, checkPermission: { .reachable })
        state.start(allowsCustomSubnet: true)
        await state.scanTask?.value
        let oldRun = try #require(state.visibleSession.networkScope?.id)

        let (started, announceStart) = AsyncStream<Void>.makeStream()
        let (release, resume) = AsyncStream<Void>.makeStream()
        defer { resume.finish() }
        let pending = Task {
            await state.revalidateNetwork {
                announceStart.finish()
                for await _ in release {}
                return a
            }
        }
        for await _ in started {}
        link.withLock { $0 = b }
        state.start(allowsCustomSubnet: true)
        await state.scanTask?.value
        let newRun = try #require(state.visibleSession.networkScope?.id)
        resume.finish()
        await pending.value
        #expect(oldRun != newRun)
        #expect(state.visibleSession.networkScope?.id == newRun)
        #expect(!state.visibleSession.rows.isEmpty)
    }

    @MainActor @Test func cancellingWhilePermissionIsPendingReleasesTheScanEntry() async throws {
        let subnet = try #require(LANDiscoverySubnet("192.168.3.0/30"))
        let connection = wirelessLAN(subnet, ssid: "Network A", accessPoint: "first")
        let (started, announceStart) = AsyncStream<Void>.makeStream()
        let shouldWait = OSAllocatedUnfairLock(initialState: true)
        let scans = OSAllocatedUnfairLock(initialState: 0)
        let state = LANDeviceDiscoveryWindowState(makeScanner: {
            LANDiscoveryScanner(connection: { connection }, probe: { _ in
                scans.withLock { $0 += 1 }
                return .noReply
            })
        }, checkPermission: {
            guard shouldWait.withLock({ $0 }) else { return .reachable }
            return await LocalNetworkPermissionEvidence.check(timeout: 2, start: { _, _ in
                announceStart.finish()
            }, stop: {}, evidenceOnTimeout: { .blocked })
        })
        state.start(allowsCustomSubnet: true)
        let first = try #require(state.scanTask)
        for await _ in started {}
        state.cancelScan()
        await first.value
        #expect(state.activeMode == nil && state.scanTask == nil)
        #expect(state.visibleSession.outcome == .cancelled)
        #expect(scans.withLock { $0 } == 0)

        shouldWait.withLock { $0 = false }
        state.start(allowsCustomSubnet: true)
        await state.scanTask?.value
        #expect(state.visibleSession.outcome == .completed(replies: [], incomplete: false))
        #expect(scans.withLock { $0 } == subnet.hosts.count)
    }

    private func wirelessLAN(
        _ subnet: LANDiscoverySubnet, ssid: String?, accessPoint: String, epoch: UInt64 = 1
    ) -> LANDiscoveryConnection {
        let wireless = LANDiscoveryNetworkIdentity.Wireless(.init(
            runSessionID: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1)),
            sequence: 0, linkEpoch: epoch,
            interfaceName: gateway.interfaceName, interfaceIndex: gateway.interfaceIndex,
            radio: .reportedOn, state: .associated,
            networkIdentity: .init(ssid: ssid, bssid: accessPoint),
            reason: .stationMode, evidenceSourceIDs: [], sampledAt: nil, publishedAt: .distantPast
        ))
        return LANDiscoveryConnection(route: gateway, interfaceAddresses: [], subnet: subnet,
            networkIdentity: .init(primaryService: "same system service", wireless: wireless))
    }

    @Test func normalizesPrivateRangesAndRejectsUnsafeOrOversizedInputs() throws {
        let subnet = try #require(LANDiscoverySubnet("192.168.3.78/24"))
        #expect(subnet.label == "192.168.3.0/24")
        #expect(subnet.hosts.count == 254)
        #expect(LANDiscoverySubnet.string(subnet.hosts.lowerBound) == "192.168.3.1")
        #expect(LANDiscoverySubnet.string(subnet.hosts.upperBound) == "192.168.3.254")
        #expect(LANDiscoverySubnet("10.1.2.3/31")?.hosts.count == 2)
        #expect(LANDiscoverySubnet("10.1.2.3/32")?.hosts.count == 1)
        for input in ["8.8.8.8/32", "127.0.0.1/32", "192.168.3.0/20", "192.168.03.1/24",
                      "192.168.3.1//24", "192.168.3.1/33", "fd00::1/24"] {
            #expect(LANDiscoverySubnet(input) == nil)
        }
        #expect(LANDiscoverySubnet(address: "192.168.3.8", mask: "255.255.0.255") == nil)
    }

    @Test func choosesOnlyTheSelectedInterfacesGatewaySubnet() throws {
        let wrong = LANDiscoveryInterfaceSnapshot(name: "en0", index: 4,
            ipv4: [.init(address: "192.168.31.10", mask: "255.255.255.0")])
        let right = LANDiscoveryInterfaceSnapshot(name: "en5", index: 5,
            ipv4: [.init(address: "192.168.3.2", mask: "255.255.255.0")])
        let connection = try #require(LANDiscoveryConnection.resolve(route: .selected(gateway), snapshot: right))
        #expect(connection.subnet?.label == "192.168.3.0/24")
        #expect(LANDiscoveryConnection.resolve(route: .selected(gateway), snapshot: wrong) == nil)
        #expect(LANDiscoveryConnection.resolve(route: .unavailable, snapshot: right) == nil)
    }

    @Test func missingOrConflictingMasksCannotCreateADiscoveryScope() throws {
        for records: Set<LANDiscoveryInterfaceSnapshot.IPv4Record> in [
            [.init(address: "192.168.3.2", mask: nil), .init(address: "192.168.31.10", mask: "255.255.255.0")],
            [.init(address: "192.168.3.2", mask: "255.255.0.255")],
            [.init(address: "192.168.3.2", mask: "255.255.255.0"), .init(address: "192.168.3.3", mask: "255.255.252.0")],
        ] {
            let snapshot = LANDiscoveryInterfaceSnapshot(name: "en5", index: 5, ipv4: records)
            let connection = try #require(LANDiscoveryConnection.resolve(route: .selected(gateway), snapshot: snapshot))
            #expect(connection.subnet == nil)
            #expect(connection.interfaceAddresses.count == records.count)
        }
        let snapshot = LANDiscoveryInterfaceSnapshot(name: "en5", index: 5, ipv4: [
            .init(address: "192.168.3.2", mask: "255.255.255.0"),
            .init(address: "192.168.31.10", mask: "255.255.255.128"),
        ])
        let connection = try #require(LANDiscoveryConnection.resolve(route: .selected(gateway), snapshot: snapshot))
        #expect(connection.subnet?.label == "192.168.3.0/24")
    }

    @Test func scansOnlyUsableRequestedAddressesAndSeparatesNoResponseFromFailure() async throws {
        let subnet = try #require(LANDiscoverySubnet("192.168.3.0/29"))
        let ownAddress = try #require(LANDiscoverySubnet.address("192.168.3.2"))
        let connection = LANDiscoveryConnection(route: gateway, interfaceAddresses: [ownAddress], subnet: subnet)
        let scanner = LANDiscoveryScanner(connection: { connection }, probe: { target in
            #expect(target.interfaceName == "en5")
            #expect(target.interfaceIndex == 5)
            #expect(["192.168.3.1", "192.168.3.3", "192.168.3.4", "192.168.3.5", "192.168.3.6"].contains(target.address))
            return target.address == "192.168.3.3" ? .replied(milliseconds: 1) : .noReply
        })
        #expect(await scanner.scan(subnet, on: connection) == .completed(replies: ["192.168.3.3"], incomplete: false))
        let empty = LANDiscoveryScanner(connection: { connection }, probe: { _ in .noReply })
        #expect(await empty.scan(subnet, on: connection) == .completed(replies: [], incomplete: false))
        let failed = LANDiscoveryScanner(connection: { connection }, probe: { _ in .executionFailed })
        #expect(await failed.scan(subnet, on: connection) == .unavailable)
        let changed = LANDiscoveryScanner(connection: { nil }, probe: { _ in
            Issue.record("A changed network must not send probes")
            return .executionFailed
        })
        #expect(await changed.scan(subnet, on: connection) == .networkChanged)
    }

    @Test func cancelledRunDoesNotStartSendingProbes() async throws {
        let subnet = try #require(LANDiscoverySubnet("192.168.3.1/32"))
        let connection = LANDiscoveryConnection(route: gateway, interfaceAddresses: [], subnet: subnet)
        let scanner = LANDiscoveryScanner(connection: { connection }, probe: { _ in
            Issue.record("A cancelled scan must not send a probe")
            return .executionFailed
        })
        let run = Task {
            do { try await Task.sleep(for: .seconds(5)) } catch {}
            return await scanner.scan(subnet, on: connection)
        }
        run.cancel()
        #expect(await run.value == .cancelled)
    }

    @Test func partialRunPreservesRepliesButReportsIncompleteCoverage() async throws {
        let subnet = try #require(LANDiscoverySubnet("192.168.3.4/31"))
        let connection = LANDiscoveryConnection(route: gateway, interfaceAddresses: [], subnet: subnet)
        let scanner = LANDiscoveryScanner(connection: { connection }, probe: {
            $0.address == "192.168.3.4" ? .replied(milliseconds: 1) : .executionFailed
        })
        #expect(await scanner.scan(subnet, on: connection) ==
            .completed(replies: ["192.168.3.4"], incomplete: true))
    }
}

extension LANDeviceDiscoveryTests {
    @Test @MainActor func publishesTheFirstReplyBeforeASlowerProbeCompletes() async throws {
        let subnet = try #require(LANDiscoverySubnet("192.168.3.4/31"))
        let gateway = DiagnosticGatewayTarget(interfaceName: "en5", interfaceIndex: 5, address: "192.168.3.1")
        let connection = LANDiscoveryConnection(route: gateway, interfaceAddresses: [], subnet: subnet)
        let release = AsyncStream<Bool>.makeStream()
        let watchdog = Task {
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            release.continuation.yield(false)
            release.continuation.finish()
        }
        defer { watchdog.cancel() }
        let scanner = LANDiscoveryScanner(connection: { connection }, probe: { target in
            if target.address == "192.168.3.4" { return .replied(milliseconds: 5) }
            var iterator = release.stream.makeAsyncIterator()
            return await iterator.next() == true ? .noReply : .executionFailed
        })
        var events: [LANDiscoveryProgress] = []
        let result = await scanner.scan(subnet, on: connection) { event in
            events.append(event)
            if event.reply?.address == "192.168.3.4" {
                release.continuation.yield(true)
                release.continuation.finish()
            }
        }
        #expect(result == .completed(replies: ["192.168.3.4"], incomplete: false))
        #expect(events.map(\.attempted) == [0, 1, 2])
        #expect(events.map(\.total) == [2, 2, 2])
        #expect(events.dropFirst().first?.reply == .init(address: "192.168.3.4", latency: 5))
    }

    @Test func aRangeContainingOnlyThisMacDoesNotReportAnEmptyScan() async throws {
        let own = try #require(LANDiscoverySubnet.address("192.168.3.4"))
        let subnet = try #require(LANDiscoverySubnet("192.168.3.4/32"))
        let gateway = DiagnosticGatewayTarget(interfaceName: "en5", interfaceIndex: 5, address: "192.168.3.1")
        let connection = LANDiscoveryConnection(route: gateway, interfaceAddresses: [own], subnet: subnet)
        let scanner = LANDiscoveryScanner(connection: { connection }, probe: { _ in
            Issue.record("This Mac should not be probed")
            return .executionFailed
        })
        #expect(await scanner.scan(subnet, on: connection) == .noEligibleAddresses)
    }
}
