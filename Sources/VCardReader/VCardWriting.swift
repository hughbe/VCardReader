//
//  VCardWriting.swift
//  VCardReader
//

import Foundation

extension VCard {
    /// A card to write, as vCard 3.0, which Outlook, Apple's Contacts and Google Contacts all read.
    ///
    /// - Parameters:
    ///   - formattedName: The name to show, for `FN`. vCard 3.0 requires it.
    ///   - name: The parts of the name, for `N`, which vCard 3.0 also requires. Its parts can be empty.
    ///   - productID: The program that writes the card, such as "-//Example//Example App//EN".
    ///   - properties: The rest of the card.
    public init(formattedName: String, name: VCardName = VCardName(), productID: String? = nil, properties: [VCardProperty] = []) {
        self.init(properties: [VCardProperty(name: "VERSION", value: "3.0")]
            + (productID.map { [VCardProperty(name: "PRODID", text: $0)] } ?? [])
            + [VCardProperty(name), VCardProperty(name: "FN", text: formattedName)]
            + properties)
    }

    /// The card as a .vcf file, in UTF-8 with lines that end in CRLF.
    ///
    /// Every property is written in order, whether or not this package has a typed value for it, so a card that was read can
    /// be changed and written back in the version it says it is. Lines are folded at 75 bytes, except for text in vCard 2.1,
    /// where folding would change the value.
    public func data() -> Data {
        return VCard.data(of: [self])
    }

    /// Several cards as one .vcf file, as an address book is exported.
    public static func data(of cards: [VCard]) -> Data {
        var writer = VCardWriter()
        for card in cards {
            writer.write(card)
        }
        return Data(writer.bytes)
    }
}

/// Writes cards as content lines (RFC 6350 section 3.2).
///
/// A line break in a name or value can't start a line of its own, so text from a message can't add a property.
struct VCardWriter {
    private(set) var bytes: [UInt8] = []
    private var line: [UInt8] = []

    /// The most bytes in a line, not counting the line break.
    static let maximumLength = 75

    mutating func write(_ card: VCard) {
        let isVersion21 = card.version?.hasPrefix("2.") == true
        bytes.append(contentsOf: "BEGIN:VCARD\r\n".utf8)
        for property in card.properties {
            write(property, isVersion21: isVersion21)
        }
        bytes.append(contentsOf: "END:VCARD\r\n".utf8)
    }

    private mutating func write(_ property: VCardProperty, isVersion21: Bool) {
        appendName(property.name)
        // A property with no name can't be written.
        guard !line.isEmpty else {
            return
        }
        if let group = property.group {
            let name = line
            line.removeAll(keepingCapacity: true)
            appendName(group)
            if !line.isEmpty {
                line.append(UInt8(ascii: "."))
            }
            line.append(contentsOf: name)
        }

        let encoding = property.encoding
        let isQuotedPrintable = encoding == "QUOTED-PRINTABLE"
        let isBase64 = encoding == "BASE64" || encoding == "B"
        for parameter in property.parameters {
            var values = parameter.values
            if parameter.name == "CHARSET", !isQuotedPrintable {
                // The value was read with the character set, and is written as UTF-8. Only vCard 2.1 has this parameter.
                guard isVersion21 else {
                    continue
                }
                values = ["UTF-8"]
            }
            line.append(UInt8(ascii: ";"))
            appendName(parameter.name)
            line.append(UInt8(ascii: "="))
            for (index, value) in values.enumerated() {
                if index > 0 {
                    line.append(UInt8(ascii: ","))
                }
                appendParameterValue(value)
            }
        }
        line.append(UInt8(ascii: ":"))

        if isBase64 {
            line.append(contentsOf: property.value.utf8.lazy.filter { $0 > 0x20 && $0 < 0x7F })
            endLine(folded: true)
            if isVersion21 {
                // In vCard 2.1 a blank line ends the data.
                bytes.append(contentsOf: "\r\n".utf8)
            }
        } else if isQuotedPrintable {
            endQuotedPrintableLine(property.value)
        } else {
            VCardWriter.forEachByte(property.value) { byte in
                if byte == UInt8(ascii: "\n") {
                    // vCard 2.1 has no way to write a line break in text that isn't encoded.
                    line.append(contentsOf: isVersion21 ? " ".utf8 : "\\n".utf8)
                } else {
                    line.append(byte)
                }
            }
            endLine(folded: !isVersion21)
        }
    }

    /// Names are ASCII letters, digits and "-". Anything else is left out.
    private mutating func appendName(_ name: String) {
        for byte in name.utf8 {
            switch byte {
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2D:
                line.append(byte)
            default:
                break
            }
        }
    }

    /// Writes a value with RFC 6868's escapes, in quotes if it has a character that would end it.
    private mutating func appendParameterValue(_ value: String) {
        let needsQuotes = value.utf8.contains { $0 == UInt8(ascii: ",") || $0 == UInt8(ascii: ";") || $0 == UInt8(ascii: ":") }
        if needsQuotes {
            line.append(UInt8(ascii: "\""))
        }
        VCardWriter.forEachByte(value) { byte in
            switch byte {
            case UInt8(ascii: "\n"):
                line.append(contentsOf: "^n".utf8)
            case UInt8(ascii: "\""):
                line.append(contentsOf: "^'".utf8)
            case UInt8(ascii: "^"):
                line.append(contentsOf: "^^".utf8)
            default:
                line.append(byte)
            }
        }
        if needsQuotes {
            line.append(UInt8(ascii: "\""))
        }
    }

    /// Calls `body` with each byte, with CRLF and CR as LF and without other control characters.
    private static func forEachByte(_ text: String, _ body: (UInt8) -> Void) {
        var previous: UInt8 = 0
        for byte in text.utf8 {
            switch byte {
            case 0x0D:
                body(0x0A)
            case 0x0A:
                if previous != 0x0D {
                    body(0x0A)
                }
            case 0x09, 0x20...0x7E, 0x80...:
                body(byte)
            default:
                break
            }
            previous = byte
        }
    }

    /// Adds the line, folded so that no part is longer than 75 bytes. A character's bytes are kept together.
    private mutating func endLine(folded: Bool) {
        var start = 0
        var limit = folded ? Self.maximumLength : line.count
        while line.count - start > limit {
            var end = start + limit
            while end > start + 1, line[end] & 0xC0 == 0x80 {
                end -= 1
            }
            bytes.append(contentsOf: line[start..<end])
            bytes.append(contentsOf: "\r\n ".utf8)
            start = end
            // The space that begins the next line counts.
            limit = Self.maximumLength - 1
        }
        bytes.append(contentsOf: line[start...])
        bytes.append(contentsOf: "\r\n".utf8)
        line.removeAll(keepingCapacity: true)
    }

    /// Adds the line with a value that's already quoted-printable, with a soft line break ("=") where it's too long. An
    /// encoded byte ("=C3") is kept together.
    private mutating func endQuotedPrintableLine(_ value: String) {
        let equals = UInt8(ascii: "=")
        var length = line.count
        var rest = 0
        let value = value.utf8.filter { $0 >= 0x20 && $0 < 0x7F || $0 == 0x09 }
        for (index, byte) in value.enumerated() {
            if rest == 0 {
                let size = byte == equals ? 3 : 1
                if length + size > Self.maximumLength - 1, index > 0 {
                    line.append(equals)
                    line.append(contentsOf: "\r\n".utf8)
                    length = 0
                }
                rest = size
            }
            line.append(byte)
            length += 1
            rest -= 1
        }
        bytes.append(contentsOf: line)
        bytes.append(contentsOf: "\r\n".utf8)
        line.removeAll(keepingCapacity: true)
    }
}

// MARK: - Properties

extension VCardProperty {
    /// A property whose value is text, such as `NOTE`. Backslashes, semicolons, commas and line breaks are escaped as vCard
    /// 3.0 and 4.0 do.
    public init(name: String, parameters: [VCardParameter] = [], text: String) {
        self.init(name: name, parameters: parameters, value: VCardProperty.escape(text))
    }

    /// A property whose value has parts separated by semicolons, such as `ORG`.
    public init(name: String, parameters: [VCardParameter] = [], components: [String]) {
        self.init(name: name, parameters: parameters, value: components.map(VCardProperty.escape).joined(separator: ";"))
    }

    /// A property whose value is a list of text, such as `CATEGORIES` or `NICKNAME`.
    public init(name: String, parameters: [VCardParameter] = [], texts: [String]) {
        self.init(name: name, parameters: parameters, value: texts.map(VCardProperty.escape).joined(separator: ","))
    }

    /// The parts of a name, as `N`.
    public init(_ name: VCardName) {
        self.init(name: "N", components: [name.familyName, name.givenName, name.additionalNames, name.prefixes, name.suffixes])
    }

    /// An organization and its units, as `ORG`.
    public init(_ organization: VCardOrganization) {
        self.init(name: "ORG", components: [organization.name] + organization.units)
    }

    /// An email address, as `EMAIL`. Its label isn't written.
    public init(_ email: VCardEmail) {
        self.init(name: "EMAIL", parameters: VCardProperty.parameters(types: email.types, preference: email.preference), text: email.address)
    }

    /// A telephone number, as `TEL`. Its label isn't written.
    public init(_ telephone: VCardTelephone) {
        self.init(name: "TEL", parameters: VCardProperty.parameters(types: telephone.types, preference: telephone.preference), text: telephone.number)
    }

    /// An address, as `ADR`. Its label isn't written.
    public init(_ address: VCardAddress) {
        self.init(name: "ADR", parameters: VCardProperty.parameters(types: address.types, preference: address.preference),
                  components: [address.postOfficeBox, address.extendedAddress, address.street, address.locality, address.region,
                               address.postalCode, address.country])
    }

    /// A property whose value is a date, such as `BDAY`. Only the year, month and day are written. vCard 3.0 has no date
    /// without a year, so one is written as Apple's Contacts does: with the year 1604, and a parameter that says to leave it
    /// out. Returns nil if there's no month or day.
    public init?(name: String, date: VCardDate) {
        guard let month = date.month, let day = date.day else {
            return nil
        }
        self.init(name: name, parameters: date.year == nil ? [VCardParameter(name: "X-APPLE-OMIT-YEAR", values: ["1604"])] : [],
                  value: String(format: "%04d-%02d-%02d", date.year ?? 1604, month, day))
    }

    /// A property whose value is data, such as `PHOTO`, in base64.
    ///
    /// - Parameters:
    ///   - name: The property's name, such as `PHOTO`.
    ///   - data: The data to write.
    ///   - type: The kind of image, such as "JPEG" or "PNG".
    public init(name: String, data: Data, type: String? = nil) {
        self.init(name: name, parameters: [VCardParameter(name: "ENCODING", values: ["b"])] + (type.map { [VCardParameter(name: "TYPE", values: [$0])] } ?? []),
                  value: data.base64EncodedString())
    }

    /// vCard 3.0 writes the preferred one of several with `TYPE=PREF`.
    private static func parameters(types: [String], preference: Int?) -> [VCardParameter] {
        let types = types + (preference == 1 ? ["PREF"] : [])
        return types.isEmpty ? [] : [VCardParameter(name: "TYPE", values: types)]
    }

    static func escape(_ text: String) -> String {
        var result: [UInt8] = []
        result.reserveCapacity(text.utf8.count)
        var previous: UInt8 = 0
        for byte in text.utf8 {
            switch byte {
            case UInt8(ascii: "\\"), UInt8(ascii: ";"), UInt8(ascii: ","):
                result.append(UInt8(ascii: "\\"))
                result.append(byte)
            case 0x0D:
                result.append(contentsOf: "\\n".utf8)
            case 0x0A:
                if previous != 0x0D {
                    result.append(contentsOf: "\\n".utf8)
                }
            default:
                result.append(byte)
            }
            previous = byte
        }
        return String(decoding: result, as: UTF8.self)
    }
}
