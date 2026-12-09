import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Rebuild the FAT16/FAT32 expansion from this repository's unlabelled
// Disk-Formats-Edition/PNG/Blanck-*.png masters and the two approved masks.
// All image operations use Apple's CoreGraphics/ImageIO frameworks.

func fail(_ message: String) -> Never {
    fputs("\(message)\n", stderr)
    exit(1)
}

func image(at url: URL) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let result = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        fail("Cannot open \(url.path)")
    }
    return result
}

func bitmap(width: Int, height: Int) -> CGContext {
    let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    guard let context = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info) else {
        fail("Cannot create RGBA bitmap")
    }
    return context
}

func pngData(_ source: CGImage) -> Data {
    let output = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
        fail("Cannot create PNG encoder")
    }
    CGImageDestinationAddImage(destination, source, nil)
    guard CGImageDestinationFinalize(destination) else { fail("Cannot encode PNG") }
    return output as Data
}

func scaled(_ source: CGImage, to size: Int) -> CGImage {
    let context = bitmap(width: size, height: size)
    context.interpolationQuality = .high
    context.draw(source, in: CGRect(x: 0, y: 0, width: size, height: size))
    guard let result = context.makeImage() else { fail("Cannot scale image") }
    return result
}

func appendSize(_ size: Int, to output: inout Data) {
    guard size <= Int(UInt32.max) else { fail("ICNS too large") }
    var value = UInt32(size).bigEndian
    withUnsafeBytes(of: &value) { output.append(contentsOf: $0) }
}

func icnsData(_ source: CGImage) -> Data {
    let entries: [(String, Int)] = [
        ("ic11", 32), ("ic12", 64), ("ic07", 128),
        ("ic13", 256), ("ic08", 256), ("ic14", 512),
        ("ic09", 512), ("ic10", 1024),
    ]
    var chunks = Data()
    var cache: [Int: Data] = [:]
    for (tag, size) in entries {
        let encoded: Data
        if let prior = cache[size] {
            encoded = prior
        } else {
            encoded = pngData(scaled(source, to: size))
            cache[size] = encoded
        }
        chunks.append(contentsOf: tag.utf8)
        appendSize(encoded.count + 8, to: &chunks)
        chunks.append(encoded)
    }
    var result = Data("icns".utf8)
    appendSize(chunks.count + 8, to: &result)
    result.append(chunks)
    return result
}

func render(master: CGImage, mask: CGImage, darkText: Bool) -> CGImage {
    guard master.width == 1254 && master.height == 1254,
          mask.width == 1024 && mask.height == 1024 else {
        fail("Expected a 1254×1254 master and a 1024×1024 label mask")
    }
    let base = bitmap(width: 1254, height: 1254)
    base.draw(master, in: CGRect(x: 0, y: 0, width: 1254, height: 1254))
    let enlargedMask = bitmap(width: 1254, height: 1254)
    enlargedMask.interpolationQuality = .high
    enlargedMask.draw(mask, in: CGRect(x: 0, y: 0, width: 1254, height: 1254))
    guard let baseData = base.data, let maskData = enlargedMask.data else {
        fail("Cannot access image pixels")
    }
    let bp = baseData.assumingMemoryBound(to: UInt8.self)
    let mp = maskData.assumingMemoryBound(to: UInt8.self)
    let ink = darkText ? 48.0 : 255.0
    for y in 0..<1254 {
        for x in 0..<1254 {
            let i = (y * 1254 + x) * 4
            let rawCoverage = Double(mp[i + 3]) / 255.0
            // The approved white FAT32 mask has slight tonal variation inside
            // the 3. Dark ink on a light drive needs an opaque letterform.
            let coverage = darkText ? min(1.0, rawCoverage * 2.5) : rawCoverage
            if coverage == 0 { continue }
            for channel in 0..<3 {
                let old = Double(bp[i + channel])
                bp[i + channel] = UInt8(max(0, min(255, Int((old * (1 - coverage) + ink * coverage).rounded()))))
            }
        }
    }
    guard let output = base.makeImage() else { fail("Cannot create output image") }
    return output
}

guard CommandLine.arguments.count == 2 else {
    fail("Usage: swift Source/FAT16-FAT32/build.swift REPOSITORY_ROOT")
}
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let source = root.appendingPathComponent("Source/FAT16-FAT32", isDirectory: true)
let pngFolder = root.appendingPathComponent("Disk-Formats-Edition/PNG", isDirectory: true)
let icnsFolder = root.appendingPathComponent("Disk-Formats-Edition/ICNS", isDirectory: true)
let colors = ["black", "blue", "green", "orange", "pink", "purple", "red", "silver", "space", "teal", "white", "yellow"]
let darkColors: Set<String> = ["silver", "white", "yellow"]

for format in ["FAT16", "FAT32"] {
    let mask = image(at: source.appendingPathComponent("\(format)-mask.png"))
    for color in colors {
        let master = image(at: pngFolder.appendingPathComponent("Blanck-\(color).png"))
        let rendered = render(master: master, mask: mask, darkText: darkColors.contains(color))
        let basename = "\(format)-\(color)"
        let pngURL = pngFolder.appendingPathComponent("\(basename).png")
        let icnsURL = icnsFolder.appendingPathComponent("\(basename).icns")
        do {
            try pngData(rendered).write(to: pngURL, options: .atomic)
            try icnsData(rendered).write(to: icnsURL, options: .atomic)
        } catch {
            fail("Cannot write \(basename): \(error)")
        }
        print("\(basename): PNG + ICNS")
    }
}
