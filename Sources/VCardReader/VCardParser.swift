//
//  VCardParser.swift
//  VCardReader
//

import CodePages
import Foundation

/// Reads content lines into cards.
///
/// The parser works on the bytes of the data, so that each property's value can be read with the character set it names.
/// Strings are made only for the names, parameters and values it keeps.
///
/// Lines are joined as each version of vCard describes:
/// - A line that begins with a space or a tab continues the line before it. vCard 3.0 and 4.0 ([RFC 6350] 3.2) remove
///   that first character. vCard 2.1 keeps it, because it folds lines at spaces that are part of the value.
/// - In a quoted-printable value, a line that ends with "=" continues on the next line, which needn't begin with a space.
/// - In a vCard 2.1 base64 value, the lines that follow continue it until a line that isn't base64, which is usually a
///   blank line.
struct VCardParser {
    static let space = UInt8(ascii: " ")
    static let tab = UInt8(ascii: "\t")
    static let lineFeed = UInt8(ascii: "\n")
    static let carriageReturn = UInt8(ascii: "\r")
    static let colon = UInt8(ascii: ":")
    static let semicolon = UInt8(ascii: ";")
    static let equals = UInt8(ascii: "=")
    static let comma = UInt8(ascii: ",")
    static let quote = UInt8(ascii: "\"")
    static let period = UInt8(ascii: ".")

    /// The parameters of vCard 2.1 that are written without a name and say how the value is encoded.
    static let encodingNames: Set<String> = ["QUOTED-PRINTABLE", "BASE64", "8BIT", "7BIT", "B"]

    private var cards: [VCard] = []
    /// The properties of the card being read, or nil between cards.
    private var properties: [VCardProperty]?
    private var isVersion21 = false
    /// Components inside a card, and outside any card, are skipped. This counts how deep the skipped one is.
    private var skippedDepth = 0
    private var issues: [String] = []

    static func parse(_ bytes: UnsafeBufferPointer<UInt8>) -> [VCard] {
        var parser = VCardParser()
        parser.read(bytes)
        if let properties = parser.properties {
            parser.issues.append("A VCARD has no END line and was ended at the end of the data.")
            parser.cards.append(VCard(properties: properties, issues: parser.issues))
            parser.issues = []
        }
        // Each card has the issues found while it was read. Issues after the last card go with it.
        if let last = parser.cards.indices.last {
            parser.cards[last].issues += parser.issues
        }
        return parser.cards
    }

    /// What a property's first line says about how its value continues onto the lines after it.
    private struct Continuation {
        var isQuotedPrintable = false
        var isBase64 = false

        init(_ line: UnsafeBufferPointer<UInt8>) {
            // The parameters are before the first colon that isn't in quotes.
            var index = 0
            var inQuotes = false
            var parametersEnd = line.count
            while index < line.count {
                let byte = line[index]
                if byte == VCardParser.quote {
                    inQuotes.toggle()
                } else if byte == VCardParser.colon && !inQuotes {
                    parametersEnd = index
                    break
                }
                index += 1
            }
            guard let semicolon = UnsafeBufferPointer(rebasing: line[..<parametersEnd]).firstIndex(of: VCardParser.semicolon) else {
                return
            }
            let parameters = UnsafeBufferPointer(rebasing: line[semicolon..<parametersEnd])
            isQuotedPrintable = ASCII.contains(parameters, uppercased: "QUOTED-PRINTABLE")
            isBase64 = ASCII.contains(parameters, uppercased: "BASE64")
        }
    }

    private mutating func read(_ bytes: UnsafeBufferPointer<UInt8>) {
        guard let base = bytes.baseAddress else {
            return
        }
        // The property being read. Most are one line, and are passed without being copied. One that continues on other
        // lines is copied into `joined`.
        var pending: (number: Int, start: Int, end: Int, continuation: Continuation)?
        var joined: [UInt8] = []
        var isJoined = false

        func lastByte() -> UInt8? {
            guard let line = pending else {
                return nil
            }
            if isJoined {
                return joined.last
            }
            return line.end > line.start ? base[line.end - 1] : nil
        }

        func startJoining() {
            if !isJoined, let line = pending {
                joined.removeAll(keepingCapacity: true)
                joined.append(contentsOf: UnsafeBufferPointer(start: base + line.start, count: line.end - line.start))
                isJoined = true
            }
        }

        var start = 0
        var number = 0
        while start < bytes.count {
            number += 1
            let lineStart = start
            var end: Int
            if let found = memchr(base + start, Int32(Self.lineFeed), bytes.count - start) {
                end = base.distance(to: found.assumingMemoryBound(to: UInt8.self))
            } else {
                end = bytes.count
            }
            start = end + 1
            if end > lineStart && base[end - 1] == Self.carriageReturn {
                end -= 1
            }
            let line = UnsafeBufferPointer(start: base + lineStart, count: end - lineStart)

            if let current = pending {
                let isVersion21 = self.isVersion21 && properties != nil
                if current.continuation.isQuotedPrintable && lastByte() == Self.equals {
                    // A soft line break: the "=" and the line break aren't part of the value.
                    startJoining()
                    joined.removeLast()
                    joined.append(contentsOf: line)
                    continue
                }
                if let first = line.first, first == Self.space || first == Self.tab {
                    startJoining()
                    joined.append(contentsOf: isVersion21 ? line : UnsafeBufferPointer(rebasing: line.dropFirst()))
                    continue
                }
                if isVersion21 && current.continuation.isBase64 && !line.isEmpty && ASCII.isBase64(line) {
                    startJoining()
                    joined.append(contentsOf: line)
                    continue
                }

                if isJoined {
                    joined.withUnsafeBufferPointer { handle($0, number: current.number) }
                } else {
                    handle(UnsafeBufferPointer(start: base + current.start, count: current.end - current.start), number: current.number)
                }
                isJoined = false
            }
            pending = (number, lineStart, end, Continuation(line))
        }

        if let current = pending {
            if isJoined {
                joined.withUnsafeBufferPointer { handle($0, number: current.number) }
            } else {
                handle(UnsafeBufferPointer(start: base + current.start, count: current.end - current.start), number: current.number)
            }
        }
    }

    private mutating func handle(_ line: UnsafeBufferPointer<UInt8>, number: Int) {
        // Empty lines and lines of spaces are skipped.
        guard line.contains(where: { $0 != Self.space && $0 != Self.tab }) else {
            return
        }

        if let (isBegin, name) = Self.beginOrEnd(line) {
            if isBegin {
                if skippedDepth > 0 {
                    skippedDepth += 1
                } else if properties == nil {
                    if name == "VCARD" {
                        properties = []
                        isVersion21 = false
                    } else {
                        skippedDepth = 1
                    }
                } else {
                    // vCard 2.1 writes the card of an AGENT inside the card it belongs to.
                    issues.append("Line \(number) begins a \(name) inside a VCARD, which was skipped.")
                    skippedDepth = 1
                }
                return
            }
            if skippedDepth > 0 {
                skippedDepth -= 1
            } else if let properties {
                if name == "VCARD" {
                    cards.append(VCard(properties: properties, issues: issues))
                    issues = []
                    self.properties = nil
                } else {
                    issues.append("Line \(number) ends a \(name) that wasn't begun.")
                }
            }
            return
        }

        guard properties != nil, skippedDepth == 0 else {
            return
        }
        guard let property = Self.parseLine(line, isVersion21: isVersion21) else {
            issues.append("Line \(number) isn't a property and was skipped.")
            return
        }
        if property.name == "VERSION" {
            isVersion21 = ASCII.trimmed(property.value).hasPrefix("2.")
        }
        properties?.append(property)
    }

    /// Whether a line is a `BEGIN:` or `END:` line, and the component's name in upper case if it is.
    static func beginOrEnd(_ line: UnsafeBufferPointer<UInt8>) -> (isBegin: Bool, name: String)? {
        let isBegin: Bool
        let nameStart: Int
        if line.count >= 6 && ASCII.hasPrefix(line, uppercased: "BEGIN:") {
            isBegin = true
            nameStart = 6
        } else if line.count >= 4 && ASCII.hasPrefix(line, uppercased: "END:") {
            isBegin = false
            nameStart = 4
        } else {
            return nil
        }
        return (isBegin, ASCII.uppercasedString(ASCII.trimmed(UnsafeBufferPointer(rebasing: line[nameStart...]))))
    }

    /// Reads `[group "."] name *(";" param) ":" value`. Parameter values can be quoted, and a quoted value can contain
    /// ";", ":" and ",". Returns nil for a line with no colon or no name.
    static func parseLine(_ line: UnsafeBufferPointer<UInt8>, isVersion21: Bool) -> VCardProperty? {
        var index = 0
        let count = line.count

        func readName() -> UnsafeBufferPointer<UInt8> {
            let start = index
            while index < count {
                let byte = line[index]
                if byte == semicolon || byte == colon || byte == equals {
                    break
                }
                index += 1
            }
            return ASCII.trimmed(UnsafeBufferPointer(rebasing: line[start..<index]))
        }

        var name = readName()
        var group: String?
        if let dot = name.lastIndex(of: period) {
            group = String(decoding: UnsafeBufferPointer(rebasing: name[..<dot]), as: UTF8.self)
            name = UnsafeBufferPointer(rebasing: name[(dot + 1)...])
        }
        guard !name.isEmpty else {
            return nil
        }

        var parameters: [VCardParameter] = []
        while index < count, line[index] == semicolon {
            index += 1
            let parameterName = readName()
            guard index < count, line[index] == equals else {
                // vCard 2.1 writes some parameters as a value alone, such as "WORK" for TYPE=WORK and
                // "QUOTED-PRINTABLE" for ENCODING=QUOTED-PRINTABLE.
                if !parameterName.isEmpty {
                    let value = ASCII.uppercasedString(parameterName)
                    parameters.append(VCardParameter(uppercasedName: encodingNames.contains(value) ? "ENCODING" : "TYPE",
                                                     values: [ASCII.string(parameterName)]))
                }
                continue
            }
            index += 1
            var values: [String] = []
            while true {
                var value: String
                if index < count, line[index] == quote {
                    index += 1
                    let start = index
                    while index < count, line[index] != quote {
                        index += 1
                    }
                    value = ASCII.string(UnsafeBufferPointer(rebasing: line[start..<index]))
                    index = min(index + 1, count)
                    // Anything between the closing quote and the next separator is kept, as some programs write it.
                    let extraStart = index
                    while index < count, line[index] != comma, line[index] != semicolon, line[index] != colon {
                        index += 1
                    }
                    if index > extraStart {
                        value += ASCII.string(UnsafeBufferPointer(rebasing: line[extraStart..<index]))
                    }
                } else {
                    let start = index
                    while index < count, line[index] != comma, line[index] != semicolon, line[index] != colon {
                        index += 1
                    }
                    value = ASCII.string(UnsafeBufferPointer(rebasing: line[start..<index]))
                }
                values.append(ParameterValue.decode(value))
                if index < count, line[index] == comma {
                    index += 1
                    continue
                }
                break
            }
            if !parameterName.isEmpty {
                parameters.append(VCardParameter(uppercasedName: ASCII.uppercasedString(parameterName), values: values))
            }
        }

        guard index < count, line[index] == colon else {
            return nil
        }
        let valueBytes = UnsafeBufferPointer(rebasing: line[(index + 1)...])
        let encoding = parameters.first { $0.name == "ENCODING" }?.values.first.map(ASCII.uppercased)
        let value: String
        if encoding == "QUOTED-PRINTABLE" || encoding == "BASE64" || encoding == "B" {
            // Encoded values are ASCII. They're decoded when they're read, with the character set the property names.
            value = ASCII.string(valueBytes)
        } else {
            value = CodePages.decodeLeniently(valueBytes, charset: parameters.first { $0.name == "CHARSET" }?.values.first)
        }
        return VCardProperty(group: group, uppercasedName: ASCII.uppercasedString(name), parameters: parameters,
                             value: value, isVersion21: isVersion21)
    }
}

/// RFC 6868's escapes in parameter values: `^n` for a line break, `^'` for a double quote and `^^` for a caret.
enum ParameterValue {
    static func decode(_ value: String) -> String {
        let caret = UInt8(ascii: "^")
        guard value.utf8.contains(caret) else {
            return value
        }

        var result: [UInt8] = []
        result.reserveCapacity(value.utf8.count)
        var iterator = value.utf8.makeIterator()
        while let byte = iterator.next() {
            guard byte == caret else {
                result.append(byte)
                continue
            }
            switch iterator.next() {
            case UInt8(ascii: "n"):
                result.append(UInt8(ascii: "\n"))
            case UInt8(ascii: "'"):
                result.append(UInt8(ascii: "\""))
            case caret:
                result.append(caret)
            case let other?:
                result.append(caret)
                result.append(other)
            case nil:
                result.append(caret)
            }
        }
        return String(decoding: result, as: UTF8.self)
    }
}
