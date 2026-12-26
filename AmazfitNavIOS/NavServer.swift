import Foundation
import Network

/// Server HTTP lokal 127.0.0.1:8765 — protokol sama persis dengan Android Companion:
/// GET /nav?zoom=16  -> JSON telemetri
/// GET /map.png?v=N  -> PNG peta jam
/// GET /tile/{z}/{x}/{y}.png -> tile OSM (cache bersama)
final class NavServer {
    static let shared = NavServer()

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "navserver")
    private let lock = NSLock()

    private var payloadJSON = "{\"active\":false,\"maneuver\":\"straight\",\"distanceToTurn\":0,\"totalDistance\":0,\"etaSeconds\":0,\"speedKmh\":0,\"speedLimit\":0,\"overspeed\":false,\"streetName\":\"\",\"nextStreet\":\"\",\"vehicle\":\"Motor\",\"arrivalTime\":\"\",\"zoom\":16,\"heading\":0,\"mapSeq\":0,\"routePoints\":[]}"
    private var mapPNG: Data?
    private(set) var mapSeq = 0
    private var lastRequestAt: Date?
    private(set) var navRequests = 0
    private(set) var mapRequests = 0
    private(set) var lastMapBytes = 0

    var onZoomRequested: ((Int) -> Void)?
    var tileProvider: ((Int, Int, Int) async -> Data?)?

    var isWatchConnected: Bool {
        lock.lock(); defer { lock.unlock() }
        guard let last = lastRequestAt else { return false }
        return Date().timeIntervalSince(last) <= 6
    }

    func updatePayload(_ json: String) {
        lock.lock(); payloadJSON = json; lock.unlock()
    }

    @discardableResult
    func updateMapPNG(_ data: Data) -> Int {
        lock.lock()
        mapPNG = data
        lastMapBytes = data.count
        mapSeq += 1
        let seq = mapSeq
        lock.unlock()
        return seq
    }

    func start() {
        guard listener == nil else { return }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: 8765)
        params.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: params) else { return }
        self.listener = listener
        listener.newConnectionHandler = { [weak self] conn in
            self?.handle(conn)
        }
        listener.start(queue: queue)
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self, let data, let text = String(data: data, encoding: .utf8) else {
                conn.cancel(); return
            }
            let path = text.split(separator: " ").dropFirst().first.map(String.init) ?? "/nav"
            Task { await self.respond(conn: conn, path: path) }
        }
    }

    private func respond(conn: NWConnection, path: String) async {
        if path.hasPrefix("/tile/") {
            let clean = path.dropFirst(6).split(separator: "?").first.map(String.init) ?? ""
            let parts = clean.replacingOccurrences(of: ".png", with: "").split(separator: "/")
            if parts.count == 3, let z = Int(parts[0]), let x = Int(parts[1]), let y = Int(parts[2]),
               let provider = tileProvider, let png = await provider(z, x, y) {
                send(conn: conn, body: png, contentType: "image/png", cache: "public, max-age=604800")
            } else {
                send404(conn: conn)
            }
            return
        }

        lock.lock()
        lastRequestAt = Date()
        if path.hasPrefix("/map.png") { mapRequests += 1 } else { navRequests += 1 }
        let json = payloadJSON
        let png = mapPNG
        lock.unlock()

        if path.hasPrefix("/map.png") {
            if let png {
                send(conn: conn, body: png, contentType: "image/jpeg", cache: "no-store")
            } else {
                send404(conn: conn)
            }
            return
        }

        if let zoomRange = path.range(of: "zoom=") {
            let rest = path[zoomRange.upperBound...]
            let zStr = rest.split(separator: "&").first.map(String.init) ?? ""
            if let z = Int(zStr), (14...18).contains(z) {
                onZoomRequested?(z)
            }
        }
        send(conn: conn, body: Data(json.utf8), contentType: "application/json; charset=utf-8", cache: "no-store")
    }

    private func send(conn: NWConnection, body: Data, contentType: String, cache: String) {
        let header = "HTTP/1.1 200 OK\r\nContent-Type: \(contentType)\r\nAccess-Control-Allow-Origin: *\r\nCache-Control: \(cache)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var out = Data(header.utf8)
        out.append(body)
        conn.send(content: out, completion: .contentProcessed { _ in conn.cancel() })
    }

    private func send404(conn: NWConnection) {
        let header = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(header.utf8), completion: .contentProcessed { _ in conn.cancel() })
    }
}
