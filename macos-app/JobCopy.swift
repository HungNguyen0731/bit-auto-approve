import Foundation

enum JobCopy {
    /// "Duyệt dev (bản sao)", then "(bản sao 2)". Copying a copy counts on instead of piling up suffixes.
    static func name(of original: String, existing: [String]) -> String {
        let base = original.replacingOccurrences(of: #" \(bản sao( \d+)?\)$"#, with: "", options: .regularExpression)
        let taken = Set(existing.map { $0.lowercased() })
        var number = 1
        while true {
            let name = number == 1 ? "\(base) (bản sao)" : "\(base) (bản sao \(number))"
            if !taken.contains(name.lowercased()) { return name }
            number += 1
        }
    }
}
