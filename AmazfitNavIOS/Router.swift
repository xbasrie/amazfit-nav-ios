import Foundation
import CoreLocation

enum Router {
    static let userAgent = "AmazfitNavIOS/0.1 (+https://github.com/xbasrie/amazfit-nav-ios)"

    static func search(query: String, bias: CLLocationCoordinate2D?) async -> [PlaceSuggestion] {
        var comps = URLComponents(string: "https://photon.komoot.io/api/")!
        var items = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: "6")]
        if let bias {
            items.append(URLQueryItem(name: "lat", value: String(bias.latitude)))
            items.append(URLQueryItem(name: "lon", value: String(bias.longitude)))
        }
        comps.queryItems = items
        guard let url = comps.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let features = root["features"] as? [[String: Any]] else { return [] }
        return features.compactMap { f in
            guard let geom = f["geometry"] as? [String: Any],
                  let coords = geom["coordinates"] as? [Double], coords.count >= 2,
                  let props = f["properties"] as? [String: Any] else { return nil }
            let name = (props["name"] as? String) ?? (props["street"] as? String) ?? "Lokasi"
            let parts = ["street", "district", "city", "state"].compactMap { props[$0] as? String }
            return PlaceSuggestion(
                name: name,
                subtitle: parts.joined(separator: ", "),
                coordinate: CLLocationCoordinate2D(latitude: coords[1], longitude: coords[0])
            )
        }
    }

    static func route(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D, mode: VehicleMode) async -> RouteResult? {
        var costingOptions: [String: Any] = [:]
        switch mode {
        case .motorcycle:
            costingOptions["motor_scooter"] = ["use_tolls": 0.0, "use_highways": 0.0, "use_primary": 0.7, "top_speed": 70]
        case .car:
            costingOptions["auto"] = ["use_tolls": 0.85, "use_highways": 1.0]
        case .walk:
            costingOptions["pedestrian"] = ["walking_speed": 5.1, "use_ferry": 0.0]
        case .bus:
            costingOptions["bus"] = ["use_tolls": 0.3, "use_highways": 0.6]
        }
        let body: [String: Any] = [
            "locations": [
                ["lat": start.latitude, "lon": start.longitude],
                ["lat": end.latitude, "lon": end.longitude]
            ],
            "costing": mode.valhallaCosting,
            "costing_options": costingOptions,
            "directions_options": ["units": "kilometers", "language": "id-ID"]
        ]
        var req = URLRequest(url: URL(string: "https://valhalla1.openstreetmap.de/route")!)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 15
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let trip = root["trip"] as? [String: Any],
              let legs = trip["legs"] as? [[String: Any]], let leg = legs.first,
              let shape = leg["shape"] as? String else { return nil }

        let geometry = decodePolyline6(shape)
        guard geometry.count >= 2 else { return nil }
        var cumulative: [Double] = [0]
        for i in 1..<geometry.count {
            cumulative.append(cumulative[i - 1] + haversine(geometry[i - 1], geometry[i]))
        }
        var steps: [NavStep] = []
        if let maneuvers = leg["maneuvers"] as? [[String: Any]] {
            for m in maneuvers {
                let type = m["type"] as? Int ?? 8
                let begin = min(max(m["begin_shape_index"] as? Int ?? 0, 0), geometry.count - 1)
                let street = (m["street_names"] as? [String])?.first ?? ""
                let maneuver = mapManeuver(type)
                let instruction = (m["instruction"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                    ?? indonesianInstruction(maneuver: maneuver, street: street)
                steps.append(NavStep(
                    maneuver: maneuver,
                    streetName: street,
                    instruction: instruction,
                    shapeIndex: begin,
                    distanceMeters: (m["length"] as? Double ?? 0) * 1000,
                    durationSeconds: m["time"] as? Double ?? 0
                ))
            }
        }
        let summary = trip["summary"] as? [String: Any]
        return RouteResult(
            geometry: geometry,
            cumulativeMeters: cumulative,
            steps: steps,
            totalDistanceMeters: (summary?["length"] as? Double ?? 0) * 1000,
            totalDurationSeconds: summary?["time"] as? Double ?? 0
        )
    }

    static func mapManeuver(_ type: Int) -> String {
        switch type {
        case 4, 5, 6: return "arrive"
        case 9, 18, 20, 23: return "slight-right"
        case 10: return "turn-right"
        case 11: return "sharp-right"
        case 12, 13: return "uturn"
        case 14: return "sharp-left"
        case 15: return "turn-left"
        case 16, 19, 21, 24: return "slight-left"
        case 26, 27: return "roundabout"
        default: return "straight"
        }
    }

    static func indonesianInstruction(maneuver: String, street: String) -> String {
        let action: String
        switch maneuver {
        case "turn-left": action = "Belok kiri"
        case "turn-right": action = "Belok kanan"
        case "sharp-left": action = "Belok tajam ke kiri"
        case "sharp-right": action = "Belok tajam ke kanan"
        case "slight-left": action = "Ambil serong kiri"
        case "slight-right": action = "Ambil serong kanan"
        case "uturn": action = "Putar balik"
        case "roundabout": action = "Masuk bundaran"
        case "arrive": action = "Anda telah tiba di tujuan"
        default: action = "Lurus terus"
        }
        if !street.isEmpty && maneuver != "arrive" { return "\(action) ke \(street)" }
        return action
    }

    static func decodePolyline6(_ encoded: String) -> [CLLocationCoordinate2D] {
        var coords: [CLLocationCoordinate2D] = []
        var lat = 0, lng = 0, index = encoded.startIndex
        func nextValue() -> Int? {
            var result = 0, shift = 0
            while index < encoded.endIndex {
                let b = Int(encoded[index].unicodeScalars.first!.value) - 63
                index = encoded.index(after: index)
                result |= (b & 0x1f) << shift
                shift += 5
                if b < 0x20 { break }
            }
            return (result & 1) != 0 ? ~(result >> 1) : (result >> 1)
        }
        while index < encoded.endIndex {
            guard let dLat = nextValue(), let dLng = nextValue() else { break }
            lat += dLat
            lng += dLng
            coords.append(CLLocationCoordinate2D(latitude: Double(lat) / 1e6, longitude: Double(lng) / 1e6))
        }
        return coords
    }
}
