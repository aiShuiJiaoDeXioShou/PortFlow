import AppKit
import SwiftUI

struct PortIcon: View {
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 187, style: .continuous)
        .fill(
          LinearGradient(
            colors: [
              Color(red: 0.2, green: 0.83, blue: 1), .blue,
              Color(red: 0.12, green: 0.23, blue: 0.84),
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 187, style: .continuous).strokeBorder(
            .white.opacity(0.28), lineWidth: 8)
        )
        .shadow(color: .black.opacity(0.22), radius: 22, y: 15)
      Image(systemName: "cloud.fill").resizable().scaledToFit().foregroundStyle(.white.gradient)
        .frame(width: 646).shadow(color: .indigo.opacity(0.3), radius: 20, y: 16).offset(y: -17)
      Image(systemName: "arrow.left.arrow.right").font(
        .system(size: 225, weight: .heavy, design: .rounded)
      )
      .foregroundStyle(Color.blue.gradient).offset(y: 38)
    }.frame(width: 824, height: 824).frame(width: 1024, height: 1024)
  }
}
@main struct ExportIcon {
  @MainActor static func main() throws {
    _ = NSApplication.shared
    for base in [16, 32, 128, 256, 512] {
      for scale in [1, 2] {
        let renderer = ImageRenderer(content: PortIcon())
        renderer.scale = Double(base * scale) / 1024
        let rep = NSBitmapImageRep(cgImage: renderer.cgImage!)
        let file = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(
          to: URL(fileURLWithPath: ".build/PortFlow.iconset/" + file))
      }
    }
  }
}
