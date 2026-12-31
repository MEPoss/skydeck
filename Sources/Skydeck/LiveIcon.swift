import SwiftUI

/// App icon; Calendar shows today and Clock shows the time when live icons are on.
struct IconView: View {
    let app: AppItem
    let size: CGFloat
    var live = true
    @ObservedObject private var changes = IconChanges.shared

    var body: some View {
        switch live ? Bundle(url: app.url)?.bundleIdentifier : nil {
        case "com.apple.iCal": TimelineView(.periodic(from: .now, by: 60)) { CalendarIcon(date: $0.date, size: size) }
        case "com.apple.clock": TimelineView(.periodic(from: .now, by: 1)) { ClockIcon(date: $0.date, size: size) }
        default:
            Image(nsImage: IconCache.icon(for: app))
                .resizable().interpolation(.high)
                .frame(width: size, height: size)
        }
    }
}

/// The white tile both icons sit on. Lengths here and below are fractions of a 1024 pt icon.
private struct Tile: View {
    let size: CGFloat
    var bottom = Color.white

    var body: some View {
        RoundedRectangle(cornerRadius: size * 200 / 1024, style: .continuous)
            .fill(LinearGradient(colors: [.white, bottom], startPoint: .top, endPoint: .bottom))
            .frame(width: size * 824 / 1024, height: size * 824 / 1024)
            .shadow(color: .black.opacity(0.3), radius: size * 10 / 1024, y: size * 8 / 1024)
    }
}

struct CalendarIcon: View {
    let date: Date
    let size: CGFloat

    var body: some View {
        let u = size / 1024
        ZStack {
            Tile(size: size)
            Text(date.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                .font(.system(size: 160 * u, weight: .bold))
                .tracking(3 * u)
                .foregroundStyle(Color(red: 1, green: 0.23, blue: 0.19))
                .offset(y: -271 * u)
            Text(date, format: .dateTime.day())
                .font(.system(size: 518 * u, weight: .light))
                .foregroundStyle(Color(white: 0.15))
                .offset(y: 58 * u)
        }
        .lineLimit(1)
        .fixedSize()
        .frame(width: size, height: size)
    }
}

struct ClockIcon: View {
    let date: Date
    let size: CGFloat

    var body: some View {
        Canvas { context, canvas in
            context.translateBy(x: canvas.width / 2, y: canvas.height / 2)
            context.scaleBy(x: size / 1024, y: size / 1024)
            face(context)
            hands(context)
        }
        .frame(width: size, height: size)
        .background(Tile(size: size, bottom: Color(white: 0.95)))
    }

    /// A round-ended line along a direction (0 is up, in turns), from one radius to another.
    private func line(_ context: GraphicsContext, _ turn: Double, _ from: Double, _ to: Double,
                      _ width: Double, _ color: Color) {
        let x = sin(turn * 2 * .pi), y = -cos(turn * 2 * .pi)
        var path = Path()
        path.move(to: CGPoint(x: x * from, y: y * from))
        path.addLine(to: CGPoint(x: x * to, y: y * to))
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    private func dot(_ context: GraphicsContext, _ radius: Double, _ color: Color) {
        context.fill(Path(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius)),
                     with: .color(color))
    }

    private func face(_ context: GraphicsContext) {
        let gray = Color(white: 0.31)
        for i in 0..<60 {
            let turn = Double(i) / 60, a = turn * 2 * .pi, n = 4.72
            // The marks end on a rounded square that follows the tile.
            let edge = 382 / pow(pow(abs(sin(a)), n) + pow(abs(cos(a)), n), 1 / n)
            if i % 5 == 0 { line(context, turn, 309, edge, 13, gray) }
            else { line(context, turn, edge - 48, edge, 10, Color(white: 0.79)) }
        }
        for (text, x, y) in [("12", 0.0, -235.0), ("3", 246, 0), ("6", 0, 232), ("9", -246, 0)] {
            context.draw(Text(text).font(.system(size: 119, weight: .medium, design: .rounded)).foregroundStyle(gray),
                         at: CGPoint(x: x, y: y - 3))
        }
    }

    private func hands(_ context: GraphicsContext) {
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        let seconds = Double(c.second ?? 0)
        let minutes = Double(c.minute ?? 0) + seconds / 60
        let hours = Double((c.hour ?? 0) % 12) + minutes / 60
        let black = Color(white: 0.05), orange = Color(red: 1, green: 0.58, blue: 0)
        var shaded = context
        shaded.addFilter(.shadow(color: .black.opacity(0.18), radius: 14, y: 12))
        shaded.drawLayer { layer in
            for (turn, length) in [(hours / 12, 204.0), (minutes / 60, 322)] {
                line(layer, turn, 0, 80, 18, black)
                line(layer, turn, 70, length, 37, black)
            }
            dot(layer, 27, black)
        }
        line(context, seconds / 60, -50, 332, 17, orange)
        dot(context, 17, orange)
        dot(context, 8, Color(white: 0.92))
    }
}
