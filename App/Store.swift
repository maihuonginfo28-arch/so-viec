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
        static let copyCalendar = "copyCalendarID"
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
        #if DEBUG
        // Chỉ dùng khi thử app: iPhone giả lập có sẵn đúng một lịch, nên tạo thêm lịch thứ hai.
        if canCalendar, ProcessInfo.processInfo.arguments.contains("thu-hai-lich"),
           !writableCalendars.contains(where: { $0.title == "Lịch thử" }), let main = eventCalendar {
            let second = EKCalendar(for: .event, eventStore: ek)
            second.title = "Lịch thử"
            second.source = main.source
            defaults.set(main.calendarIdentifier, forKey: Key.eventCalendar)
            do {
                try ek.saveCalendar(second, commit: true)
                defaults.set(second.calendarIdentifier, forKey: Key.copyCalendar)
            } catch { print("Không tạo được lịch thử: \(error)") }
        }
        if canCalendar, canReminders, ProcessInfo.processInfo.arguments.contains("thu-ngay-mau"),
           !defaults.bool(forKey: "daTaoNgayMau") {
            defaults.set(true, forKey: "daTaoNgayMau")
            let today = Calendar.current.startOfDay(for: Date())
            func at(_ hour: Double, _ days: Int = 0) -> Date { today.addingDays(days).addingTimeInterval(hour * 3600) }
            for item in [
                ParsedItem(kind: .task, title: "Gửi mẫu cho khách Đức", date: at(10, -1), hasTime: true),
                ParsedItem(kind: .task, title: "Kiểm hồ sơ EUDR", date: today),
                ParsedItem(kind: .task, title: "Gửi báo giá gỗ sồi", date: at(9), hasTime: true),
                ParsedItem(kind: .appointment, title: "Họp với xưởng", date: at(14), hasTime: true),
                ParsedItem(kind: .task, title: "Gọi khách Pháp", date: at(16.5), hasTime: true),
                ParsedItem(kind: .appointment, title: "Ăn tối với khách Bỉ", date: at(19), hasTime: true, durationMinutes: 120),
                ParsedItem(kind: .task, title: "Đặt vé đi Paris", date: at(9, 3), hasTime: true),
            ] {
                do { try save(item) } catch { print("Không tạo được ngày mẫu: \(error)") }
            }
        }
        #endif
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

    /// Lịch thứ hai để lưu kèm một bản sao, ví dụ iCloud là chính và Outlook là bản sao. Không chọn thì là nil.
    var copyCalendar: EKCalendar? {
        guard let saved = defaults.string(forKey: Key.copyCalendar), !saved.isEmpty,
              saved != eventCalendar?.calendarIdentifier else { return nil }
        return writableCalendars.first { $0.calendarIdentifier == saved }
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
        let all = ek.events(matching: ek.predicateForEvents(withStart: start, end: end, calendars: nil))
            .sorted { $0.startDate < $1.startDate }
        guard let main = eventCalendar?.calendarIdentifier, let copy = copyCalendar?.calendarIdentifier else { return all }
        // Lịch hẹn lưu ở hai nơi chỉ hiện một dòng.
        return all.filter { e in
            e.calendar?.calendarIdentifier != copy
                || !all.contains { $0.calendar?.calendarIdentifier == main && $0.isSameAppointment(as: e) }
        }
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
        do {
            try ek.save(event(item, on: date, in: calendar, alarm: true), span: .thisEvent, commit: false)
            // Bản sao không kèm báo giờ, để iPhone không báo hai lần.
            if let copyCalendar {
                try ek.save(event(item, on: date, in: copyCalendar, alarm: false), span: .thisEvent, commit: false)
            }
            try ek.commit()
        } catch {
            // Lưu được cả hai nơi hoặc không lưu gì, để bấm Lưu lại không bị trùng.
            ek.reset()
            throw error
        }
    }

    private func event(_ item: ParsedItem, on date: Date, in calendar: EKCalendar, alarm: Bool) -> EKEvent {
        let e = EKEvent(eventStore: ek)
        e.title = item.title
        e.calendar = calendar
        e.startDate = date
        if item.hasTime {
            e.endDate = date.addingTimeInterval(Double(item.durationMinutes ?? 60) * 60)
            if alarm { e.addAlarm(EKAlarm(relativeOffset: -Double(defaults.integer(forKey: Key.alertMinutes)) * 60)) }
        } else {
            e.isAllDay = true
            e.endDate = date
            // Lịch cả ngày: báo lúc 8 giờ sáng hôm đó.
            if alarm { e.addAlarm(EKAlarm(relativeOffset: 8 * 3600)) }
        }
        if let rule = item.recurrence?.rule { e.addRecurrenceRule(rule) }
        return e
    }

    func setDone(_ r: EKReminder, _ done: Bool) throws {
        r.isCompleted = done
        try ek.save(r, commit: true)
    }

    /// Dời việc sang ngày khác, giữ nguyên giờ. Trả về cách hoàn tác.
    func move(_ list: [EKReminder], to day: Date) throws -> () throws -> Void {
        let before = list.map { ($0, $0.dueDateComponents, $0.alarms) }
        try saveTogether(list) { r in
            guard let due = r.dueDate else { return setDue(r, day, hasTime: false) }
            let moved = due.moved(to: day)
            // Giờ cũ của hôm nay đã qua thì chỉ giữ ngày, vì báo giờ đó không kêu nữa.
            setDue(r, moved, hasTime: r.isTimed && moved > Date())
        }
        return { [weak self] in
            try self?.saveTogether(before.map(\.0)) { r in
                guard let old = before.first(where: { $0.0 === r }) else { return }
                r.dueDateComponents = old.1
                r.alarms = old.2
            }
        }
    }

    func update(_ r: EKReminder, title: String, date: Date?, hasTime: Bool) throws {
        try saveTogether([r]) { r in
            r.title = title
            // Chỉ sửa tên thì không đụng tới báo giờ.
            guard date != r.dueDate || (date != nil && hasTime != r.isTimed) else { return }
            setDue(r, date, hasTime: hasTime)
        }
    }

    private func setDue(_ r: EKReminder, _ date: Date?, hasTime: Bool) {
        for alarm in r.alarms ?? [] where alarm.absoluteDate != nil { r.removeAlarm(alarm) }
        guard let date else {
            r.dueDateComponents = nil
            return
        }
        let parts: Set<Calendar.Component> = hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day]
        var due = Calendar.current.dateComponents(parts, from: date)
        due.calendar = Calendar.current
        r.dueDateComponents = due
        if hasTime { r.addAlarm(EKAlarm(absoluteDate: date)) }
    }

    /// Lưu được hết hoặc không lưu gì.
    private func saveTogether(_ list: [EKReminder], change: (EKReminder) -> Void) throws {
        do {
            for r in list {
                change(r)
                try ek.save(r, commit: false)
            }
            try ek.commit()
        } catch {
            ek.reset()
            throw error
        }
    }

    /// Sửa cả bản sao ở lịch thứ hai, để hai nơi luôn giống nhau.
    func update(_ e: EKEvent, title: String, date: Date, hasTime: Bool, minutes: Int) throws {
        let copies = twins(of: e)
        let wasAllDay = e.isAllDay
        // Lịch cả ngày kéo dài nhiều ngày thì giữ nguyên số ngày.
        let days = wasAllDay ? Calendar.current.dateComponents([.day], from: e.startDate, to: e.endDate).day ?? 0 : 0
        let timeChanged = date != e.startDate || hasTime == wasAllDay
            || (hasTime && Int(e.endDate.timeIntervalSince(e.startDate) / 60) != minutes)
        do {
            for (index, item) in ([e] + copies).enumerated() {
                item.title = title
                if timeChanged {
                    item.isAllDay = !hasTime
                    item.startDate = date
                    item.endDate = hasTime ? date.addingTimeInterval(Double(minutes) * 60) : date.addingDays(days)
                }
                if index == 0, hasTime == wasAllDay {
                    let ahead = hasTime ? -Double(defaults.integer(forKey: Key.alertMinutes)) * 60 : 8 * 3600
                    item.alarms = [EKAlarm(relativeOffset: ahead)]
                }
                try ek.save(item, span: .thisEvent, commit: false)
            }
            try ek.commit()
        } catch {
            ek.reset()
            throw error
        }
    }

    private func twins(of e: EKEvent) -> [EKEvent] {
        guard let copyCalendar, e.calendar?.calendarIdentifier == eventCalendar?.calendarIdentifier else { return [] }
        let day = Calendar.current.startOfDay(for: e.startDate)
        return Array(ek.events(matching: ek.predicateForEvents(withStart: day, end: day.addingDays(1), calendars: [copyCalendar]))
            .filter { $0.isSameAppointment(as: e) && !$0.hasAttendees }.prefix(1))
    }

    func delete(_ r: EKReminder) throws { try ek.remove(r, commit: true) }

    /// Xóa luôn bản sao ở lịch thứ hai. Lịch có mời người khác thì không đụng tới.
    func delete(_ e: EKEvent) throws {
        let copies = twins(of: e)
        do {
            for item in [e] + copies { try ek.remove(item, span: .thisEvent, commit: false) }
            try ek.commit()
        } catch {
            ek.reset()
            throw error
        }
    }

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

extension EKEvent {
    func isSameAppointment(as other: EKEvent) -> Bool {
        title == other.title && startDate == other.startDate && isAllDay == other.isAllDay
    }
}

extension EKReminder {
    var dueDate: Date? { dueDateComponents.flatMap { Calendar.current.date(from: $0) } }
    var isTimed: Bool { dueDateComponents?.hour != nil }

    /// Việc lặp theo tuần hay tháng mà dời ngày thì mọi lần sau cũng lệch, nên không cho dời nhanh.
    var canMove: Bool {
        calendar?.allowsContentModifications == true
            && (recurrenceRules ?? []).allSatisfy { $0.frequency == .daily && $0.interval == 1 }
    }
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
