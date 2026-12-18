import Foundation

// Deep Personal is signed for free with an Apple Account, so iOS stops opening
// it seven days after each install. Reinstalling over it keeps the journal;
// deleting it does not. These pieces keep a journal safe through that cycle:
// knowing when the signature runs out, reminding in time, and a copy of the
// journal kept outside the app, where deleting Deep can't reach it.

/// The provisioning profile Xcode or a sideloading tool embeds in the app.
/// App Store builds carry none, so there is nothing to renew.
enum SigningProfile {
    /// The date in a profile (`embedded.mobileprovision`): a signed envelope
    /// around a property list. Only the list is read; the signature isn't
    /// needed to learn a date that the system enforces anyway.
    static func expirationDate(in data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex)
        else { return nil }
        let list = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let profile = try? PropertyListSerialization.propertyList(from: list, format: nil) as? [String: Any]
        else { return nil }
        return profile["ExpirationDate"] as? Date
    }
}

enum RenewalNotice {
    /// Today mentions renewing from two days before the signature runs out.
    static let warningWindow: TimeInterval = 2 * 86_400

    static func showsWarning(expires: Date, now: Date) -> Bool {
        expires > now && expires.timeIntervalSince(now) <= warningWindow
    }

    /// One reminder, at 10 in the morning the day before. When that has
    /// passed already, three hours before the end, so long as that is still
    /// at least a minute away. Nil when there is no time left to remind in.
    static func reminderDate(expires: Date, now: Date, calendar: Calendar = .current) -> Date? {
        if let dayBefore = calendar.date(byAdding: .day, value: -1, to: expires),
           let morning = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: dayBefore),
           morning > now, morning < expires {
            return morning
        }
        let late = expires.addingTimeInterval(-3 * 3_600)
        return late > now.addingTimeInterval(60) ? late : nil
    }
}

/// Automatic copies of the journal in a folder the user picked (iCloud Drive,
/// On My iPhone or another provider in Files). One file a day, replaced as
/// the day goes on, in the same format as Export my data → Full journal, so
/// Restore from file reads it. Only the newest `kept` days stay.
enum AutoBackupPlan {
    static let prefix = "Deep-Backup-"
    static let suffix = ".json"
    static let kept = 14

    static func fileName(on date: Date, zone: TimeZone = .current) -> String {
        prefix + Journal.dayKey(date, zone: zone) + suffix
    }

    /// The automatic backups to remove: all but the newest `kept`. Only
    /// names Deep writes are considered, so other files in the folder, and a
    /// copy the user renamed, are never touched.
    static func expired(_ names: [String]) -> [String] {
        let ours = names.filter(isAutomatic).sorted(by: >)
        return Array(ours.dropFirst(kept))
    }

    static func isAutomatic(_ name: String) -> Bool {
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return false }
        let day = name.dropFirst(prefix.count).dropLast(suffix.count)
        guard day.count == 10 else { return false }
        return day.enumerated().allSatisfy { index, character in
            index == 4 || index == 7 ? character == "-" : character.isASCII && character.isNumber
        }
    }

    /// Nothing worth keeping: a fresh install, or a journal just erased. A
    /// backup of it would replace the day's good copy with an empty one.
    static func worthSaving(_ journal: Journal) -> Bool {
        !journal.tasks.isEmpty || !journal.sessions.isEmpty
    }

    /// A journal with nothing in it yet, where bringing back a backup loses
    /// nothing: a new phone, a reinstall, or SideStore's copy of Deep.
    static func offersRestore(_ journal: Journal) -> Bool {
        journal.tasks.isEmpty && journal.sessions.isEmpty && journal.active == nil
    }

    /// The automatic backup a file in the folder stands for. iCloud Drive
    /// leaves a placeholder, `.<name>.icloud`, for a file it has moved off the
    /// iPhone until something reads it.
    static func backupName(_ fileName: String) -> String? {
        var name = fileName
        if name.hasPrefix("."), name.hasSuffix(".icloud") {
            name = String(name.dropFirst().dropLast(".icloud".count))
        }
        return isAutomatic(name) ? name : nil
    }

    /// The newest automatic backup among a folder's files. Names carry the
    /// day as YYYY-MM-DD, so the greatest name is the newest day.
    static func newest(_ fileNames: [String]) -> String? {
        fileNames.compactMap(backupName).max()
    }
}

/// A Deep Personal build published on GitHub. Each build of the personal
/// branch becomes a release tagged `personal-<build>`, and the installed app
/// carries the same number as its CFBundleVersion, so the two compare
/// directly. Installing a newer build is the same as renewing: over the app,
/// with the same Apple Account, and the journal stays.
struct PersonalRelease: Equatable {
    static let owner = "JoshuaNguyen123"
    static let repository = "deep-ios-simulator"
    static let tagPrefix = "personal-"
    /// GitHub's answer for the newest release. Asked only when the user taps
    /// Check for updates.
    static let latestURL = URL(string: "https://api.github.com/repos/\(owner)/\(repository)/releases/latest")!
    /// The page to open when the check can't be made.
    static let pageURL = URL(string: "https://github.com/\(owner)/\(repository)/releases/latest")!
    /// The SideStore source in the newest release. Added once in SideStore,
    /// it installs, refreshes and updates Deep from the iPhone itself.
    static let sourceURL = URL(string: "https://github.com/\(owner)/\(repository)/releases/latest/download/sidestore-source.json")!
    let build: Int
    let page: URL

    /// Reads GitHub's release JSON. Nil for anything that isn't a personal
    /// build: another tag, a draft or a prerelease.
    init?(json data: Data) {
        struct Release: Decodable {
            let tag_name: String
            let html_url: URL
            let draft: Bool?
            let prerelease: Bool?
        }
        guard let release = try? JSONDecoder().decode(Release.self, from: data),
              release.draft != true, release.prerelease != true,
              let build = Self.build(fromTag: release.tag_name) else { return nil }
        self.build = build
        page = release.html_url
    }

    static func build(fromTag tag: String) -> Int? {
        guard tag.hasPrefix(tagPrefix) else { return nil }
        let digits = tag.dropFirst(tagPrefix.count)
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(digits)
    }

    /// The build number in CFBundleVersion. Builds made outside the release
    /// workflow (Xcode, the simulator) carry 1.
    static func installedBuild(_ version: String?) -> Int? {
        guard let version, let number = Int(version), number > 0 else { return nil }
        return number
    }

    func isNewer(than installed: Int?) -> Bool {
        guard let installed else { return true }
        return build > installed
    }
}
