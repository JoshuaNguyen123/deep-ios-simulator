import Foundation
import XCTest
@testable import DeepCore

final class KeepingProgressTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    // A profile as it ships: a signed envelope, binary on both sides of the list.
    private func profile(expiring date: Date) throws -> Data {
        let list = try PropertyListSerialization.data(
            fromPropertyList: ["ExpirationDate": date, "Name": "Deep", "TeamIdentifier": ["TEAM"]],
            format: .xml, options: 0)
        return Data([0x30, 0x82, 0x0F, 0x1A, 0x06, 0x09]) + list + Data([0xA0, 0x82, 0x03, 0x00])
    }

    func testReadsTheExpiryFromAnEmbeddedProfile() throws {
        let expires = date(24, 15, 12)
        XCTAssertEqual(SigningProfile.expirationDate(in: try profile(expiring: expires)), expires)
    }

    func testAProfileWithoutADateOrNoProfileGivesNothing() throws {
        XCTAssertNil(SigningProfile.expirationDate(in: Data()))
        XCTAssertNil(SigningProfile.expirationDate(in: Data("not a profile".utf8)))
        let list = try PropertyListSerialization.data(fromPropertyList: ["Name": "Deep"], format: .xml, options: 0)
        XCTAssertNil(SigningProfile.expirationDate(in: list))
    }

    func testTodayMentionsRenewingOnlyInTheLastTwoDays() {
        let expires = date(24, 15)
        XCTAssertFalse(RenewalNotice.showsWarning(expires: expires, now: date(22, 14)))
        XCTAssertTrue(RenewalNotice.showsWarning(expires: expires, now: date(22, 15)))
        XCTAssertTrue(RenewalNotice.showsWarning(expires: expires, now: date(24, 14)))
        XCTAssertFalse(RenewalNotice.showsWarning(expires: expires, now: date(24, 16)))
    }

    func testTheReminderComesTheMorningBefore() {
        let expires = date(24, 15, 12)
        XCTAssertEqual(RenewalNotice.reminderDate(expires: expires, now: date(17, 15), calendar: calendar), date(23, 10))
    }

    func testALateInstallIsRemindedHoursBeforeOrNotAtAll() {
        let expires = date(24, 15)
        // The morning before has gone: three hours before the end instead.
        XCTAssertEqual(RenewalNotice.reminderDate(expires: expires, now: date(23, 11), calendar: calendar), date(24, 12))
        // Under three hours left: nothing to schedule.
        XCTAssertNil(RenewalNotice.reminderDate(expires: expires, now: date(24, 13), calendar: calendar))
    }

    func testAnEarlyMorningExpiryIsStillRemindedTheDayBefore() {
        let expires = date(24, 7)
        XCTAssertEqual(RenewalNotice.reminderDate(expires: expires, now: date(20, 9), calendar: calendar), date(23, 10))
    }

    func testBackupsAreNamedByDay() {
        let zone = TimeZone(identifier: "America/Los_Angeles")!
        XCTAssertEqual(AutoBackupPlan.fileName(on: date(17, 23, 30), zone: zone), "Deep-Backup-2026-12-17.json")
    }

    func testOnlyTheNewestFourteenAutomaticBackupsAreKept() {
        let days = (1...20).map { String(format: "Deep-Backup-2026-11-%02d.json", $0) }
        let others = ["Deep-Journal-2026-11-01.json", "Deep-Backup-2026-11-01 copy.json", "notes.txt",
                      ".Deep-Backup-2026-10-01.json.icloud", "Deep-Backup-latest.json"]
        let expired = AutoBackupPlan.expired((days + others).shuffled())
        XCTAssertEqual(Set(expired), Set(days.prefix(6)))
        XCTAssertTrue(AutoBackupPlan.expired(Array(days.suffix(14))).isEmpty)
    }

    func testAnEmptyJournalIsNeverBackedUpOverAGoodCopy() {
        var journal = Journal()
        XCTAssertFalse(AutoBackupPlan.worthSaving(journal))
        journal.addTask(title: "Read", minutes: 25, steps: [], now: date(17, 9))
        XCTAssertTrue(AutoBackupPlan.worthSaving(journal))
    }

    func testABackupIsAJournalRestoreAccepts() throws {
        var journal = Journal()
        journal.addTask(title: "Essay", minutes: 45, steps: ["Outline"], now: date(17, 9))
        let data = try JournalExportFormat.journal.data(from: journal, at: date(17, 10))
        let review = try JournalRecovery(data, current: Journal())
        XCTAssertEqual(review.result.tasks.map(\.title), ["Essay"])
    }
}
