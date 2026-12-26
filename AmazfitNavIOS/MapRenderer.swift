import Foundation
import UIKit
import CoreLocation

/// Render peta PNG 390x450 (layar Bip 6) heading-up dari tile OSM/CARTO,
/// garis rute cyan, kursor arah hijau di tengah bawah.
enum MapRenderer {
    static let width = 360
    static let height = 360
    static let tileSize = 256.0

    private static var cache: [String: UIImage] = [:]
    private static let cacheLock = NSLock()

    static func tileData(z: Int, x: Int, y: Int) async -> Data? {
        let n = 1 << z
        let wrappedX = ((x % n) + n) % n
        guard y >= 0, y < n else { return nil }
        let key = "\(z)/\(wrappedX)/\(y)"
        cacheLock.lock()
        let hit = cache[key]
        cacheLock.unlock()
        if let hit { return hit.pngData() }

        let hosts = [
            "https://tile.openstreetmap.org/\(z)/\(wrappedX)/\(y).png",
            "https://a.basemaps.cartocdn.com/rastertiles/voyager/\(z)/\(wrappedX)/\(y).png",
            "https://tile.openstreetmap.de/\(z)/\(wrappedX)/\(y).png"
        ]
        for host in hosts {
            var req = URLRequest(url: URL(string: host)!)
            req.setValue(Router.userAgent, forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 6
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let img = UIImage(data: data) {
                cacheLock.lock()
                if cache.count > 96 { cache.removeAll() }
                cache[key] = img
                cacheLock.unlock()
                return data
            }
        }
        return nil
    }

    private static func worldPx(lat: Double, lon: Double, zoom: Int) -> CGPoint {
        let n = pow(2.0, Double(zoom))
        let x = (lon + 180) / 360 * n * tileSize
        let latRad = max(min(lat, 85.0511), -85.0511) * .pi / 180
        let y = (1 - log(tan(latRad) + 1 / cos(latRad)) / .pi) / 2 * n * tileSize
        return CGPoint(x: x, y: y)
    }

    static func render(center: CLLocationCoordinate2D, heading: Double, zoom: Int,
                       route: [CLLocationCoordinate2D]) async -> Data? {
        let size = CGSize(width: width, height: height)
        let centerPx = worldPx(lat: center.latitude, lon: center.longitude, zoom: zoom)
        // Kursor di (195, 315) — ruang pandang ke depan lebih luas
        let cursor = CGPoint(x: 180, y: 235)
        let diag = sqrt(Double(width * width + height * height))
        let minTileX = Int(floor((centerPx.x - diag / 2) / tileSize))
        let maxTileX = Int(floor((centerPx.x + diag / 2) / tileSize))
        let minTileY = Int(floor((centerPx.y - diag / 2) / tileSize))
        let maxTileY = Int(floor((centerPx.y + diag / 2) / tileSize))

        var tiles: [(Int, Int, UIImage)] = []
        await withTaskGroup(of: (Int, Int, UIImage)?.self) { group in
            for tx in minTileX...maxTileX {
                for ty in minTileY...maxTileY {
                    group.addTask {
                        guard let data = await tileData(z: zoom, x: tx, y: ty),
                              let img = UIImage(data: data) else { return nil }
                        return (tx, ty, img)
                    }
                }
            }
            for await t in group {
                if let t { tiles.append(t) }
            }
        }

        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.93, green: 0.93, blue: 0.90, alpha: 1).setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            cg.saveGState()
            cg.translateBy(x: cursor.x, y: cursor.y)
            cg.rotate(by: CGFloat(-heading * .pi / 180))

            for (tx, ty, img) in tiles {
                let rect = CGRect(
                    x: Double(tx) * tileSize - centerPx.x,
                    y: Double(ty) * tileSize - centerPx.y,
                    width: tileSize, height: tileSize
                )
                img.draw(in: rect)
            }

            if route.count >= 2 {
                let path = UIBezierPath()
                for (i, p) in route.enumerated() {
                    let px = worldPx(lat: p.latitude, lon: p.longitude, zoom: zoom)
                    let pt = CGPoint(x: px.x - centerPx.x, y: px.y - centerPx.y)
                    if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                }
                UIColor.white.setStroke()
                path.lineWidth = 11
                path.lineJoinStyle = .round
                path.lineCapStyle = .round
                path.stroke()
                UIColor(red: 0, green: 0.75, blue: 0.95, alpha: 1).setStroke()
                path.lineWidth = 7
                path.stroke()
            }
            cg.restoreGState()

            // Kursor arah (segitiga hijau, selalu menghadap atas)
            let cursorPath = UIBezierPath()
            cursorPath.move(to: CGPoint(x: cursor.x, y: cursor.y - 20))
            cursorPath.addLine(to: CGPoint(x: cursor.x - 13, y: cursor.y + 14))
            cursorPath.addLine(to: CGPoint(x: cursor.x, y: cursor.y + 6))
            cursorPath.addLine(to: CGPoint(x: cursor.x + 13, y: cursor.y + 14))
            cursorPath.close()
            UIColor(red: 0, green: 0.85, blue: 0.35, alpha: 1).setFill()
            cursorPath.fill()
            UIColor.white.setStroke()
            cursorPath.lineWidth = 3
            cursorPath.stroke()
        }
        return image.jpegData(compressionQuality: 0.72)
    }
}
