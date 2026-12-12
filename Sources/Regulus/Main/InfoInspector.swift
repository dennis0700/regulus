import RegulusCore
import SwiftUI

/// 预览右侧可折叠的信息栏：直方图和拍摄参数 / The collapsible panel right of the preview: histogram and shooting details.
struct InfoInspector: View {
    let library: LibraryModel
    let photo: LibraryPhoto
    @State private var histogram: Histogram?
    @State private var exif: PhotoExif?
    @State private var fileSize: Int64?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HistogramView(histogram: histogram)
                    .frame(height: 110)
                details
            }
            .padding(12)
        }
        // 按照片（含修改时间）重新读取 / reload per photo incl. its modification time
        .task(id: photo) {
            let url = photo.url
            // 与胶片栏共用 512 的缩略图缓存，统计几十万像素就够 / shares the filmstrip's 512 thumbnails; plenty of pixels
            async let thumbnail = library.thumbnails.thumbnail(for: url, maxPixelSize: 512)
            let read = await Task.detached(priority: .userInitiated) {
                (PhotoExif.read(url), (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize)
            }.value
            exif = read.0
            fileSize = read.1.map(Int64.init)
            if let image = await thumbnail?.image {
                let made = await Task.detached(priority: .userInitiated) { Histogram(cgImage: image) }.value
                if !Task.isCancelled { histogram = made }
            } else {
                histogram = nil
            }
        }
    }

    private var details: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 6) {
            row("文件", photo.url.lastPathComponent)
            row("拍摄时间", exif?.dateTakenText)
            row("相机", exif?.cameraText)
            row("镜头", exif?.lens)
            row("焦距", exif?.focalLengthText)
            row("光圈", exif?.apertureText)
            row("快门", exif?.shutterText)
            row("ISO", exif?.iso.map(String.init))
            row("曝光补偿", exif?.exposureBiasText)
            if let width = exif?.pixelWidth, let height = exif?.pixelHeight {
                row("尺寸", "\(width) × \(height)")
            }
            row("大小", fileSize.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) })
        }
        .font(.callout)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func row(_ title: LocalizedStringKey, _ value: String?) -> some View {
        if let value {
            GridRow {
                Text(title).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                Text(value).lineLimit(2)
            }
        }
    }
}

/// RGB 三通道叠加的直方图，重叠处混成白色 / RGB histogram with the channels overlaid; overlaps blend towards white.
private struct HistogramView: View {
    let histogram: Histogram?

    var body: some View {
        Canvas { context, size in
            guard let histogram else { return }
            // 按第二高的档位定高，免得一个过曝或纯黑的尖峰把其余压平 / scale by the second-highest bin so a single
            // clipped spike doesn't flatten the rest
            let channels = [histogram.red, histogram.green, histogram.blue]
            let peaks = channels.flatMap { $0.sorted().suffix(2) }.sorted()
            let top = CGFloat(max(peaks.dropLast().last ?? 1, 1))
            context.blendMode = .plusLighter
            for (bins, color) in zip(channels, [Color.red, .green, .blue]) {
                context.fill(path(bins, top: top, in: size), with: .color(color.opacity(0.75)))
            }
        }
        .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 6))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            if histogram == nil { ProgressView().controlSize(.small) }
        }
        .accessibilityLabel("直方图")
    }

    private func path(_ bins: [Int], top: CGFloat, in size: CGSize) -> Path {
        Path { path in
            let step = size.width / CGFloat(bins.count - 1)
            path.move(to: CGPoint(x: 0, y: size.height))
            for (index, count) in bins.enumerated() {
                let height = min(CGFloat(count) / top, 1) * size.height
                path.addLine(to: CGPoint(x: CGFloat(index) * step, y: size.height - height))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
        }
    }
}
