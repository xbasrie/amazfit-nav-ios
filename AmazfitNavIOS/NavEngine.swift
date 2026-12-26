import Foundation
import CoreLocation
import AVFoundation
import UIKit

@MainActor
final class NavEngine: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var location: CLLocationCoordinate2D?
    @Published var heading: Double = 0
    @Published var speedKmh: Int = 0
    @Published var route: RouteResult?
    @Published var destinationName: String = ""
    @Published var destinationCoordinate: CLLocationCoordinate2D?
    @Published var etaSeconds: Int = 0
    @Published var navigating = false
    @Published var instruction: String = ""
    @Published var distanceToTurn: Int = 0
    @Published var remainingDistance: Int = 0
    @Published var watchConnected = false
    @Published var diagText: String = ""
    @Published var statusText: String = "Server lokal jalan di 127.0.0.1:8765"
    @Published var mapPreview: UIImage?

    var mode: VehicleMode = .motorcycle
    private var watchZoom = 16
    private let manager = CLLocationManager()
    private let synth = AVSpeechSynthesizer()
    private var lastRenderAt = Date.distantPast
    private var lastSpokenKey = ""
    private var timer: Timer?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 3
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()

        NavServer.shared.onZoomRequested = { [weak self] z in
            Task { @MainActor in self?.watchZoom = z }
        }
        NavServer.shared.tileProvider = { z, x, y in
            await MapRenderer.tileData(z: z, x: x, y: y)
        }
        NavServer.shared.start()

        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func startNavigation(to dest: PlaceSuggestion, mode: VehicleMode) async {
        guard let loc = location else {
            statusText = "GPS belum dapat posisi"
            return
        }
        self.mode = mode
        destinationName = dest.name
        destinationCoordinate = dest.coordinate
        statusText = "Menghitung rute…"
        guard let result = await Router.route(from: loc, to: dest.coordinate, mode: mode) else {
            statusText = "Rute gagal dihitung, coba lagi"
            return
        }
        route = result
        navigating = true
        lastSpokenKey = ""
        statusText = "Navigasi ke \(dest.name)"
        UIApplication.shared.isIdleTimerDisabled = true
        pushPayload(forceRender: true)
    }

    func stopNavigation() {
        navigating = false
        route = nil
        destinationCoordinate = nil
        instruction = ""
        UIApplication.shared.isIdleTimerDisabled = false
        pushPayload(forceRender: true)
    }

    private func tick() {
        watchConnected = NavServer.shared.isWatchConnected
        let srv = NavServer.shared
        diagText = "mapSeq \(srv.mapSeq) • peta \(srv.lastMapBytes / 1024) KB • req /nav \(srv.navRequests) • req /map.png \(srv.mapRequests)"
        pushPayload(forceRender: false)
    }

    private func effectiveHeading() -> Double {
        if heading > 0 { return heading }
        if let route, let loc = location, route.geometry.count > 1 {
            let idx = closestIndex(loc, route.geometry)
            let next = route.geometry[min(idx + 3, route.geometry.count - 1)]
            return bearingDegrees(from: loc, to: next)
        }
        return 0
    }

    private func closestIndex(_ pos: CLLocationCoordinate2D, _ geometry: [CLLocationCoordinate2D]) -> Int {
        var best = 0
        var bestDist = Double.greatestFiniteMagnitude
        for (i, p) in geometry.enumerated() {
            let d = haversine(pos, p)
            if d < bestDist { bestDist = d; best = i }
        }
        return best
    }

    private func pushPayload(forceRender: Bool) {
        let head = effectiveHeading()
        guard navigating, let route, let loc = location, !route.steps.isEmpty else {
            let json = """
            {"active":false,"maneuver":"straight","distanceToTurn":0,"totalDistance":0,"etaSeconds":0,"speedKmh":\(speedKmh),"speedLimit":\(mode.speedLimit),"overspeed":false,"streetName":"","nextStreet":"","vehicle":"\(mode.shortLabel)","arrivalTime":"","zoom":\(watchZoom),"heading":\(Int(head)),"mapSeq":\(NavServer.shared.mapSeq),"routePoints":[]}
            """
            NavServer.shared.updatePayload(json)
            maybeRender(force: forceRender)
            return
        }

        let idx = closestIndex(loc, route.geometry)
        let traveled = route.cumulativeMeters[idx]
        let remaining = max(0, route.totalDistanceMeters - traveled)
        let eta = route.totalDistanceMeters > 0
            ? route.totalDurationSeconds * (remaining / route.totalDistanceMeters) : 0

        // Langkah berikutnya: step pertama yang shapeIndex-nya di depan posisi kita
        let nextStep = route.steps.first { $0.shapeIndex > idx } ?? route.steps.last!
        let distToTurn = max(0, route.cumulativeMeters[nextStep.shapeIndex] - traveled)
        let currentStep = route.steps.last { $0.shapeIndex <= idx } ?? route.steps.first!

        instruction = nextStep.instruction
        distanceToTurn = Int(distToTurn)
        remainingDistance = Int(remaining)
        etaSeconds = Int(eta)

        let arrival = Date().addingTimeInterval(eta)
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        let overspeed = mode.speedLimit > 0 && speedKmh > mode.speedLimit + 2
        let points = projectRoutePoints(loc: loc, heading: head, route: route, fromIndex: idx)

        let obj: [String: Any] = [
            "active": true,
            "maneuver": nextStep.maneuver,
            "distanceToTurn": Int(distToTurn),
            "totalDistance": Int(remaining),
            "etaSeconds": Int(eta),
            "speedKmh": speedKmh,
            "speedLimit": mode.speedLimit,
            "overspeed": overspeed,
            "streetName": currentStep.streetName,
            "nextStreet": nextStep.streetName.isEmpty ? nextStep.instruction : nextStep.streetName,
            "vehicle": mode.shortLabel,
            "arrivalTime": fmt.string(from: arrival),
            "zoom": watchZoom,
            "heading": Int(head),
            "mapSeq": NavServer.shared.mapSeq,
            "routePoints": points
        ]
        if let data = try? JSONSerialization.data(withJSONObject: obj),
           let json = String(data: data, encoding: .utf8) {
            NavServer.shared.updatePayload(json)
        }

        speakIfNeeded(step: nextStep, distToTurn: distToTurn)
        maybeRender(force: forceRender)
    }

    private func projectRoutePoints(loc: CLLocationCoordinate2D, heading: Double, route: RouteResult, fromIndex: Int) -> [[Int]] {
        var result: [[Int]] = []
        let rad = heading * .pi / 180
        let cosH = cos(rad), sinH = sin(rad)
        let metersPerDegLat = 111320.0
        let metersPerDegLon = 111320.0 * cos(loc.latitude * .pi / 180)
        var accumulated = 0.0
        var prev = route.geometry[fromIndex]
        var lastPx = Int.min, lastPy = Int.min
        for i in fromIndex..<route.geometry.count {
            let pt = route.geometry[i]
            accumulated += haversine(prev, pt)
            prev = pt
            let east = (pt.longitude - loc.longitude) * metersPerDegLon
            let north = (pt.latitude - loc.latitude) * metersPerDegLat
            let rx = east * cosH - north * sinH
            let ry = east * sinH + north * cosH
            let px = min(max(Int((rx * 0.45).rounded()), -150), 150)
            let py = min(max(Int((-ry * 0.45).rounded()), -130), 60)
            let moved = lastPx == Int.min || abs(px - lastPx) + abs(py - lastPy) >= 6
            if i == fromIndex || moved {
                result.append([px, py])
                lastPx = px; lastPy = py
            }
            if result.count >= 18 { break }
            if accumulated > 250 && result.count >= 2 { break }
        }
        return result
    }

    private func speakIfNeeded(step: NavStep, distToTurn: Double) {
        let base = "\(step.shapeIndex)_\(step.maneuver)"
        let key: String?
        let text: String
        if step.maneuver == "arrive" && distToTurn <= 35 {
            key = base + "_arr"; text = "Anda telah tiba di tujuan"
        } else if distToTurn <= 45 {
            key = base + "_45"; text = step.instruction
        } else if distToTurn <= 150 {
            key = base + "_150"; text = "Dalam \(Int(distToTurn)) meter, \(step.instruction)"
        } else {
            key = nil; text = ""
        }
        guard let key, key != lastSpokenKey else { return }
        lastSpokenKey = key
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "id-ID")
        synth.speak(utterance)
    }

    private func maybeRender(force: Bool) {
        guard let loc = location else { return }
        let now = Date()
        guard force || now.timeIntervalSince(lastRenderAt) >= 4 else { return }
        lastRenderAt = now
        let head = effectiveHeading()
        let zoom = watchZoom
        let geometry = route?.geometry ?? []
        Task {
            if let png = await MapRenderer.render(center: loc, heading: head, zoom: zoom, route: geometry) {
                NavServer.shared.updateMapPNG(png)
                await MainActor.run { self.mapPreview = UIImage(data: png) }
            }
        }
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in
            self.location = loc.coordinate
            if loc.speed >= 0 { self.speedKmh = Int(loc.speed * 3.6) }
            if loc.course >= 0 && loc.speed > 1.5 { self.heading = loc.course }
            self.pushPayload(forceRender: false)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let h = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in
            if self.speedKmh < 5 { self.heading = h }
        }
    }
}
