import SwiftUI

struct DayDotView: View {
    let day: DaySummary
    let viewMode: HistoryViewMode
    let selected: Bool

    private var baseColor: Color {
        switch day.dotLevel {
        case .empty:  return Color(red: 235 / 255, green: 235 / 255, blue: 235 / 255)
        case .light:  return Color(red: 192 / 255, green: 192 / 255, blue: 192 / 255)
        case .medium: return Color(red: 119 / 255, green: 119 / 255, blue: 119 / 255)
        case .dense:  return Color(red: 25 / 255, green: 25 / 255, blue: 25 / 255)
        }
    }

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.isDateInToday(day.date)
        let future = day.date > Date()
        let mini = viewMode == .year
        let shape = RoundedRectangle(cornerRadius: mini ? 5 : 11, style: .continuous)
        shape
            .fill(future ? Color.clear : baseColor)
            // Map the shared density ramp onto the dark Timeline surface.
            .colorInvert()
            .brightness(0.08)
            .overlay {
                if future { shape.strokeBorder(.white.opacity(0.13)) }
                if !mini && (today || selected) {
                    Text(day.date, format: .dateTime.day())
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(day.dotLevel.rawValue >= DotLevel.medium.rawValue ? .black : .white)
                }
            }
            .overlay {
                if selected {
                    shape.inset(by: -2).stroke(.white, lineWidth: 1.5)
                } else if today && mini {
                    shape.strokeBorder(.orange, lineWidth: 2)
                }
            }
            .shadow(color: !mini && day.dotLevel == .dense ? .white.opacity(0.17) : .clear, radius: 5)
            .padding(mini ? 2 : 3)
            .frame(height: mini ? 18 : 44)
            .contentShape(Rectangle())
    }
}
