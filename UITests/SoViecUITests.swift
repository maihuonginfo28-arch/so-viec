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
        say("Nhắc tôi gọi xưởng gỗ")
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
        say("Xong việc gọi xưởng gỗ")
        XCTAssertTrue(app.staticTexts["Đã đánh dấu xong: Gọi xưởng gỗ"].waitForExistence(timeout: 15))
        app.buttons["Đóng"].tap()

        app.tabBars.buttons["Cài đặt"].tap()
        XCTAssertTrue(app.staticTexts["Nối lịch Outlook"].waitForExistence(timeout: 10)
            || app.staticTexts["NỐI LỊCH OUTLOOK"].exists)
        capture("5-cai-dat")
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

    private func say(_ sentence: String) {
        let keyboard = app.buttons.matching(identifier: "Gõ câu lệnh").firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 30))
        keyboard.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.typeText(sentence)
        app.alerts.buttons["Ghi"].tap()
        _ = app.buttons["Lưu"].waitForExistence(timeout: 5)
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
