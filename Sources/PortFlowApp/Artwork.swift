import SwiftUI

let blue = Color(rgb: 0x087eff)
extension Color {
  init(rgb: Int) {
    self.init(
      .sRGB, red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }
}
func gradient(_ values: [Int], _ start: UnitPoint = .top, _ end: UnitPoint = .bottom)
  -> LinearGradient
{
  LinearGradient(colors: values.map { Color(rgb: $0) }, startPoint: start, endPoint: end)
}
func rect(_ r: CGFloat) -> RoundedRectangle {
  RoundedRectangle(cornerRadius: r, style: .continuous)
}
struct Waves: View {
  var body: some View {
    ZStack {
      gradient([0x81e4fd, 0x499bfe, 0x6366f6, 0x271a8b], .topLeading, .bottomTrailing)
      GeometryReader { g in
        let w = g.size.width
        let h = g.size.height
        Path { p in
          p.move(to: .init(x: 0, y: h * 0.05))
          p.addCurve(
            to: .init(x: w * 0.91, y: h), control1: .init(x: w * 0.6, y: h * 0.41),
            control2: .init(x: w * 0.32, y: h * 0.84))
          p.addLine(to: .init(x: 0, y: h))
          p.closeSubpath()
        }.fill(gradient([0xb9fbfd, 0x46bffc, 0x2255eb, 0x3228aa], .topLeading, .bottom))
        Path { p in
          p.move(to: .init(x: w * 0.14, y: h))
          p.addCurve(
            to: .init(x: w * 0.92, y: 0), control1: .init(x: w * 0.82, y: h * 0.97),
            control2: .init(x: w * 0.54, y: h * 0.08))
          p.addLine(to: .init(x: w, y: 0))
          p.addLine(to: .init(x: w, y: h))
          p.closeSubpath()
        }.fill(gradient([0xaff1ff, 0x4c99ff, 0x204af2, 0x190891], .topTrailing, .bottomLeading))
        Path { p in
          p.move(to: .init(x: w * 0.42, y: h))
          p.addCurve(
            to: .init(x: w, y: h * 0.1), control1: .init(x: w * 0.98, y: h * 0.67),
            control2: .init(x: w * 0.72, y: h * 0.43))
          p.addLine(to: .init(x: w, y: h))
          p.closeSubpath()
        }.fill(gradient([0x88f4ff, 0x3ca3ff, 0x2242d8], .topTrailing, .bottom))
        Path { p in
          p.move(to: .init(x: 0, y: h * 0.35))
          p.addCurve(
            to: .init(x: w * 0.65, y: h), control1: .init(x: w * 0.08, y: h * 0.96),
            control2: .init(x: w * 0.31, y: h * 0.72))
          p.addLine(to: .init(x: 0, y: h))
          p.closeSubpath()
        }.fill(gradient([0x7ee2ff, 0x358bff, 0x4c39da], .leading, .bottomTrailing))
      }
    }.clipped()
  }
}
struct Laptop: View {
  var body: some View {
    VStack(spacing: 0) {
      Waves().frame(width: 77, height: 48).clipShape(rect(3))
        .overlay(alignment: .top) { rect(1.5).fill(.black).frame(width: 12, height: 3) }
        .padding(2.6).padding(.bottom, 1.5).background(Color(rgb: 0x17171c), in: rect(5))
        .overlay(rect(5).strokeBorder(Color(rgb: 0x858b97), lineWidth: 0.85))
      UnevenRoundedRectangle(bottomLeadingRadius: 5, bottomTrailingRadius: 5)
        .fill(gradient([0xe6e9ef, 0xa7afbc, 0x656d7d])).frame(width: 100, height: 5)
        .overlay(alignment: .top) {
          Capsule().fill(.black.opacity(0.22)).frame(width: 16, height: 1.8)
        }
        .offset(y: -1)
    }.compositingGroup().shadow(color: .black.opacity(0.17), radius: 2, y: 2).frame(height: 70)
  }
}
struct RemoteCloud: View {
  var body: some View {
    Image(systemName: "cloud.fill")
      .resizable().scaledToFit()
      .foregroundStyle(
        gradient([0x8ae6ff, 0x3fafff, 0x0675fb, 0x385ce6], .topLeading, .bottomTrailing)
      )
      .frame(width: 85, height: 58)
      .overlay {
        Image(systemName: "cloud")
          .resizable().scaledToFit()
          .foregroundStyle(gradient([0xb4f2ff, 0x4594ff])).opacity(0.35)
          .frame(width: 85, height: 58)
      }
      .compositingGroup()
      .shadow(color: blue.opacity(0.19), radius: 4, y: 4)
      .frame(height: 70)
  }
}
