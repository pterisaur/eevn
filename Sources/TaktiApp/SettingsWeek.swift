import PaceCore
import SwiftUI

/// "Week starts on": a popup of the seven day names, Sunday first.
struct WeekStartPopup: View {
    let day: Int
    let set: (Int) -> Void

    var body: some View {
        Picker("Week starts on", selection: Binding(get: { day }, set: { if $0 != day { set($0) } })) {
            ForEach(1...7, id: \.self) { d in Text(Weekdays.name(d)).tag(d) }
        }
        .labelsHidden()
        .fixedSize()
    }
}

/// "Regular days off": seven 26 by 24 pt day toggles, S M T W T F S. A day off is filled in
/// the selection indigo with white text; a workday is a bordered button. The seventh day off
/// is refused (a week needs at least one workday), as on the command line.
struct DayToggles: View {
    let off: Set<Int>
    let set: ([Int]) -> Void
    @Environment(\.colorScheme) private var scheme
    static let letters = ["S", "M", "T", "W", "T", "F", "S"]

    var body: some View {
        let dark = scheme == .dark
        HStack(spacing: 4) {
            ForEach(1...7, id: \.self) { d in
                let on = off.contains(d)
                let last = !on && off.count >= 6
                Button {
                    var next = off
                    if on { next.remove(d) } else { next.insert(d) }
                    if let days = try? Weekdays.parseList(next.isEmpty ? "none" : next.map(String.init).joined(separator: ",")) { set(days) }
                } label: {
                    Text(Self.letters[d - 1])
                        .font(.system(size: 13))
                        .foregroundStyle(on ? Color.white : Color.primary)
                        .frame(width: 26, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6).fill(on ? Selection.fill(dark: dark) : Color(hex: dark ? 0x3A3A3A : 0xFFFFFF)))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Color.clear : Color(hex: dark ? 0x4A4A4A : 0xD0D0D0), lineWidth: 0.5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(last)
                .help(last ? "At least one day each week has to be a workday." : "")
                .accessibilityLabel(Weekdays.name(d))
                .accessibilityValue(on ? "day off" : "workday")
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
    }
}
