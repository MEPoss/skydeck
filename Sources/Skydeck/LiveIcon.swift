import SwiftUI

/// App icon; Calendar shows today and Clock shows the time when live icons are on.
struct IconView: View {
    let app: AppItem
    let size: CGFloat
    var live = true

    var body: some View {
        switch live ? Bundle(url: app.url)?.bundleIdentifier : nil {
        case "com.apple.iCal": TimelineView(.periodic(from: .now, by: 60)) { calendar($0.date) }
        case "com.apple.clock": TimelineView(.periodic(from: .now, by: 1)) { clock($0.date) }
        default:
            Image(nsImage: IconCache.icon(for: app))
                .resizable().interpolation(.high)
                .frame(width: size, height: size)
        }
    }

    private var tile: some View {
        RoundedRectangle(cornerRadius: size * 0.21)
            .fill(.white)
            .frame(width: size * 0.82, height: size * 0.82)
    }

    private func calendar(_ date: Date) -> some View {
        tile.overlay {
            VStack(spacing: -size * 0.03) {
                Text(date, format: .dateTime.weekday(.abbreviated))
                    .font(.system(size: size * 0.16, weight: .semibold))
                    .foregroundStyle(.red)
                Text(date, format: .dateTime.day())
                    .font(.system(size: size * 0.44))
                    .foregroundStyle(.black)
            }
        }
        .frame(width: size, height: size)
    }

    private func clock(_ date: Date) -> some View {
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        let seconds = Double(c.second ?? 0)
        let minutes = Double(c.minute ?? 0) + seconds / 60
        let hours = Double((c.hour ?? 0) % 12) + minutes / 60
        func hand(_ turn: Double, _ length: CGFloat, _ width: CGFloat, _ color: Color) -> some View {
            Capsule().fill(color)
                .frame(width: size * width, height: size * length)
                .offset(y: -size * length / 2)
                .rotationEffect(.degrees(turn * 360))
        }
        return ZStack {
            tile
            ForEach(0..<12, id: \.self) { i in
                Capsule().fill(.black.opacity(0.6))
                    .frame(width: size * 0.015, height: size * 0.06)
                    .offset(y: -size * 0.33)
                    .rotationEffect(.degrees(Double(i) * 30))
            }
            hand(hours / 12, 0.2, 0.045, .black)
            hand(minutes / 60, 0.3, 0.035, .black)
            hand(seconds / 60, 0.32, 0.012, .orange)
            Circle().fill(.orange).frame(width: size * 0.05, height: size * 0.05)
        }
        .frame(width: size, height: size)
    }
}
