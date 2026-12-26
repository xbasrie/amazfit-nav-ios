import Foundation
import CoreLocation

enum VehicleMode: String, CaseIterable, Identifiable {
    case motorcycle, car, walk, bus
    var id: String { rawValue }
    var label: String {
        switch self {
        case .motorcycle: return "Motor"
        case .car: return "Mobil"
        case .walk: return "Jalan Kaki"
        case .bus: return "Bus"
        }
    }
    var shortLabel: String {
        switch self {
        case .motorcycle: return "Motor"
        case .car: return "Mobil"
        case .walk: return "Jalan"
        case .bus: return "Bus"
        }
    }
    var valhallaCosting: String {
        switch self {
        case .motorcycle: return "motor_scooter"
        case .car: return "auto"
        case .walk: return "pedestrian"
        case .bus: return "bus"
        }
    }
    var speedLimit: Int {
        switch self {
        case .motorcycle: return 60
        case .car: return 80
        case .walk: return 0
        case .bus: return 60
        }
    }
}

struct PlaceSuggestion: Identifiable {
    let id = UUID()
    let name: String
    let subtitle: String
    let coordinate: CLLocationCoordinate2D
}

struct NavStep {
    let maneuver: String
    let streetName: String
    let instruction: String
    let shapeIndex: Int
    let distanceMeters: Double
    let durationSeconds: Double
}

struct RouteResult {
    let geometry: [CLLocationCoordinate2D]
    let cumulativeMeters: [Double]
    let steps: [NavStep]
    let totalDistanceMeters: Double
    let totalDurationSeconds: Double
}

func haversine(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
    let r = 6371000.0
    let dLat = (b.latitude - a.latitude) * .pi / 180
    let dLon = (b.longitude - a.longitude) * .pi / 180
    let lat1 = a.latitude * .pi / 180
    let lat2 = b.latitude * .pi / 180
    let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
    return 2 * r * asin(min(1, sqrt(h)))
}

func bearingDegrees(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) -> Double {
    let lat1 = from.latitude * .pi / 180
    let lat2 = to.latitude * .pi / 180
    let dLon = (to.longitude - from.longitude) * .pi / 180
    let y = sin(dLon) * cos(lat2)
    let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
    return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
}
