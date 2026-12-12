import CoreGraphics
import Foundation

/// 照片的 RGB 和亮度直方图，每个通道 256 档 / RGB and luminance histograms of a photo, 256 bins per channel.
public struct Histogram: Sendable, Equatable {
    public let red: [Int]
    public let green: [Int]
    public let blue: [Int]
    /// Rec. 709 亮度 / Rec. 709 luminance.
    public let luma: [Int]

    public static let binCount = 256

    /// 统计一个 sRGB 缓冲的每个像素 / Count every pixel of an sRGB buffer.
    ///
    /// # Examples
    /// ```
    /// let histogram = Histogram(RGBA8Buffer(width: 1, height: 1, bytes: [255, 0, 0, 255]))
    /// histogram.red[255]   // 1
    /// ```
    public init(_ buffer: RGBA8Buffer) {
        var red = [Int](repeating: 0, count: Self.binCount)
        var green = red, blue = red, luma = red
        buffer.bytes.withUnsafeBufferPointer { bytes in
            var index = 0
            while index + 3 < bytes.count {
                let r = Int(bytes[index]), g = Int(bytes[index + 1]), b = Int(bytes[index + 2])
                red[r] += 1
                green[g] += 1
                blue[b] += 1
                // 整数近似 0.2126 R + 0.7152 G + 0.0722 B / integer approximation of Rec. 709 weights
                luma[(r * 54 + g * 183 + b * 19 + 128) >> 8] += 1
                index += 4
            }
        }
        self.red = red
        self.green = green
        self.blue = blue
        self.luma = luma
    }

    /// 画进 sRGB 后统计；空图返回 nil。传入的应是缩略图，几百像素就够 / Count after drawing into sRGB; nil for an
    /// empty image. Pass a thumbnail; a few hundred pixels is plenty.
    ///
    /// # Examples
    /// ```
    /// let histogram = Histogram(cgImage: thumbnail.image)
    /// ```
    public init?(cgImage: CGImage) {
        guard let buffer = RGBA8Buffer(cgImage: cgImage) else { return nil }
        self.init(buffer)
    }
}
