import CoreGraphics
import XCTest
import PuckFlixArtwork

final class ArtworkTests: XCTestCase {
    private func render(_ time: Double, _ w: Int, _ h: Int, opaque: Bool = false) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        try bytes.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
            let ctx = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            PFDrawIntro(ctx, Double(w), Double(h), time, opaque ? 1 : 0)
            ctx.flush()
        }
        return bytes
    }

    func testCenterAndWidth() throws {
        for (w, h) in [(320, 694), (640, 360), (420, 420)] {
            for t in [0.0, PFIntroDuration()] {
                let pixels = try render(t, w, h)
                var minX = w, maxX = -1, minY = h, maxY = -1
                for i in 0..<(w * h) where pixels[4 * i + 3] > 32 {
                    minX = min(minX, i % w)
                    maxX = max(maxX, i % w)
                    minY = min(minY, i / w)
                    maxY = max(maxY, i / w)
                }
                let width = min(0.79 * Double(w), 0.85 * Double(h))
                let target = t == 0 ? width * 127 * 1.98 / 785 : width
                XCTAssertEqual(Double(maxX - minX + 1), target, accuracy: 2)
                XCTAssertLessThanOrEqual(abs(minX + maxX + 1 - w), 3)
                XCTAssertLessThanOrEqual(abs(minY + maxY + 1 - h), 3)
            }
        }
    }

    func testMotionAndHold() throws {
        let start = try render(0, 640, 360)
        let middle = try render(0.78, 640, 360)
        let end = try render(PFIntroDuration(), 640, 360)
        XCTAssertTrue(start != middle && middle != end)
        XCTAssertTrue(try render(9.0, 640, 360) == end)
        XCTAssertTrue(try render(-1.0, 640, 360) == start)
        let background = try render(0.65, 640, 360, opaque: true)
        XCTAssertTrue(stride(from: 3, to: background.count, by: 4).allSatisfy { background[$0] == 255 })
    }
}
