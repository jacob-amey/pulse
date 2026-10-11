import AppKit
let target=CommandLine.arguments[1]
let size=1024
let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
let bounds=NSRect(x:70,y:70,width:884,height:884)
let shape=NSBezierPath(roundedRect:bounds,xRadius:200,yRadius:200)
NSGradient(starting:NSColor(calibratedRed:0.08,green:0.22,blue:0.29,alpha:1),ending:NSColor(calibratedRed:0.015,green:0.055,blue:0.12,alpha:1))!.draw(in:shape,angle:-45)
let inset=NSBezierPath(roundedRect:bounds.insetBy(dx:14,dy:14),xRadius:188,yRadius:188);NSColor.white.withAlphaComponent(0.08).setStroke();inset.lineWidth=3;inset.stroke()
let pulse=NSBezierPath();pulse.move(to:NSPoint(x:180,y:500));pulse.line(to:NSPoint(x:327,y:500));pulse.line(to:NSPoint(x:400,y:660));pulse.line(to:NSPoint(x:503,y:305));pulse.line(to:NSPoint(x:595,y:755));pulse.line(to:NSPoint(x:681,y:500));pulse.line(to:NSPoint(x:846,y:500));pulse.lineWidth=44;pulse.lineCapStyle = .round;pulse.lineJoinStyle = .round
NSColor(calibratedRed:0.20,green:0.90,blue:0.79,alpha:1).setStroke();pulse.stroke()
NSGraphicsContext.restoreGraphicsState()
try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:target))
