import Foundation

public enum Recurrence: Equatable, Sendable {
    case daily
    case weekdays
    case weekly
    case monthly
}

public enum ItemKind: Equatable, Sendable {
    case task
    case appointment
}

public struct ParsedItem: Equatable, Sendable {
    public var kind: ItemKind
    public var title: String
    public var date: Date?
    /// false khi câu nói chỉ có ngày, không có giờ.
    public var hasTime: Bool
    public var durationMinutes: Int?
    public var recurrence: Recurrence?

    public init(kind: ItemKind, title: String, date: Date? = nil, hasTime: Bool = false,
                durationMinutes: Int? = nil, recurrence: Recurrence? = nil) {
        self.kind = kind
        self.title = title
        self.date = date
        self.hasTime = hasTime
        self.durationMinutes = durationMinutes
        self.recurrence = recurrence
    }
}

public enum VoiceCommand: Equatable, Sendable {
    case add([ParsedItem])
    case complete(String)
    /// Hỏi lịch và việc của một ngày.
    case agenda(Date)
    case empty
}

/// Hiểu câu lệnh tiếng Việt: việc gì, ngày nào, mấy giờ, có lặp lại không.
public struct VietParser: Sendable {
    public var calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    public func parse(_ input: String, now: Date = Date()) -> VoiceCommand {
        let text = Self.clean(input)
        guard !text.isEmpty else { return .empty }

        if let day = agendaDay(text, now: now) { return .agenda(day) }
        if let done = completedTitle(text) { return .complete(done) }

        let items = Self.split(text).compactMap { parseItem($0, now: now) }
        return items.isEmpty ? .empty : .add(items)
    }

    // MARK: - Chuẩn hóa

    static func clean(_ s: String) -> String {
        var t = s.precomposedStringWithCanonicalMapping
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " .,;!"))
        return t.replacingOccurrences(of: "^(hey |này |ê )?siri[ ,]+", with: "",
                                      options: [.regularExpression, .caseInsensitive])
    }

    static func split(_ text: String) -> [String] {
        let starters = "(?:nhớ )?nhắc (?:tôi|mình|em|anh|chị) |thêm việc |tạo (?:một )?(?:cuộc|lịch|sự kiện) |đặt lịch |lên lịch "
        guard let re = try? NSRegularExpression(
            pattern: "(?:\\s*[,;.]\\s*(?:và |rồi )?|\\s+(?:và|rồi)\\s+)(?=\(starters))",
            options: [.caseInsensitive]) else { return [text] }
        let ns = text as NSString
        var parts: [String] = []
        var start = 0
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            parts.append(ns.substring(with: NSRange(location: start, length: m.range.location - start)))
            start = m.range.location + m.range.length
        }
        parts.append(ns.substring(from: start))
        return parts.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    // MARK: - Câu hỏi và báo xong

    private func agendaDay(_ text: String, now: Date) -> Date? {
        let asks = "(có (những )?(việc|lịch|cuộc hẹn|cuộc họp|lời nhắc|sự kiện)?\\s*(gì|nào)|(làm|có) (những )?gì|(việc|lịch|cuộc hẹn|cuộc họp|lời nhắc|sự kiện) (gì|nào))( không)?( ạ| nhỉ| vậy)?\\??$"
        let reads = "^(đọc|xem|cho (tôi|mình) (biết|xem)) .*(việc|lịch|cuộc hẹn|lời nhắc)"
        guard text.matches(asks) || text.matches(reads) else { return nil }
        var work = Working(text)
        let today = calendar.startOfDay(for: now)
        return takeDay(&work, now: now)?.day ?? today
    }

    private func completedTitle(_ text: String) -> String? {
        let patterns = [
            "^(?:tôi |mình )?(?:đã )?(?:làm )?xong (?:việc |rồi )?(.+)$",
            "^đánh dấu (?:đã )?(?:xong|hoàn thành) (?:việc )?(.+)$",
            "^(?:tôi |mình )?đã hoàn thành (?:việc )?(.+)$",
            "^(?:đánh dấu )?(?:việc )?(.+?) (?:đã |là )?(?:làm )?xong rồi$",
        ]
        for p in patterns {
            if let g = text.firstMatch(p), let title = g[1] {
                return title.trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    // MARK: - Một việc hoặc một cuộc hẹn

    private struct Clock { var hour: Int; var minute: Int }

    private enum DayPart: String {
        case morning = "sáng", noon = "trưa", afternoon = "chiều", evening = "tối", night = "đêm", late = "khuya"

        var defaultHour: Int {
            switch self {
            case .morning: return 8
            case .noon: return 12
            case .afternoon: return 14
            case .evening: return 19
            case .night, .late: return 22
            }
        }
    }

    private func parseItem(_ raw: String, now: Date) -> ParsedItem? {
        var work = Working(raw)
        let asksReminder = raw.matches("^(hãy |nhớ )?nhắc ")
        let looksLikeMeeting = raw.matches("\\b(họp|hẹn|gặp|phỏng vấn|sự kiện|chuyến bay|đặt lịch|lên lịch|thêm lịch|tạo lịch)\\b")

        let relative = takeRelative(&work, now: now)
        let recurrence = takeRecurrence(&work)
        var range = relative == nil ? takeRange(&work) : nil
        var duration = takeDuration(&work)
        let clock: (Clock, DayPart?)? = (relative == nil && range == nil) ? takeClock(&work) : nil
        let dayInfo = relative == nil ? takeDay(&work, now: now) : nil
        let loosePart = (relative == nil) ? (dayInfo?.part ?? takeLoosePart(&work)) : nil

        var date: Date?
        var hasTime = false
        let today = calendar.startOfDay(for: now)

        if let r = relative {
            date = r.date
            hasTime = r.hasTime
            // "3 ngày nữa lúc 9 giờ": vẫn còn giờ cụ thể trong câu.
            if !r.hasTime, let (c, p) = takeClock(&work) {
                let t = Self.resolve(c, part: p ?? takeLoosePart(&work))
                date = at(r.date, t)
                hasTime = true
            }
        } else {
            var time: (dayOffset: Int, hour: Int, minute: Int)?
            if let (c, p) = clock {
                time = Self.resolve(c, part: p ?? loosePart)
            } else if let r = range {
                let part = r.part ?? loosePart
                let s = Self.resolve(r.start, part: part, before: r.end)
                let e = Self.resolve(r.end, part: part)
                var minutes = (e.hour * 60 + e.minute + e.dayOffset * 1440) - (s.hour * 60 + s.minute + s.dayOffset * 1440)
                if minutes <= 0 { minutes += 720 }
                duration = minutes
                time = s
                range = nil
            } else if let p = loosePart {
                time = (0, p.defaultHour, 0)
            }

            if let t = time {
                let base = dayInfo?.day ?? today
                var d = at(base, t)
                if dayInfo == nil, d <= now { d = calendar.date(byAdding: .day, value: 1, to: d) ?? d }
                if let info = dayInfo, info.isWeekdayOnly, d <= now {
                    d = calendar.date(byAdding: .day, value: 7, to: d) ?? d
                }
                date = d
                hasTime = true
            } else if let info = dayInfo {
                date = info.day
            } else if recurrence != nil {
                date = today
            }
        }

        if recurrence == .weekdays, let d = date { date = nextWeekday(from: d) }

        let title = Self.tidyTitle(work.remaining)
        let isMeeting = !asksReminder && looksLikeMeeting && date != nil
        guard !title.isEmpty else {
            guard date != nil, raw.matches("họp|hẹn|lịch") else { return nil }
            let name = raw.matches("họp") ? "Họp" : "Lịch hẹn"
            return ParsedItem(kind: isMeeting ? .appointment : .task, title: name, date: date, hasTime: hasTime,
                              durationMinutes: duration, recurrence: recurrence)
        }
        return ParsedItem(kind: isMeeting ? .appointment : .task, title: title, date: date, hasTime: hasTime,
                          durationMinutes: duration, recurrence: recurrence)
    }

    private func at(_ day: Date, _ t: (dayOffset: Int, hour: Int, minute: Int)) -> Date {
        let start = calendar.startOfDay(for: day)
        let shifted = calendar.date(byAdding: .day, value: t.dayOffset, to: start) ?? start
        return calendar.date(bySettingHour: t.hour, minute: t.minute, second: 0, of: shifted) ?? shifted
    }

    private func nextWeekday(from date: Date) -> Date {
        var d = date
        while calendar.isDateInWeekend(d) { d = calendar.date(byAdding: .day, value: 1, to: d) ?? d.addingTimeInterval(86400) }
        return d
    }

    /// Giờ nói trống không: 1 đến 6 giờ hiểu là buổi chiều, 7 đến 12 giữ nguyên.
    private static func resolve(_ c: Clock, part: DayPart?, before end: Clock? = nil) -> (dayOffset: Int, hour: Int, minute: Int) {
        let h = c.hour
        guard h <= 12 else { return (h == 24 ? 1 : 0, h % 24, c.minute) }
        switch part {
        case .morning:
            return (0, h == 12 ? 0 : h, c.minute)
        case .noon:
            return (0, h <= 3 ? h + 12 : h, c.minute)
        case .afternoon:
            // "từ 10 giờ đến 2 giờ chiều": giờ bắt đầu lớn hơn giờ kết thúc thì vẫn là buổi sáng.
            if let e = end, h < 12, h > e.hour % 12 { return (0, h, c.minute) }
            return (0, h == 12 ? 12 : h + 12, c.minute)
        case .evening:
            if h == 12 { return (1, 0, c.minute) }
            return (0, h + 12, c.minute)
        case .night, .late:
            if h == 12 { return (1, 0, c.minute) }
            if h <= 5 { return (1, h, c.minute) }
            return (0, h + 12, c.minute)
        case nil:
            return (0, (1...6).contains(h) ? h + 12 : h, c.minute)
        }
    }

    // MARK: - Lấy từng phần thời gian ra khỏi câu

    private static let num = "(\\d{1,2}|(?:hai|ba|bốn|năm) mươi(?: (?:mốt|một|hai|ba|bốn|tư|lăm|năm|sáu|bảy|tám|chín))?|mười(?: (?:một|hai|ba|bốn|lăm|năm|sáu|bảy|tám|chín))?|một|hai|ba|bốn|năm|sáu|bảy|tám|chín)"
    private static let part = "(sáng|trưa|chiều|tối|đêm|khuya)"

    private func takeRelative(_ w: inout Working, now: Date) -> (date: Date, hasTime: Bool)? {
        let unit = "(phút|giờ|tiếng(?: đồng hồ)?|ngày|tuần|tháng)"
        if let g = w.take("\\b(?:sau |trong |trong vòng )?nửa (?:tiếng|giờ)(?: đồng hồ)? nữa\\b")
            ?? w.take("\\bsau nửa (?:tiếng|giờ)\\b") {
            _ = g
            return (now.addingTimeInterval(1800), true)
        }
        guard let g = w.take("\\b(?:sau |trong |trong vòng )?\(Self.num) \(unit)( rưỡi)? nữa\\b")
            ?? w.take("\\bsau \(Self.num) \(unit)( rưỡi)?\\b"),
              let n = Self.number(g[1]), let u = g[2]?.lowercased() else { return nil }
        let half = g[3] != nil
        switch u {
        case "phút":
            return (now.addingTimeInterval(Double(n) * 60), true)
        case "ngày":
            return (calendar.startOfDay(for: calendar.date(byAdding: .day, value: n, to: now) ?? now), false)
        case "tuần":
            return (calendar.startOfDay(for: calendar.date(byAdding: .day, value: 7 * n, to: now) ?? now), false)
        case "tháng":
            return (calendar.startOfDay(for: calendar.date(byAdding: .month, value: n, to: now) ?? now), false)
        default:
            return (now.addingTimeInterval(Double(n) * 3600 + (half ? 1800 : 0)), true)
        }
    }

    private func takeRecurrence(_ w: inout Working) -> Recurrence? {
        let every = "(?:mỗi|hằng|hàng)"
        // "Hàng" thường là hàng hóa: "gửi hàng thứ sáu", "giao hàng ngày mai", "xuất hàng tuần sau".
        let each = "(?:mỗi|hằng)"
        let notDate = "(?! (?:mai|kia|mốt|này|sau|tới|trước|\(Self.num))\\b)"
        if w.take("\\b(?:từ )?thứ (?:hai|2) đến (?:thứ )?(?:sáu|6)(?: \(every) tuần)?\\b") != nil
            || w.take("\\b(?:\(every) |các )ngày (?:làm việc|trong tuần)\\b") != nil { return .weekdays }
        if w.take("\\b\(every) ngày\\b\(notDate)") != nil { return .daily }
        // Giữ lại buổi trong ngày để còn suy ra giờ.
        if w.take("\\b\(each) (?=(?:buổi )?\(Self.part)\\b)") != nil { return .daily }
        if w.take("\\b\(each) (?=(?:thứ (?:hai|ba|tư|năm|sáu|bảy|[2-7])|chủ nhật)\\b)") != nil {
            _ = w.take("\\b\(every) tuần\\b")
            return .weekly
        }
        if w.take("\\b\(every) tuần\\b\(notDate)") != nil { return .weekly }
        if w.take("\\b\(every) tháng\\b\(notDate)") != nil { return .monthly }
        return nil
    }

    private static let clockCore = "\(num)(?: ?(?:giờ|h|g)(?!\\p{L})|(?=:\\d{2}))(?: ?:?(\\d{2})\\b(?! ?(?:tháng|/))(?: phút)?| (rưỡi)\\b| kém \(num)(?: phút)?\\b| \(num) phút\\b)?"

    private static func clock(_ g: [String?], _ o: Int) -> Clock? {
        guard let h = number(g[o]), h <= 24 else { return nil }
        if g[o + 2] != nil { return Clock(hour: h, minute: 30) }
        if let less = number(g[o + 3]), less > 0, less < 60 {
            return Clock(hour: h == 0 ? 23 : h - 1, minute: 60 - less)
        }
        let m = g[o + 1].flatMap { Int($0) } ?? number(g[o + 4]) ?? 0
        return m < 60 ? Clock(hour: h, minute: m) : nil
    }

    private func takeRange(_ w: inout Working) -> (start: Clock, end: Clock, part: DayPart?)? {
        let p = "\\b(?:từ |lúc )?\(Self.clockCore)(?: \(Self.part))? (?:đến|tới) (?:lúc )?\(Self.clockCore)(?: (?:buổi )?\(Self.part)\\b)?"
        guard let g = w.take(p), let s = Self.clock(g, 1), let e = Self.clock(g, 7) else { return nil }
        let endPart = g[12].flatMap { DayPart(rawValue: $0.lowercased()) }
        let startPart = g[6].flatMap { DayPart(rawValue: $0.lowercased()) }
        if let sp = startPart, let ep = endPart, sp != ep {
            let a = Self.resolve(s, part: sp), b = Self.resolve(e, part: ep)
            return (Clock(hour: a.hour == 0 ? 24 : a.hour, minute: a.minute),
                    Clock(hour: b.hour == 0 ? 24 : b.hour, minute: b.minute), ep)
        }
        return (s, e, endPart ?? startPart)
    }

    private func takeClock(_ w: inout Working) -> (Clock, DayPart?)? {
        // Chữ "chiều nay", "sáng mai" ngay sau giờ thuộc về ngày, để takeDay đọc.
        let p = "\\b(?:vào lúc |lúc |vào |hồi )?\(Self.clockCore)(?: (?:buổi )?\(Self.part)\\b(?! (?:nay|mai|mốt|kia|qua)\\b))?"
        guard let g = w.take(p), let c = Self.clock(g, 1) else { return nil }
        return (c, g[6].flatMap { DayPart(rawValue: $0.lowercased()) })
    }

    private func takeDuration(_ w: inout Working) -> Int? {
        if let g = w.take("\\b(?:trong |kéo dài )(?:khoảng |vòng )?\(Self.num) (phút|giờ|tiếng)( rưỡi)?\\b"),
           let n = Self.number(g[1]) {
            return g[2]?.lowercased() == "phút" ? n : n * 60 + (g[3] != nil ? 30 : 0)
        }
        if w.take("\\b(?:trong |kéo dài )(?:khoảng |vòng )?nửa (?:tiếng|giờ)\\b") != nil { return 30 }
        return nil
    }

    private func takeLoosePart(_ w: inout Working) -> DayPart? {
        w.take("\\b(?:vào )?(?:buổi )\(Self.part)\\b").flatMap { $0[1] }.flatMap { DayPart(rawValue: $0.lowercased()) }
            ?? w.take("^(?:vào )?\(Self.part)\\b").flatMap { $0[1] }.flatMap { DayPart(rawValue: $0.lowercased()) }
            ?? w.take(" (?:vào )?\(Self.part)$").flatMap { $0[1] }.flatMap { DayPart(rawValue: $0.lowercased()) }
    }

    private func takeDay(_ w: inout Working, now: Date) -> (day: Date, part: DayPart?, isWeekdayOnly: Bool)? {
        let today = calendar.startOfDay(for: now)
        func plus(_ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: today) ?? today }
        func dayPart(_ s: String?) -> DayPart? { s.flatMap { DayPart(rawValue: $0.lowercased()) } }
        let lead = "(?:vào |trong )?(?:buổi )?(?:\(Self.part) )?"

        // Ngày 25 tháng 12 năm 2026, 25/12, mùng 3 tháng sau
        if let g = w.take("\\b\(lead)(?:ngày |mùng |mồng )?\(Self.num)(?: tháng | ?/ ?)\(Self.num)(?:(?: năm | ?/ ?)(\\d{4}))?\\b"),
           let d = Self.number(g[2]), let m = Self.number(g[3]) {
            var c = calendar.dateComponents([.year], from: now)
            c.day = d; c.month = m
            if let y = g[4].flatMap({ Int($0) }) { c.year = y }
            if (1...31).contains(d), (1...12).contains(m), var date = calendar.date(from: c) {
                if g[4] == nil, date < today {
                    c.year = (c.year ?? 0) + 1
                    date = calendar.date(from: c) ?? date
                }
                return (date, dayPart(g[1]), false)
            }
        }
        if let g = w.take("\\b\(lead)(?:ngày |mùng |mồng )\(Self.num)(?: (tháng sau|tháng tới|tháng này))?\\b"),
           let d = Self.number(g[2]), (1...31).contains(d) {
            var c = calendar.dateComponents([.year, .month], from: now)
            let next = g[3].map { !$0.lowercased().hasSuffix("này") } ?? false
            c.day = d
            if next { c.month = (c.month ?? 1) + 1 }
            if var date = calendar.date(from: c) {
                if !next, date < today {
                    c.month = (c.month ?? 1) + 1
                    date = calendar.date(from: c) ?? date
                }
                return (date, dayPart(g[1]), false)
            }
        }

        // Thứ hai tuần sau, chiều thứ ba, chủ nhật này
        if let g = w.take("(?<!lần )\\b\(lead)(?:thứ (hai|ba|tư|năm|sáu|bảy|[2-7])|(chủ nhật|chúa nhật))(?: (tuần sau|tuần tới|tuần này|tới|này|sau))?\\b") {
            let names = ["hai": 2, "ba": 3, "tư": 4, "năm": 5, "sáu": 6, "bảy": 7]
            let target = g[3] != nil ? 1 : (g[2].flatMap { names[$0.lowercased()] ?? Int($0) } ?? 2)
            let current = calendar.component(.weekday, from: now)
            // Tính theo tuần bắt đầu từ thứ Hai như cách nói ở Việt Nam.
            let t = (target + 5) % 7, c = (current + 5) % 7
            var diff = t - c
            var weekdayOnly = false
            switch g[4]?.lowercased() {
            case "tuần sau", "tuần tới": diff += 7
            case "tuần này": break
            default:
                if diff < 0 { diff += 7 }
                weekdayOnly = true
            }
            return (plus(diff), dayPart(g[1]), weekdayOnly)
        }

        if let g = w.take("\\b\(lead)(?:hôm nay|ngày hôm nay)\\b") { return (today, dayPart(g[1]), false) }
        if let g = w.take("\\b(?:vào )?(?:buổi )?\(Self.part) nay\\b") { return (today, dayPart(g[1]), false) }
        if let g = w.take("\\b\(lead)ngày mai\\b") { return (plus(1), dayPart(g[1]), false) }
        if let g = w.take("\\b\(lead)(?:ngày kia|ngày mốt)\\b") { return (plus(2), dayPart(g[1]), false) }
        if let g = w.take("\\b(?:vào )?(?:buổi )?\(Self.part) (mai|mốt|kia)\\b") {
            return (plus(g[2]?.lowercased() == "mai" ? 1 : 2), dayPart(g[1]), false)
        }
        // "mai" đứng một mình có thể là tên người, nên chỉ nhận khi viết thường và không đi sau từ xưng hô.
        if w.take("(?<!chị )(?<!cô )(?<!em )(?<!bà )(?<!bạn )(?<!gặp )(?<!cho )(?<!với )\\bmai\\b|^Mai\\b", caseSensitive: true) != nil {
            return (plus(1), nil, false)
        }
        if w.take("\\b(?:tuần sau|tuần tới)\\b") != nil { return (plus(7), nil, false) }
        if w.take("\\bcuối tuần(?: này)?\\b") != nil {
            let c = (calendar.component(.weekday, from: now) + 5) % 7
            return (plus(max(0, 5 - c)), nil, false)
        }
        return nil
    }

    // MARK: - Tên việc

    static func tidyTitle(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        let opt: String.CompareOptions = [.regularExpression, .caseInsensitive]
        let leads: [(String, String)] = [
            ("^(?:hãy |nhớ |làm ơn |vui lòng )+", ""),
            ("^nhắc (?:nhở )?(?:tôi |mình |em |anh |chị )?(?:là |rằng |về việc |về |phải |cần )?", ""),
            ("^(?:thêm|ghi|tạo) (?:một )?(?:việc|công việc|ghi chú|lời nhắc|nhắc nhở|checklist)(?: cần làm| mới)?(?: là)?(?:[: ]+|$)", ""),
            ("^(?:ghi chú|ghi lại|note lại|note)(?: là)?(?:[: ]+|$)", ""),
            ("^(?:đặt|lên|tạo|thêm|ghi) (?:một |cho tôi |cho tôi một )?(?:cuộc |lịch |buổi )+(?=họp|hẹn|gặp|phỏng vấn)", ""),
            ("^(?:đặt|lên|tạo|thêm|ghi) (?:một )?(?:lịch|sự kiện)(?: là)?(?:[: ]+|$)", ""),
            ("^(?:là|rằng|phải|để|thì)\\s+", ""),
        ]
        for (p, r) in leads { t = t.replacingOccurrences(of: p, with: r, options: opt).trimmingCharacters(in: .whitespaces) }
        let tail = "(?:[ ,.;]+|^)(?:vào lúc|vào|lúc|từ|ngày|trong|và|trước|nhé|nha|ạ)$"
        while let r = t.range(of: tail, options: .regularExpression) { t.removeSubrange(r) }
        t = t.replacingOccurrences(of: "\\s+([,.;])", with: "$1", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:"))
        guard let first = t.first else { return "" }
        return first.uppercased() + t.dropFirst()
    }

    static func number(_ s: String?) -> Int? {
        guard let s = s?.lowercased() else { return nil }
        if let n = Int(s) { return n }
        let digit = ["một": 1, "mốt": 1, "hai": 2, "ba": 3, "bốn": 4, "tư": 4, "năm": 5, "lăm": 5,
                     "sáu": 6, "bảy": 7, "tám": 8, "chín": 9]
        let w = s.split(separator: " ").map(String.init)
        if w.first == "mười" { return 10 + (w.count > 1 ? digit[w[1]] ?? 0 : 0) }
        if w.count >= 2, w[1] == "mươi", let tens = digit[w[0]] {
            return tens * 10 + (w.count > 2 ? digit[w[2]] ?? 0 : 0)
        }
        return w.count == 1 ? digit[s] : nil
    }
}

// MARK: - Tiện ích biểu thức chính quy

/// Câu đang xử lý: mỗi lần nhận ra một phần thời gian thì cắt phần đó khỏi tên việc.
struct Working {
    private(set) var remaining: String

    init(_ s: String) { remaining = s }

    mutating func take(_ pattern: String, caseSensitive: Bool = false) -> [String?]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: caseSensitive ? [] : [.caseInsensitive]) else {
            assertionFailure("Mẫu sai: \(pattern)")
            return nil
        }
        let ns = remaining as NSString
        guard let m = re.firstMatch(in: remaining, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let groups = m.groups(in: ns)
        let left = ns.substring(to: m.range.location).trimmingCharacters(in: .whitespaces)
        let right = ns.substring(from: m.range.location + m.range.length).trimmingCharacters(in: .whitespaces)
        remaining = [left, right].filter { !$0.isEmpty }.joined(separator: " ")
        return groups
    }
}

extension NSTextCheckingResult {
    func groups(in ns: NSString) -> [String?] {
        (0..<numberOfRanges).map { i in
            let r = range(at: i)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
    }
}

extension String {
    func matches(_ pattern: String) -> Bool {
        range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    func firstMatch(_ pattern: String) -> [String?]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = self as NSString
        return re.firstMatch(in: self, range: NSRange(location: 0, length: ns.length))?.groups(in: ns)
    }

    /// Bỏ dấu để so tên việc khi nghe chưa thật chuẩn.
    public var foldedVietnamese: String {
        folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
            .replacingOccurrences(of: "đ", with: "d").replacingOccurrences(of: "Đ", with: "d")
    }
}
