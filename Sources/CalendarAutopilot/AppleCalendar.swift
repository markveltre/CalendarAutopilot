import EventKit
import Foundation

/// Apple Calendar (the Calendar app's calendars: iCloud, Google, Exchange… whatever is set up on this Mac).
enum AppleCalendar {
    static let store = EKEventStore()

    static var hasAccess: Bool {
        let s = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) { return s == .fullAccess }
        return s == .authorized
    }

    /// Asks once ("Calendar Autopilot would like full access to your Calendar"). Blocks until answered.
    static func requestAccess() -> Bool {
        if hasAccess { return true }
        let sem = DispatchSemaphore(value: 0)
        var granted = false
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents { ok, _ in granted = ok; sem.signal() }
        } else {
            store.requestAccess(to: .event) { ok, _ in granted = ok; sem.signal() }
        }
        sem.wait()
        if granted { store.reset() }
        return granted
    }

    struct Info { let id: String; let name: String; let account: String; let writable: Bool }

    static func calendars() -> [Info] {
        store.calendars(for: .event).map {
            Info(id: $0.calendarIdentifier, name: $0.title, account: $0.source.title, writable: $0.allowsContentModifications)
        }
    }

    static func create(calendarID: String, title: String, date: String, allDay: Bool, start: String, end: String,
                       location: String, notes: String, url: String) throws -> String {
        guard requestAccess() else { throw noAccess }
        guard let cal = store.calendar(withIdentifier: calendarID) else {
            throw CAError("That calendar wasn't found. Open Set Up Calendars… from the menu bar icon.")
        }
        let d = date.split(separator: "-").compactMap { Int($0) }
        guard d.count == 3 else { throw CAError("The date doesn't look right.") }
        func hm(_ s: String) -> (Int, Int) {
            let p = s.split(separator: ":").compactMap { Int($0) }
            return (p.first ?? 0, p.count > 1 ? p[1] : 0)
        }
        func make(_ h: Int, _ m: Int) throws -> Date {
            var c = DateComponents()
            c.year = d[0]; c.month = d[1]; c.day = d[2]; c.hour = h; c.minute = m
            guard let x = Calendar.current.date(from: c) else { throw CAError("The date doesn't look right.") }
            return x
        }
        let ev = EKEvent(eventStore: store)
        ev.calendar = cal
        ev.title = title
        ev.isAllDay = allDay
        if allDay {
            ev.startDate = try make(0, 0)
            ev.endDate = ev.startDate
        } else {
            let (sh, sm) = hm(start), (eh, em) = hm(end)
            ev.startDate = try make(sh, sm)
            ev.endDate = try make(eh, em)
        }
        if !location.isEmpty { ev.location = location }
        if !notes.isEmpty { ev.notes = notes }
        if !url.isEmpty, let u = URL(string: url) { ev.url = u }
        try store.save(ev, span: .thisEvent, commit: true)
        return ev.eventIdentifier ?? ""
    }

    static func delete(eventID: String) throws {
        guard requestAccess() else { throw noAccess }
        if let ev = store.event(withIdentifier: eventID) {
            try store.remove(ev, span: .thisEvent, commit: true)
        }
    }

    static let noAccess = CAError("Calendar Autopilot isn't allowed to use your calendars. Open System Settings → Privacy & Security → Calendars and set Calendar Autopilot to Full Access.")
}
