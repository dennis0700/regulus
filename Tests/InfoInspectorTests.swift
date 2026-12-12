import Foundation
import ImageIO
import Testing
@testable import RegulusCore

@Test func histogramCountsChannelsAndLuma() {
    let buffer = RGBA8Buffer(width: 3, height: 1, bytes: [255, 0, 0, 255, 0, 0, 0, 255, 255, 255, 255, 255])
    let histogram = Histogram(buffer)
    #expect(histogram.red[255] == 2 && histogram.red[0] == 1)
    #expect(histogram.green[0] == 2 && histogram.blue[255] == 1)
    #expect(histogram.luma[0] == 1 && histogram.luma[255] == 1 && histogram.luma[54] == 1)
    #expect(histogram.luma.reduce(0, +) == 3)
}

@Test func exifParsesAndFormatsShootingDetails() {
    let exif = PhotoExif(properties: [
        kCGImagePropertyPixelWidth: 6000,
        kCGImagePropertyPixelHeight: 4000,
        kCGImagePropertyOrientation: 6,
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "SONY", kCGImagePropertyTIFFModel: "ILCE-1"],
        kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifLensModel: "FE 600mm F4 GM OSS",
            kCGImagePropertyExifFocalLength: 600.0,
            kCGImagePropertyExifFocalLenIn35mmFilm: 600,
            kCGImagePropertyExifFNumber: 4.0,
            kCGImagePropertyExifExposureTime: 0.0005,
            kCGImagePropertyExifISOSpeedRatings: [800],
            kCGImagePropertyExifExposureBiasValue: 0.6666,
            kCGImagePropertyExifDateTimeOriginal: "2026:05:01 07:32:10",
        ] as [CFString: Any],
    ])
    #expect(exif.cameraText == "SONY ILCE-1")
    #expect(exif.lens == "FE 600mm F4 GM OSS")
    #expect(exif.focalLengthText == "600 mm")
    #expect(exif.apertureText == "ƒ/4")
    #expect(exif.shutterText == "1/2000 s")
    #expect(exif.iso == 800)
    #expect(exif.exposureBiasText == "+0.7 EV")
    #expect(exif.dateTakenText == "2026-05-01 07:32:10")
    #expect(exif.pixelWidth == 4000 && exif.pixelHeight == 6000)
}

@Test func exifFormattingEdgeCases() {
    var exif = PhotoExif()
    exif.cameraMake = "Canon"
    exif.cameraModel = "Canon EOS R5"
    exif.exposureTime = 2
    exif.focalLength = 300
    exif.focalLength35mm = 450
    exif.exposureBias = -0.01
    #expect(exif.cameraText == "Canon EOS R5")
    #expect(exif.shutterText == "2 s")
    #expect(exif.focalLengthText == "300 mm (450 mm)")
    #expect(exif.exposureBiasText == "0 EV")
    #expect(PhotoExif().shutterText == nil)
}
