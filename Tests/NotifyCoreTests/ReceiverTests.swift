import XCTest
@testable import NotifyCore

final class ReceiverTests: XCTestCase {

    private final class Box: @unchecked Sendable {
        var payloads: [(HookPayload, UUID)] = []
    }

    private func start(_ receiver: HookReceiver) async throws {
        let ready = expectation(description: "listening")
        receiver.onStatusChange = { status in
            if case .listening = status { ready.fulfill() }
            if case .failed(let message) = status { XCTFail("receiver failed: \(message)") }
        }
        try receiver.start()
        await fulfillment(of: [ready], timeout: 5)
    }

    private func post(port: UInt16, token: String?, body: String, timeout: TimeInterval = 10) async -> (Int, String) {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/event")!)
        request.httpMethod = "POST"
        request.httpBody = Data(body.utf8)
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        do {
            let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            return (status, String(decoding: data, as: UTF8.self))
        } catch {
            return (-1, String(describing: error))
        }
    }

    func testRefusesNonLoopbackHost() {
        let receiver = HookReceiver(config: .init(host: "0.0.0.0", port: 47651, token: "t"))
        XCTAssertThrowsError(try receiver.start()) { error in
            XCTAssertEqual(error as? HookReceiver.StartError, .nonLoopbackHost)
        }
    }

    func testMissingTokenIsRejectedAndStoresNothing() async throws {
        let receiver = HookReceiver(config: .init(port: 47652, token: "right"))
        let box = Box()
        receiver.onPayload = { payload, id in box.payloads.append((payload, id)) }
        try await start(receiver)
        defer { receiver.stop() }

        let (status, body) = await post(port: 47652, token: nil, body: #"{"hook_event_name":"Stop"}"#)
        XCTAssertEqual(status, 401)
        XCTAssertTrue(body.isEmpty)
        XCTAssertTrue(box.payloads.isEmpty)
    }

    func testStopEventIsAcceptedWithEmptyBody() async throws {
        let receiver = HookReceiver(config: .init(port: 47653, token: "right"))
        let box = Box()
        let received = expectation(description: "payload")
        receiver.onPayload = { payload, id in
            box.payloads.append((payload, id))
            received.fulfill()
        }
        try await start(receiver)
        defer { receiver.stop() }

        let (status, body) = await post(
            port: 47653,
            token: "right",
            body: #"{"hook_event_name":"Stop","session_id":"s1","last_assistant_message":"done"}"#
        )
        await fulfillment(of: [received], timeout: 5)
        XCTAssertEqual(status, 204)
        XCTAssertTrue(body.isEmpty, "non decision paths must never carry a body")
        XCTAssertEqual(box.payloads.first?.0.hookEventName, "Stop")
    }

    func testPermissionRequestHoldsUntilDecisionThenReturnsAllowJSON() async throws {
        let receiver = HookReceiver(config: .init(port: 47654, token: "right", interactive: true, decisionTimeout: 20))
        let box = Box()
        let received = expectation(description: "pending")
        receiver.onPayload = { payload, id in
            box.payloads.append((payload, id))
            received.fulfill()
        }
        try await start(receiver)
        defer { receiver.stop() }

        let responseTask = Task {
            await post(
                port: 47654,
                token: "right",
                body: #"{"hook_event_name":"PermissionRequest","session_id":"s1","tool_name":"Bash","tool_input":{"command":"ls"}}"#,
                timeout: 20
            )
        }

        await fulfillment(of: [received], timeout: 10)
        let pendingId = try XCTUnwrap(box.payloads.first?.1)
        let resolved = await receiver.broker.resolve(id: pendingId, decision: .allow(updatedInputJSON: nil))
        XCTAssertTrue(resolved, "the pending request must still be waiting")

        let (status, body) = await responseTask.value
        XCTAssertEqual(status, 200)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
        let output = try XCTUnwrap(object["hookSpecificOutput"] as? [String: Any])
        XCTAssertEqual(output["hookEventName"] as? String, "PermissionRequest")
        let decision = try XCTUnwrap(output["decision"] as? [String: Any])
        XCTAssertEqual(decision["behavior"] as? String, "allow")
    }

    func testPermissionRequestWithoutDecisionReturnsEmpty204() async throws {
        let receiver = HookReceiver(config: .init(port: 47655, token: "right", interactive: true, decisionTimeout: 0.4))
        let box = Box()
        let received = expectation(description: "pending")
        receiver.onPayload = { payload, id in
            box.payloads.append((payload, id))
            received.fulfill()
        }
        try await start(receiver)
        defer { receiver.stop() }

        let responseTask = Task {
            await post(
                port: 47655,
                token: "right",
                body: #"{"hook_event_name":"PermissionRequest","session_id":"s1","tool_name":"Bash"}"#,
                timeout: 15
            )
        }
        await fulfillment(of: [received], timeout: 10)
        let (status, body) = await responseTask.value
        XCTAssertEqual(status, 204)
        XCTAssertTrue(body.isEmpty)
    }

    func testSecondReceiverOnSamePortReportsPortBusy() async throws {
        let holder = HookReceiver(config: .init(port: 47657, token: "right"))
        try await start(holder)
        defer { holder.stop() }

        let second = HookReceiver(config: .init(port: 47657, token: "right"))
        let busy = expectation(description: "port busy")
        second.onStatusChange = { status in
            if case .portBusy(let port) = status {
                XCTAssertEqual(port, 47657)
                busy.fulfill()
            }
            if case .failed(let message) = status {
                XCTFail("unexpected failure: \(message)")
            }
        }
        try second.start()
        await fulfillment(of: [busy], timeout: 5)
        second.stop()
    }

    func testUnknownPathAndMethodAreRejected() async throws {
        let receiver = HookReceiver(config: .init(port: 47656, token: "right"))
        try await start(receiver)
        defer { receiver.stop() }

        var request = URLRequest(url: URL(string: "http://127.0.0.1:47656/other")!)
        request.httpMethod = "POST"
        request.setValue("Bearer right", forHTTPHeaderField: "Authorization")
        request.httpBody = Data(#"{"hook_event_name":"Stop"}"#.utf8)
        let (_, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 404)
    }
}
