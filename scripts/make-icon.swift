#!/usr/bin/env swift
import AppKit
import CoreGraphics
import CoreImage
import Foundation
import SwiftUI

let canvasSize: CGFloat = 1024
let iconInset: CGFloat = 100
let iconSize: CGFloat = 824
let cornerRadius: CGFloat = 185.4

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
let ciContext = CIContext(options: [.workingColorSpace: sRGB])

func squirclePath(in rect: CGRect, radius: CGFloat) -> CGPath {
  RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect).cgPath
}

func make16BitContext(width: Int, height: Int) -> CGContext {
  let ctx = CGContext(
    data: nil,
    width: width,
    height: height,
    bitsPerComponent: 16,
    bytesPerRow: width * 8,
    space: sRGB,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue
  )!
  ctx.interpolationQuality = .high
  ctx.setAllowsAntialiasing(true)
  ctx.setShouldAntialias(true)
  ctx.translateBy(x: 0, y: CGFloat(height))
  ctx.scaleBy(x: 1, y: -1)
  return ctx
}

func make8BitContext(width: Int, height: Int) -> CGContext {
  let ctx = CGContext(
    data: nil,
    width: width,
    height: height,
    bitsPerComponent: 8,
    bytesPerRow: width * 4,
    space: sRGB,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
  )!
  ctx.interpolationQuality = .high
  ctx.setAllowsAntialiasing(true)
  ctx.setShouldAntialias(true)
  ctx.translateBy(x: 0, y: CGFloat(height))
  ctx.scaleBy(x: 1, y: -1)
  return ctx
}

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
  CGColor(colorSpace: sRGB, components: [r, g, b, a])!
}

func hex(_ value: UInt32, _ alpha: CGFloat = 1.0) -> CGColor {
  let r = CGFloat((value >> 16) & 0xFF) / 255.0
  let g = CGFloat((value >> 8) & 0xFF) / 255.0
  let b = CGFloat(value & 0xFF) / 255.0
  return rgba(r, g, b, alpha)
}

func drawLinearGradient(
  _ ctx: CGContext,
  colors: [CGColor],
  locations: [CGFloat],
  start: CGPoint,
  end: CGPoint
) {
  let grad = CGGradient(colorsSpace: sRGB, colors: colors as CFArray, locations: locations)!
  ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func drawRadialGradient(
  _ ctx: CGContext,
  colors: [CGColor],
  locations: [CGFloat],
  startCenter: CGPoint,
  startRadius: CGFloat,
  endCenter: CGPoint,
  endRadius: CGFloat
) {
  let grad = CGGradient(colorsSpace: sRGB, colors: colors as CFArray, locations: locations)!
  ctx.drawRadialGradient(
    grad,
    startCenter: startCenter,
    startRadius: startRadius,
    endCenter: endCenter,
    endRadius: endRadius,
    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
  )
}

func blurImage(_ image: CGImage, radius: CGFloat) -> CGImage {
  let extent = CGRect(x: 0, y: 0, width: image.width, height: image.height)
  let ci = CIImage(cgImage: image).clampedToExtent()
  let filter = CIFilter(name: "CIGaussianBlur")!
  filter.setValue(ci, forKey: kCIInputImageKey)
  filter.setValue(radius, forKey: kCIInputRadiusKey)
  let out = filter.outputImage!.cropped(to: extent)
  return ciContext.createCGImage(out, from: extent)!
}

func drawFlippedImage(_ ctx: CGContext, _ image: CGImage, in rect: CGRect) {
  ctx.saveGState()
  ctx.translateBy(x: rect.minX, y: rect.maxY)
  ctx.scaleBy(x: 1, y: -1)
  ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
  ctx.restoreGState()
}

func drawObsidianHull(_ ctx: CGContext) {
  let iconRect = CGRect(x: iconInset, y: iconInset, width: iconSize, height: iconSize)
  let path = squirclePath(in: iconRect, radius: cornerRadius)

  // Native macOS downward drop shadow within the 100px canvas padding
  ctx.saveGState()
  ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: rgba(0, 0, 0, 0.34))
  ctx.addPath(path)
  ctx.setFillColor(hex(0x060911))
  ctx.fillPath()
  ctx.restoreGState()

  ctx.saveGState()
  ctx.addPath(path)
  ctx.clip()

  drawLinearGradient(
    ctx,
    colors: [hex(0x1B2436), hex(0x101624), hex(0x080C15), hex(0x0B111E)],
    locations: [0.0, 0.36, 0.76, 1.0],
    start: CGPoint(x: 512, y: iconInset),
    end: CGPoint(x: 512, y: iconInset + iconSize)
  )

  // Atmospheric cyan-sapphire light aura behind the porthole
  drawRadialGradient(
    ctx,
    colors: [hex(0x12AEFF, 0.30), hex(0x095EC4, 0.14), hex(0x05245E, 0.0)],
    locations: [0.0, 0.52, 1.0],
    startCenter: CGPoint(x: 512, y: 550),
    startRadius: 140,
    endCenter: CGPoint(x: 512, y: 530),
    endRadius: 445
  )

  // Overhead Liquid Glass sheen across upper squircle
  drawRadialGradient(
    ctx,
    colors: [rgba(0.90, 0.95, 1.0, 0.13), rgba(0.76, 0.88, 1.0, 0.03), rgba(1, 1, 1, 0.0)],
    locations: [0.0, 0.48, 1.0],
    startCenter: CGPoint(x: 512, y: 50),
    startRadius: 10,
    endCenter: CGPoint(x: 512, y: 200),
    endRadius: 480
  )

  // Crisp Liquid Glass edge rim around the squircle perimeter
  let rimRect = iconRect.insetBy(dx: 2.5, dy: 2.5)
  let rimPath = squirclePath(in: rimRect, radius: cornerRadius - 2.5)
  ctx.saveGState()
  ctx.addPath(rimPath)
  ctx.setLineWidth(4.5)
  ctx.replacePathWithStrokedPath()
  ctx.clip()
  drawLinearGradient(
    ctx,
    colors: [
      rgba(0.94, 0.97, 1.0, 0.44),
      rgba(0.80, 0.90, 1.0, 0.15),
      rgba(0.42, 0.68, 1.0, 0.08),
      rgba(0.32, 0.84, 1.0, 0.24),
    ],
    locations: [0.0, 0.25, 0.72, 1.0],
    start: CGPoint(x: 512, y: iconInset),
    end: CGPoint(x: 512, y: iconInset + iconSize)
  )
  ctx.restoreGState()

  ctx.restoreGState()
}

func drawBezelOuterShadow(_ ctx: CGContext, center: CGPoint, outerR: CGFloat) {
  let outerRect = CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)

  ctx.saveGState()
  ctx.setShadow(offset: CGSize(width: 0, height: -22), blur: 42, color: rgba(0, 0, 0, 0.82))
  ctx.setFillColor(rgba(0, 0, 0, 1))
  ctx.fillEllipse(in: outerRect)
  ctx.restoreGState()

  ctx.saveGState()
  let grooveRect = outerRect.insetBy(dx: -6, dy: -6)
  ctx.addEllipse(in: grooveRect)
  ctx.setStrokeColor(rgba(0.01, 0.02, 0.05, 0.72))
  ctx.setLineWidth(12)
  ctx.strokePath()
  ctx.restoreGState()
}

func drawPrecisionFasteners(_ ctx: CGContext, center: CGPoint, orbit: CGFloat, radius: CGFloat) {
  for deg: CGFloat in [45, 135, 225, 315] {
    let rad = deg * .pi / 180.0
    let bx = center.x + cos(rad) * orbit
    let by = center.y + sin(rad) * orbit
    let bRect = CGRect(x: bx - radius, y: by - radius, width: radius * 2, height: radius * 2)

    // Countersunk bevel ring
    ctx.saveGState()
    let chamferRect = bRect.insetBy(dx: -3.2, dy: -3.2)
    ctx.addEllipse(in: chamferRect)
    ctx.clip()
    drawLinearGradient(
      ctx,
      colors: [rgba(0.08, 0.14, 0.24, 0.56), rgba(0.55, 0.66, 0.80, 0.22), rgba(1, 1, 1, 0.88)],
      locations: [0.0, 0.46, 1.0],
      start: CGPoint(x: bx, y: by - radius - 3.2),
      end: CGPoint(x: bx, y: by + radius + 3.2)
    )
    ctx.restoreGState()

    // Satin titanium bolt head with recessed hex socket
    ctx.saveGState()
    ctx.addEllipse(in: bRect)
    ctx.clip()
    drawLinearGradient(
      ctx,
      colors: [hex(0x6D7E96), hex(0x43536B), hex(0x2B374A)],
      locations: [0.0, 0.50, 1.0],
      start: CGPoint(x: bx, y: by - radius),
      end: CGPoint(x: bx, y: by + radius)
    )
    let hexR = radius * 0.46
    let hexPath = CGMutablePath()
    for i in 0..<6 {
      let a = CGFloat(i) * .pi / 3.0 + .pi / 6.0
      let px = bx + cos(a) * hexR
      let py = by + sin(a) * hexR
      if i == 0 { hexPath.move(to: CGPoint(x: px, y: py)) } else { hexPath.addLine(to: CGPoint(x: px, y: py)) }
    }
    hexPath.closeSubpath()
    ctx.addPath(hexPath)
    ctx.setFillColor(rgba(0.06, 0.10, 0.16, 0.62))
    ctx.fillPath()
    ctx.restoreGState()
  }
}

func drawPortholeBezel(_ ctx: CGContext, center: CGPoint, outerR: CGFloat, innerR: CGFloat) {
  let outerRect = CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)
  let innerRect = CGRect(x: center.x - innerR, y: center.y - innerR, width: innerR * 2, height: innerR * 2)
  let midR = (outerR + innerR) / 2.0

  let ringPath = CGMutablePath()
  ringPath.addEllipse(in: outerRect)
  ringPath.addEllipse(in: innerRect)

  ctx.saveGState()
  ctx.addPath(ringPath)
  ctx.clip(using: .evenOdd)

  // Satin pearl-titanium / frosted Liquid Glass base gradient
  drawLinearGradient(
    ctx,
    colors: [
      hex(0xEFF5FC),
      hex(0xDAE6F4),
      hex(0xB3C5DA),
      hex(0x8CA4C0),
      hex(0x9AC2DE),
    ],
    locations: [0.0, 0.22, 0.54, 0.80, 1.0],
    start: CGPoint(x: center.x, y: center.y - outerR),
    end: CGPoint(x: center.x, y: center.y + outerR)
  )

  // Seamless radial convex crown shading from innerR to outerR
  let innerLoc = innerR / outerR
  let midLoc = midR / outerR
  drawRadialGradient(
    ctx,
    colors: [
      rgba(0.08, 0.15, 0.28, 0.24),
      rgba(1, 1, 1, 0.26),
      rgba(1, 1, 1, 0.30),
      rgba(0.12, 0.20, 0.34, 0.26),
    ],
    locations: [innerLoc, innerLoc + (midLoc - innerLoc) * 0.65, midLoc + (1.0 - midLoc) * 0.25, 1.0],
    startCenter: center,
    startRadius: 0,
    endCenter: center,
    endRadius: outerR
  )

  // Overhead highlight lifting top arc while preserving outer specular edge separation
  drawRadialGradient(
    ctx,
    colors: [rgba(1, 1, 1, 0.30), rgba(1, 1, 1, 0.06), rgba(1, 1, 1, 0.0)],
    locations: [0.0, 0.55, 1.0],
    startCenter: CGPoint(x: center.x, y: center.y - outerR * 0.80),
    startRadius: 10,
    endCenter: CGPoint(x: center.x, y: center.y - outerR * 0.25),
    endRadius: outerR * 0.92
  )

  // Optical cyan light spill from the glowing viewport onto the lower bezel
  ctx.saveGState()
  ctx.translateBy(x: center.x, y: center.y + innerR * 0.92)
  ctx.scaleBy(x: 1.55, y: 0.78)
  drawRadialGradient(
    ctx,
    colors: [hex(0x5CF4FF, 0.46), hex(0x1AB8FF, 0.18), hex(0x1090FF, 0.0)],
    locations: [0.0, 0.48, 1.0],
    startCenter: .zero,
    startRadius: 10,
    endCenter: .zero,
    endRadius: 195
  )
  ctx.restoreGState()

  // Crisp outer edge specular rim
  ctx.saveGState()
  ctx.addEllipse(in: outerRect.insetBy(dx: 3, dy: 3))
  ctx.setLineWidth(6)
  ctx.replacePathWithStrokedPath()
  ctx.clip()
  drawLinearGradient(
    ctx,
    colors: [
      rgba(1, 1, 1, 0.98),
      rgba(0.90, 0.96, 1.0, 0.44),
      rgba(0.14, 0.22, 0.34, 0.42),
      rgba(0.58, 0.92, 1.0, 0.42),
    ],
    locations: [0.0, 0.30, 0.72, 1.0],
    start: CGPoint(x: center.x, y: center.y - outerR),
    end: CGPoint(x: center.x, y: center.y + outerR)
  )
  ctx.restoreGState()

  // Inner chamfered optical rim (top recess shadow -> luminous cyan-white bottom catch light)
  ctx.saveGState()
  ctx.addEllipse(in: innerRect.insetBy(dx: -4.5, dy: -4.5))
  ctx.setLineWidth(9)
  ctx.replacePathWithStrokedPath()
  ctx.clip()
  drawLinearGradient(
    ctx,
    colors: [
      rgba(0.03, 0.06, 0.12, 0.72),
      rgba(0.16, 0.25, 0.38, 0.24),
      rgba(0.54, 0.93, 1.0, 0.85),
      rgba(0.94, 0.99, 1.0, 0.98),
    ],
    locations: [0.0, 0.42, 0.82, 1.0],
    start: CGPoint(x: center.x, y: center.y - innerR),
    end: CGPoint(x: center.x, y: center.y + innerR)
  )
  ctx.restoreGState()

  drawPrecisionFasteners(ctx, center: center, orbit: midR, radius: 14.5)

  ctx.restoreGState()
}

func drawDeepGlassAperture(_ ctx: CGContext, center: CGPoint, innerR: CGFloat) {
  let innerRect = CGRect(x: center.x - innerR, y: center.y - innerR, width: innerR * 2, height: innerR * 2)

  drawLinearGradient(
    ctx,
    colors: [hex(0x030816), hex(0x061A3E), hex(0x0B407A), hex(0x127EC2), hex(0x22BCE4)],
    locations: [0.0, 0.32, 0.64, 0.87, 1.0],
    start: CGPoint(x: center.x, y: center.y - innerR),
    end: CGPoint(x: center.x, y: center.y + innerR)
  )

  // Broad, silky elliptical Liquid Glass caustic glow hugging the lower curve
  ctx.saveGState()
  ctx.translateBy(x: center.x, y: center.y + innerR * 0.84)
  ctx.scaleBy(x: 1.55, y: 0.76)
  drawRadialGradient(
    ctx,
    colors: [hex(0x9CFFF8, 0.74), hex(0x28DCFF, 0.46), hex(0x0A78F5, 0.14), hex(0x043888, 0.0)],
    locations: [0.0, 0.36, 0.72, 1.0],
    startCenter: .zero,
    startRadius: 10,
    endCenter: .zero,
    endRadius: innerR * 0.95
  )
  ctx.restoreGState()

  // Soft ambient indigo-cyan core lift behind the floating preview cards
  drawRadialGradient(
    ctx,
    colors: [hex(0x18A8FF, 0.22), hex(0x0855B8, 0.08), hex(0x041840, 0.0)],
    locations: [0.0, 0.55, 1.0],
    startCenter: CGPoint(x: center.x + 8, y: center.y + 12),
    startRadius: 10,
    endCenter: CGPoint(x: center.x, y: center.y + 8),
    endRadius: innerR * 0.92
  )

  // Deep recessed barrel shadow cast by the top overhang of the porthole ring
  ctx.saveGState()
  let shadowCutout = CGMutablePath()
  shadowCutout.addRect(innerRect.insetBy(dx: -80, dy: -80))
  shadowCutout.addEllipse(in: innerRect)
  ctx.setShadow(offset: CGSize(width: 0, height: -20), blur: 32, color: rgba(0, 0, 0, 0.88))
  ctx.addPath(shadowCutout)
  ctx.setFillColor(rgba(0, 0, 0, 1))
  ctx.fillPath(using: .evenOdd)
  ctx.restoreGState()
}

func drawLiquidGlassDomeOverlay(_ ctx: CGContext, center: CGPoint, innerR: CGFloat) {
  let temp = make8BitContext(width: 1024, height: 1024)
  let outerDome = CGRect(
    x: center.x - innerR * 0.93,
    y: center.y - innerR * 0.93,
    width: innerR * 1.86,
    height: innerR * 1.86
  )
  let cutDome = CGRect(
    x: center.x - innerR * 1.12,
    y: center.y - innerR * 0.60,
    width: innerR * 2.24,
    height: innerR * 2.02
  )
  temp.saveGState()
  temp.addEllipse(in: outerDome)
  temp.clip()
  let maskPath = CGMutablePath()
  maskPath.addRect(outerDome.insetBy(dx: -20, dy: -20))
  maskPath.addEllipse(in: cutDome)
  temp.addPath(maskPath)
  temp.clip(using: .evenOdd)
  drawLinearGradient(
    temp,
    colors: [rgba(0.96, 0.99, 1.0, 0.42), rgba(0.84, 0.96, 1.0, 0.14), rgba(1, 1, 1, 0.0)],
    locations: [0.0, 0.56, 1.0],
    start: CGPoint(x: center.x, y: center.y - innerR * 0.93),
    end: CGPoint(x: center.x, y: center.y - innerR * 0.14)
  )
  temp.restoreGState()

  let softCrescent = blurImage(temp.makeImage()!, radius: 5.5)
  drawFlippedImage(ctx, softCrescent, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))

  // Thin crisp upper specular rim arc
  ctx.saveGState()
  let topRimRect = CGRect(
    x: center.x - innerR + 10,
    y: center.y - innerR + 10,
    width: (innerR - 10) * 2,
    height: (innerR - 10) * 2
  )
  ctx.addEllipse(in: topRimRect)
  ctx.setLineWidth(4.5)
  ctx.replacePathWithStrokedPath()
  ctx.clip()
  drawLinearGradient(
    ctx,
    colors: [rgba(1, 1, 1, 0.52), rgba(0.85, 0.96, 1.0, 0.14), rgba(1, 1, 1, 0.0)],
    locations: [0.0, 0.22, 0.42],
    start: CGPoint(x: center.x, y: center.y - innerR),
    end: CGPoint(x: center.x, y: center.y + innerR)
  )
  ctx.restoreGState()

  // Silky luminous caustic arc hugging the lower inner glass edge
  ctx.saveGState()
  let causticRect = CGRect(
    x: center.x - innerR + 6,
    y: center.y - innerR + 6,
    width: (innerR - 6) * 2,
    height: (innerR - 6) * 2
  )
  ctx.addEllipse(in: causticRect)
  ctx.setLineWidth(12)
  ctx.replacePathWithStrokedPath()
  ctx.clip()
  drawLinearGradient(
    ctx,
    colors: [rgba(1, 1, 1, 0.0), rgba(0.20, 0.85, 1.0, 0.0), rgba(0.45, 0.96, 1.0, 0.56), rgba(0.92, 1.0, 1.0, 0.92)],
    locations: [0.0, 0.62, 0.86, 1.0],
    start: CGPoint(x: center.x, y: center.y - innerR),
    end: CGPoint(x: center.x, y: center.y + innerR)
  )
  ctx.restoreGState()
}

func drawGlassCardSurface(_ ctx: CGContext, rect: CGRect, radius: CGFloat, isFront: Bool, backdropBlur: CGImage?) {
  let cardPath = squirclePath(in: rect, radius: radius)
  let b: CGFloat = isFront ? 1.0 : 0.56

  // Depth shadow beneath card
  ctx.saveGState()
  ctx.setShadow(
    offset: CGSize(width: isFront ? -6 : 0, height: isFront ? -16 : -10),
    blur: isFront ? 32 : 22,
    color: rgba(0, 0.04, 0.14, isFront ? 0.66 : 0.40)
  )
  ctx.addPath(cardPath)
  ctx.setFillColor(rgba(0.05, 0.20, 0.40, isFront ? 0.40 : 0.24))
  ctx.fillPath()
  ctx.restoreGState()

  ctx.saveGState()
  ctx.addPath(cardPath)
  ctx.clip()

  // Real optical frosted backdrop blur clipped to front Liquid Glass card
  if let blurred = backdropBlur {
    drawFlippedImage(ctx, blurred, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
  }

  // Luminous Liquid Glass body tint
  drawLinearGradient(
    ctx,
    colors: isFront
      ? [
        rgba(0.95, 0.99, 1.0, 0.68),
        rgba(0.60, 0.91, 1.0, 0.40),
        rgba(0.26, 0.76, 1.0, 0.28),
      ]
      : [
        rgba(0.68, 0.89, 1.0, 0.42),
        rgba(0.32, 0.68, 0.98, 0.22),
        rgba(0.16, 0.48, 0.88, 0.15),
      ],
    locations: [0.0, 0.48, 1.0],
    start: CGPoint(x: rect.midX, y: rect.minY),
    end: CGPoint(x: rect.midX, y: rect.maxY)
  )

  // Subtle diagonal specular sweep across glass pane
  drawLinearGradient(
    ctx,
    colors: [rgba(1, 1, 1, 0.28 * b), rgba(1, 1, 1, 0.0)],
    locations: [0.0, 0.56],
    start: CGPoint(x: rect.minX, y: rect.minY),
    end: CGPoint(x: rect.maxX, y: rect.maxY)
  )

  // Subtle bottom caustic bounce inside front glass card
  if isFront {
    drawRadialGradient(
      ctx,
      colors: [hex(0xB8FFFF, 0.34), hex(0x48E4FF, 0.10), hex(0x48E4FF, 0.0)],
      locations: [0.0, 0.55, 1.0],
      startCenter: CGPoint(x: rect.midX, y: rect.maxY),
      startRadius: 5,
      endCenter: CGPoint(x: rect.midX, y: rect.maxY - 10),
      endRadius: rect.width * 0.72
    )
  }

  ctx.restoreGState()

  // Crisp Liquid Glass prismatic border highlight
  ctx.saveGState()
  ctx.addPath(cardPath)
  ctx.setLineWidth(isFront ? 4.2 : 3.2)
  ctx.replacePathWithStrokedPath()
  ctx.clip()
  drawLinearGradient(
    ctx,
    colors: isFront
      ? [rgba(1, 1, 1, 0.98), rgba(0.78, 0.96, 1.0, 0.52), rgba(0.58, 0.96, 1.0, 0.82)]
      : [rgba(0.92, 0.98, 1.0, 0.64), rgba(0.62, 0.90, 1.0, 0.26), rgba(0.45, 0.86, 1.0, 0.38)],
    locations: [0.0, 0.52, 1.0],
    start: CGPoint(x: rect.midX, y: rect.minY),
    end: CGPoint(x: rect.midX, y: rect.maxY)
  )
  ctx.restoreGState()
}

func renderIcon() -> CGImage {
  let center = CGPoint(x: 512, y: 512)
  let outerR: CGFloat = 306
  let innerR: CGFloat = 224

  // Step 1: Render aperture backdrop + back card into a dedicated layer so front card can optically frost-blur it
  let apertureCtx = make16BitContext(width: 1024, height: 1024)
  apertureCtx.addEllipse(in: CGRect(x: center.x - innerR, y: center.y - innerR, width: innerR * 2, height: innerR * 2))
  apertureCtx.clip()

  drawDeepGlassAperture(apertureCtx, center: center, innerR: innerR)

  // Back landscape preview card (balanced upper-left)
  let backRect = CGRect(x: center.x - 152, y: center.y - 110, width: 204, height: 148)
  drawGlassCardSurface(apertureCtx, rect: backRect, radius: 28, isFront: false, backdropBlur: nil)

  // Snapshot and optically blur backdrop for authentic Liquid Glass frosting behind front card
  let preFrontBackdrop = apertureCtx.makeImage()!
  let frostedBackdrop = blurImage(preFrontBackdrop, radius: 11.0)

  // Front hero landscape preview card (balanced lower-right)
  let frontRect = CGRect(x: center.x - 52, y: center.y - 40, width: 208, height: 150)
  drawGlassCardSurface(apertureCtx, rect: frontRect, radius: 30, isFront: true, backdropBlur: frostedBackdrop)

  // Domed Liquid Glass specular crescent & lower caustic arc
  drawLiquidGlassDomeOverlay(apertureCtx, center: center, innerR: innerR)

  let apertureImage = apertureCtx.makeImage()!

  // Step 2: Assemble full 1024x1024 icon in 16-bit precision
  let ctx = make16BitContext(width: 1024, height: 1024)
  drawObsidianHull(ctx)
  drawBezelOuterShadow(ctx, center: center, outerR: outerR)
  drawFlippedImage(ctx, apertureImage, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
  drawPortholeBezel(ctx, center: center, outerR: outerR, innerR: innerR)

  // Down-convert cleanly to 8-bit sRGB PNG output
  let raw16 = ctx.makeImage()!
  let out8 = make8BitContext(width: 1024, height: 1024)
  drawFlippedImage(out8, raw16, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
  return out8.makeImage()!
}

func downsample(_ image: CGImage, to size: Int) -> CGImage {
  if image.width == size && image.height == size { return image }
  let ctx = make8BitContext(width: size, height: size)
  ctx.interpolationQuality = .high
  drawFlippedImage(ctx, image, in: CGRect(x: 0, y: 0, width: size, height: size))
  return ctx.makeImage()!
}

func savePNG(_ image: CGImage, to url: URL) throws {
  let rep = NSBitmapImageRep(cgImage: image)
  let data = rep.representation(using: .png, properties: [:])!
  try data.write(to: url)
}

guard CommandLine.arguments.count > 1 else {
  fputs("Usage: make-icon.swift <output.iconset>\n", stderr)
  exit(1)
}

let outDir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let specs: [(Int, String)] = [
  (16, "icon_16x16.png"),
  (32, "icon_16x16@2x.png"),
  (32, "icon_32x32.png"),
  (64, "icon_32x32@2x.png"),
  (128, "icon_128x128.png"),
  (256, "icon_128x128@2x.png"),
  (256, "icon_256x256.png"),
  (512, "icon_256x256@2x.png"),
  (512, "icon_512x512.png"),
  (1024, "icon_512x512@2x.png"),
]

let master = renderIcon()
for (size, name) in specs {
  try savePNG(downsample(master, to: size), to: outDir.appendingPathComponent(name))
}
