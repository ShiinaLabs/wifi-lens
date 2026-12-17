import CoreFoundation
import Foundation
import Logging
import MCP
import Network

struct MCPSnapshot: Sendable {
    enum PowerState: String, Sendable, Equatable {
        case poweredOn
        case poweredOff
        case interfaceUnavailable
        case unknown
    }

    enum AccessState: String, Sendable, Equatable {
        case waitingForAuthorization
        case denied
        case scanning
        case grantedButSSIDUnavailable
        case scanFailed
    }

    var networks: [WiFiNetwork] = []
    var capturedAt: Date?
    var interfaceName: String?
    var isScanning = false
    var powerState: PowerState = .poweredOn
    var accessState: AccessState = .waitingForAuthorization
    var supportedBands: [String] = []
    var scanIntervalSeconds: Int?

    init(
        networks: [WiFiNetwork] = [],
        capturedAt: Date? = nil,
        interfaceName: String? = nil,
        isScanning: Bool = false,
        powerState: PowerState = .poweredOn,
        accessState: AccessState = .waitingForAuthorization,
        supportedBands: [String] = [],
        scanIntervalSeconds: Int? = nil
    ) {
        self.networks = networks
        self.capturedAt = capturedAt
        self.interfaceName = interfaceName
        self.isScanning = isScanning
        self.powerState = powerState
        self.accessState = accessState
        self.supportedBands = supportedBands
        self.scanIntervalSeconds = scanIntervalSeconds
    }
    static let empty = MCPSnapshot()
}

/// MCP Streamable HTTP server on localhost.
/// Only accessible from this machine — no external network exposure.
final class MCPServer: @unchecked Sendable {
    static let maximumRequestBodyLength = 1_048_576

    enum StartError: Error, Equatable {
        case productionPortReservedForDevelopment
    }

    enum ContentLengthFailure: Error, Equatable {
        case badRequest
        case payloadTooLarge
    }

    enum BodyFraming: Equatable {
        case complete(Data)
        case needsMore(Int)
        case invalid
    }

    enum HTTPAdmission: Equatable {
        case forward(requestID: String?)
        case invalidRequest
        case localAuthorityRequired
    }

    private struct HTTPIngress: Sendable {
        let transport: StatelessHTTPServerTransport
        let port: UInt16
    }

    private static let logger = Logger(label: "mcp")
    private let lock = NSLock()
    private var listener: NWListener?
    private var activeRequestIDs: [ObjectIdentifier: Set<String>] = [:]
    private(set) var isRunning = false
    var port: UInt16 =
        UInt16(exactly: AppEnvironment.current.defaultMCPPort)
        ?? UInt16(AppEnvironment.productionMCPPort)

    var snapshotProvider: (@MainActor @Sendable () -> MCPSnapshot)? {
        get { lock.withLock { _snapshotProvider } }
        set { lock.withLock { _snapshotProvider = newValue } }
    }
    private var _snapshotProvider: (@MainActor @Sendable () -> MCPSnapshot)?

    var inventoryProvider: (@MainActor @Sendable () async -> MCPInventoryResult)? {
        get { lock.withLock { _inventoryProvider } }
        set { lock.withLock { _inventoryProvider = newValue } }
    }
    private var _inventoryProvider: (@MainActor @Sendable () async -> MCPInventoryResult)?

    private var transport: StatelessHTTPServerTransport?
    private var mcpServer: Server?
    private var serverTask: Task<Void, Never>?

    let supportsLANInventory: Bool

    init(supportsLANInventory: Bool = false) {
        self.supportsLANInventory = supportsLANInventory
    }

    static func validatePort(_ port: UInt16, environment: AppEnvironment) throws {
        guard environment.allowsMCPPort(Int(port)) else {
            throw StartError.productionPortReservedForDevelopment
        }
    }

    func start() async throws {
        guard !isRunning else { return }
        try Self.validatePort(port, environment: AppEnvironment.current)

        let listeningPort = port
        let transport = StatelessHTTPServerTransport()
        self.transport = transport

        let server = Server(
            name: AppEnvironment.current.displayName,
            version: "1.0.0",
            capabilities: Self.advertisedCapabilities
        )

        let tools = advertisedTools
        await server.withMethodHandler(ListTools.self) { _ in
            .init(tools: tools)
        }

        await server.withMethodHandler(CallTool.self) { [weak self] params in
            guard let self else {
                return CallTool.Result(
                    content: [.text(text: "Server unavailable", annotations: nil, _meta: nil)],
                    isError: true
                )
            }
            return await self.dispatchToolCall(
                name: params.name, arguments: params.arguments,
                httpHeaders: Server.currentHandlerContext?.httpContext?.headers, port: listeningPort)
        }

        // Start the server — this registers the default Initialize/Ping handlers
        try await server.start(transport: transport)

        // Replace the default Initialize handler with one that allows re-initialization.
        // Default handler rejects initialize after the first one, but in stateless HTTP
        // every connection is independent so repeated initialize is valid.
        let info = Server.Info(name: server.name, version: server.version)
        let inst = server.instructions
        await server.withMethodHandler(Initialize.self) { _ in
            Initialize.Result(
                protocolVersion: Version.latest,
                capabilities: Self.advertisedCapabilities,
                serverInfo: info,
                instructions: inst
            )
        }

        mcpServer = server

        let params = NWParameters.tcp
        guard let endpointPort = NWEndpoint.Port(rawValue: listeningPort) else {
            Self.logger.error("Invalid MCP port: \(port)")
            return
        }
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: endpointPort)
        listener = try NWListener(using: params)
        let ingress = HTTPIngress(transport: transport, port: listeningPort)
        listener?.newConnectionHandler = { [weak self] conn in
            self?.handle(conn, ingress: ingress)
        }
        listener?.start(queue: .global(qos: .utility))
        isRunning = true
        Self.logger.info("MCP server started on port \(port)")
    }

    func stop() {
        listener?.cancel()
        listener = nil
        serverTask?.cancel()
        serverTask = nil
        let server = mcpServer
        let t = transport
        mcpServer = nil
        transport = nil
        isRunning = false
        Task {
            await server?.stop()
            await t?.disconnect()
        }
    }

    // MARK: - Tool definitions

    #if DEBUG
        static var toolNamesForTesting: [String] {
            tools.map(\.name)
        }
    #endif

    // The stateless transport does not send tool-list notifications. Edition
    // support is fixed; opening or closing a window changes only availability.
    static let advertisedCapabilities = Server.Capabilities(tools: .init())

    var advertisedToolNames: [String] { advertisedTools.map(\.name) }

    private var advertisedTools: [Tool] {
        supportsLANInventory ? Self.tools + [Self.inventoryTool] : Self.tools
    }

    private static let inventoryTool = Tool(
        name: "scan_lan_devices",
        description: "Start one fresh device discovery scan on the Mac's current local network and wait for its results.",
        inputSchema: .object([
            "type": .string("object"),
            "properties": .object([:]),
            "required": .array([]),
            "additionalProperties": .bool(false),
        ])
    )

    func dispatchToolCall(
        name: String, arguments: [String: Value]?, httpHeaders: [String: String]?, port: UInt16
    ) async -> CallTool.Result {
        if name == Self.inventoryTool.name {
            guard supportsLANInventory else { return Self.unknownTool(name) }
            guard let httpHeaders, Self.allowsInventoryAuthority(headers: httpHeaders, port: port) else {
                return .init(content: [.text(text: #"{"status":"localClientRequired"}"#,
                    annotations: nil, _meta: nil)], isError: true)
            }
            return await Self.runInventory(arguments: arguments, provider: inventoryProvider)
        }

        let snapshot = await MainActor.run { self.snapshotProvider?() ?? .empty }
        return Self.handleCallTool(name: name, arguments: arguments, snapshot: snapshot)
    }

    private static func runInventory(
        arguments: [String: Value]?,
        provider: (@MainActor @Sendable () async -> MCPInventoryResult)?
    ) async -> CallTool.Result {
        let result: MCPInventoryResult
        if arguments?.isEmpty == false {
            result = .failure("unexpectedArguments")
        } else if let provider {
            result = await provider()
        } else {
            result = .failure("unavailable")
        }
        let json = (try? JSONEncoder().encode(result)).map { String(decoding: $0, as: UTF8.self) }
        return .init(
            content: [.text(text: json ?? #"{"status":"unavailable"}"#, annotations: nil, _meta: nil)],
            isError: !result.succeeded || json == nil
        )
    }

    private static let tools: [Tool] = [
        Tool(
            name: "scan_networks",
            description:
                "Scan nearby Wi-Fi networks. Returns SSID, BSSID, RSSI, channel, band, PHY mode, channel width, security, MCS/NSS, and country code for each visible network.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "band": .object([
                        "type": .string("string"),
                        "enum": .array(["24", "5", "6"].map { .string($0) }),
                        "description": .string("Filter by band: 24 = 2.4 GHz, 5 = 5 GHz, 6 = 6 GHz."),
                    ])
                ]),
                "required": .array([]),
            ])
        ),
        Tool(
            name: "get_network_detail",
            description: "Get detailed information about a specific Wi-Fi network by BSSID.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "bssid": .object([
                        "type": .string("string"),
                        "description": .string(
                            "The BSSID (MAC address) of the target network, e.g. 'aa:bb:cc:dd:ee:ff'."),
                    ])
                ]),
                "required": .array([.string("bssid")]),
            ])
        ),
        Tool(
            name: "get_channel_occupancy",
            description: "Get per-channel network count for each band. Useful for finding the least congested channel.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([:]),
                "required": .array([]),
            ])
        ),
        Tool(
            name: "get_scan_metadata",
            description:
                "Return read-only context for the most recent Wi-Fi scan snapshot. It does not trigger a new scan.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([:]),
                "required": .array([]),
            ])
        ),
    ]

    // MARK: - Client setup

    static func setupPrompt(port: UInt16) -> String {
        let url = "http://127.0.0.1:\(port)/"
        let serverName = AppEnvironment.current.mcpServerName

        return """
            Add or update an MCP server entry named "\(serverName)" with these properties:
            - Transport: Streamable HTTP
            - URL: \(url)
            - Purpose: Read Wi-Fi scan snapshots and use any on-demand local diagnostics advertised by \(AppEnvironment.current.displayName).

            Use this client's native configuration format. Preserve every other setting and MCP server.
            Do not expose this server through LAN, tunneling, or public networking. It must stay bound to 127.0.0.1.
            Do not install dependencies or modify unrelated settings.
            After applying the configuration, verify that the \(serverName) MCP server is available and list its tools.
            If you cannot modify the client configuration directly, return the exact minimal configuration snippet and the manual step required.
            """
    }

    // MARK: - HTTP adapter (NWListener → StatelessHTTPServerTransport)

    private func handle(_ conn: NWConnection, ingress: HTTPIngress) {
        conn.start(queue: .global(qos: .utility))
        receiveRequest(conn, ingress: ingress, accumulated: Data())
    }

    private func receiveRequest(
        _ conn: NWConnection, ingress: HTTPIngress, accumulated: Data
    ) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, error in
            guard let self, error == nil, let data else {
                conn.cancel()
                return
            }
            var buf = accumulated
            buf.append(data)

            guard let headerEnd = buf.range(of: Data("\r\n\r\n".utf8)) else {
                if buf.count < 65536 {
                    self.receiveRequest(conn, ingress: ingress, accumulated: buf)
                } else {
                    conn.cancel()
                }
                return
            }

            let headerData = buf[..<headerEnd.lowerBound]
            let afterHeaders = buf[headerEnd.upperBound...]

            guard let headerStr = String(data: headerData, encoding: .utf8) else {
                conn.cancel()
                return
            }
            let lines = headerStr.components(separatedBy: "\r\n")
            guard let requestLine = lines.first else {
                conn.cancel()
                return
            }
            let parts = requestLine.components(separatedBy: " ")
            guard parts.count >= 2 else {
                conn.cancel()
                return
            }
            let method = parts[0]
            let path = parts[1]

            guard let headers = Self.parseHTTPHeaders(lines.dropFirst()) else {
                conn.send(content: Self.serialize(statusCode: 400, body: Data("Bad Request".utf8)),
                    completion: .contentProcessed { _ in conn.cancel() })
                return
            }

            let contentLength: Int
            switch Self.parseContentLength(headers["content-length"]) {
            case .success(let parsedLength):
                contentLength = parsedLength
            case .failure(let failure):
                let statusCode = failure == .payloadTooLarge ? 413 : 400
                let message = failure == .payloadTooLarge ? "Payload Too Large" : "Bad Request"
                conn.send(
                    content: Self.serialize(statusCode: statusCode, body: Data(message.utf8)),
                    completion: .contentProcessed { _ in conn.cancel() })
                return
            }
            let bodySoFar = Data(afterHeaders)

            switch Self.frameBody(bodySoFar, contentLength: contentLength) {
            case .complete(let body):
                self.processRequest(
                    conn, ingress: ingress, method: method, path: path, headers: headers, body: body)
            case .needsMore:
                self.receiveBody(
                    conn, ingress: ingress, method: method, path: path,
                    headers: headers, bodySoFar: bodySoFar, contentLength: contentLength)
            case .invalid:
                conn.cancel()
            }
        }
    }

    private func receiveBody(
        _ conn: NWConnection, ingress: HTTPIngress,
        method: String, path: String, headers: [String: String],
        bodySoFar: Data, contentLength: Int
    ) {
        guard case .needsMore(let remaining) = Self.frameBody(bodySoFar, contentLength: contentLength) else {
            if case .complete(let body) = Self.frameBody(bodySoFar, contentLength: contentLength) {
                processRequest(
                    conn, ingress: ingress, method: method, path: path,
                    headers: headers, body: body)
            } else {
                conn.cancel()
            }
            return
        }
        conn.receive(minimumIncompleteLength: remaining, maximumLength: remaining) { [weak self] data, _, _, error in
            guard let self else {
                conn.cancel()
                return
            }
            if error != nil {
                conn.cancel()
                return
            }
            var full = bodySoFar
            if let data { full.append(data) }
            switch Self.frameBody(full, contentLength: contentLength) {
            case .complete(let body):
                self.processRequest(
                    conn, ingress: ingress, method: method, path: path,
                    headers: headers, body: body)
            case .needsMore:
                self.receiveBody(
                    conn, ingress: ingress, method: method, path: path,
                    headers: headers, bodySoFar: full, contentLength: contentLength)
            case .invalid:
                conn.cancel()
            }
        }
    }

    static func parseHTTPHeaders(_ lines: ArraySlice<String>) -> [String: String]? {
        let whitespace = CharacterSet(charactersIn: " \t")
        let punctuation = "!#$%&'*+-.^_`|~".utf8
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":"), colon != line.startIndex else { return nil }
            let name = line[..<colon]
            guard name.utf8.allSatisfy({
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || punctuation.contains($0)
            }) else { return nil }

            let key = name.lowercased()
            if headers[key] != nil && (key == "host" || key == "origin" || key == "content-length") {
                return nil
            }
            let value = line[line.index(after: colon)...]
            guard value.utf8.allSatisfy({ $0 == 9 || ($0 >= 32 && $0 != 127) }) else { return nil }
            let trimmed = value.trimmingCharacters(in: whitespace)
            // DNS hostnames are case-insensitive; the SDK validator matches literals.
            headers[key] = key == "host" ? trimmed.lowercased() : trimmed
        }
        return headers
    }

    static func allowsInventoryAuthority(headers: [String: String], port: UInt16) -> Bool {
        let host = headers["host"]?.lowercased()
        return headers["origin"] == nil && (host == "127.0.0.1:\(port)" || host == "localhost:\(port)")
    }

    static func parseContentLength(_ header: String?) -> Result<Int, ContentLengthFailure> {
        guard let header else { return .success(0) }
        let bytes = header.utf8
        guard !bytes.isEmpty, bytes.allSatisfy({ $0 >= 48 && $0 <= 57 }),
            let length = Int(header)
        else {
            return .failure(.badRequest)
        }
        guard length <= maximumRequestBodyLength else { return .failure(.payloadTooLarge) }
        return .success(length)
    }

    static func frameBody(_ body: Data, contentLength: Int) -> BodyFraming {
        guard (0...maximumRequestBodyLength).contains(contentLength) else {
            return .invalid
        }
        if body.count < contentLength { return .needsMore(contentLength - body.count) }
        return .complete(Data(body.prefix(contentLength)))
    }

    static func admitHTTPRequest(_ request: HTTPRequest, port: UInt16) -> HTTPAdmission {
        guard request.method.uppercased() == "POST" else { return .forward(requestID: nil) }
        guard let body = request.body, let message = classifyPOST(body) else { return .invalidRequest }
        switch message {
        case .unbound:
            return .forward(requestID: nil)
        case .request(let id, let isInventory):
            // Vet the actual ingress headers before any SDK context lookup by ID.
            guard !isInventory || allowsInventoryAuthority(headers: request.headers, port: port) else {
                return .localAuthorityRequired
            }
            return .forward(requestID: id)
        }
    }

    static func requestIDForReservation(method: String, body: Data) -> String? {
        guard method.uppercased() == "POST", case .request(let id, _)? = classifyPOST(body) else { return nil }
        return id
    }

    private enum RPCMessage {
        case request(id: String, isInventory: Bool)
        case unbound  // Notification or client response, never a method call.
    }

    private struct DecodedIdentity: Decodable {
        let id: ID
    }

    private static func classifyPOST(_ body: Data) -> RPCMessage? {
        guard body.count <= maximumRequestBodyLength,
            let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
            object["jsonrpc"] as? String == "2.0"
        else { return nil }
        var boundary = RPCKeyBoundary(body)
        guard boundary.hasUniqueKeys() else { return nil }

        if let method = object["method"] as? String {
            guard !method.isEmpty, object["result"] == nil, object["error"] == nil else { return nil }
            if method.hasPrefix("notifications/") {
                guard object["id"] == nil, method != "notifications/" else { return nil }
                return .unbound
            }
            guard let id = validatedWireID(object["id"], body: body) else { return nil }
            let params = object["params"] as? [String: Any]
            let isInventory = method == CallTool.name && params?["name"] as? String == inventoryTool.name
            return .request(id: id, isInventory: isInventory)
        }

        guard object["method"] == nil, (object["result"] != nil) != (object["error"] != nil),
            validatedWireID(object["id"], body: body) != nil else { return nil }
        return .unbound
    }

    private static func validatedWireID(_ raw: Any?, body: Data) -> String? {
        // The transport reserves by a Foundation string/int projection. The server then
        // decodes the same bytes as an MCP ID. Both must agree before it may dispatch.
        guard let raw, let decoded = try? JSONDecoder().decode(DecodedIdentity.self, from: body).id else {
            return nil
        }
        if let string = raw as? String, decoded == .string(string) { return string }
        if let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
            let integer = raw as? Int, decoded == .number(integer) { return String(integer) }
        return nil
    }

    /// Foundation decoders collapse duplicate JSON keys. Inspect the already
    /// validated object's routing-bearing scopes without reinterpreting values.
    private struct RPCKeyBoundary {
        let bytes: [UInt8]
        let keyDecoder = JSONDecoder()
        var index = 0

        init(_ data: Data) { bytes = Array(data) }

        var current: UInt8? { index < bytes.count ? bytes[index] : nil }

        mutating func hasUniqueKeys() -> Bool {
            skipWhitespace()
            return inspectObject(inspectParams: true)
        }

        private mutating func inspectObject(inspectParams: Bool) -> Bool {
            guard take(0x7B) else { return false }  // {
            var keys = Set<String>()
            skipWhitespace()
            if take(0x7D) { return true }  // }
            repeat {
                skipWhitespace()
                let keyStart = index
                guard skipString(),
                    let key = try? keyDecoder.decode(String.self, from: Data(bytes[keyStart..<index])),
                    keys.insert(key).inserted else { return false }
                skipWhitespace()
                guard take(0x3A) else { return false }  // :
                skipWhitespace()
                if inspectParams && key == "params" && current == 0x7B {
                    guard inspectObject(inspectParams: false) else { return false }
                } else {
                    guard skipValue() else { return false }
                }
                skipWhitespace()
            } while take(0x2C)  // ,
            return take(0x7D)
        }

        private mutating func skipValue() -> Bool {
            var depth = 0
            while let byte = current {
                switch byte {
                case 0x22:  // "
                    guard skipString() else { return false }
                    continue
                case 0x7B, 0x5B:  // { [
                    depth += 1
                case 0x7D, 0x5D:  // } ]
                    if depth == 0 { return true }
                    depth -= 1
                case 0x2C where depth == 0:  // ,
                    return true
                default:
                    break
                }
                index += 1
            }
            return false
        }

        private mutating func skipString() -> Bool {
            guard take(0x22) else { return false }
            while let byte = current {
                index += 1
                if byte == 0x22 { return true }
                if byte == 0x5C { index += 1 }  // Skip an escape's next byte.
            }
            return false
        }

        private mutating func skipWhitespace() {
            while let byte = current, byte == 0x20 || (0x09...0x0D).contains(byte) { index += 1 }
        }

        private mutating func take(_ byte: UInt8) -> Bool {
            guard current == byte else { return false }
            index += 1
            return true
        }
    }

    func reserveRequestID(_ id: String, transport: ObjectIdentifier) -> Bool {
        lock.withLock { activeRequestIDs[transport, default: []].insert(id).inserted }
    }

    func releaseRequestID(_ id: String, transport: ObjectIdentifier) {
        lock.withLock {
            activeRequestIDs[transport]?.remove(id)
            if activeRequestIDs[transport]?.isEmpty == true { activeRequestIDs[transport] = nil }
        }
    }

    private func processRequest(
        _ conn: NWConnection, ingress: HTTPIngress,
        method: String, path: String, headers: [String: String], body: Data
    ) {
        let request = HTTPRequest(
            method: method, headers: headers,
            body: body.isEmpty ? nil : body, path: path)
        let admission = Self.admitHTTPRequest(request, port: ingress.port)
        guard case .forward(let id) = admission else {
            let response: HTTPResponse = admission == .localAuthorityRequired
                ? .error(statusCode: 403, .invalidRequest("Local HTTP authority required"))
                : .error(statusCode: 400, .invalidRequest("Invalid JSON-RPC request"))
            conn.send(content: Self.serialize(response), completion: .contentProcessed { _ in conn.cancel() })
            return
        }
        let transport = ingress.transport
        let key = ObjectIdentifier(transport)
        if let id, !reserveRequestID(id, transport: key) {
            conn.send(content: Self.serialize(statusCode: 409, body: Data("Request ID in use".utf8)),
                completion: .contentProcessed { _ in conn.cancel() })
            return
        }
        Task {
            defer { if let id { releaseRequestID(id, transport: key) } }
            let response = await transport.handleRequest(request)
            let raw = Self.serialize(response)
            conn.send(content: raw, completion: .contentProcessed { _ in conn.cancel() })
        }
    }

    // MARK: - HTTP response serialization

    private static func serialize(_ response: HTTPResponse) -> Data {
        serialize(statusCode: response.statusCode, headers: response.headers, body: response.bodyData ?? Data())
    }

    static func serialize(statusCode: Int, body: Data) -> Data {
        serialize(statusCode: statusCode, headers: [:], body: body)
    }

    private static func serialize(statusCode: Int, headers: [String: String], body: Data) -> Data {
        let statusLine: String
        switch statusCode {
        case 200: statusLine = "HTTP/1.1 200 OK\r\n"
        case 202: statusLine = "HTTP/1.1 202 Accepted\r\n"
        case 400: statusLine = "HTTP/1.1 400 Bad Request\r\n"
        case 403: statusLine = "HTTP/1.1 403 Forbidden\r\n"
        case 413: statusLine = "HTTP/1.1 413 Payload Too Large\r\n"
        case 404: statusLine = "HTTP/1.1 404 Not Found\r\n"
        case 405: statusLine = "HTTP/1.1 405 Method Not Allowed\r\n"
        case 406: statusLine = "HTTP/1.1 406 Not Acceptable\r\n"
        case 409: statusLine = "HTTP/1.1 409 Conflict\r\n"
        case 415: statusLine = "HTTP/1.1 415 Unsupported Media Type\r\n"
        default: statusLine = "HTTP/1.1 \(statusCode) Error\r\n"
        }

        var headerStr = statusLine
        for (key, value) in headers {
            headerStr += "\(key): \(value)\r\n"
        }
        headerStr += "Content-Length: \(body.count)\r\n"
        headerStr += "\r\n"

        guard let headerData = headerStr.data(using: .ascii) else { return Data() }
        return headerData + body
    }

    // MARK: - Tool dispatch

    static func handleCallTool(
        name: String, arguments: [String: Value]?, networks: [WiFiNetwork]
    ) -> CallTool.Result {
        handleCallTool(
            name: name,
            arguments: arguments,
            snapshot: MCPSnapshot(networks: networks)
        )
    }

    static func handleCallTool(
        name: String, arguments: [String: Value]?, snapshot: MCPSnapshot
    ) -> CallTool.Result {
        let networks = snapshot.networks
        switch name {
        case "scan_networks":
            var nets = networks
            if let bandArg = arguments?["band"]?.stringValue {
                nets = nets.filter { $0.channel.band.id == bandArg }
            }
            return .init(content: [.text(text: serializeNetworks(nets), annotations: nil, _meta: nil)])

        case "get_network_detail":
            guard let bssid = arguments?["bssid"]?.stringValue else {
                return .init(
                    content: [
                        .text(text: #"{"error":"missing required parameter: bssid"}"#, annotations: nil, _meta: nil)
                    ],
                    isError: true
                )
            }
            guard let nw = networks.first(where: { $0.bssid.caseInsensitiveCompare(bssid) == .orderedSame }) else {
                return .init(
                    content: [.text(text: #"{"error":"network not found"}"#, annotations: nil, _meta: nil)],
                    isError: true
                )
            }
            return .init(content: [.text(text: serializeNetwork(nw, detail: true), annotations: nil, _meta: nil)])

        case "get_channel_occupancy":
            var bands: [String: [Int: Int]] = [:]
            for nw in networks {
                bands[nw.channel.band.id, default: [:]][nw.channel.channelNumber, default: 0] += 1
            }
            let dict = bands.mapValues { band in
                band.reduce(into: [String: Int]()) { $0[String($1.key)] = $1.value }
            }
            if let data = try? JSONSerialization.data(withJSONObject: dict, options: .prettyPrinted),
                let json = String(data: data, encoding: .utf8)
            {
                return .init(content: [.text(text: json, annotations: nil, _meta: nil)])
            }
            return .init(content: [.text(text: "{}", annotations: nil, _meta: nil)], isError: true)

        case "get_scan_metadata":
            return serializeMetadata(snapshot)

        default:
            return unknownTool(name)
        }
    }

    private static func unknownTool(_ name: String) -> CallTool.Result {
        .init(content: [.text(text: "Unknown tool: \(name)", annotations: nil, _meta: nil)], isError: true)
    }

    // MARK: - JSON helpers

    private static func serializeNetworks(_ nets: [WiFiNetwork]) -> String {
        let entries = nets.map { entryDict($0, detail: false) }
        guard JSONSerialization.isValidJSONObject(entries),
            let data = try? JSONSerialization.data(withJSONObject: entries, options: .prettyPrinted),
            let json = String(data: data, encoding: .utf8)
        else {
            return "[]"
        }
        return json
    }

    private static func serializeNetwork(_ nw: WiFiNetwork, detail: Bool) -> String {
        let dict = entryDict(nw, detail: detail)
        guard JSONSerialization.isValidJSONObject(dict),
            let data = try? JSONSerialization.data(withJSONObject: dict, options: .prettyPrinted),
            let json = String(data: data, encoding: .utf8)
        else {
            return "{}"
        }
        return json
    }

    private static func entryDict(_ nw: WiFiNetwork, detail: Bool) -> [String: Any] {
        let ie = nw.informationElements
        var dict: [String: Any] = [
            "ssid": nw.ssid ?? "n/a",
            "bssid": nw.bssid,
            "rssi": nw.rssi,
            "channel": nw.channel.channelNumber,
            "band": nw.channel.band.id,
            "channelWidthMHz": nw.channel.channelWidthMHz,
            "phyMode": ie.map { phyLabel($0) } ?? "",
            "channelWidth": ie.map { widthLabel($0) } ?? "",
            "supports80211k": ie?.supports80211k ?? false,
            "supports80211r": ie?.supports80211r ?? false,
            "supports80211v": ie?.supports80211v ?? false,
            "supports80211w": ie?.supports80211w ?? false,
            "supportsWPA3": ie?.supportsWPA3 ?? false,
            "isHiddenSSID": ie?.isHiddenSSID ?? false,
            "security": ie?.securitySummary ?? "",
            "mcs": ie?.mcsSummary ?? "",
            "nss": ie?.nssSummary ?? "",
            "country": ie?.countryCode ?? "",
        ]
        if detail {
            dict["isIBSS"] = nw.isIBSS
        }
        return dict
    }

    private static func phyLabel(_ ie: IEData) -> String {
        if ie.heSupported { return "ax" }
        if ie.vhtSupported { return "ac" }
        if ie.htSupported { return "n" }
        return ""
    }

    private static func widthLabel(_ ie: IEData) -> String {
        ie.operatingChannelWidth?.label ?? ""
    }

    private static func serializeMetadata(_ snapshot: MCPSnapshot) -> CallTool.Result {
        var dict: [String: Any] = [
            "isScanning": snapshot.isScanning,
            "powerState": snapshot.powerState.rawValue,
            "accessState": snapshot.accessState.rawValue,
        ]

        if let capturedAt = snapshot.capturedAt {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            dict["capturedAt"] = formatter.string(from: capturedAt)
        }
        if let interfaceName = snapshot.interfaceName {
            dict["interfaceName"] = interfaceName
        }
        if !snapshot.supportedBands.isEmpty {
            dict["supportedBands"] = snapshot.supportedBands
        }
        if let scanIntervalSeconds = snapshot.scanIntervalSeconds {
            dict["scanIntervalSeconds"] = scanIntervalSeconds
        }

        guard JSONSerialization.isValidJSONObject(dict),
            let data = try? JSONSerialization.data(withJSONObject: dict, options: .prettyPrinted),
            let json = String(data: data, encoding: .utf8)
        else {
            return .init(
                content: [.text(text: #"{"error":"metadata serialization failed"}"#, annotations: nil, _meta: nil)],
                isError: true
            )
        }
        return .init(content: [.text(text: json, annotations: nil, _meta: nil)])
    }
}
