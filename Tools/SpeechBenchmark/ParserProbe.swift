import Foundation

@main struct ParserProbe {
    static func main() throws {
        NSTimeZone.default = TimeZone(identifier: "America/Chicago")!
        let now = ISO8601DateFormatter().date(from: "2026-12-10T15:00:00Z")!
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(identifier: "America/Chicago")!
        let texts = try JSONDecoder().decode([String].self, from: FileHandle.standardInput.readDataToEndOfFile())
        let output = texts.map { text in
            OfflineNLP.parse(text, now: now).map { task -> [String: Any] in
                ["title": task.title, "minutes": task.estimatedMinutes,
                 "start": task.scheduledStart.map(formatter.string) as Any? ?? NSNull(),
                 "day": task.targetDay.map(formatter.string) as Any? ?? NSNull()]
            }
        }
        FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: output, options: [.sortedKeys]))
    }
}
