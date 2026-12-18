import Foundation

/// The type picker's A-Z list: catalogue entries grouped under their first letter.
enum WorkoutTypeSections {
    struct Section: Equatable {
        let letter: String
        let names: [String]
    }

    /// Shown for a name that does not start with a letter or digit.
    static let otherLetter = "#"

    /// Names sorted case-insensitively and grouped by first letter, letters in order.
    static func sections(_ names: [String]) -> [Section] {
        let sorted = names.sorted { $0.lowercased() < $1.lowercased() }
        var sections: [Section] = []
        for name in sorted {
            let letter = letter(of: name)
            if let last = sections.last, last.letter == letter {
                sections[sections.count - 1] = Section(letter: letter, names: last.names + [name])
            } else {
                sections.append(Section(letter: letter, names: [name]))
            }
        }
        return sections
    }

    static func letter(of name: String) -> String {
        guard let first = name.first, first.isLetter || first.isNumber else { return otherLetter }
        return String(first).uppercased()
    }
}
