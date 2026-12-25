import XCTest

/// Đi hết các việc chính bằng cách gõ câu lệnh, vì iPhone giả lập không có người nói.
/// Cần cấp sẵn quyền Lịch và Lời nhắc trước khi chạy.
final class SoViecUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        app.launch()
    }

    func testTaskAppointmentAndDone() {
        say("Nhắc tôi gọi xưởng gỗ hôm nay")
        capture("1-xem-lai")
        app.buttons["Lưu"].tap()
        let task = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Gọi xưởng gỗ'")).firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 15), "Việc vừa lưu phải hiện trong danh sách")
        capture("2-hom-nay")

        say("Đặt lịch họp với khách Bỉ lúc 3 giờ chiều mai")
        capture("3-lich-hen-xem-lai")
        app.buttons["Lưu"].tap()
        app.tabBars.buttons["Lịch hẹn"].tap()
        let event = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Họp với khách Bỉ'")).firstMatch
        XCTAssertTrue(event.waitForExistence(timeout: 15), "Lịch hẹn vừa lưu phải hiện trong thẻ Lịch hẹn")
        capture("4-lich-hen")

        app.tabBars.buttons["Hôm nay"].tap()
        say("Xong việc gọi xưởng gỗ", review: false)
        XCTAssertTrue(app.staticTexts["Đã đánh dấu xong: Gọi xưởng gỗ"].waitForExistence(timeout: 15))
        capture("4b-bao-xong")
        app.buttons["Hoàn tác"].tap()
        XCTAssertTrue(app.staticTexts["Còn 1 việc cần làm hôm nay"].waitForExistence(timeout: 15)
            || app.buttons.containing(NSPredicate(format: "label CONTAINS 'Gọi xưởng gỗ'")).firstMatch.exists)

        app.tabBars.buttons["Cài đặt"].tap()
        let guide = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Nối lịch Outlook'")).firstMatch
        XCTAssertTrue(guide.waitForExistence(timeout: 10))
        capture("5-cai-dat")
    }

    /// Ngày có đủ việc và lịch hẹn: xếp chung theo buổi, việc quá hạn dời được, sửa được bằng cách bấm vào dòng.
    func testDayTimelineMoveAndEdit() {
        relaunch(["thu-ngay-mau"])
        let move = app.buttons["Dời sang hôm nay"]
        XCTAssertTrue(move.waitForExistence(timeout: 30))
        sleep(1)
        capture("10-ngay-day-du")
        move.tap()
        XCTAssertTrue(app.buttons["Hoàn tác"].waitForExistence(timeout: 10))
        XCTAssertTrue(move.waitForNonExistence(timeout: 10), "Dời xong thì hết nhóm Quá hạn")
        capture("11-da-doi")
        app.buttons["Hoàn tác"].tap()
        XCTAssertTrue(move.waitForExistence(timeout: 10), "Hoàn tác phải trả lại ngày cũ")

        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Gửi mẫu cho khách Đức'")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Sửa việc"].waitForExistence(timeout: 10))
        capture("12-sua-viec")
        app.cells.buttons["Hôm nay"].firstMatch.tap()
        app.navigationBars["Sửa việc"].buttons["Lưu"].tap()
        XCTAssertTrue(app.navigationBars["Sửa việc"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(move.waitForNonExistence(timeout: 10), "Đổi sang hôm nay thì không còn quá hạn")
    }

    /// Nói hoặc gõ nhiều việc: thấy trước từng việc, bỏ được một việc ở trang xem lại.
    func testPreviewAndRemoveOneItem() {
        let sentence = "Nhắc tôi gửi báo giá lúc 9 giờ sáng mai, đặt lịch họp với xưởng 2 giờ chiều mai"
        relaunch(["-thuNghe", sentence])
        XCTAssertTrue(app.buttons["Bỏ câu này"].firstMatch.waitForExistence(timeout: 30))
        capture("13-dang-nghe")
        relaunch([])
        say(sentence, shot: "14-go-cau-lenh")
        capture("15-xem-lai-hai-muc")
        app.buttons["Bỏ mục này"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Xem lại"].waitForExistence(timeout: 10), "Còn một mục")
        app.buttons["Lưu"].tap()
        XCTAssertTrue(app.buttons["Lưu"].waitForNonExistence(timeout: 15))
    }

    /// Lỗi Théo gặp trên iOS 18: cuộn hết danh sách mà dòng cuối vẫn nằm dưới thanh micro.
    func testLastRowIsNotHiddenByMicBar() {
        say((1...20).map { "nhắc tôi kiểm mẫu số \($0)" }.joined(separator: ", "))
        app.buttons["Lưu"].tap()
        XCTAssertTrue(app.buttons["Lưu"].waitForNonExistence(timeout: 20))
        let row = app.buttons.containing(NSPredicate(format: "label == 'Kiểm mẫu số 9'")).firstMatch
        for _ in 0..<6 { app.swipeUp(velocity: .fast) }
        sleep(3)
        capture("6-cuoi-danh-sach")
        XCTAssertTrue(row.exists, "Phải cuộn được tới dòng cuối")
        let mic = app.buttons["Nói để ghi việc"].firstMatch
        XCTAssertLessThanOrEqual(row.frame.maxY, mic.frame.minY, "Dòng cuối bị thanh micro che")
    }

    /// Lưu ở hai lịch: app hiện một dòng, thực tế có hai bản, xóa một lần là hết cả hai.
    func testAppointmentIsSavedInTwoCalendars() {
        relaunch(["thu-hai-lich"])
        say("Đặt lịch gặp khách Pháp lúc 10 giờ sáng mai")
        app.buttons["Lưu"].tap()
        app.tabBars.buttons["Lịch hẹn"].tap()
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 15))
        XCTAssertEqual(rows.count, 1, "Hai bản phải gộp thành một dòng")
        capture("7-hai-lich-mot-dong")

        // Tắt bản sao riêng cho lần mở này thì thấy đủ hai bản.
        let noCopy = ["-copyCalendarID", ""]
        relaunch(noCopy)
        app.tabBars.buttons["Lịch hẹn"].tap()
        XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 15), "Phải có bản sao ở lịch thứ hai")
        capture("8-du-hai-ban")

        relaunch([])
        app.tabBars.buttons["Lịch hẹn"].tap()
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 15))
        rows.firstMatch.swipeLeft()
        app.buttons["Xóa"].tap()
        XCTAssertTrue(rows.firstMatch.waitForNonExistence(timeout: 15))

        relaunch(noCopy)
        app.tabBars.buttons["Lịch hẹn"].tap()
        XCTAssertTrue(app.navigationBars["Lịch hẹn"].waitForExistence(timeout: 15))
        sleep(3)
        XCTAssertEqual(rows.count, 0, "Xóa phải xóa cả bản sao")

        relaunch([])
        app.tabBars.buttons["Cài đặt"].tap()
        XCTAssertTrue(app.staticTexts["Lưu thêm vào"].waitForExistence(timeout: 15))
        capture("9-cai-dat-hai-lich")
    }

    /// Bảng lịch tháng: ngày có lịch hẹn phải ghi nhận, bấm vào ngày thì thấy lịch hẹn đó.
    func testMonthOverviewShowsTheDay() {
        say("Đặt lịch gặp thợ mộc lúc 9 giờ sáng mai")
        app.buttons["Lưu"].tap()
        app.tabBars.buttons["Tổng quan"].tap()
        capture("10-tong-quan")
        let cal = Calendar.current
        let tomorrow = cal.date(byAdding: .day, value: 1, to: Date())!
        if cal.component(.month, from: tomorrow) != cal.component(.month, from: Date()) {
            app.buttons["Tháng sau"].tap()
        }
        let c = cal.dateComponents([.day, .month], from: tomorrow)
        let cell = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Ngày \(c.day!)/\(c.month!),")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 15), "Ô ngày mai phải ghi có lịch hẹn")
        XCTAssertTrue(cell.label.contains("lịch hẹn"))
        cell.tap()
        let event = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'ặp thợ mộc'")).firstMatch
        XCTAssertTrue(event.waitForExistence(timeout: 15), "Bấm vào ngày phải thấy lịch hẹn của ngày đó")
        capture("11-tong-quan-chon-ngay")
    }

    private var rows: XCUIElementQuery {
        app.cells.containing(NSPredicate(format: "label CONTAINS 'ặp khách Pháp'"))
    }

    private func relaunch(_ arguments: [String]) {
        app.terminate()
        app.launchArguments = arguments
        app.launch()
    }

    private func say(_ sentence: String, review: Bool = true, shot: String? = nil) {
        let keyboard = app.buttons.matching(identifier: "Gõ câu lệnh").firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 30))
        keyboard.tap()
        let field = app.descendants(matching: .any)
            .matching(NSPredicate(format: "placeholderValue == 'Bạn cần ghi gì?'")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(sentence)
        if let shot { capture(shot) }
        app.buttons["Ghi"].tap()
        if review { _ = app.buttons["Lưu"].waitForExistence(timeout: 5) }
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
