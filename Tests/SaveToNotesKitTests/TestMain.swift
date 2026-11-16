import Foundation

enum TestFailure: Error, CustomStringConvertible {
    case message(String)
    var description: String {
        switch self { case .message(let text): return text }
    }
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw TestFailure.message(message) }
}

func require<T>(_ value: T?, _ message: String) throws -> T {
    guard let value else { throw TestFailure.message(message) }
    return value
}

@main
struct TestMain {
    static func main() async {
        do {
            try ImageCropperTests.run()
            try await SessionStoreTests.run()
            print("PASS: 5 SaveToNotes core tests")
        } catch {
            print("FAIL: \(error)")
            exit(1)
        }
    }
}
