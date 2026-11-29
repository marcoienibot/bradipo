import BradipoCore
import Foundation

/// The UserDefaults keys that the app and its settings window share. `AppDelegate` registers a default for each
/// setting that starts out on, with a number, or with working hours. The others start out off or empty, like the
/// `false` that `@AppStorage` falls back to.
enum DefaultsKey {
    static let workSeconds = "workSeconds"
    static let breakSeconds = "breakSeconds"
    static let longBreaksEnabled = "longBreaksEnabled"
    static let longBreakSeconds = "longBreakSeconds"
    static let shortBreaksBeforeLongBreak = "shortBreaksBeforeLongBreak"
    static let showBreakBanner = "showBreakBanner"
    /// The phrases the banner can show for a kind of break, as typed: one on each line. Empty until some are
    /// typed, which leaves the banner saying which kind of break it is.
    static let shortBreakPhrases = "shortBreakPhrases"
    static let longBreakPhrases = "longBreakPhrases"
    static let showBreaksInScreenSharing = "showBreaksInScreenSharing"
    static let breakStartSound = "breakStartSoundEnabled"
    static let breakEndSound = "breakEndSoundEnabled"
    /// A sound's file name, rather than the name Settings shows. Empty until a sound is chosen, which leaves
    /// `BreakSound` playing its default.
    static let breakStartSoundName = "breakStartSoundName"
    static let breakEndSoundName = "breakEndSoundName"
    static let deferBreaksDuringMeetings = "pauseDuringMeetings"
    static let ignoredMeetingApps = "ignoredMeetingApps"
    static let workingHoursOnly = "workingHoursOnly"
    /// The raw value of `WorkingHours`.
    static let workingHours = "workingHours"
    /// The `Date` at which a timed pause ends. Absent while there's none, as it is while reminders are paused
    /// indefinitely, which a relaunch resumes.
    static let pauseEnd = "pauseEnd"
}

/// What the timer makes of a saved number, which a preference edited by hand can put out of range.
/// Settings shows the same value the timer runs with.
enum ScheduleLimits {
    /// A work interval or a break length in seconds, from 0:01 to 99:59.
    static func seconds(_ saved: Int) -> Int {
        min(5999, max(1, saved))
    }

    static func shortBreaks(_ saved: Int) -> Int {
        max(1, saved)
    }
}

extension UserDefaults {
    /// Moves working hours saved before each day had blocks of its own into the key that replaced the old ones, and
    /// removes those. Call it before registering the defaults, which would make the new key look saved.
    func migrateWorkingHours() {
        // The start and end in minutes after midnight, and the days as the raw value of `DaysOfWeek`.
        let keys = ["workingHoursStart", "workingHoursEnd", "workingDays"]
        guard object(forKey: DefaultsKey.workingHours) == nil,
              keys.contains(where: { object(forKey: $0) != nil }) else { return }
        let saved = keys.map { object(forKey: $0) == nil ? nil : integer(forKey: $0) }
        set(WorkingHours(migratingStart: saved[0], end: saved[1], days: saved[2]).rawValue,
            forKey: DefaultsKey.workingHours)
        keys.forEach(removeObject(forKey:))
    }
}
