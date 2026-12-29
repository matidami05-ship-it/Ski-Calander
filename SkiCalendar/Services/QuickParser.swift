import Foundation

/// Turns "Dinner with Sam Friday 6pm for 2 hours at Culver's" into the parts of an event.
struct QuickParse {
    var title: String
    var start: Date?
    var end: Date?
    var isAllDay = false
    var location: String?
    var repeats: Repeats?

    static func parse(_ text: String, defaultMinutes: Int) -> QuickParse {
        var rest = text
        var result = QuickParse(title: text)

        // Repeats. "every monday" keeps "monday" so the date is still found.
        let phrases: [(String, Repeats)] = [
            (#"\b(every other week|every 2 weeks|biweekly)\b"#, .biweekly),
            (#"\b(every day|daily)\b"#, .daily),
            (#"\b(every week|weekly)\b"#, .weekly),
            (#"\b(every month|monthly)\b"#, .monthly),
            (#"\b(every year|yearly|annually)\b"#, .yearly)
        ]
        for (pattern, choice) in phrases where result.repeats == nil {
            if let range = find(pattern, in: rest) {
                result.repeats = choice
                rest.removeSubrange(range)
            }
        }
        if result.repeats == nil,
           let range = find(#"\bevery (?=(mon|tues|wednes|thurs|fri|satur|sun)day\b)"#, in: rest) {
            result.repeats = .weekly
            rest.removeSubrange(range)
        }

        // Length, such as "for 2 hours" or "for 45 min".
        var minutes: Double?
        if let range = find(#"\bfor (half an|an|a|\d+(\.\d+)?) ?(minutes?|mins?|hours?|hrs?|h|m)\b"#, in: rest) {
            let phrase = rest[range].lowercased()
            let isHours = phrase.hasSuffix("h") || phrase.contains("hour") || phrase.contains("hr")
            var amount = 1.0
            if phrase.contains("half an") {
                amount = 0.5
            } else if let number = find(#"\d+(\.\d+)?"#, in: phrase) {
                amount = Double(phrase[number]) ?? 1
            }
            minutes = isHours ? amount * 60 : amount
            rest.removeSubrange(range)
        }

        var saysAllDay = false
        if let range = find(#"\ball[ -]day\b"#, in: rest) {
            saysAllDay = true
            rest.removeSubrange(range)
        }

        // The date and time.
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
           let match = detector.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)),
           let date = match.date,
           let range = Range(match.range, in: rest) {
            let phrase = String(rest[range])
            let timePattern = #"\d ?(a|p)\.?m?\b|\d:\d\d|\bat \d|\b(noon|midnight|morning|afternoon|evening|tonight)\b"#
            let hasTime = find(timePattern, in: phrase) != nil
            result.start = date
            if saysAllDay || !hasTime {
                result.isAllDay = true
                result.start = Cal.day(date)
                result.end = result.start
            } else {
                var length = Double(defaultMinutes) * 60
                if let minutes {
                    length = minutes * 60
                } else if match.duration > 0 {
                    length = match.duration
                }
                result.end = date.addingTimeInterval(length)
            }
            rest.removeSubrange(range)
        } else if saysAllDay {
            result.isAllDay = true
        }

        // Whatever follows "at" or "@" once the time is gone is the place.
        if let range = find(#"(^|\s)(at |@ ?)\S.*$"#, in: rest) {
            let place = rest[range]
                .trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: #"^(at |@ ?)"#, with: "", options: [.regularExpression, .caseInsensitive])
            rest.removeSubrange(range)
            result.location = clean(place)
        }

        let title = clean(rest)
        result.title = title.isEmpty ? text.trimmingCharacters(in: .whitespaces) : title
        return result
    }

    private static func find(_ pattern: String, in text: String) -> Range<String.Index>? {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive])
    }

    /// Removes doubled spaces and connecting words left hanging at the end.
    private static func clean(_ text: String) -> String {
        text
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"[\s,\-]*\b(on|at|from|for)?[\s,\-]*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
