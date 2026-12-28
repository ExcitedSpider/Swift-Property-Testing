/// A type with its own text for reports.
///
/// Conform to it in your tests when the usual description of a type is too long or says too little, but must not
/// change. It is used wherever a report shows a value, also inside arrays, sets, dictionaries, optionals and tuples, but
/// not inside other types.
public protocol CustomReportStringConvertible {
    /// The text that stands for this value in a report. It can have several lines.
    var reportDescription: String { get }
}

package func describe(_ values: Any...) -> String {
    // Quote strings, or an empty one would be invisible.
    values.map { special($0) ?? ($0 as? String)?.debugDescription ?? String(describing: $0) }.joined(separator: ", ")
}

/// The text of a value that Swift does not describe as a report needs it, or nil.
private func special(_ value: Any) -> String? {
    let mirror = Mirror(reflecting: value)
    // Before the cast, which looks through an optional.
    if mirror.displayStyle == .optional {
        return mirror.children.first.flatMap { special($0.value) }.map { "Optional(\($0))" }
    }
    if let value = value as? any CustomReportStringConvertible { return value.reportDescription }
    if let text = value as? String { return multilineLiteral(text) }

    switch mirror.displayStyle {
    case .set, .dictionary:
        return describeUnordered(value, mirror)
    case .collection:
        // Only with a special element, since a type can have a description of its own.
        guard !(value is any CustomStringConvertible) || value is [Any] else { return nil }
        let texts = mirror.children.map { special($0.value) }
        guard texts.contains(where: { $0 != nil }) else { return nil }
        return "[" + zip(mirror.children, texts).map { $1 ?? String(reflecting: $0.value) }.joined(separator: ", ") + "]"
    case .tuple:
        let texts = mirror.children.map { special($0.value) }
        guard texts.contains(where: { $0 != nil }) else { return nil }
        return "(" + zip(mirror.children, texts).map { child, text in
            // Without a label, it is a number such as ".0".
            let label = child.label.flatMap { $0.hasPrefix(".") ? nil : $0 + ": " } ?? ""
            return label + (text ?? String(reflecting: child.value))
        }.joined(separator: ", ") + ")"
    default:
        return nil
    }
}

/// A long text with several lines, such as a message, as Swift writes it. Short ones are easier to compare on one line.
private func multilineLiteral(_ text: String) -> String? {
    guard text.count > 60, text.contains("\n") else { return nil }
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
        String(line).debugDescription.dropFirst().dropLast().replacing("\\\"", with: "\"")
    }
    return (["\"\"\""] + lines + ["\"\"\""]).joined(separator: "\n")
}

/// A set or dictionary in a fixed order, since its own differs between processes.
private func describeUnordered(_ value: Any, _ mirror: Mirror) -> String {
    if mirror.children.isEmpty { return String(describing: value) }
    let elements = mirror.children.map { child -> (key: Any, text: String) in
        // The elements of a dictionary are pairs.
        let parts = mirror.displayStyle == .set ? [child.value] : Mirror(reflecting: child.value).children.map(\.value)
        return (parts[0], parts.map { special($0) ?? String(reflecting: $0) }.joined(separator: ": "))
    }
    let sorted = elements.sorted { a, b in
        if let key = a.key as? any Comparable, let isLess = isLess(key, b.key) { return isLess }
        return a.text < b.text
    }
    return "[" + sorted.map(\.text).joined(separator: ", ") + "]"
}

private func isLess<T: Comparable>(_ a: T, _ b: Any) -> Bool? { (b as? T).map { a < $0 } }
