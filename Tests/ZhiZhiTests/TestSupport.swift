import Foundation

let projectRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
let fixtureDirectory = projectRoot.appendingPathComponent("Tests/Fixtures")

struct TestFailure: Error {
    let message: String
}

var testAssertions = 0
var testFailures: [String] = []

func recordFailure(_ message: String, file: StaticString = #filePath, line: UInt = #line) {
    let fileName = URL(fileURLWithPath: "\(file)").lastPathComponent
    testFailures.append("\(fileName):\(line): \(message)")
}

func fail(_ message: String = "Test failed", file: StaticString = #filePath, line: UInt = #line) {
    testAssertions += 1
    recordFailure(message, file: file, line: line)
}

func expectTrue(_ condition: @autoclosure () -> Bool, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    testAssertions += 1
    if !condition() {
        let suffix = message().isEmpty ? "" : " — \(message())"
        recordFailure("expected true\(suffix)", file: file, line: line)
    }
}

func expectFalse(_ condition: @autoclosure () -> Bool, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    testAssertions += 1
    if condition() {
        let suffix = message().isEmpty ? "" : " — \(message())"
        recordFailure("expected false\(suffix)", file: file, line: line)
    }
}

func expectEqual<T: Equatable>(_ lhs: @autoclosure () -> T, _ rhs: @autoclosure () -> T, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    testAssertions += 1
    let a = lhs()
    let b = rhs()
    if a != b {
        let suffix = message().isEmpty ? "" : " — \(message())"
        recordFailure("expected \(b), got \(a)\(suffix)", file: file, line: line)
    }
}

func expectEqual<T: FloatingPoint>(_ lhs: @autoclosure () -> T, _ rhs: @autoclosure () -> T, accuracy: T, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    testAssertions += 1
    let a = lhs()
    let b = rhs()
    if abs(a - b) > accuracy {
        let suffix = message().isEmpty ? "" : " — \(message())"
        recordFailure("expected \(b) ± \(accuracy), got \(a)\(suffix)", file: file, line: line)
    }
}

func expectNotEqual<T: Equatable>(_ lhs: @autoclosure () -> T, _ rhs: @autoclosure () -> T, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    testAssertions += 1
    let a = lhs()
    let b = rhs()
    if a == b {
        let suffix = message().isEmpty ? "" : " — \(message())"
        recordFailure("expected values to differ, both are \(a)\(suffix)", file: file, line: line)
    }
}

func expectGreaterThan<T: Comparable>(_ lhs: @autoclosure () -> T, _ rhs: @autoclosure () -> T, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    testAssertions += 1
    let a = lhs(); let b = rhs()
    if !(a > b) {
        let suffix = message().isEmpty ? "" : " — \(message())"
        recordFailure("expected \(a) > \(b)\(suffix)", file: file, line: line)
    }
}

func expectLessThan<T: Comparable>(_ lhs: @autoclosure () -> T, _ rhs: @autoclosure () -> T, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    testAssertions += 1
    let a = lhs(); let b = rhs()
    if !(a < b) {
        let suffix = message().isEmpty ? "" : " — \(message())"
        recordFailure("expected \(a) < \(b)\(suffix)", file: file, line: line)
    }
}

func expectLessThanOrEqual<T: Comparable>(_ lhs: @autoclosure () -> T, _ rhs: @autoclosure () -> T, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    testAssertions += 1
    let a = lhs(); let b = rhs()
    if !(a <= b) {
        let suffix = message().isEmpty ? "" : " — \(message())"
        recordFailure("expected \(a) <= \(b)\(suffix)", file: file, line: line)
    }
}

func expectNil<T>(_ value: @autoclosure () -> T?, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    testAssertions += 1
    if let value = value() {
        let suffix = message().isEmpty ? "" : " — \(message())"
        recordFailure("expected nil, got \(value)\(suffix)", file: file, line: line)
    }
}

func expectNotNil<T>(_ value: @autoclosure () -> T?, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    testAssertions += 1
    if value() == nil {
        let suffix = message().isEmpty ? "" : " — \(message())"
        recordFailure("expected non-nil value\(suffix)", file: file, line: line)
    }
}

func unwrap<T>(_ value: T?, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) throws -> T {
    testAssertions += 1
    guard let value = value else {
        let suffix = message().isEmpty ? "" : " — \(message())"
        recordFailure("unexpected nil\(suffix)", file: file, line: line)
        throw TestFailure(message: "unexpected nil\(suffix)")
    }
    return value
}

func expectThrows<T>(_ expression: @autoclosure () throws -> T, file: StaticString = #filePath, line: UInt = #line, _ handler: (Error) -> Void = { _ in }) {
    testAssertions += 1
    do {
        _ = try expression()
        recordFailure("expected an error to be thrown", file: file, line: line)
    } catch {
        handler(error)
    }
}
