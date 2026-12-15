import SwiftUI

struct DailyPreferences: View {
    @AppStorage("quickies_daily_disabled") private var disabled = ""
    private let sections = ["Weather", "Audio briefing", "Around you", "Market snapshot", "Public holiday",
                            "Today in history", "Word of the day", "Daily motivation"]

    var body: some View {
        DisclosureGroup("Quickies Daily") {
            ForEach(sections, id: \.self) { name in
                Toggle(name, isOn: Binding(
                    get: { !disabled.split(separator: "|").contains(Substring(name)) },
                    set: { visible in
                        var hidden = Set(disabled.split(separator: "|").map(String.init))
                        if visible { hidden.remove(name) } else { hidden.insert(name) }
                        disabled = hidden.sorted().joined(separator: "|")
                    }
                ))
            }
        }
    }
}
