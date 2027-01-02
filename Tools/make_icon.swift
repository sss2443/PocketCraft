import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// 纯代码画的图标：16x16 像素方块，纯色填充，没有渐变、没有光效、没有描边。
// 用法：swift Tools/make_icon.swift <输出 png 路径>

let side = 1024
let cells = 16
let cell = side / cells

let background: (CGFloat, CGFloat, CGFloat) = (0.078, 0.094, 0.118)

// 每个字符一格，14x14 的方块居中，四周留 1 格底色
let art: [String] = [
    "................",
    ".baabbaabbaabb..",
    ".abbaabbaabbaab.",
    ".bbabbbaabbbaab.",
    ".abbaabbabbaabb.",
    ".baabbaabbaabba.",
    "..eedeeedeedeedd",
    "..deededeeddeede",
    "..edeeedeedeedee",
    "..efeeefeefefeef",
    "..deedeedeedeeed",
    "..edeedeedeedeed",
    "..feededeededeef",
    "..deeddeedeeddee",
    "..edeedeedeedeee",
    "................"
]

func color(for unit: Character) -> (CGFloat, CGFloat, CGFloat) {
    switch unit {
    case "a": return (0.42, 0.70, 0.30)
    case "b": return (0.33, 0.58, 0.24)
    case "d": return (0.55, 0.38, 0.22)
    case "e": return (0.45, 0.30, 0.17)
    case "f": return (0.35, 0.23, 0.13)
    default: return background
    }
}

guard let space = CGColorSpace(name: CGColorSpace.sRGB) else {
    FileHandle.standardError.write(Data("sRGB color space unavailable\n".utf8))
    exit(1)
}

guard let context = CGContext(
    data: nil,
    width: side,
    height: side,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: space,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    FileHandle.standardError.write(Data("CGContext creation failed\n".utf8))
    exit(1)
}

context.setFillColor(CGColor(srgbRed: background.0, green: background.1, blue: background.2, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: side, height: side))

for (row, line) in art.enumerated() {
    let characters = Array(line)
    for column in 0..<min(characters.count, cells) {
        let unit = characters[column]
        if unit == "." { continue }
        let rgb = color(for: unit)
        context.setFillColor(CGColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1))
        let y = side - (row + 1) * cell
        context.fill(CGRect(x: column * cell, y: y, width: cell, height: cell))
    }
}

guard let image = context.makeImage() else {
    FileHandle.standardError.write(Data("makeImage failed\n".utf8))
    exit(1)
}

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"
let url = URL(fileURLWithPath: output)

guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    FileHandle.standardError.write(Data("cannot create \(output)\n".utf8))
    exit(1)
}
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else {
    FileHandle.standardError.write(Data("cannot write \(output)\n".utf8))
    exit(1)
}
print("wrote \(output)")
