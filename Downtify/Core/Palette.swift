import SwiftUI
import UIKit

extension UIImage {
    /// Cor dominante aproximada: média ponderada pela saturação numa miniatura 12×12, ajustada para fundo escuro.
    func dominantColor() -> Color? {
        let n = 12
        guard let cg = self.cgImage else { return nil }
        var pixels = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &pixels, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var r = 0.0, g = 0.0, b = 0.0, w = 0.0
        for i in 0..<(n * n) {
            let pr = Double(pixels[i * 4]) / 255, pg = Double(pixels[i * 4 + 1]) / 255, pb = Double(pixels[i * 4 + 2]) / 255
            let mx = max(pr, pg, pb), mn = min(pr, pg, pb)
            let sat = mx == 0 ? 0 : (mx - mn) / mx
            let weight = 0.15 + sat * sat * 2 + (mx > 0.15 ? 0.2 : 0)   // fundo preto/cinza pesa pouco
            r += pr * weight; g += pg * weight; b += pb * weight; w += weight
        }
        guard w > 0 else { return nil }
        let base = UIColor(red: r / w, green: g / w, blue: b / w, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        base.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        let tuned = UIColor(hue: h, saturation: min(1, max(s, 0.3)), brightness: min(0.62, max(v, 0.38)), alpha: 1)
        return Color(tuned)
    }
}

/// Guarda a cor de cada capa para não recalcular a cada tela.
@MainActor
final class PaletteCache {
    static let shared = PaletteCache()
    private var cache: [String: Color] = [:]

    func color(for trackId: String, app: AppState) async -> Color? {
        if let hit = cache[trackId] { return hit }
        guard let img = await app.loadImage(trackId: trackId, size: 150), let c = img.dominantColor() else { return nil }
        cache[trackId] = c
        return c
    }
}
