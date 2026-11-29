// Video helpers for `make record`, using only what macOS ships (AVFoundation, CoreGraphics,
// CoreText, ImageIO); ffmpeg is not installed on this Mac.
//
//   video-tool transcode <in.mov> <out.mp4>          H.264 copy at half size, about 5 Mbps
//   video-tool frames <in.mov> <prefix> <s>...       full-size PNGs at those seconds
//   video-tool sheet <in.mov> <out.png> <from> <to> <step> <columns> <thumb width> [x,y,w,h]
//                                                   a contact sheet of frames every <step> s,
//                                                   each labelled with its time, optionally
//                                                   cut to a rectangle (pixels, from top-left)
//   video-tool diffs <in.mov> <from> <to> <step>     how much each frame differs from the one
//                                                   before (mean grey difference on a small
//                                                   thumbnail), as a bar per frame: a smooth
//                                                   move is a smooth hump, a cut is a spike
//   video-tool compare <a.png> <b.png> <out.png>     one above the other, a gap between
//   video-tool info <file>                           duration, pixel size, codec, bytes
//
// The simulator records the phone's portrait framebuffer, which is the app's own (only)
// orientation since the modernization's stage (the sign is drawn turned inside it), so nothing
// here rotates anything.

import AVFoundation
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("video-tool: \(message)\n".utf8))
    exit(1)
}

func writePNG(_ image: CGImage, to url: URL) {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fail("cannot write \(url.path)")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fail("cannot finish \(url.path)") }
}

func loadImage(_ path: String) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fail("cannot read \(path)") }
    return image
}

func videoTrack(_ asset: AVURLAsset) async throws -> AVAssetTrack {
    guard let track = try await asset.loadTracks(withMediaType: .video).first else { fail("no video track") }
    return track
}

func generator(for input: String) -> AVAssetImageGenerator {
    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: input)))
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    return generator
}

func transcode(_ input: String, _ output: String) async throws {
    let asset = AVURLAsset(url: URL(fileURLWithPath: input))
    let track = try await videoTrack(asset)
    let size = try await track.load(.naturalSize)
    let duration = try await asset.load(.duration)
    let factor: CGFloat = 0.5
    // Even dimensions for H.264.
    let renderSize = CGSize(width: (size.width * factor / 2).rounded() * 2, height: (size.height * factor / 2).rounded() * 2)

    var layer = AVVideoCompositionLayerInstruction.Configuration(assetTrack: track)
    layer.setTransform(CGAffineTransform(scaleX: factor, y: factor), at: .zero)
    let instruction = AVVideoCompositionInstruction(configuration: .init(
        layerInstructions: [AVVideoCompositionLayerInstruction(configuration: layer)],
        timeRange: CMTimeRange(start: .zero, duration: duration)
    ))
    let composition = AVVideoComposition(configuration: .init(
        frameDuration: CMTime(value: 1, timescale: 60),
        instructions: [instruction],
        renderSize: renderSize
    ))

    // AVAssetExportSession's presets either shrink the picture or use bitrates that make a short
    // clip over 20 MB; a reader and writer let the bitrate be set (about 0.6 MB a second).
    let reader = try AVAssetReader(asset: asset)
    let readerOutput = AVAssetReaderVideoCompositionOutput(
        videoTracks: [track],
        videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    )
    readerOutput.videoComposition = composition
    reader.add(readerOutput)

    let url = URL(fileURLWithPath: output)
    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: renderSize.width,
        AVVideoHeightKey: renderSize.height,
        AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: 5_000_000,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        ],
    ])
    input.expectsMediaDataInRealTime = false
    writer.add(input)
    guard reader.startReading(), writer.startWriting() else {
        fail("cannot start: \(reader.error?.localizedDescription ?? writer.error?.localizedDescription ?? "?")")
    }
    writer.startSession(atSourceTime: .zero)
    while let sample = readerOutput.copyNextSampleBuffer() {
        while !input.isReadyForMoreMediaData { usleep(2_000) }
        guard input.append(sample) else { fail("append failed: \(writer.error?.localizedDescription ?? "?")") }
    }
    input.markAsFinished()
    await writer.finishWriting()
    guard writer.status == .completed else { fail("write failed: \(writer.error?.localizedDescription ?? "?")") }
}

func frames(_ input: String, _ prefix: String, _ seconds: [Double]) async throws {
    let generator = generator(for: input)
    for (index, second) in seconds.enumerated() {
        let (image, actual) = try await generator.image(at: CMTime(seconds: max(second, 0), preferredTimescale: 600))
        let url = URL(fileURLWithPath: "\(prefix)-\(index + 1).png")
        writePNG(image, to: url)
        print(String(format: "%@ at %.3f s", url.lastPathComponent, actual.seconds))
    }
}

func times(from: Double, to: Double, step: Double) -> [Double] {
    var result: [Double] = []
    var t = max(from, 0)
    while t <= to + 1e-9 {
        result.append(t)
        t += step
    }
    return result
}

func sheet(_ input: String, _ output: String, from: Double, to: Double, step: Double, columns: Int, thumbWidth: Int, crop: CGRect? = nil) async throws {
    let generator = generator(for: input)
    let stamps = times(from: from, to: to, step: step)
    guard !stamps.isEmpty else { fail("sheet: no times") }
    var images: [(CGImage, Double)] = []
    for t in stamps {
        let (image, actual) = try await generator.image(at: CMTime(seconds: t, preferredTimescale: 600))
        images.append((crop.flatMap { image.cropping(to: $0) } ?? image, actual.seconds))
    }
    let first = images[0].0
    let thumbHeight = first.height * thumbWidth / first.width
    let label = 22, gap = 6
    let rows = (images.count + columns - 1) / columns
    let width = columns * (thumbWidth + gap) + gap
    let height = rows * (thumbHeight + label + gap) + gap
    guard let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { fail("no context") }
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.interpolationQuality = .high
    let font = CTFontCreateWithName("Menlo" as CFString, 15, nil)
    for (index, (image, time)) in images.enumerated() {
        let column = index % columns, row = index / columns
        let x = gap + column * (thumbWidth + gap)
        // y up: row 0 at the top.
        let top = height - gap - row * (thumbHeight + label + gap)
        context.draw(image, in: CGRect(x: x, y: top - label - thumbHeight, width: thumbWidth, height: thumbHeight))
        let text = String(format: "%.3f", time) as CFString
        let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(gray: 0, alpha: 1)] as CFDictionary
        let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text, attributes))
        context.textPosition = CGPoint(x: x + 2, y: top - label + 6)
        CTLineDraw(line, context)
    }
    guard let result = context.makeImage() else { fail("no image") }
    writePNG(result, to: URL(fileURLWithPath: output))
    print("\((output as NSString).lastPathComponent): \(images.count) frames, \(String(format: "%.3f", images.first!.1)) to \(String(format: "%.3f", images.last!.1)) s")
}

/// Grey levels of an image scaled to `width` pixels wide, for comparing frames.
func thumbnail(_ image: CGImage, width: Int) -> [UInt8] {
    let height = max(1, image.height * width / image.width)
    var bytes = [UInt8](repeating: 0, count: width * height)
    bytes.withUnsafeMutableBytes { buffer in
        let context = CGContext(
            data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        )
        context?.interpolationQuality = .medium
        context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    return bytes
}

func diffs(_ input: String, from: Double, to: Double, step: Double) async throws {
    let generator = generator(for: input)
    var previous: [UInt8]?
    var values: [(Double, Double)] = []
    for t in times(from: from, to: to, step: step) {
        let (image, actual) = try await generator.image(at: CMTime(seconds: t, preferredTimescale: 600))
        let current = thumbnail(image, width: 120)
        if let previous {
            let total = zip(current, previous).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            values.append((actual.seconds, Double(total) / Double(current.count)))
        }
        previous = current
    }
    let peak = max(values.map(\.1).max() ?? 1, 0.01)
    for (time, value) in values {
        let bar = String(repeating: "#", count: Int((value / peak * 50).rounded()))
        print(String(format: "%8.3f %7.2f %@", time, value, bar))
    }
}

func compare(_ a: String, _ b: String, _ output: String) {
    let top = loadImage(a), bottom = loadImage(b)
    let gap = 24
    let width = max(top.width, bottom.width)
    let height = top.height + gap + bottom.height
    guard let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { fail("no context") }
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    // y up: the first image goes at the top.
    context.draw(top, in: CGRect(x: 0, y: bottom.height + gap, width: top.width, height: top.height))
    context.draw(bottom, in: CGRect(x: 0, y: 0, width: bottom.width, height: bottom.height))
    guard let image = context.makeImage() else { fail("no image") }
    writePNG(image, to: URL(fileURLWithPath: output))
}

func info(_ path: String) async throws {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    let track = try await videoTrack(asset)
    let size = try await track.load(.naturalSize)
    let duration = try await asset.load(.duration)
    let descriptions = try await track.load(.formatDescriptions)
    let codec = descriptions.first.map { description -> String in
        let code = CMFormatDescriptionGetMediaSubType(description).bigEndian
        return withUnsafeBytes(of: code) { String(decoding: $0, as: UTF8.self) }
    } ?? "?"
    let bytes = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
    print(String(format: "%@: %.2f s, %dx%d, %@, %.1f MB", (path as NSString).lastPathComponent,
                 duration.seconds, Int(size.width), Int(size.height), codec, Double(bytes) / 1_000_000))
}

let arguments = CommandLine.arguments
guard arguments.count >= 3 else { fail("usage: transcode|frames|sheet|diffs|compare|info ...") }
switch arguments[1] {
case "transcode" where arguments.count == 4:
    try await transcode(arguments[2], arguments[3])
case "frames" where arguments.count >= 5:
    try await frames(arguments[2], arguments[3], arguments[4...].compactMap(Double.init))
case "sheet" where arguments.count == 9 || arguments.count == 10:
    guard let from = Double(arguments[4]), let to = Double(arguments[5]), let step = Double(arguments[6]),
          let columns = Int(arguments[7]), let width = Int(arguments[8]) else { fail("sheet: numbers") }
    var crop: CGRect?
    if arguments.count == 10 {
        let n = arguments[9].split(separator: ",").compactMap { Double($0) }
        guard n.count == 4 else { fail("sheet: crop is x,y,w,h") }
        crop = CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
    }
    try await sheet(arguments[2], arguments[3], from: from, to: to, step: step, columns: columns, thumbWidth: width, crop: crop)
case "diffs" where arguments.count == 6:
    guard let from = Double(arguments[3]), let to = Double(arguments[4]), let step = Double(arguments[5]) else { fail("diffs: numbers") }
    try await diffs(arguments[2], from: from, to: to, step: step)
case "compare" where arguments.count == 5:
    compare(arguments[2], arguments[3], arguments[4])
case "info":
    try await info(arguments[2])
default:
    fail("usage: transcode|frames|sheet|diffs|compare|info ...")
}
