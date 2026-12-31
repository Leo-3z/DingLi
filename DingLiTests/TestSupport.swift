import XCTest

enum TestRuntime {
    static var isStandalone = false
}

private struct StandaloneAssertionFailure: Error, CustomStringConvertible {
    let description: String
}

func expectTrue(
    _ expression: @autoclosure () throws -> Bool,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) throws {
    let value = try expression()
    guard !value else {
        return
    }
    let detail = message().nilIfEmpty ?? "Expected true"
    XCTFail(detail, file: file, line: line)
    if TestRuntime.isStandalone {
        throw StandaloneAssertionFailure(description: "\(file):\(line): \(detail)")
    }
}

func expectFalse(
    _ expression: @autoclosure () throws -> Bool,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) throws {
    try expectTrue(!(try expression()), message(), file: file, line: line)
}

func expectEqual<T: Equatable>(
    _ actual: @autoclosure () throws -> T,
    _ expected: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) throws {
    let actualValue = try actual()
    let expectedValue = try expected()
    guard actualValue == expectedValue else {
        let suffix = message().nilIfEmpty.map { " - \($0)" } ?? ""
        let detail = "期望 \(expectedValue)，实际 \(actualValue)\(suffix)"
        XCTFail(detail, file: file, line: line)
        if TestRuntime.isStandalone {
            throw StandaloneAssertionFailure(description: "\(file):\(line): \(detail)")
        }
        return
    }
}

func expectEqual<T: FloatingPoint>(
    _ actual: @autoclosure () throws -> T,
    _ expected: @autoclosure () throws -> T,
    accuracy: T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) throws {
    let actualValue = try actual()
    let expectedValue = try expected()
    guard abs(actualValue - expectedValue) <= accuracy else {
        let suffix = message().nilIfEmpty.map { " - \($0)" } ?? ""
        let detail = "期望 \(expectedValue) ± \(accuracy)，实际 \(actualValue)\(suffix)"
        XCTFail(detail, file: file, line: line)
        if TestRuntime.isStandalone {
            throw StandaloneAssertionFailure(description: "\(file):\(line): \(detail)")
        }
        return
    }
}

func expectThrowsError(
    _ expression: @autoclosure () throws -> Any,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) throws {
    var didThrow = false
    do {
        _ = try expression()
    } catch {
        didThrow = true
    }
    guard didThrow else {
        let detail = message().nilIfEmpty ?? "Expected expression to throw"
        XCTFail(detail, file: file, line: line)
        if TestRuntime.isStandalone {
            throw StandaloneAssertionFailure(description: "\(file):\(line): \(detail)")
        }
        return
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
