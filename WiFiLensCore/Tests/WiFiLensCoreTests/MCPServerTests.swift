import Foundation
import MCP
import Testing

@testable import WiFiLensCore

@Suite struct MCPServerTests {

    @Test func contentLengthParserPreservesMissingAndAcceptsZero() {
        #expect(MCPServer.parseContentLength(nil) == .success(0))
        #expect(MCPServer.parseContentLength("0") == .success(0))
    }

    @Test(arguments: ["-1", "abc", ""])
    func contentLengthParserRejectsMalformedValues(_ value: String) {
        #expect(MCPServer.parseContentLength(value) == .failure(.badRequest))
    }

    @Test func contentLengthParserRejectsValuesOverBodyLimit() {
        #expect(
            MCPServer.parseContentLength(String(MCPServer.maximumRequestBodyLength + 1))
                == .failure(.payloadTooLarge)
        )
    }

    @Test func oversizedResponseHasPayloadTooLargeStatus() {
        let response = MCPServer.serialize(statusCode: 413, body: Data("Payload Too Large".utf8))
        #expect(String(decoding: response, as: UTF8.self).hasPrefix("HTTP/1.1 413 Payload Too Large\r\n"))
    }

    @Test func bodyFramingWaitsForPartialBodyAndTruncatesExcess() {
        let partial = Data("{\"json".utf8)
        #expect(MCPServer.frameBody(partial, contentLength: 10) == .needsMore(4))

        let body = Data("{\"json\":true}extra".utf8)
        #expect(MCPServer.frameBody(body, contentLength: 13) == .complete(Data("{\"json\":true}".utf8)))
        #expect(MCPServer.frameBody(Data(), contentLength: 0) == .complete(Data()))
        #expect(MCPServer.frameBody(Data(), contentLength: -1) == .invalid)
        #expect(MCPServer.frameBody(Data(), contentLength: MCPServer.maximumRequestBodyLength + 1) == .invalid)
    }

    @Test(arguments: ["Host:127.0.0.1:28461", "HOST: LOCALHOST:28461", "Host:\tlocalhost:28461 \t"])
    func httpHeaderParserAcceptsOptionalWhitespace(_ host: String) throws {
        let lines = [host, "Content-Length:12", "Accept: application/json"]
        let headers = try #require(MCPServer.parseHTTPHeaders(lines[...]))
        #expect(MCPServer.allowsInventoryAuthority(headers: headers, port: 28461))
        let request = HTTPRequest(method: "POST", headers: headers)
        #expect(OriginValidator.localhost(port: 28461).validate(request, context: .init(httpMethod: "POST")) == nil)
        #expect(headers["content-length"] == "12")
        #expect(headers["accept"] == "application/json")
    }

    @Test(arguments: [
        ["Host:127.0.0.1:28461", "host:127.0.0.1:28461"],
        ["Origin:", "origin:"],
        ["Content-Length:12", "content-length:12"],
        ["Host :127.0.0.1:28461"],
        [" Host:127.0.0.1:28461"],
        ["discarded header"],
    ])
    func httpHeaderParserRejectsAmbiguousAndMalformedLines(_ lines: [String]) {
        #expect(MCPServer.parseHTTPHeaders(lines[...]) == nil)
    }

    @Test(arguments: ["null", "true", "1.5", "{}", "[]"])
    func httpAdmissionRejectsInvalidCallIDs(_ id: String) {
        let json = "{\"jsonrpc\":\"2.0\",\"method\":\"ping\",\"id\":\(id)}"
        #expect(admitPOST(json) == .invalidRequest)
    }

    @Test(arguments: [
        #"{"jsonrpc":"2.0","method":"ping"}"#,
        #"{"jsonrpc":"2.0","method":"notifications/initialized","id":1}"#,
        #"{"jsonrpc":"2.0","id":1,"id":1,"method":"ping"}"#,
        #"{"jsonrpc":"2.0","id":1,"i\u0064":1,"method":"ping"}"#,
        #"{"jsonrpc":"2.0","id":1,"method":"ping","method":"ping"}"#,
        #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"example","name":"example"}}"#,
        #"{"jsonrpc":"2.0","id":1,"method":"ping","result":{}}"#,
    ])
    func httpAdmissionRejectsAmbiguousOrUnaddressableMethods(_ json: String) {
        #expect(admitPOST(json) == .invalidRequest)
    }

    @Test func httpAdmissionDistinguishesRequestsNotificationsAndResponses() {
        let valid = #"{"jsonrpc":"2.0","id":7,"method":"ping"}"#
        let quoted = #"{"jsonrpc":"2.0","id":"7","method":"ping"}"#
        let emptyString = #"{"jsonrpc":"2.0","id":"","method":"ping"}"#
        let notification = #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#
        let response = #"{"jsonrpc":"2.0","id":7,"result":{}}"#
        #expect(admitPOST(valid) == .forward(requestID: "7"))
        #expect(admitPOST(quoted) == .forward(requestID: "7"))
        #expect(admitPOST(emptyString) == .forward(requestID: ""))
        #expect(admitPOST(notification) == .forward(requestID: nil))
        #expect(admitPOST(response) == .forward(requestID: nil))
    }

    @Test func httpAdmissionChecksTheActualInventoryRequestAuthority() {
        let json = #"{"jsonrpc":"2.0","id":"example","method":"tools/call","params":{"name":"scan_lan_devices","arguments":{}}}"#
        let local = ["host": "127.0.0.1:28461"]
        #expect(admitPOST(json, headers: local) == .forward(requestID: "example"))
        #expect(admitPOST(json, headers: ["host": "127.0.0.1:28462"]) == .localAuthorityRequired)
        #expect(admitPOST(json) == .localAuthorityRequired)
        #expect(admitPOST(json, headers: local.merging(["origin": "http://localhost"]) { _, new in new })
            == .localAuthorityRequired)
        let snapshot = #"{"jsonrpc":"2.0","id":"example","method":"tools/call","params":{"name":"get_scan_metadata"}}"#
        #expect(admitPOST(snapshot, headers: local) == .forward(requestID: "example"))
    }

    private func admitPOST(_ json: String, headers: [String: String] = [:]) -> MCPServer.HTTPAdmission {
        MCPServer.admitHTTPRequest(HTTPRequest(method: "POST", headers: headers, body: Data(json.utf8)), port: 28461)
    }

    @Test func capabilitiesAdvertiseToolsWithoutChangeNotifications() {
        let tools = MCPServer.advertisedCapabilities.tools
        #expect(tools != nil)
        #expect(tools?.listChanged == nil)
    }

    @Test @MainActor func inventoryToolListSurvivesWindowRegistrationAndRemoval() async throws {
        let server = MCPServer(supportsLANInventory: true)
        let stub = InventoryStub()
        let name = "scan_lan_devices"
        let headers = ["host": "127.0.0.1:28461"]
        let initialList = MCPServer().advertisedToolNames + [name]

        #expect(server.advertisedToolNames == initialList)
        let before = await server.dispatchToolCall(name: name, arguments: nil, httpHeaders: headers, port: 28461)
        #expect(before.isError == true)
        #expect((resultJSON(from: before) as? [String: Any])?["status"] as? String == "unavailable")

        server.inventoryProvider = { stub.provide() }
        #expect(server.advertisedToolNames == initialList)
        let registered = await server.dispatchToolCall(name: name, arguments: [:], httpHeaders: headers, port: 28461)
        #expect(registered.isError == false)
        let run = try #require(resultJSON(from: registered) as? [String: Any])
        #expect(run["status"] as? String == "completed")
        #expect(run["runID"] as? String == stub.runID.uuidString)
        #expect(stub.invocations == 1)

        server.inventoryProvider = nil
        #expect(server.advertisedToolNames == initialList)
        let after = await server.dispatchToolCall(name: name, arguments: nil, httpHeaders: headers, port: 28461)
        #expect(after.isError == true)
        let missing = try #require(resultJSON(from: after) as? [String: Any])
        #expect(missing["status"] as? String == "unavailable")
        #expect(missing["runID"] == nil)
        #expect(stub.invocations == 1)
    }

    @Test @MainActor func unsupportedEditionCannotDispatchInventoryWithAnInstalledProvider() async {
        let server = MCPServer()
        let stub = InventoryStub()
        server.inventoryProvider = { stub.provide() }
        let name = "scan_lan_devices"

        #expect(server.advertisedToolNames == [
            "scan_networks", "get_network_detail", "get_channel_occupancy", "get_scan_metadata",
        ])
        let result = await server.dispatchToolCall(
            name: name, arguments: nil, httpHeaders: ["host": "127.0.0.1:28461"], port: 28461)
        #expect(result.isError == true)
        #expect(resultText(from: result) == "Unknown tool: \(name)")
        #expect(stub.invocations == 0)
    }

    @MainActor private final class InventoryStub {
        let runID = UUID()
        private(set) var invocations = 0

        func provide() -> MCPInventoryResult {
            invocations += 1
            return .init(status: "completed", runID: runID, observedCount: 0, rows: [])
        }
    }

    private func makeNetwork(
        ssid: String? = "TestNet",
        bssid: String = "aa:bb:cc:dd:ee:ff",
        rssi: Int = -50,
        channelNumber: Int = 6,
        band: ChannelBand = .band24GHz,
        ieData: Data? = nil
    ) -> WiFiNetwork {
        let ch = WiFiChannel(band: band, channelNumber: channelNumber)
        return WiFiNetwork(ssid: ssid, bssid: bssid, rssi: rssi, channel: ch, ieData: ieData)
    }

    private func resultText(from result: CallTool.Result) -> String {
        if case .text(let text, _, _) = result.content.first {
            return text
        }
        return ""
    }

    private func resultJSON(from result: CallTool.Result) -> Any? {
        let text = resultText(from: result)
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    // MARK: - scan_networks

    @Test func scanNetworksReturnsAllNetworks() {
        let net = makeNetwork()
        let result = MCPServer.handleCallTool(name: "scan_networks", arguments: nil, networks: [net])

        let json = resultJSON(from: result) as? [[String: Any]]
        #expect(json?.count == 1)
        #expect(json?.first?["ssid"] as? String == "TestNet")
    }

    @Test func scanNetworksBandFilter() {
        let n24 = makeNetwork(bssid: "aa:bb:cc:dd:ee:01", channelNumber: 6, band: .band24GHz)
        let n5 = makeNetwork(bssid: "aa:bb:cc:dd:ee:02", channelNumber: 36, band: .band5GHz)
        let args: [String: Value] = ["band": .string("5")]
        let result = MCPServer.handleCallTool(name: "scan_networks", arguments: args, networks: [n24, n5])

        let json = resultJSON(from: result) as? [[String: Any]]
        #expect(json?.count == 1)
        #expect(json?.first?["bssid"] as? String == "aa:bb:cc:dd:ee:02")
    }

    @Test func scanNetworksEmptyReturnsEmptyArray() {
        let result = MCPServer.handleCallTool(name: "scan_networks", arguments: nil, networks: [])
        let json = resultJSON(from: result) as? [[String: Any]]
        #expect(json?.isEmpty == true)
    }

    @Test func scanNetworksWidthLabelsDistinguishKnown20FromUnknown() {
        var ht20 = [UInt8](repeating: 0, count: 22)
        ht20[0] = 6
        ht20[1] = 0
        var ht40 = [UInt8](repeating: 0, count: 22)
        ht40[0] = 6
        ht40[1] = 0x05  // STA Channel Width Any + secondary channel above

        let known20 = makeNetwork(
            bssid: "aa:bb:cc:dd:ee:20",
            ieData: Data([61, UInt8(ht20.count)] + ht20)
        )
        let unknown = makeNetwork(
            bssid: "aa:bb:cc:dd:ee:21",
            ieData: Data([61, 1, 6])
        )
        let known40 = makeNetwork(
            bssid: "aa:bb:cc:dd:ee:40",
            ieData: Data([61, UInt8(ht40.count)] + ht40)
        )
        let vht80 = makeNetwork(
            bssid: "aa:bb:cc:dd:ee:80",
            channelNumber: 36,
            band: .band5GHz,
            ieData: Data([192, 5, 1, 42, 0, 0, 0])
        )
        let vht80plus80 = makeNetwork(
            bssid: "aa:bb:cc:dd:ee:88",
            channelNumber: 36,
            band: .band5GHz,
            ieData: Data([192, 5, 3, 42, 106, 0, 0])
        )

        let result = MCPServer.handleCallTool(
            name: "scan_networks",
            arguments: nil,
            networks: [known20, unknown, known40, vht80, vht80plus80]
        )
        let json = resultJSON(from: result) as? [[String: Any]]
        let widths: [String: String] = Dictionary(
            uniqueKeysWithValues: json?.compactMap { entry in
                guard let bssid = entry["bssid"] as? String,
                    let width = entry["channelWidth"] as? String
                else { return nil }
                return (bssid, width)
            } ?? [])

        #expect(widths[known20.bssid] == "20")
        #expect(widths[unknown.bssid] == "")
        #expect(widths[known40.bssid] == "40")
        #expect(widths[vht80.bssid] == "80")
        #expect(widths[vht80plus80.bssid] == "80+80")
    }

    // MARK: - get_network_detail

    @Test func getNetworkDetailByBSSID() {
        let net = makeNetwork(bssid: "aa:bb:cc:dd:ee:ff", rssi: -42)
        let args: [String: Value] = ["bssid": .string("aa:bb:cc:dd:ee:ff")]
        let result = MCPServer.handleCallTool(name: "get_network_detail", arguments: args, networks: [net])

        let dict = resultJSON(from: result) as? [String: Any]
        #expect(dict?["bssid"] as? String == "aa:bb:cc:dd:ee:ff")
        #expect(dict?["rssi"] as? Int == -42)
    }

    @Test func getNetworkDetailNotFoundReturnsError() {
        let args: [String: Value] = ["bssid": .string("xx:xx:xx:xx:xx:xx")]
        let result = MCPServer.handleCallTool(name: "get_network_detail", arguments: args, networks: [])

        #expect(result.isError == true)
        #expect(resultText(from: result).contains("not found"))
    }

    @Test func getNetworkDetailMissingBSSIDReturnsError() {
        let result = MCPServer.handleCallTool(name: "get_network_detail", arguments: nil, networks: [])

        #expect(result.isError == true)
        #expect(resultText(from: result).contains("missing"))
    }

    // MARK: - get_channel_occupancy

    @Test func channelOccupancyReturnsGroupedCounts() {
        let nets = [
            makeNetwork(bssid: "aa:bb:cc:dd:ee:01", channelNumber: 1),
            makeNetwork(bssid: "aa:bb:cc:dd:ee:02", channelNumber: 1),
            makeNetwork(bssid: "aa:bb:cc:dd:ee:03", channelNumber: 6),
        ]
        let result = MCPServer.handleCallTool(name: "get_channel_occupancy", arguments: nil, networks: nets)

        let json = resultJSON(from: result) as? [String: [String: Int]]
        #expect(json?["24"]?["1"] == 2)
        #expect(json?["24"]?["6"] == 1)
    }

    // MARK: - Unknown tool

    @Test func unknownToolReturnsError() {
        let result = MCPServer.handleCallTool(name: "nonexistent_tool", arguments: nil, networks: [])
        #expect(result.isError == true)
        #expect(resultText(from: result).contains("Unknown tool"))
    }

    // MARK: - Contract: raw-data-only surface

    @Test func scanNetworksInvalidBandTypeDoesNotFilter() {
        let n24 = makeNetwork(bssid: "aa:bb:cc:dd:ee:01", channelNumber: 6, band: .band24GHz)
        let n5 = makeNetwork(bssid: "aa:bb:cc:dd:ee:02", channelNumber: 36, band: .band5GHz)
        let args: [String: Value] = ["band": .int(5)]
        let result = MCPServer.handleCallTool(
            name: "scan_networks",
            arguments: args,
            networks: [n24, n5]
        )

        let json = resultJSON(from: result) as? [[String: Any]]
        #expect(json?.count == 2)
        let bssids = json?.compactMap { $0["bssid"] as? String }
        #expect(bssids?.contains("aa:bb:cc:dd:ee:01") == true)
        #expect(bssids?.contains("aa:bb:cc:dd:ee:02") == true)
    }

    @Test func channelOccupancyGroupsAllBands() {
        let nets = [
            makeNetwork(bssid: "aa:bb:cc:dd:ee:01", channelNumber: 1, band: .band24GHz),
            makeNetwork(bssid: "aa:bb:cc:dd:ee:02", channelNumber: 36, band: .band5GHz),
            makeNetwork(bssid: "aa:bb:cc:dd:ee:03", channelNumber: 6, band: .band6GHz),
        ]
        let result = MCPServer.handleCallTool(name: "get_channel_occupancy", arguments: nil, networks: nets)

        let json = resultJSON(from: result) as? [String: [String: Int]]
        #expect(json?["24"]?["1"] == 1)
        #expect(json?["5"]?["36"] == 1)
        #expect(json?["6"]?["6"] == 1)
    }

    // MARK: - Snapshot dispatch

    @Test func snapshotDispatchPreservesRawNetworkBehavior() {
        let net = makeNetwork(ssid: "SnapshotNet", bssid: "aa:bb:cc:dd:ee:ff", rssi: -47)
        let snapshot = MCPSnapshot(networks: [net])

        let scanResult = MCPServer.handleCallTool(
            name: "scan_networks",
            arguments: nil,
            snapshot: snapshot
        )
        let missingResult = MCPServer.handleCallTool(
            name: "get_network_detail",
            arguments: ["bssid": .string("aa:bb:cc:dd:ee:00")],
            snapshot: snapshot
        )

        let json = resultJSON(from: scanResult) as? [[String: Any]]
        #expect(json?.first?["ssid"] as? String == "SnapshotNet")
        #expect(missingResult.isError == true)
        #expect(resultText(from: missingResult).contains("network not found"))
    }

    // MARK: - get_scan_metadata

    @Test func metadataToolIsAdvertisedAfterRawTools() {
        #expect(
            MCPServer.toolNamesForTesting == [
                "scan_networks",
                "get_network_detail",
                "get_channel_occupancy",
                "get_scan_metadata",
            ]
        )
    }

    @Test func metadataReturnsFactualRuntimeContext() {
        let capturedAt = Date(timeIntervalSince1970: 100)
        let snapshot = MCPSnapshot(
            capturedAt: capturedAt,
            interfaceName: "en0",
            isScanning: true,
            powerState: .poweredOn,
            accessState: .scanning,
            supportedBands: ["24", "5"],
            scanIntervalSeconds: 5
        )

        let result = MCPServer.handleCallTool(
            name: "get_scan_metadata",
            arguments: nil,
            snapshot: snapshot
        )
        let json = resultJSON(from: result) as? [String: Any]

        #expect(result.isError != true)
        #expect(json?["interfaceName"] as? String == "en0")
        #expect(json?["isScanning"] as? Bool == true)
        #expect(json?["powerState"] as? String == "poweredOn")
        #expect(json?["accessState"] as? String == "scanning")
        #expect((json?["supportedBands"] as? [String]) == ["24", "5"])
        #expect(json?["scanIntervalSeconds"] as? Int == 5)
        #expect(json?["capturedAt"] != nil)
    }

    @Test func metadataOmitsUnavailableOptionalContext() {
        let result = MCPServer.handleCallTool(
            name: "get_scan_metadata",
            arguments: nil,
            snapshot: .empty
        )
        let json = resultJSON(from: result) as? [String: Any]

        #expect(result.isError != true)
        #expect(json?.keys.contains("capturedAt") == false)
        #expect(json?.keys.contains("interfaceName") == false)
        #expect(json?.keys.contains("supportedBands") == false)
        #expect(json?.keys.contains("scanIntervalSeconds") == false)
    }

    // MARK: - Setup prompt

    @Test func appEnvironmentSeparatesBuildDefaultsAndStorageNamespaces() {
        let development = AppEnvironment(
            environmentValue: "development",
            bundleIdentity: "com.example.app.dev",
            displayName: "Example App Dev",
            storageNamespace: "ExampleApp-Dev",
            defaultMCPPort: 19841,
            mcpServerName: "example-app-dev"
        )
        let production = AppEnvironment(
            environmentValue: "production",
            bundleIdentity: "com.example.app",
            displayName: "Example App",
            storageNamespace: "ExampleApp",
            defaultMCPPort: 19840,
            mcpServerName: "example-app"
        )
        #expect(development.isDevelopment)
        #expect(development.bundleIdentity == "com.example.app.dev")
        #expect(development.displayName == "Example App Dev")
        #expect(development.defaultMCPPort == 19841)
        #expect(production.defaultMCPPort == 19840)
        #expect(!development.allowsMCPPort(AppEnvironment.productionMCPPort))
        #expect(development.allowsMCPPort(19841))
        #expect(production.allowsMCPPort(AppEnvironment.productionMCPPort))
        #expect(production.allowsMCPPort(28461))
        do {
            try MCPServer.validatePort(UInt16(AppEnvironment.productionMCPPort), environment: development)
            Issue.record("Development must not listen on the production MCP port")
        } catch {
            #expect(error as? MCPServer.StartError == .productionPortReservedForDevelopment)
        }
    }

    @Test func setupPromptUsesConfiguredPort() {
        let prompt = MCPServer.setupPrompt(port: 28461)

        #expect(prompt.contains(AppEnvironment.current.mcpServerName))
        #expect(prompt.contains("http://127.0.0.1:28461/"))
        #expect(!prompt.contains("19840"))
    }

    @Test func setupPromptIncludesClientFormatsAndSafetyBoundaries() {
        let prompt = MCPServer.setupPrompt(port: UInt16(AppEnvironment.current.defaultMCPPort))

        #expect(prompt.contains("Streamable HTTP"))
        #expect(prompt.contains("Read Wi-Fi scan snapshots"))
        #expect(prompt.contains("on-demand local diagnostics"))
        #expect(prompt.contains("127.0.0.1"))
        #expect(prompt.contains("Preserve every other setting"))
        #expect(prompt.contains("Do not expose this server"))
        #expect(prompt.contains("verify that the \(AppEnvironment.current.mcpServerName) MCP server"))
        #expect(prompt.contains("Use this client's native configuration format"))
    }
}

@Suite("MCP snapshot projection") @MainActor struct MCPScannerViewModelTests {
    @Test func projectsAuthoritativeRuntimeContextWithoutAnalysis() {
        let store = WiFiObservationStore()
        let runtime = WiFiObservationRuntime(store: store)
        let viewModel = ScannerViewModel(observationRuntime: runtime)
        let capturedAt = Date()
        let cycleID = UUID()
        store.beginScanLifecycle(at: capturedAt.addingTimeInterval(-1))
        let network = WiFiNetwork(
            ssid: "ProjectionNet",
            bssid: "aa:bb:cc:dd:ee:ff",
            rssi: -51,
            channel: WiFiChannel(band: .band5GHz, channelNumber: 36)
        )

        viewModel.scanIntervalSeconds = 5
        viewModel.wifiPowerState = .poweredOn
        viewModel.accessState = .scanning
        viewModel.isScanning = true
        viewModel.interfaceName = "en0"
        viewModel.debugApplyNetworksForTesting(
            [network],
            supportedBands: [.band24GHz, .band5GHz],
            timestamp: capturedAt
        )
        store.apply(
            WiFiObservation(
                timestamp: capturedAt,
                sourceCycleID: cycleID,
                environmentSnapshot: WiFiEnvironmentSnapshot(
                    timestamp: capturedAt,
                    networks: [],
                    sourceCycleID: cycleID
                )
            ))

        let snapshot = viewModel.makeMCPSnapshot()
        #expect(snapshot.networks.map(\.bssid) == ["aa:bb:cc:dd:ee:ff"])
        #expect(snapshot.capturedAt == capturedAt)
        #expect(snapshot.interfaceName == "en0")
        #expect(snapshot.isScanning == true)
        #expect(snapshot.powerState == .poweredOn)
        #expect(snapshot.accessState == .scanning)
        #expect(snapshot.supportedBands == ["24", "5"])
        #expect(snapshot.scanIntervalSeconds == 5)

        viewModel.isScanning = false
        let stopped = viewModel.makeMCPSnapshot()
        #expect(stopped.networks.isEmpty)
        #expect(stopped.capturedAt == nil)

        viewModel.isScanning = true
        let failedAt = capturedAt.addingTimeInterval(1)
        store.apply(
            WiFiObservation(
                timestamp: failedAt,
                sourceCycleID: UUID(),
                environmentSnapshot: WiFiEnvironmentSnapshot(
                    timestamp: failedAt,
                    networks: [],
                    error: .environmentScanFailed("test failure")
                )
            ))
        let failed = viewModel.makeMCPSnapshot()
        #expect(failed.networks.isEmpty)
        #expect(failed.capturedAt == nil)

        let recoveredAt = failedAt.addingTimeInterval(1)
        let recoveryCycleID = UUID()
        store.beginScanLifecycle(at: recoveredAt)
        viewModel.debugApplyNetworksForTesting([network], supportedBands: [.band5GHz], timestamp: recoveredAt)
        store.apply(
            WiFiObservation(
                timestamp: recoveredAt,
                sourceCycleID: recoveryCycleID,
                environmentSnapshot: WiFiEnvironmentSnapshot(
                    timestamp: recoveredAt, networks: [], sourceCycleID: recoveryCycleID)
            ))
        #expect(viewModel.makeMCPSnapshot(at: recoveredAt).networks.count == 1)
        #expect(viewModel.makeMCPSnapshot(at: recoveredAt.addingTimeInterval(16)).networks.isEmpty)

        store.endScanLifecycle()
        #expect(viewModel.makeMCPSnapshot(at: recoveredAt).networks.isEmpty)

        viewModel.wifiPowerState = .poweredOff
        let unavailable = viewModel.makeMCPSnapshot()
        #expect(unavailable.networks.isEmpty)
        #expect(unavailable.capturedAt == nil)
        #expect(unavailable.supportedBands.isEmpty)
        #expect(unavailable.powerState == .poweredOff)
    }
}
