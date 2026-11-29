import XCTest
@testable import NotifyCore

final class HookResponseTests: XCTestCase {

    private func json(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func testAllowResponseMatchesDocumentedSchema() throws {
        let body = try json(Decision.allow(updatedInputJSON: nil).responseJSON())
        let output = try XCTUnwrap(body["hookSpecificOutput"] as? [String: Any])
        XCTAssertEqual(output["hookEventName"] as? String, "PermissionRequest")
        let decision = try XCTUnwrap(output["decision"] as? [String: Any])
        XCTAssertEqual(decision["behavior"] as? String, "allow")
    }

    func testAllowWithUpdatedInputKeepsObject() throws {
        let body = try json(Decision.allow(updatedInputJSON: "{\"command\":\"ls\"}").responseJSON())
        let output = try XCTUnwrap(body["hookSpecificOutput"] as? [String: Any])
        let decision = try XCTUnwrap(output["decision"] as? [String: Any])
        let updated = try XCTUnwrap(decision["updatedInput"] as? [String: Any])
        XCTAssertEqual(updated["command"] as? String, "ls")
    }

    func testDenyResponseCarriesMessage() throws {
        let body = try json(Decision.deny(message: "No thanks", interrupt: false).responseJSON())
        let output = try XCTUnwrap(body["hookSpecificOutput"] as? [String: Any])
        let decision = try XCTUnwrap(output["decision"] as? [String: Any])
        XCTAssertEqual(decision["behavior"] as? String, "deny")
        XCTAssertEqual(decision["message"] as? String, "No thanks")
        XCTAssertEqual(decision["interrupt"] as? Bool, false)
    }

    func testNoDecisionFieldEverLeaksIntoEmptyResponses() {
        for status in [200, 204, 401, 404, 405, 413, 400] {
            let response = HTTPResponse.empty(status, "x")
            XCTAssertTrue(response.body.isEmpty, "status \(status) carried a body")
        }
    }

    func testUnknownNotificationTypeStillMapsToGeneric() throws {
        let payload = try HookPayload.decode(Data("""
        {"hook_event_name":"Notification","notification_type":"something_new","message":"hi","session_id":"s1"}
        """.utf8))
        XCTAssertEqual(CategoryMap.category(for: payload), .generic)
        let event = CategoryMap.storedEvent(from: payload)
        XCTAssertEqual(event.body, "hi")
    }

    func testUnknownFieldsDoNotDropEvent() throws {
        let payload = try HookPayload.decode(Data("""
        {"hook_event_name":"Stop","last_assistant_message":"done","brand_new_field":{"a":1},"session_id":"s1"}
        """.utf8))
        XCTAssertEqual(payload.unknownKeys, ["brand_new_field"])
        XCTAssertEqual(CategoryMap.category(for: payload), .taskComplete)
    }

    func testWronglyTypedFieldDoesNotThrow() throws {
        let payload = try HookPayload.decode(Data("""
        {"hook_event_name":"Notification","message":123,"notification_type":true}
        """.utf8))
        XCTAssertEqual(payload.message, "123")
    }

    func testCategoryMappingOfAllFourSignals() throws {
        let cases: [(String, EventCategory)] = [
            (#"{"hook_event_name":"PermissionRequest","tool_name":"Bash"}"#, .permissionRequest),
            (#"{"hook_event_name":"Notification","notification_type":"permission_prompt"}"#, .permissionRequest),
            (#"{"hook_event_name":"Notification","notification_type":"elicitation_dialog"}"#, .question),
            (#"{"hook_event_name":"Notification","notification_type":"agent_needs_input"}"#, .question),
            (#"{"hook_event_name":"Stop"}"#, .taskComplete),
            (#"{"hook_event_name":"Notification","notification_type":"agent_completed"}"#, .taskComplete),
            (#"{"hook_event_name":"StopFailure","error":"rate_limit"}"#, .error)
        ]
        for (json, expected) in cases {
            let payload = try HookPayload.decode(Data(json.utf8))
            XCTAssertEqual(CategoryMap.category(for: payload), expected, json)
        }
    }

    func testRateLimitErrorRendersCategoryText() throws {
        let payload = try HookPayload.decode(Data(#"{"hook_event_name":"StopFailure","error":"rate_limit"}"#.utf8))
        let event = CategoryMap.storedEvent(from: payload)
        XCTAssertEqual(event.body, "Rate limit reached")
    }

    func testDedupeWindowCollapsesPermissionAndPermissionPrompt() {
        var window = DedupeWindow(window: 8)
        let key = DedupeWindow.key(sessionId: "s1", toolName: "Bash")
        let start = Date()
        XCTAssertFalse(window.isDuplicate(key: key, at: start))
        XCTAssertTrue(window.isDuplicate(key: key, at: start.addingTimeInterval(6)))
        XCTAssertFalse(window.isDuplicate(key: key, at: start.addingTimeInterval(10)))
        XCTAssertFalse(window.isDuplicate(key: DedupeWindow.key(sessionId: "s2", toolName: "Bash"), at: start))
    }

    func testAskQuestionParsing() throws {
        let input = """
        {"questions":[{"question":"Which database?","header":"DB","options":[{"label":"Postgres","description":"SQL"},{"label":"SQLite"}],"multiSelect":false}]}
        """
        let questions = QuestionParser.parse(toolInputJSON: input)
        XCTAssertEqual(questions.count, 1)
        XCTAssertEqual(questions[0].question, "Which database?")
        XCTAssertEqual(questions[0].options.map(\.label), ["Postgres", "SQLite"])
    }

    func testAskQuestionParserIgnoresForeignShapes() {
        XCTAssertTrue(QuestionParser.parse(toolInputJSON: "{\"command\":\"ls\"}").isEmpty)
        XCTAssertTrue(QuestionParser.parse(toolInputJSON: nil).isEmpty)
        XCTAssertTrue(QuestionParser.parse(toolInputJSON: "not json").isEmpty)
    }

    func testBrokerReturnsDecisionAndNilOnTimeout() async {
        let broker = DecisionBroker()
        let id = UUID()
        await broker.register(.init(id: id, payload: HookPayload(hookEventName: "PermissionRequest")))

        Task {
            try? await Task.sleep(nanoseconds: 50_000_000)
            await broker.resolve(id: id, decision: .deny(message: "no", interrupt: false))
        }
        let decision = await broker.waitForDecision(id: id, timeout: 2)
        XCTAssertEqual(decision, .deny(message: "no", interrupt: false))

        let timedOut = await broker.waitForDecision(id: UUID(), timeout: 0.05)
        XCTAssertNil(timedOut)
    }

    func testStoreRoundTripAndLimit() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("events.json")

        let store = EventStore(fileURL: url, limit: 3)
        for index in 0..<5 {
            await store.append(StoredEvent(category: .generic, hookEventName: "Notification", sessionId: "s", projectName: "p", cwd: nil, title: "t\(index)", body: "b"))
        }
        let reloaded = EventStore(fileURL: url, limit: 3)
        let events = await reloaded.load()
        XCTAssertEqual(events.count, 3)
        XCTAssertEqual(events.last?.title, "t4")
    }
}
