//
//  VCard.swift
//  VCardReader
//

import Foundation

/// A vCard: the contact in a .vcf file, or in a `text/vcard` or `text/x-vcard` part of an email.
///
/// It reads vCard 2.1, which Outlook writes, vCard 3.0 ([RFC 2426](https://www.rfc-editor.org/rfc/rfc2426)), which Apple's
/// Contacts writes, and vCard 4.0 ([RFC 6350](https://www.rfc-editor.org/rfc/rfc6350)).
public struct VCard: Sendable, Hashable {
    /// Every property, in the order it's written.
    public var properties: [VCardProperty]
    /// What the reader worked around, such as a line it couldn't read or a card with no `END:` line.
    public var issues: [String]

    /// Reads the first `VCARD` in the data.
    ///
    /// Each property is read with the character set its `CHARSET` parameter names. Others are read as UTF-8, or as
    /// Windows-1252 if they aren't valid UTF-8. Data that starts with a UTF-16 byte order mark is read as UTF-16.
    public init(data: Data) throws {
        guard let first = try VCard.cards(in: data).first else {
            throw VCardError.noCard
        }
        self = first
    }

    /// Reads the first `VCARD` in the text.
    public init(string: String) throws {
        guard let first = try VCard.cards(in: string).first else {
            throw VCardError.noCard
        }
        self = first
    }

    /// Reads the first `VCARD` in a file.
    public init(contentsOf url: URL) throws {
        try self.init(data: Data(contentsOf: url))
    }

    public init(properties: [VCardProperty], issues: [String] = []) {
        self.properties = properties
        self.issues = issues
    }

    /// Every `VCARD` in the data. A .vcf file exported from an address book has one for each contact.
    public static func cards(in data: Data) throws -> [VCard] {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            guard let text = String(data: data, encoding: .utf16) else {
                throw VCardError.noCard
            }
            return try cards(in: text)
        }
        let cards = data.withUnsafeBytes { raw -> [VCard] in
            var bytes = raw.bindMemory(to: UInt8.self)
            if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
                bytes = UnsafeBufferPointer(rebasing: bytes[3...])
            }
            return VCardParser.parse(bytes)
        }
        guard !cards.isEmpty else {
            throw VCardError.noCard
        }
        return cards
    }

    /// Every `VCARD` in the text.
    public static func cards(in text: String) throws -> [VCard] {
        var text = text
        let cards = text.withUTF8 { VCardParser.parse($0) }
        guard !cards.isEmpty else {
            throw VCardError.noCard
        }
        return cards
    }

    /// The first property with this name, compared without regard to case, or nil if there isn't one.
    public subscript(name: String) -> VCardProperty? {
        let name = ASCII.uppercased(name)
        return properties.first { $0.name == name }
    }

    /// The properties with this name, compared without regard to case.
    public func properties(named name: String) -> [VCardProperty] {
        let name = ASCII.uppercased(name)
        return properties.filter { $0.name == name }
    }

    /// The first property with this name whose text isn't blank.
    private func text(_ name: String) -> String? {
        let name = ASCII.uppercased(name)
        for property in properties where property.name == name {
            let text = property.text.trimmedWhitespace
            if !text.isEmpty {
                return text
            }
        }
        return nil
    }

    // MARK: - Identification

    /// The vCard version, from `VERSION`: "2.1", "3.0" or "4.0".
    public var version: String? {
        return self["VERSION"].map { String(ASCII.trimmed($0.value)) }
    }

    /// The name to show, from `FN`. vCard 3.0 and 4.0 require it, but a vCard 2.1 may have only `N`.
    public var formattedName: String? {
        return text("FN")
    }

    /// The name to show for the card: `FN`, or else the parts of `N`, the organization, or the first email address.
    public var displayName: String? {
        return formattedName ?? name?.formatted ?? organization?.name.nilIfBlank ?? emails.first?.address
    }

    /// The parts of the name, from `N`.
    public var name: VCardName? {
        return self["N"].map { VCardName(components: $0.components) }
    }

    /// The nicknames, from `NICKNAME`.
    public var nicknames: [String] {
        return properties(named: "NICKNAME").flatMap(\.texts).compactMap(\.nilIfBlank)
    }

    /// What the card describes, from vCard 4.0's `KIND`, in lower case: "individual", "group", "org" or "location". Nil
    /// if it isn't written, which means an individual.
    public var kind: String? {
        return text("KIND")?.lowercased()
    }

    /// The date of birth, from `BDAY`.
    public var birthday: VCardDate? {
        return self["BDAY"]?.date
    }

    /// The date of marriage or an equivalent, from vCard 4.0's `ANNIVERSARY` or Outlook and Apple's `X-ANNIVERSARY`.
    public var anniversary: VCardDate? {
        return (self["ANNIVERSARY"] ?? self["X-ANNIVERSARY"] ?? self["X-MS-ANNIVERSARY"])?.date
    }

    /// The photo, from `PHOTO`.
    public var photo: VCardMedia? {
        return self["PHOTO"].flatMap(VCardMedia.init(property:))
    }

    /// The organization's logo, from `LOGO`.
    public var logo: VCardMedia? {
        return self["LOGO"].flatMap(VCardMedia.init(property:))
    }

    // MARK: - Organization

    /// The organization and its units, from `ORG`.
    public var organization: VCardOrganization? {
        guard let property = self["ORG"] else {
            return nil
        }
        let components = property.components
        return VCardOrganization(name: components.first ?? "", units: components.dropFirst().compactMap(\.nilIfBlank))
    }

    /// The job title, from `TITLE`.
    public var title: String? {
        return text("TITLE")
    }

    /// The role or occupation, from `ROLE`.
    public var role: String? {
        return text("ROLE")
    }

    // MARK: - Communication

    /// The email addresses, from `EMAIL`, in the order they're written.
    public var emails: [VCardEmail] {
        return properties(named: "EMAIL").compactMap { property in
            guard let address = property.text.trimmedWhitespace.nilIfBlank else {
                return nil
            }
            let (types, preference) = property.typesAndPreference
            return VCardEmail(address: address, types: types, preference: preference, label: label(of: property))
        }
    }

    /// The telephone numbers, from `TEL`, in the order they're written.
    public var telephones: [VCardTelephone] {
        return properties(named: "TEL").compactMap { property in
            var number = property.text.trimmedWhitespace
            // vCard 4.0 can write the number as a tel: URI.
            if ASCII.withUTF8(number, { ASCII.hasPrefix($0, uppercased: "TEL:") }) {
                number = String(number.dropFirst(4))
            }
            guard number.nilIfBlank != nil else {
                return nil
            }
            let (types, preference) = property.typesAndPreference
            return VCardTelephone(number: number, types: types, preference: preference, label: label(of: property))
        }
    }

    /// The addresses, from `ADR`, in the order they're written.
    public var addresses: [VCardAddress] {
        return properties(named: "ADR").map { property in
            let (types, preference) = property.typesAndPreference
            return VCardAddress(components: property.components, types: types, preference: preference,
                         label: property.parameter("LABEL").map { VCardProperty.unescape($0, isVersion21: false) } ?? label(of: property))
        }
    }

    /// The web addresses, from `URL`.
    public var urls: [String] {
        return properties(named: "URL").compactMap { $0.text.trimmedWhitespace.nilIfBlank }
    }

    /// The instant messaging addresses, from vCard 4.0's `IMPP` and the `X-` properties that vCard 3.0 programs write,
    /// such as `X-SKYPE` and `X-MS-IMADDRESS`.
    public var instantMessaging: [String] {
        let names: Set<String> = ["IMPP", "X-AIM", "X-ICQ", "X-JABBER", "X-MSN", "X-YAHOO", "X-SKYPE", "X-SKYPE-USERNAME",
                                  "X-GOOGLE-TALK", "X-GTALK", "X-MS-IMADDRESS", "X-QQ"]
        return properties.filter { names.contains($0.name) }.compactMap { $0.text.trimmedWhitespace.nilIfBlank }
    }

    // MARK: - Other

    /// The note, from `NOTE`.
    public var note: String? {
        return text("NOTE")
    }

    /// The categories, from `CATEGORIES`.
    public var categories: [String] {
        return properties(named: "CATEGORIES").flatMap(\.texts).compactMap { $0.trimmedWhitespace.nilIfBlank }
    }

    /// The card's unique identifier, from `UID`.
    public var uid: String? {
        return text("UID")
    }

    /// When the card was last changed, from `REV`.
    public var revision: VCardDate? {
        return self["REV"]?.date
    }

    /// The program that wrote the card, from `PRODID`.
    public var productID: String? {
        return text("PRODID")
    }

    /// The label Apple's Contacts gives a property with `X-ABLabel` in the same group, such as "_$!<Mobile>!$_" or "Gym".
    /// Apple's own labels are given without the "_$!<" and ">!$_" around them.
    private func label(of property: VCardProperty) -> String? {
        guard let group = property.group else {
            return nil
        }
        let label = properties.first { $0.group == group && $0.name == "X-ABLABEL" }?.text
        guard let label, let trimmed = label.nilIfBlank else {
            return nil
        }
        if trimmed.hasPrefix("_$!<") && trimmed.hasSuffix(">!$_") {
            return String(trimmed.dropFirst(4).dropLast(4))
        }
        return trimmed
    }
}

/// Why a vCard couldn't be read.
public enum VCardError: Error, Sendable, Equatable {
    /// The data has no `BEGIN:VCARD` line.
    case noCard
}

extension String {
    /// The string, or nil if it has only spaces, tabs and line breaks.
    var nilIfBlank: String? {
        return utf8.allSatisfy(ASCII.isWhitespace) ? nil : self
    }

    /// The string without spaces, tabs and line breaks at either end. Returns the string itself when there are none.
    var trimmedWhitespace: String {
        let utf8 = self.utf8
        guard let first = utf8.first, let last = utf8.last, ASCII.isWhitespace(first) || ASCII.isWhitespace(last) else {
            return self
        }
        var start = utf8.startIndex
        var end = utf8.endIndex
        while start < end, ASCII.isWhitespace(utf8[start]) {
            start = utf8.index(after: start)
        }
        while end > start, ASCII.isWhitespace(utf8[utf8.index(before: end)]) {
            end = utf8.index(before: end)
        }
        return String(self[start..<end])
    }
}
