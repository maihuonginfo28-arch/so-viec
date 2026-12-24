import EventKit
import Foundation
import UserNotifications
import VietParser

/// Nơi lưu duy nhất là Lời nhắc và Lịch của iPhone. App không giữ bản sao riêng,
/// nên việc và lịch hẹn vẫn còn, vẫn báo đúng giờ kể cả khi app bị xóa.
@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    enum Key {
        static let eventCalendar = "eventCalendarID"
        static let reminderList = "reminderListID"
        static let alertMinutes = "alertMinutes"
        static let briefOn = "briefOn"
        static let briefMinutes = "briefMinutes"
    }

    enum StoreError: LocalizedError {
        case noReminderAccess, noCalendarAccess, noList, noCalendar, missingDate

        var errorDescription: String? {
            switch self {
            case .noReminderAccess: return "Chưa có quyền dùng Lời nhắc. Mở Cài đặt > Ứng dụng > Sổ Việc để cho phép."
            case .noCalendarAccess: return "Chưa có quyền dùng Lịch. Mở Cài đặt > Ứng dụng > Sổ Việc để cho phép."
            case .noList: return "Chưa có danh sách lời nhắc nào. Hãy mở ứng dụng Lời nhắc và tạo một danh sách."
            case .noCalendar: return "Chưa có lịch nào ghi được. Hãy mở ứng dụng Lịch và tạo một lịch."
            case .missingDate: return "Lịch hẹn cần có ngày."
            }
        }
    }

    let ek = EKEventStore()
    private let defaults = UserDefaults.standard

    @Published private(set) var open: [EKReminder] = []
    @Published private(set) var doneToday: [EKReminder] = []
    @Published private(set) var events: [EKEvent] = []
    @Published private(set) var canReminders = false
    @Published private(set) var canCalendar = false
    @Published private(set) var loaded = false

    private init() {
        defaults.register(defaults: [Key.alertMinutes: 30, Key.briefMinutes: 7 * 60 + 30])
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: ek, queue: .main) { _ in
            Task { @MainActor in await Store.shared.reload() }
        }
    }

    // MARK: - Quyền và danh sách

    func requestAccess() async {
        canReminders = (try? await ek.requestFullAccessToReminders()) ?? false
        canCalendar = (try? await ek.requestFullAccessToEvents()) ?? false
        await reload()
    }

    var writableCalendars: [EKCalendar] {
        ek.calendars(for: .event).filter(\.allowsContentModifications)
            .sorted { ($0.source.title, $0.title) < ($1.source.title, $1.title) }
    }

    var reminderLists: [EKCalendar] {
        ek.calendars(for: .reminder).filter(\.allowsContentModifications)
            .sorted { ($0.source.title, $0.title) < ($1.source.title, $1.title) }
    }

    var eventCalendar: EKCalendar? {
        let saved = defaults.string(forKey: Key.eventCalendar)
        return writableCalendars.first { $0.calendarIdentifier == saved }
            ?? ek.defaultCalendarForNewEvents ?? writableCalendars.first
    }

    var reminderList: EKCalendar? {
        let saved = defaults.string(forKey: Key.reminderList)
        return reminderLists.first { $0.calendarIdentifier == saved }
            ?? ek.defaultCalendarForNewReminders() ?? reminderLists.first
    }

    // MARK: - Đọc

    func reload() async {
        if canReminders {
            open = await reminders(ek.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil))
                .sorted { ($0.dueDate ?? .distantFuture, $0.title ?? "") < ($1.dueDate ?? .distantFuture, $1.title ?? "") }
            let start = Calendar.current.startOfDay(for: Date())
            doneToday = await reminders(ek.predicateForCompletedReminders(
                withCompletionDateStarting: start, ending: start.addingDays(1), calendars: nil))
        }
        if canCalendar {
            let start = Calendar.current.startOfDay(for: Date())
            events = eventsBetween(start, start.addingDays(60))
        }
        loaded = true
    }

    private func reminders(_ predicate: NSPredicate) async -> [EKReminder] {
        await withCheckedContinuation { done in
            ek.fetchReminders(matching: predicate) { done.resume(returning: $0 ?? []) }
        }
    }

    func eventsBetween(_ start: Date, _ end: Date) -> [EKEvent] {
        guard canCalendar else { return [] }
        return ek.events(matching: ek.predicateForEvents(withStart: start, end: end, calendars: nil))
            .sorted { $0.startDate < $1.startDate }
    }

    func tasks(on day: Date) -> [EKReminder] {
        let cal = Calendar.current
        return open.filter { $0.dueDate.map { cal.isDate($0, inSameDayAs: day) } ?? false }
    }

    // MARK: - Ghi

    func save(_ item: ParsedItem) throws {
        switch item.kind {
        case .task: try saveReminder(item)
        case .appointment: try saveEvent(item)
        }
    }

    private func saveReminder(_ item: ParsedItem) throws {
        guard canReminders else { throw StoreError.noReminderAccess }
        guard let list = reminderList else { throw StoreError.noList }
        let r = EKReminder(eventStore: ek)
        r.title = item.title
        r.calendar = list
        if let date = item.date {
            let parts: Set<Calendar.Component> = item.hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day]
            var due = Calendar.current.dateComponents(parts, from: date)
            due.calendar = Calendar.current
            r.dueDateComponents = due
            if item.hasTime { r.addAlarm(EKAlarm(absoluteDate: date)) }
            if let rule = item.recurrence?.rule { r.addRecurrenceRule(rule) }
        }
        try ek.save(r, commit: true)
    }

    private func saveEvent(_ item: ParsedItem) throws {
        guard canCalendar else { throw StoreError.noCalendarAccess }
        guard let calendar = eventCalendar else { throw StoreError.noCalendar }
        guard let date = item.date else { throw StoreError.missingDate }
        let e = EKEvent(eventStore: ek)
        e.title = item.title
        e.calendar = calendar
        e.startDate = date
        if item.hasTime {
            e.endDate = date.addingTimeInterval(Double(item.durationMinutes ?? 60) * 60)
            e.addAlarm(EKAlarm(relativeOffset: -Double(defaults.integer(forKey: Key.alertMinutes)) * 60))
        } else {
            e.isAllDay = true
            e.endDate = date
            // Lịch cả ngày: báo lúc 8 giờ sáng hôm đó.
            e.addAlarm(EKAlarm(relativeOffset: 8 * 3600))
        }
        if let rule = item.recurrence?.rule { e.addRecurrenceRule(rule) }
        try ek.save(e, span: .thisEvent, commit: true)
    }

    func setDone(_ r: EKReminder, _ done: Bool) throws {
        r.isCompleted = done
        try ek.save(r, commit: true)
    }

    func delete(_ r: EKReminder) throws { try ek.remove(r, commit: true) }

    func delete(_ e: EKEvent) throws { try ek.remove(e, span: .thisEvent, commit: true) }

    /// Tìm việc theo tên vừa nói, bỏ qua dấu. Trả về nhiều kết quả khi chưa chắc là việc nào.
    func matches(for spoken: String) -> [EKReminder] {
        let wanted = spoken.foldedVietnamese
        let exact = open.filter { ($0.title ?? "").foldedVietnamese == wanted }
        if !exact.isEmpty { return exact }
        return open.filter {
            let t = ($0.title ?? "").foldedVietnamese
            return !t.isEmpty && (t.contains(wanted) || wanted.contains(t))
        }
    }

    // MARK: - Đọc lịch trong ngày

    func agenda(for day: Date) -> String {
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        let events = eventsBetween(start, start.addingDays(1))
        let tasks = tasks(on: day)
        let name = cal.isDateInToday(day) ? "Hôm nay" : cal.isDateInTomorrow(day) ? "Ngày mai" : day.dayText
        if events.isEmpty && tasks.isEmpty { return "\(name) chưa có việc hay lịch hẹn nào." }
        var lines = ["\(name) có \(events.count) lịch hẹn và \(tasks.count) việc."]
        lines += events.map { ($0.isAllDay ? "Cả ngày" : $0.startDate.timeText) + ": " + ($0.title ?? "") + "." }
        lines += tasks.map { r in
            let time = r.dueDateComponents?.hour != nil ? (r.dueDate?.timeText ?? "") + ": " : ""
            return time + (r.title ?? "") + "."
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Tin nhắc mỗi sáng

    /// Trả về false khi người dùng không cho phép thông báo.
    func updateMorningBrief() async -> Bool {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["brief"])
        guard defaults.bool(forKey: Key.briefOn) else { return true }
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return false }
        let content = UNMutableNotificationContent()
        content.title = "Xem việc hôm nay"
        content.body = "Mở Sổ Việc để xem checklist và lịch hẹn của ngày."
        content.sound = .default
        let minutes = defaults.integer(forKey: Key.briefMinutes)
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: DateComponents(hour: minutes / 60, minute: minutes % 60), repeats: true)
        do {
            try await center.add(UNNotificationRequest(identifier: "brief", content: content, trigger: trigger))
            return true
        } catch {
            return false
        }
    }
}

extension EKReminder {
    var dueDate: Date? { dueDateComponents.flatMap { Calendar.current.date(from: $0) } }
}

extension Recurrence {
    var rule: EKRecurrenceRule {
        switch self {
        case .daily: return EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil)
        case .weekly: return EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil)
        case .monthly: return EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, end: nil)
        case .weekdays:
            let days = [EKWeekday.monday, .tuesday, .wednesday, .thursday, .friday].map { EKRecurrenceDayOfWeek($0) }
            return EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, daysOfTheWeek: days, daysOfTheMonth: nil,
                                    monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil,
                                    setPositions: nil, end: nil)
        }
    }

    var label: String {
        switch self {
        case .daily: return "Mỗi ngày"
        case .weekdays: return "Thứ Hai đến thứ Sáu"
        case .weekly: return "Mỗi tuần"
        case .monthly: return "Mỗi tháng"
        }
    }
}

extension Date {
    private static let vi = Locale(identifier: "vi_VN")

    func addingDays(_ n: Int) -> Date { Calendar.current.date(byAdding: .day, value: n, to: self) ?? self }

    var timeText: String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: self)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// "Thứ Hai, 28/12"
    var dayText: String {
        let f = DateFormatter()
        f.locale = Self.vi
        f.dateFormat = "EEEE, d/M"
        let s = f.string(from: self)
        return s.prefix(1).uppercased() + s.dropFirst()
    }
}
