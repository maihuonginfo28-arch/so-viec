import XCTest
@testable import VietParser

final class VietParserTests: XCTestCase {
    /// Thứ Năm 24/12/2026, 10:00 giờ Việt Nam.
    var cal: Calendar!
    var now: Date!
    var parser: VietParser!

    override func setUp() {
        cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        now = d(24, 12, 2026, 10, 0)
        parser = VietParser(calendar: cal)
    }

    func d(_ day: Int, _ month: Int, _ year: Int = 2026, _ h: Int = 0, _ m: Int = 0) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: h, minute: m))!
    }

    func one(_ s: String, file: StaticString = #filePath, line: UInt = #line) -> ParsedItem {
        guard case .add(let items) = parser.parse(s, now: now), items.count == 1 else {
            XCTFail("Không ra đúng một việc: \(s) -> \(parser.parse(s, now: now))", file: file, line: line)
            return ParsedItem(kind: .task, title: "?")
        }
        return items[0]
    }

    func check(_ s: String, _ title: String, _ date: Date?, time: Bool = true, kind: ItemKind = .task,
               minutes: Int? = nil, every: Recurrence? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let r = one(s, file: file, line: line)
        let e = ParsedItem(kind: kind, title: title, date: date, hasTime: time, durationMinutes: minutes, recurrence: every)
        XCTAssertEqual(r, e, "\(s)", file: file, line: line)
    }

    func testTasks() {
        check("Nhắc tôi gửi báo giá cho khách Pháp lúc 9 giờ sáng mai", "Gửi báo giá cho khách Pháp", d(25, 12, 2026, 9))
        check("Hey Siri, nhắc tôi gọi cho xưởng lúc 3 giờ chiều", "Gọi cho xưởng", d(24, 12, 2026, 15))
        check("Nhớ nhắc tôi nộp báo cáo cho anh Thông trước 4 giờ rưỡi chiều thứ sáu", "Nộp báo cáo cho anh Thông", d(25, 12, 2026, 16, 30))
        check("Thêm việc gửi mẫu gỗ sồi", "Gửi mẫu gỗ sồi", nil, time: false)
        check("mua cà phê", "Mua cà phê", nil, time: false)
        check("Nhắc tôi kiểm tra container ngày mai", "Kiểm tra container", d(25, 12), time: false)
        check("Nhắc tôi gọi khách Đức lúc 9 giờ kém 15 sáng thứ hai", "Gọi khách Đức", d(28, 12, 2026, 8, 45))
        check("Nhắc tôi gửi email 14:30", "Gửi email", d(24, 12, 2026, 14, 30))
        check("Nhắc tôi gửi email lúc 14h30", "Gửi email", d(24, 12, 2026, 14, 30))
        check("Nhắc tôi uống thuốc lúc tám giờ tối", "Uống thuốc", d(24, 12, 2026, 20))
        check("Nhắc tôi uống thuốc lúc chín giờ mười lăm phút tối nay", "Uống thuốc", d(24, 12, 2026, 21, 15))
        check("Nhắc tôi họp với anh Thiện lúc 2 giờ chiều", "Họp với anh Thiện", d(24, 12, 2026, 14))
    }

    func testRelative() {
        check("Nhắc tôi uống nước sau 2 phút nữa", "Uống nước", now.addingTimeInterval(120))
        check("Nửa tiếng nữa nhắc tôi gọi lại cho khách", "Gọi lại cho khách", now.addingTimeInterval(1800))
        check("Nhắc tôi xem lại hợp đồng sau 1 tiếng rưỡi", "Xem lại hợp đồng", now.addingTimeInterval(5400))
        check("3 ngày nữa nhắc tôi gọi hãng tàu lúc 9 giờ", "Gọi hãng tàu", d(27, 12, 2026, 9))
        check("Hai tuần nữa nhắc tôi đóng tiền", "Đóng tiền", d(7, 1, 2027), time: false)
    }

    func testAppointments() {
        check("Tạo cuộc họp với anh Thiện lúc 2 giờ chiều thứ ba", "Họp với anh Thiện", d(29, 12, 2026, 14), kind: .appointment)
        check("Đặt lịch hẹn khách Bỉ từ 2 giờ đến 4 giờ chiều mai", "Hẹn khách Bỉ", d(25, 12, 2026, 14), kind: .appointment, minutes: 120)
        check("Họp xưởng từ 10 giờ đến 2 giờ chiều mai", "Họp xưởng", d(25, 12, 2026, 10), kind: .appointment, minutes: 240)
        check("Họp nội bộ từ 8 giờ sáng đến 5 giờ chiều thứ hai", "Họp nội bộ", d(28, 12, 2026, 8), kind: .appointment, minutes: 540)
        check("Gặp khách Tây Ban Nha ngày 5 tháng 1 lúc 10 giờ trong 2 tiếng", "Gặp khách Tây Ban Nha", d(5, 1, 2027, 10), kind: .appointment, minutes: 120)
        check("Họp online với khách Đức 9 giờ 30 ngày 28/12", "Họp online với khách Đức", d(28, 12, 2026, 9, 30), kind: .appointment)
        check("Tạo lịch hẹn thử nghiệm lúc 3 giờ chiều mai", "Hẹn thử nghiệm", d(25, 12, 2026, 15), kind: .appointment)
        check("Họp lúc 3 giờ", "Họp", d(24, 12, 2026, 15), kind: .appointment)
        check("Đặt lịch họp 9 giờ sáng mai", "Họp", d(25, 12, 2026, 9), kind: .appointment)
    }

    func testDays() {
        check("Nhắc tôi gửi hàng sáng thứ hai tuần sau", "Gửi hàng", d(28, 12, 2026, 8))
        check("Nhắc tôi gửi hàng thứ sáu tuần sau", "Gửi hàng", d(1, 1, 2027), time: false)
        check("Nhắc tôi gửi hàng chủ nhật", "Gửi hàng", d(27, 12), time: false)
        check("Nhắc tôi trả lương ngày 5", "Trả lương", d(5, 1, 2027), time: false)
        check("Nhắc tôi trả lương ngày 5 tháng sau", "Trả lương", d(5, 1, 2027), time: false)
        check("Nhắc tôi gia hạn chứng chỉ ngày 15 tháng 3 năm 2027 lúc 8 giờ", "Gia hạn chứng chỉ", d(15, 3, 2027, 8))
        check("Nhắc tôi nộp hồ sơ 8 giờ sáng thứ năm", "Nộp hồ sơ", d(31, 12, 2026, 8))
        check("Nhắc tôi xem mail lúc 8 giờ", "Xem mail", d(25, 12, 2026, 8))
        check("Nhắc tôi đi ngủ lúc 12 giờ đêm nay", "Đi ngủ", d(25, 12, 2026, 0))
    }

    func testNamesAreKept() {
        check("Nhắc tôi gọi cho chị Mai lúc 4 giờ chiều", "Gọi cho chị Mai", d(24, 12, 2026, 16))
        check("Nhắc tôi gọi chị mai lúc 4 giờ chiều", "Gọi chị mai", d(24, 12, 2026, 16))
        check("Nhắc tôi gửi 5 mẫu gỗ cho khách", "Gửi 5 mẫu gỗ cho khách", nil, time: false)
        check("Hoàn thành báo cáo thị trường trước thứ sáu", "Hoàn thành báo cáo thị trường", d(25, 12), time: false)
    }

    func testGoodsAreNotRecurrence() {
        check("Nhắc tôi giao hàng ngày mai lúc 9 giờ", "Giao hàng", d(25, 12, 2026, 9))
        check("Nhắc tôi giao hàng ngày 28 tháng 12", "Giao hàng", d(28, 12), time: false)
        check("Nhắc tôi xuất hàng tuần sau", "Xuất hàng", d(31, 12), time: false)
        check("Nhắc tôi kiểm hàng chiều thứ hai", "Kiểm hàng", d(28, 12, 2026, 14))
        check("Nhắc tôi kiểm hàng hàng ngày lúc 5 giờ chiều", "Kiểm hàng", d(24, 12, 2026, 17), every: .daily)
    }

    func testMorePhrases() {
        check("Nhắc tôi gọi khách 7 giờ 30 tối nay", "Gọi khách", d(24, 12, 2026, 19, 30))
        check("Chiều nay 4h gọi cho anh Thông", "Gọi cho anh Thông", d(24, 12, 2026, 16))
        check("Chiều nay nhắc tôi gọi cho anh Thông", "Gọi cho anh Thông", d(24, 12, 2026, 14))
        check("Sáng mai 9 giờ họp với xưởng", "Họp với xưởng", d(25, 12, 2026, 9), kind: .appointment)
        check("Nhắc tôi chốt giá trước 5 giờ", "Chốt giá", d(24, 12, 2026, 17))
        check("Nhắc tôi soạn hợp đồng cuối tuần này", "Soạn hợp đồng", d(26, 12), time: false)
        check("Mai 9 giờ gặp khách Pháp ở văn phòng", "Gặp khách Pháp ở văn phòng", d(25, 12, 2026, 9), kind: .appointment)
        check("Họp với khách Anh 15 giờ thứ tư", "Họp với khách Anh", d(30, 12, 2026, 15), kind: .appointment)
        check("Tạo lịch bay đi Paris ngày 10 tháng 1 lúc 11 giờ đêm", "Bay đi Paris", d(10, 1, 2027, 23), kind: .appointment)
    }

    func testRecurrence() {
        check("Nhắc tôi kiểm tra email lúc 8 giờ sáng mỗi ngày", "Kiểm tra email", d(25, 12, 2026, 8), every: .daily)
        check("Mỗi sáng nhắc tôi xem lịch", "Xem lịch", d(25, 12, 2026, 8), every: .daily)
        check("Nhắc tôi gửi báo cáo tuần lúc 4 giờ chiều mỗi thứ sáu", "Gửi báo cáo tuần", d(25, 12, 2026, 16), every: .weekly)
        check("Nhắc tôi chấm công lúc 5 giờ chiều từ thứ hai đến thứ sáu", "Chấm công", d(24, 12, 2026, 17), every: .weekdays)
        check("Nhắc tôi trả tiền nhà ngày 5 hàng tháng", "Trả tiền nhà", d(5, 1, 2027), time: false, every: .monthly)
        check("Họp giao ban 8 giờ sáng thứ hai hàng tuần", "Họp giao ban", d(28, 12, 2026, 8), kind: .appointment, every: .weekly)
    }

    func testSeveralAtOnce() {
        guard case .add(let items) = parser.parse("Nhắc tôi gọi xưởng lúc 3 giờ chiều và nhắc tôi gửi báo giá lúc 9 giờ sáng mai, đặt lịch họp với anh Thông 10 giờ thứ hai", now: now) else { return XCTFail() }
        XCTAssertEqual(items.map(\.title), ["Gọi xưởng", "Gửi báo giá", "Họp với anh Thông"])
        XCTAssertEqual(items.map(\.date), [d(24, 12, 2026, 15), d(25, 12, 2026, 9), d(28, 12, 2026, 10)])
        XCTAssertEqual(items.map(\.kind), [.task, .task, .appointment])
    }

    func testQuestionsAndDone() {
        XCTAssertEqual(parser.parse("Hôm nay tôi có việc gì?", now: now), .agenda(d(24, 12)))
        XCTAssertEqual(parser.parse("Ngày mai có lịch gì không", now: now), .agenda(d(25, 12)))
        XCTAssertEqual(parser.parse("Thứ hai tôi có cuộc họp nào không?", now: now), .agenda(d(28, 12)))
        XCTAssertEqual(parser.parse("Đọc lịch hôm nay", now: now), .agenda(d(24, 12)))
        XCTAssertEqual(parser.parse("Xong việc gửi báo giá", now: now), .complete("gửi báo giá"))
        XCTAssertEqual(parser.parse("Gọi cho xưởng xong rồi", now: now), .complete("Gọi cho xưởng"))
        XCTAssertEqual(parser.parse("  ", now: now), .empty)
    }

    func testDecomposedInput() {
        check("Nhắc tôi gọi xưởng lúc 3 giờ chiều".decomposedStringWithCanonicalMapping, "Gọi xưởng", d(24, 12, 2026, 15))
    }

    func testFolding() {
        XCTAssertEqual("Đặt gỗ Sồi".foldedVietnamese, "dat go soi")
    }
}
