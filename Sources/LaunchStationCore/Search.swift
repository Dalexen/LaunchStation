import Foundation

/// Ranks apps against what was typed.
public enum AppSearch {
    /// Text without case, accents or width differences.
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// Apps matching the query, best first.
    public static func rank(_ query: String, in apps: [AppRecord]) -> [AppRecord] {
        let needle = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !needle.isEmpty else { return [] }
        return apps.compactMap { app -> (AppRecord, Int)? in
            let best = [score(needle, app.name), app.fileName == app.name ? nil : score(needle, app.fileName)]
                .compactMap { $0 }.max()
            return best.map { (app, $0) }
        }
        .sorted { a, b in a.1 != b.1 ? a.1 > b.1 : Layout.byName(a.0, b.0) }
        .map(\.0)
    }

    /// How well a name matches, or nil. Exact beats prefix, then word starts, initials, anywhere, and scattered letters.
    static func score(_ needle: String, _ name: String) -> Int? {
        let hay = fold(name)
        if hay == needle { return 1000 }
        if hay.hasPrefix(needle) { return 900 }
        let words = splitWords(name).map(fold)
        if words.contains(where: { $0.hasPrefix(needle) }) { return 800 }
        // Every typed word starts a word of the name, in any order: "studio visual".
        let typed = needle.split(separator: " ").map(String.init)
        if typed.count > 1, typed.allSatisfy({ part in words.contains { $0.hasPrefix(part) } }) { return 750 }
        let compact = needle.replacingOccurrences(of: " ", with: "")
        if compact.count > 1, words.compactMap(\.first).map(String.init).joined().hasPrefix(compact) { return 700 }
        if hay.contains(needle) { return 600 }
        guard compact.count > 2 else { return nil }
        // Letters in order, starting at a word, and reasonably close together: "phshp".
        guard words.contains(where: { $0.first == compact.first }) else { return nil }
        var index = hay.startIndex, first: String.Index?, last = hay.startIndex
        for letter in compact {
            guard let found = hay[index...].firstIndex(of: letter) else { return nil }
            if first == nil { first = found }
            last = found
            index = hay.index(after: found)
        }
        let span = hay.distance(from: first!, to: last) + 1
        return span <= compact.count * 2 ? 300 - span : nil
    }

    /// Splits on punctuation and on capitals, so "coconutBattery" has the word "Battery".
    static func splitWords(_ name: String) -> [String] {
        var words: [String] = [], current = "", previous: Character?
        for character in name {
            if !character.isLetter && !character.isNumber {
                if !current.isEmpty { words.append(current); current = "" }
            } else {
                if character.isUppercase, previous?.isLowercase == true, !current.isEmpty {
                    words.append(current); current = ""
                }
                current.append(character)
            }
            previous = character
        }
        if !current.isEmpty { words.append(current) }
        return words
    }
}
