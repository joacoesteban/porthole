import AppKit
import SwiftUI

typealias Point = SIMD2<Float>
typealias Light = SIMD3<Float>
typealias Scene = @Sendable (Point) -> Light

// Scenes are described on Apple's 1024 pt icon canvas, y down, in linear light.
let canvas: Float = 1024
let center = Point(512, 512)

func rgb(_ hex: UInt32) -> Light {
    let channel = { (shift: UInt32) in pow(Float((hex >> shift) & 0xff) / 255, 2.2) }
    return Light(channel(16), channel(8), channel(0))
}

func length(_ v: Point) -> Float {
    (v * v).sum().squareRoot()
}

func mix(_ a: Light, _ b: Light, _ amount: Float) -> Light {
    a + (b - a) * min(max(amount, 0), 1)
}

func smooth(_ low: Float, _ high: Float, _ x: Float) -> Float {
    let t = min(max((x - low) / (high - low), 0), 1)
    return t * t * (3 - 2 * t)
}

enum Harbour {
    static let portRadius: Float = 272

    static let scene: Scene = { p in
        mix(view(p), hull(p), smooth(-1, 1, length(p - center) - portRadius))
    }

    private static func hull(_ p: Point) -> Light {
        let u = p / canvas
        let base = mix(rgb(0x2a55d8), rgb(0x070d2b), smooth(0.05, 0.95, u.y * 0.75 + u.x * 0.3))
        let teal = mix(base, rgb(0x12b89a), 0.62 * (1 - smooth(0, 0.55, length(u - Point(0.95, 0.98)))))
        return mix(teal, rgb(0x5aa2ff), 0.6 * (1 - smooth(0, 0.6, length(u - Point(0.12, 0.06)))))
    }

    private static func view(_ p: Point) -> Light {
        let sun = length(p - Point(556, 520))
        let dawn = mix(rgb(0x1f8dff), rgb(0x9adfff), smooth(230, 450, p.y))
        let sky = mix(dawn, rgb(0xffd49a), smooth(430, 580, p.y))
        let glow = mix(sky, rgb(0xffb84d), 0.9 * (1 - smooth(70, 185, sun)))
        let day = mix(glow, rgb(0xfff3cf), 1 - smooth(82, 86, sun))
        let far = wave(day, at: p, crest: 560, swing: 15, phase: 0.6, top: rgb(0x3fe0c5), bottom: rgb(0x0c9fb0))
        let near = wave(far, at: p, crest: 625, swing: 20, phase: 2.9, top: rgb(0x2f8bff), bottom: rgb(0x0d2f9e))
        return near
    }

    private static func wave(
        _ scene: Light, at p: Point, crest: Float, swing: Float, phase: Float, top: Light, bottom: Light
    ) -> Light {
        let depth = p.y - crest - swing * sin(p.x / 74 + phase)
        return mix(scene, mix(top, bottom, smooth(0, 150, depth)), smooth(-1, 1, depth))
    }
}

struct Glass {
    let distance: @Sendable (Point) -> Float
    let bevel: Float
    let bend: Float
    let frost: Float
    let gloss: Float
    let shadow: Float

    private static let sun = Point(-0.6, -0.8)

    func over(_ scene: @escaping Scene) -> Scene {
        { p in
            let d = distance(p)
            guard d < 1 else { return shaded(scene(p), at: p) }

            let normal = slope(at: p) * pow(1 - min(max(-d / bevel, 0), 1), 1.6)
            let tilt = length(normal)
            let facing = (normal * Self.sun).sum()
            let rim = smooth(0, 3, -d) * (1 - smooth(6, 15, -d))

            // Blue bends more than red, which leaves the coloured fringe of real glass.
            let refracted = Light(
                scene(p - normal * bend * 0.92).x,
                scene(p - normal * bend).y,
                scene(p - normal * bend * 1.08).z
            )
            let body = mix(refracted, Light(repeating: 1), frost) * (1 - 0.35 * tilt * tilt * (1 - abs(facing)))
            let key = 0.7 * pow(max(facing, 0), 2.2) + 1.7 * rim * pow(max(facing, 0), 1.2)
            let kick = 0.45 * pow(max(-facing, 0), 3) + 1.0 * rim * pow(max(-facing, 0), 2)
            let lit = body + Light(repeating: (key + kick + rim * 0.14) * gloss)
            return mix(shaded(scene(p), at: p), lit, smooth(1, -1, d))
        }
    }

    private func slope(at p: Point) -> Point {
        let step: Float = 1.5
        return Point(
            distance(p + Point(step, 0)) - distance(p - Point(step, 0)),
            distance(p + Point(0, step)) - distance(p - Point(0, step))
        ) / (2 * step)
    }

    private func shaded(_ light: Light, at p: Point) -> Light {
        let cast = 1 - smooth(-30, 70, distance(p - Point(0, 28)))
        let contact = 1 - smooth(-6, 16, distance(p - Point(0, 7)))
        return light * (1 - shadow * cast) * (1 - shadow * 0.5 * contact)
    }
}

struct Icon {
    let size: Int

    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    // macOS shrinks artwork that misses this 824 pt continuous-corner tile onto a grey plate.
    private static let tile = RoundedRectangle(cornerRadius: 185.4, style: .continuous)
        .path(in: CGRect(x: 100, y: 100, width: 824, height: 824))
        .cgPath

    private static let ringRadius: Float = 254

    // Wider ring for sizes where the 1024 pt proportions fall under two pixels.
    private var ringHalfWidth: Float { size <= 32 ? 74 : 60 }

    private var scene: Scene {
        let halfWidth = ringHalfWidth
        let lens = Glass(
            distance: { p in length(p - center) - Self.ringRadius },
            bevel: 150,
            bend: 70,
            frost: 0,
            gloss: 0.3,
            shadow: 0
        )
        let ring = Glass(
            distance: { p in abs(length(p - center) - Self.ringRadius) - halfWidth },
            bevel: halfWidth,
            bend: 84,
            frost: 0.06,
            gloss: 0.95,
            shadow: 0.42
        )
        return ring.over(lens.over(Harbour.scene))
    }

    func png() -> Data {
        let context = Self.context(size)
        let scale = CGFloat(size) / CGFloat(canvas)
        context.scaleBy(x: scale, y: scale)
        context.addPath(Self.tile)
        context.clip()
        context.draw(render(), in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
        strokeRim(in: context)
        return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    }

    private func strokeRim(in context: CGContext) {
        let stops: [(alpha: CGFloat, location: CGFloat)] = [(0.85, 0), (0.12, 0.35), (0.05, 0.65), (0.5, 1)]
        let gradient = CGGradient(
            colorsSpace: Self.space,
            colors: stops.map { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: $0.alpha) } as CFArray,
            locations: stops.map(\.location)
        )!
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.addPath(Self.tile)
        context.setLineWidth(max(10, 1.2 * CGFloat(canvas) / CGFloat(size)))
        context.setStrokeColor(.white)
        context.strokePath()
        context.setBlendMode(.sourceIn)
        context.drawLinearGradient(gradient, start: CGPoint(x: 250, y: 924), end: CGPoint(x: 774, y: 100), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.endTransparencyLayer()
    }

    private func render() -> CGImage {
        let samples = max(3, 1024 / size)
        let scene = scene
        let pitch = canvas / Float(size * samples)
        let context = Self.context(size)
        let row = context.bytesPerRow
        nonisolated(unsafe) let bytes = context.data!.assumingMemoryBound(to: UInt8.self)

        DispatchQueue.concurrentPerform(iterations: size) { y in
            for x in 0..<size {
                var light = Light.zero
                for index in 0..<(samples * samples) {
                    let sample = Point(Float(x * samples + index % samples), Float(y * samples + index / samples))
                    light += scene((sample + 0.5) * pitch).clamped(lowerBound: .zero, upperBound: .one)
                }
                light /= Float(samples * samples)
                let offset = y * row + x * 4
                for channel in 0..<3 {
                    bytes[offset + channel] = UInt8(pow(light[channel], 1 / 2.2) * 255)
                }
                bytes[offset + 3] = 255
            }
        }
        return context.makeImage()!
    }

    private static func context(_ size: Int) -> CGContext {
        CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
    }
}

let iconset = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for points in [16, 32, 128, 256, 512] {
    try Icon(size: points).png().write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try Icon(size: points * 2).png().write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
