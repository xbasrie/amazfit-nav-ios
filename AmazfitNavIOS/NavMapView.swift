import SwiftUI
import MapKit

struct NavMapView: UIViewRepresentable {
    var route: [CLLocationCoordinate2D]
    var destination: CLLocationCoordinate2D?
    var navigating: Bool

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsUserLocation = true
        map.showsCompass = true
        map.showsTraffic = false
        map.pointOfInterestFilter = .includingAll
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coord = context.coordinator

        if navigating {
            if map.userTrackingMode != .followWithHeading {
                map.setUserTrackingMode(.followWithHeading, animated: true)
            }
        } else if map.userTrackingMode != .follow {
            map.setUserTrackingMode(.follow, animated: true)
        }

        let routeKey = route.count
        if coord.lastRouteCount != routeKey {
            coord.lastRouteCount = routeKey
            map.removeOverlays(map.overlays)
            if route.count >= 2 {
                map.addOverlay(MKPolyline(coordinates: route, count: route.count))
            }
        }

        let destKey = destination.map { "\($0.latitude),\($0.longitude)" } ?? ""
        if coord.lastDestKey != destKey {
            coord.lastDestKey = destKey
            map.removeAnnotations(map.annotations.filter { !($0 is MKUserLocation) })
            if let destination {
                let pin = MKPointAnnotation()
                pin.coordinate = destination
                pin.title = "Tujuan"
                map.addAnnotation(pin)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var lastRouteCount = -1
        var lastDestKey = ""

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKPolylineRenderer(polyline: line)
            renderer.strokeColor = UIColor(red: 0.1, green: 0.45, blue: 0.95, alpha: 1)
            renderer.lineWidth = 7
            renderer.lineCap = .round
            renderer.lineJoin = .round
            return renderer
        }
    }
}
