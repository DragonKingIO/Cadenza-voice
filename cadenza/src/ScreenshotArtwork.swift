import AppKit

/// Original toolbar silhouettes at 32 design points. The small bitmap cache is shared
/// by all capture panels, pinned images and result windows.
enum ScreenshotArtwork {
    private static var cache: [String: NSImage] = [:]
    static func image(_ name: String, skin: PlushSkin) -> NSImage {
        let key = skin.rawValue + "/" + name
        if let icon = cache[key] { return icon }
        guard let painter = FeltGlyph(skin), let icon = painter.render(name) else { return ScreenshotIcon.image(name) }
        cache[key] = icon
        return icon
    }
}

private struct FeltGlyph {
    let ctx: CGContext
    let dark, thread, light, trim: NSColor
    let cream = PlushSkin.rgb(0xFFF9E9), berry = PlushSkin.rgb(0xE77178)
    let honey = PlushSkin.rgb(0xF7B34D)

    init?(_ skin: PlushSkin) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let bitmap = CGContext(data: nil, width: 96, height: 96, bitsPerComponent: 8, bytesPerRow: 384,
                                     space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx = bitmap
        ctx.translateBy(x: 0, y: 96); ctx.scaleBy(x: 3, y: -3)
        thread = PlushSkin.rgb(skin.palette.thread)
        dark = PlushSkin.rgb(skin.palette.ink).blended(withFraction: 0.44, of: .black) ?? .black
        light = PlushSkin.rgb(skin.palette.soft)
        trim = PlushSkin.rgb(skin.palette.trim)
    }

    func shape(_ path: CGPath, _ color: NSColor, rim: CGFloat = 1.6) {
        ctx.saveGState()
        if rim > 0 {
            ctx.setLineJoin(.round)
            ctx.setLineWidth(rim)
            ctx.translateBy(x: 0, y: 0.75)
            ctx.setStrokeColor(dark.cgColor); ctx.addPath(path); ctx.strokePath()
            ctx.translateBy(x: 0, y: -0.75)
            ctx.setStrokeColor(dark.cgColor); ctx.addPath(path); ctx.strokePath()
        }
        ctx.addPath(path); ctx.clip()
        let box = path.boundingBoxOfPath
        let top = color.blended(withFraction: 0.48, of: .white) ?? color
        let base = color.blended(withFraction: 0.28, of: dark) ?? color
        let tones = [top.cgColor, color.cgColor, base.cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: tones, locations: [0,0.43,1]) {
            ctx.drawLinearGradient(gradient, start: CGPoint(x: box.midX, y: box.minY), end: CGPoint(x: box.midX, y: box.maxY), options: [])
        }
        ctx.restoreGState()
    }
    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: NSColor, _ rim: CGFloat = 1.6) {
        shape(CGPath(roundedRect: CGRect(x: x,y: y,width: w,height: h), cornerWidth: r, cornerHeight: r, transform: nil), color, rim: rim)
    }
    func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: NSColor, _ rim: CGFloat = 1.6) {
        shape(CGPath(ellipseIn: CGRect(x:x,y:y,width:w,height:h), transform: nil), color, rim: rim)
    }
    func path(_ points: [CGFloat]) -> CGMutablePath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: points[0],y: points[1]))
        for i in stride(from: 2, to: points.count, by: 2) { p.addLine(to: CGPoint(x: points[i], y: points[i+1])) }
        return p
    }
    func cord(_ p: CGPath, _ width: CGFloat, _ color: NSColor, _ rim: CGFloat = 1.35) {
        shape(p.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1), color, rim: rim)
    }
    func line(_ points: [CGFloat], _ width: CGFloat, _ color: NSColor, _ rim: CGFloat = 1.35) {
        cord(path(points), width, color, rim)
    }
    func face(_ x: CGFloat, _ y: CGFloat) {
        for offset in [-3.8,3.8] as [CGFloat] { oval(x+offset-1.25,y-1.6,2.5,3.2,dark,0) }
        let mouth = path([x-1.6,y+1.6])
        mouth.addQuadCurve(to: CGPoint(x:x+1.6,y:y+1.6),control: CGPoint(x:x,y:y+4))
        cord(mouth,1.45,dark,0)
    }
    func render(_ name: String) -> NSImage? {
        switch name {
        case "frame","outline":
            let p = CGPath(roundedRect: CGRect(x:4,y:6,width:24,height:19), cornerWidth:3.5,cornerHeight:3.5,transform:nil)
            cord(p,4.3,light)
        case "ring": cord(CGPath(ellipseIn: CGRect(x:4,y:6,width:24,height:19),transform:nil),4.4,light)
        case "swoosh":
            line([6,25,25,6],5,thread); line([12,6,25,6,25,19],5,light)
        case "marker","highlight","eraser":
            if name == "highlight" { rect(3,24,26,4,2,honey,1) }
            ctx.saveGState(); ctx.translateBy(x:16,y:15); ctx.rotate(by:.pi/4)
            if name == "eraser" {
                rect(-8,-12,16,24,4,berry);rect(-8,-1,16,12,3,cream)
                line([-4,-8,3,-8],1.6,trim,0)
            } else if name == "marker" {
                shape(path([-5,6,0,15,5,6,-5,6]),cream)
                rect(-5,-13,10,20,3,thread);rect(-5,-14,10,5,2,berry,1)
                line([-2,-7,-2,4],1.8,trim,0);oval(-1.5,11,3,3,dark,0)
            } else {
                rect(-4,6,8,6,1,honey);rect(-7,-13,14,21,3,honey)
                rect(-7,-1,14,5,1,cream,1);line([-3,-9,-3,-5],2,cream,0)
            }
            ctx.restoreGState()
        case "blocks":
            for i in 0..<9 {
                rect(3+CGFloat(i%3)*9,3+CGFloat(i/3)*9,7.7,7.7,2,[thread,trim,light,light,thread,cream,trim,light,thread][i],1)
            }
        case "blur":
            let p = path([16,2])
            p.addCurve(to:CGPoint(x:27,y:18),control1:CGPoint(x:19,y:5),control2:CGPoint(x:27,y:13))
            p.addCurve(to:CGPoint(x:5,y:18),control1:CGPoint(x:27,y:32),control2:CGPoint(x:5,y:32))
            p.addCurve(to:CGPoint(x:16,y:2),control1:CGPoint(x:5,y:13),control2:CGPoint(x:13,y:5))
            shape(p,light); oval(10,10,3,5,cream,0); face(16,20)
        case "type","textplain","textfilled","textoutline":
            if name == "textfilled" { rect(2,2,28,27,6,thread) }
            let c = name == "textfilled" || name == "textoutline" ? cream : light
            let w: CGFloat = name == "type" ? 5 : 4
            line([16,7,16,25],w,c)
            line([7,10,7,6,25,6,25,10],w,c)
            line([12,25,20,25],w,c)
        case "badge":
            oval(3,2,26,26,thread);line([12,12,16,9,16,22],3.6,cream,0);line([12,22,20,22],3.4,cream,0)
        case "scan":
            for _ in 0..<4 {
                line([4,10,4,4,10,4],3.8,light)
                ctx.translateBy(x:32,y:0);ctx.rotate(by:.pi/2)
            }
            rect(8,9,16,13,3,cream,1);line([11,13,21,13],2.2,dark,0);line([11,18,18,18],2.2,dark,0)
        case "translate":
            rect(2,3,18,20,5,thread);rect(13,11,17,18,5,cream)
            line([5.5,9,15,9],2.1,cream,0);line([10,6.5,10,9],2,cream,0)
            line([13,9,10,14,6,17],2.1,cream,0);line([7,11,10,14,13,17],2.1,cream,0)
            line([17,25,21.5,15,26,25],2.6,dark,0);line([19,22,24,22],2,dark,0)
        case "rewind","forward","rotate":
            if name != "rewind" { ctx.translateBy(x:32,y:0);ctx.scaleBy(x:-1,y:1) }
            let p=path([6,11,17,11])
            p.addCurve(to:CGPoint(x: name == "rotate" ? 7:21,y:25),control1:CGPoint(x:30,y:11),control2:CGPoint(x:30,y:name == "rotate" ? 33:25))
            cord(p,4.5,light);line([11,4,4,11,11,18],4.5,thread)
        case "tray":
            rect(3,18,26,10,3,thread);line([9,24,23,24],2,cream,0)
            line([16,4,16,18],4.8,light);line([9,12,16,19,23,12],4.8,light)
        case "float":
            rect(3,9,23,19,4,cream);face(13,19)
            ctx.translateBy(x:21,y:10);ctx.rotate(by:.pi/4)
            line([0,1,0,11],2.9,dark,0);rect(-4,-6,8,11,2,berry);rect(-8,2,16,4,2,berry);rect(-6,-8,12,4,2,berry)
        case "clip","copytext":
            rect(3,3,18,21,4,light);rect(10,8,19,21,4,cream)
            if name == "clip" { face(19.5,18) }
            else { for i in [14,19,24] as [CGFloat] { line([14,i,i == 24 ? 21:25,i],2.3,dark,0) } }
        case "close":
            oval(3,2,26,26,berry);line([11,10,21,20],3.7,cream,0);line([11,20,21,10],3.7,cream,0)
        case "trash":
            rect(7,8,18,20,4,berry);rect(12,3,8,5,2,light);rect(4,6,24,5,2,berry)
            for x in [13,19] as [CGFloat] {line([x,15,x,23],2.3,cream,0)}
        case "qr":
            for (x,y) in [(3,3),(18,3),(3,18)] as [(CGFloat,CGFloat)] {
                rect(x,y,11,11,2,light);rect(x+3,y+3,5,5,1,dark,0)
            }
            rect(18,18,5,5,1,thread);rect(25,24,4,5,1,thread)
        case "selecttext":
            rect(2,7,28,17,4,light);line([16,4,16,27],3,cream);line([11,4,21,4],3,cream);line([11,27,21,27],3,cream)
        case "openwindow":
            rect(3,5,26,21,4,cream);rect(3,5,26,7,2,thread,1);oval(6,7,3,3,cream,0);oval(11,7,3,3,honey,0);face(16,18)
        case "back": line([20,5,9,15.5,20,26],5.5,light)
        case "link":
            line([11,5,5,5,5,26,26,26,26,20],3.5,light)
            line([14,17,27,4],3.7,thread);line([17,4,27,4,27,14],3.7,thread)
        case "opacity":
            oval(3,2,26,26,cream)
            ctx.clip(to: CGRect(x:16,y:0,width:16,height:32));oval(3,2,26,26,thread)
        case "ghost":
            let p=path([4,26,4,14])
            p.addCurve(to:CGPoint(x:28,y:14),control1:CGPoint(x:4,y:-2),control2:CGPoint(x:28,y:-2))
            for (x,y) in [(28,26),(22,23),(16,28),(10,23),(4,26)] {p.addLine(to:CGPoint(x:x,y:y))}
            shape(p,cream);face(16,14);oval(7,16,3,2,berry,0);oval(22,16,3,2,berry,0)
        case "hide","show":
            oval(2,7,28,17,cream);oval(10,9.5,12,12,thread);oval(14,11,4,4,cream,0)
            if name=="hide" { line([5,4,27,27],3.6,berry) }
        case "zoomin","zoomout":
            line([20,20,28,28],5,thread);oval(3,2,21,21,light);line([8,12,19,12],3,cream,0)
            if name=="zoomin" {line([13.5,7,13.5,17],3,cream,0)}
        case "solid":rect(3,5,26,21,5,thread)
        case "arrow0","arrow1","arrow2":
            line([4,16,28,16],3.5,light)
            if name != "arrow0" {line([21,9,28,16,21,23],3.5,thread)}
            if name == "arrow2" {line([11,9,4,16,11,23],3.5,thread)}
        default: return nil
        }
        // Texture the fill only. Preserve the original silhouette and antialiased edges.
        guard let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var seed: UInt32 = 137
        for y in 2..<94 {
            for x in 2..<94 {
                let i = y*384+x*4
                seed = seed &* 1664525 &+ 1013904223
                let noise = Int(seed >> 24)
                let alpha = Int(pixels[i+3])
                guard alpha > 160 else { continue }
                let shift = (noise-125)/6
                for c in 0..<3 {
                    pixels[i+c] = UInt8(clamping: min(alpha, Int(pixels[i+c])+shift))
                }
            }
        }
        guard let image = ctx.makeImage() else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: 32, height: 32))
    }
}
