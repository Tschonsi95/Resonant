import CoreGraphics
import Foundation
import ResonantCore

/// Frequency runs left to right. Each image row represents one 200 ms slot.
/// Pixel conversion runs on a worker; the UI only displays the resulting image.
enum SpectrogramRaster {
    private static let palette: [[UInt8]] = (0...255).map { index in
        let stops: [(Double, [Double])] = [
            (0, [5, 4, 7]), (0.45, [24, 102, 205]),
            (0.82, [228, 136, 3]), (1, [246, 246, 247])
        ]
        let value = Double(index) / 255
        for i in 1..<stops.count where value <= stops[i].0 {
            let (start, a) = stops[i - 1], (end, b) = stops[i]
            let t = (value - start) / (end - start)
            return zip(a, b).map { UInt8(($0 + ($1 - $0) * t).rounded()) } + [255]
        }
        return [246, 246, 247, 255]
    }

    static func image(frames: [SpectrumFrame], depth: Int) -> CGImage? {
        let width = 240, height = depth * 5
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for pixel in stride(from: 0, to: pixels.count, by: 4) {
            pixels[pixel] = 5; pixels[pixel + 1] = 4; pixels[pixel + 2] = 7; pixels[pixel + 3] = 255
        }
        if let newest = frames.last {
            let newestSlot = Int(newest.timestamp * 5)
            for frame in frames.reversed() {
                let y = newestSlot - Int(frame.timestamp * 5)
                guard y < height else { break }
                guard !frame.bins.isEmpty else { continue }
                let upperFrequency = frame.bins.last?.frequency ?? 20_000
                let visibleFraction = log10(upperFrequency / 20) / 3
                guard visibleFraction > 0 else { continue }
                for x in 0..<width {
                    let fraction = Double(x) / Double(width - 1)
                    guard fraction <= visibleFraction else { break }
                    let index = Int((fraction / visibleFraction * Double(frame.bins.count - 1)).rounded())
                    let level = frame.bins[index].level
                    let intensity = level.isFinite ? max(0, min(1, (level + 78) / 48)) : 0
                    let color = palette[Int((intensity * 255).rounded())]
                    let offset = (y * width + x) * 4
                    for component in 0..<4 { pixels[offset + component] = color[component] }
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
