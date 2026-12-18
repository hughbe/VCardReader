//
//  VCardProperty.swift
//  VCardReader
//

import CodePages
import Foundation

/// A property of a vCard, such as `FN:Alice Smith` or `item1.EMAIL;TYPE=INTERNET:alice@example.com`.
///
/// The value is kept as written, apart from line folding and the character set. Use ``text`` for a property whose value
/// is text, which undoes quoted-printable encoding and the escaping vCard gives text, and ``data`` for a value stored in
/// base64 or in a `data:` URL.
public struct VCardProperty: Sendable, Hashable {
    /// The group before the name, such as "item1" in `item1.EMAIL`. Apple's Contacts uses groups to give a property a
    /// label with `X-ABLabel`.
    public var group: String?
    /// The property's name, in upper case, such as "FN" or "X-MS-OL-DESIGN".
    public var name: String
    /// The parameters between the name and the colon, in the order they're written. A vCard 2.1 parameter written as a
    /// value alone, such as `WORK` in `TEL;WORK:...`, is read as `TYPE=WORK`, and one of `QUOTED-PRINTABLE`, `BASE64`,
    /// `8BIT` and `7BIT` as `ENCODING`.
    public var parameters: [VCardParameter]
    /// The value after the colon, as written. A value in a character set that a `CHARSET` parameter names has been read
    /// with it. A quoted-printable or base64 value hasn't been decoded.
    public var value: String
    /// Whether the property is in a vCard 2.1, where a backslash escapes only a semicolon.
    var isVersion21: Bool

    public init(group: String? = nil, name: String, parameters: [VCardParameter] = [], value: String) {
        self.group = group
        self.name = ASCII.uppercased(name)
        self.parameters = parameters
        self.value = value
        self.isVersion21 = false
    }

    init(group: String?, uppercasedName name: String, parameters: [VCardParameter], value: String, isVersion21: Bool) {
        self.group = group
        self.name = name
        self.parameters = parameters
        self.value = value
        self.isVersion21 = isVersion21
    }

    /// The first value of the parameter with this name, compared without regard to case, or nil if there isn't one.
    public func parameter(_ name: String) -> String? {
        let name = ASCII.uppercased(name)
        return parameters.first { $0.name == name }?.values.first
    }

    /// Every value of the parameters with this name.
    public func parameterValues(_ name: String) -> [String] {
        let name = ASCII.uppercased(name)
        return parameters.filter { $0.name == name }.flatMap(\.values)
    }

    /// The `TYPE` values in upper case, such as ["WORK", "VOICE"], with "PREF" left out. vCard 3.0 can write several in
    /// one parameter separated by commas, and vCard 4.0 in quotes, and these are split.
    public var types: [String] {
        return typesAndPreference.types
    }

    /// How much the property is preferred over others with the same name: 1 is the most preferred. This is the `PREF`
    /// parameter of vCard 4.0, or 1 for vCard 2.1 and 3.0's `TYPE=PREF`. Nil if neither is written.
    public var preference: Int? {
        return typesAndPreference.preference
    }

    /// The types and the preference, read in one pass over the parameters.
    var typesAndPreference: (types: [String], preference: Int?) {
        var types: [String] = []
        var preference: Int?
        var hasPreferredType = false
        func add(_ value: Substring) {
            let type = ASCII.uppercased(ASCII.trimmed(String(value)))
            if type == "PREF" {
                hasPreferredType = true
            } else if !type.isEmpty {
                types.append(type)
            }
        }
        for parameter in parameters {
            if parameter.name == "TYPE" {
                for value in parameter.values {
                    // Most values are one type in upper case, which needs no copy.
                    if !value.isEmpty, value.utf8.allSatisfy({ ($0 >= 0x41 && $0 <= 0x5A) || $0 == 0x2D || ($0 >= 0x30 && $0 <= 0x39) }) {
                        if value == "PREF" {
                            hasPreferredType = true
                        } else {
                            types.append(value)
                        }
                    } else {
                        value.split(separator: ",").forEach(add)
                    }
                }
            } else if parameter.name == "PREF", preference == nil, let value = parameter.values.first {
                preference = Int(ASCII.trimmed(value))
            }
        }
        return (types, preference ?? (hasPreferredType ? 1 : nil))
    }

    /// How the value is encoded, in upper case: "QUOTED-PRINTABLE", "BASE64" or "B". Nil for a value that isn't encoded.
    public var encoding: String? {
        return parameter("ENCODING").map { ASCII.uppercased(ASCII.trimmed($0)) }
    }

    /// The value with quoted-printable encoding undone, read with the character set the `CHARSET` parameter names, or
    /// as UTF-8 or Windows-1252 if there isn't one. Other values are returned as written.
    public var decodedValue: String {
        guard encoding == "QUOTED-PRINTABLE" else {
            return value
        }
        let bytes = QuotedPrintable.decode(value)
        return CodePages.decodeLeniently(bytes, charset: parameter("CHARSET"))
    }

    /// The value read as text. `\n` and `\N` become line breaks, and `\\`, `\;`, `\,` and `\:` become the character after
    /// the backslash. In a vCard 2.1 only `\;` is undone, as that's the only escape vCard 2.1 has.
    public var text: String {
        return VCardProperty.unescape(decodedValue, isVersion21: isVersion21)
    }

    /// The value read as text separated by semicolons, such as the parts of a name (`N`) or an address (`ADR`). A
    /// semicolon escaped with a backslash doesn't separate parts.
    public var components: [String] {
        return VCardProperty.split(decodedValue, at: UInt8(ascii: ";")).map { VCardProperty.unescape($0, isVersion21: isVersion21) }
    }

    /// The value read as a list of text values separated by commas, such as the value of `CATEGORIES` or `NICKNAME`. A
    /// comma escaped with a backslash doesn't separate values.
    public var texts: [String] {
        return VCardProperty.split(decodedValue, at: UInt8(ascii: ",")).map { VCardProperty.unescape($0, isVersion21: isVersion21) }
    }

    /// The data in the value, for a value in base64 (`ENCODING=B` or `ENCODING=BASE64`) or in a `data:` URL. Nil for
    /// other values, such as a URL of a photo stored elsewhere.
    public var data: Data? {
        let encoding = self.encoding
        if encoding == "B" || encoding == "BASE64" {
            return Base64.decode(value)
        }
        return DataURL(value)?.data
    }

    /// The value read as a date, such as the value of `BDAY`. Apple's Contacts writes a date with no year with the year
    /// 1604 and an `X-APPLE-OMIT-YEAR=1604` parameter, and that year is left out.
    public var date: VCardDate? {
        guard var date = VCardDate(text) else {
            return nil
        }
        if let omitted = parameter("X-APPLE-OMIT-YEAR").flatMap({ Int(ASCII.trimmed($0)) }), date.year == omitted {
            date.year = nil
        }
        return date
    }

    static func split(_ text: String, at separator: UInt8) -> [String] {
        let backslash = UInt8(ascii: "\\")
        guard text.utf8.contains(separator) else {
            return [text]
        }
        var parts: [String] = []
        var start = text.utf8.startIndex
        var escaped = false
        for index in text.utf8.indices {
            let byte = text.utf8[index]
            if escaped {
                escaped = false
            } else if byte == backslash {
                escaped = true
            } else if byte == separator {
                parts.append(String(text[start..<index]))
                start = text.utf8.index(after: index)
            }
        }
        parts.append(String(text[start...]))
        return parts
    }

    static func unescape(_ text: String, isVersion21: Bool) -> String {
        let backslash = UInt8(ascii: "\\")
        guard text.utf8.contains(backslash) else {
            return text
        }
        var result: [UInt8] = []
        result.reserveCapacity(text.utf8.count)
        var iterator = text.utf8.makeIterator()
        while let byte = iterator.next() {
            guard byte == backslash else {
                result.append(byte)
                continue
            }
            guard let next = iterator.next() else {
                result.append(backslash)
                break
            }
            switch next {
            case UInt8(ascii: ";"):
                result.append(next)
            case UInt8(ascii: "n"), UInt8(ascii: "N"):
                if isVersion21 {
                    result.append(backslash)
                    result.append(next)
                } else {
                    result.append(UInt8(ascii: "\n"))
                }
            case backslash, UInt8(ascii: ","), UInt8(ascii: ":"):
                if isVersion21 {
                    result.append(backslash)
                }
                result.append(next)
            default:
                result.append(backslash)
                result.append(next)
            }
        }
        return String(decoding: result, as: UTF8.self)
    }
}

/// A parameter of a property, such as `TYPE=WORK,VOICE`. Its values have their quotes removed and RFC 6868's `^n`, `^'`
/// and `^^` escapes undone.
public struct VCardParameter: Sendable, Hashable {
    /// The parameter's name, in upper case.
    public var name: String
    /// The values, separated by commas where they were written.
    public var values: [String]

    public init(name: String, values: [String]) {
        self.name = ASCII.uppercased(name)
        self.values = values
    }

    init(uppercasedName name: String, values: [String]) {
        self.name = name
        self.values = values
    }
}
