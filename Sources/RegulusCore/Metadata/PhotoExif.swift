import Foundation
import ImageIO

/// 信息面板里显示的拍摄参数，从 EXIF / TIFF 读出；读不到的项为 nil
/// Shooting details for the info panel, read from EXIF / TIFF; nil where missing.
public struct PhotoExif: Sendable, Equatable {
    public var cameraMake: String?
    public var cameraModel: String?
    public var lens: String?
    /// 毫米 / Millimetres.
    public var focalLength: Double?
    public var focalLength35mm: Int?
    public var fNumber: Double?
    /// 秒 / Seconds.
    public var exposureTime: Double?
    public var iso: Int?
    /// EV
    public var exposureBias: Double?
    /// EXIF 原样的 "yyyy:MM:dd HH:mm:ss" / EXIF's own "yyyy:MM:dd HH:mm:ss".
    public var dateTaken: String?
    /// 已按方向换算 / Already oriented.
    public var pixelWidth: Int?
    public var pixelHeight: Int?

    public init() {}

    /// 读取一个文件的拍摄参数；文件打不开返回 nil / Read a file's shooting details; nil if it cannot be opened.
    ///
    /// # Examples
    /// ```
    /// let exif = PhotoExif.read(URL(fileURLWithPath: "/Photos/DSC00001.ARW"))
    /// exif?.shutterText   // "1/2000 s"
    /// ```
    public static func read(_ url: URL) -> PhotoExif? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return nil }
        return PhotoExif(properties: properties)
    }

    /// 从 ImageIO 的属性字典解析 / Parse ImageIO's property dictionary.
    public init(properties: [CFString: Any]) {
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let exifAux = properties[kCGImagePropertyExifAuxDictionary] as? [CFString: Any] ?? [:]
        cameraMake = Self.text(tiff[kCGImagePropertyTIFFMake])
        cameraModel = Self.text(tiff[kCGImagePropertyTIFFModel])
        lens = Self.text(exif[kCGImagePropertyExifLensModel]) ?? Self.text(exifAux[kCGImagePropertyExifAuxLensModel])
        focalLength = Self.number(exif[kCGImagePropertyExifFocalLength])
        focalLength35mm = Self.number(exif[kCGImagePropertyExifFocalLenIn35mmFilm]).map { Int($0.rounded()) }
        fNumber = Self.number(exif[kCGImagePropertyExifFNumber])
        exposureTime = Self.number(exif[kCGImagePropertyExifExposureTime])
        iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first?.intValue
        exposureBias = Self.number(exif[kCGImagePropertyExifExposureBiasValue])
        dateTaken = Self.text(exif[kCGImagePropertyExifDateTimeOriginal])
        var width = properties[kCGImagePropertyPixelWidth] as? Int
        var height = properties[kCGImagePropertyPixelHeight] as? Int
        if let orientation = properties[kCGImagePropertyOrientation] as? Int, (5...8).contains(orientation) {
            swap(&width, &height)
        }
        pixelWidth = width
        pixelHeight = height
    }

    /// 相机名：型号已带厂商名时不重复（如 "Canon EOS R5"）/ Camera name, without repeating the make when the model
    /// already starts with it (e.g. "Canon EOS R5").
    ///
    /// # Examples
    /// ```
    /// // make "SONY", model "ILCE-1" → "SONY ILCE-1"; make "Canon", model "Canon EOS R5" → "Canon EOS R5"
    /// ```
    public var cameraText: String? {
        guard let model = cameraModel else { return cameraMake }
        guard let make = cameraMake, !model.lowercased().hasPrefix(make.lowercased().split(separator: " ").first ?? "")
        else { return model }
        return "\(make) \(model)"
    }

    /// 快门："1/2000 s"、"0.5 s"、"2 s"；不到 1/3 秒的写成倒数 / Shutter: reciprocal below 1/3 s, else seconds.
    public var shutterText: String? {
        guard let time = exposureTime, time > 0 else { return nil }
        if time < 0.3 { return "1/\(Int((1 / time).rounded())) s" }
        return "\(Self.trimmed(time, digits: 1)) s"
    }

    /// "ƒ/5.6"
    public var apertureText: String? {
        fNumber.map { "ƒ/\(Self.trimmed($0, digits: 1))" }
    }

    /// "600 mm"，等效焦距不同时附上（如 "300 mm (450 mm)"）/ Adds the 35 mm equivalent when it differs.
    public var focalLengthText: String? {
        guard let focalLength else { return nil }
        let base = "\(Self.trimmed(focalLength, digits: 1)) mm"
        guard let equivalent = focalLength35mm, equivalent > 0, equivalent != Int(focalLength.rounded()) else { return base }
        return "\(base) (\(equivalent) mm)"
    }

    /// "2026-05-01 07:32:10"
    public var dateTakenText: String? {
        guard let date = dateTaken, date.count >= 10 else { return dateTaken }
        let day = date.prefix(10).replacingOccurrences(of: ":", with: "-")
        return day + date.dropFirst(10)
    }

    /// "+0.7 EV"、"0 EV"
    public var exposureBiasText: String? {
        guard let bias = exposureBias else { return nil }
        let rounded = (bias * 10).rounded() / 10
        if rounded == 0 { return "0 EV" }
        return "\(rounded > 0 ? "+" : "")\(Self.trimmed(rounded, digits: 1)) EV"
    }

    /// 去掉末尾的 0："5.0" → "5"，"5.6" → "5.6" / Drop trailing zeros.
    static func trimmed(_ value: Double, digits: Int) -> String {
        var text = String(format: "%.\(digits)f", value)
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        return text
    }

    private static func text(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)),
              !text.isEmpty else { return nil }
        return text
    }

    private static func number(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }
}
