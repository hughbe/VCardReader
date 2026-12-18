//
//  VCardValues.swift
//  VCardReader
//

import Foundation

/// The parts of a name, from `N`. A part that isn't written is empty. A part can hold several names separated by commas,
/// such as two given names.
public struct VCardName: Sendable, Hashable {
    public var familyName: String
    public var givenName: String
    public var additionalNames: String
    /// Honorific prefixes, such as "Dr.".
    public var prefixes: String
    /// Honorific suffixes, such as "Jr.".
    public var suffixes: String

    public init(familyName: String = "", givenName: String = "", additionalNames: String = "", prefixes: String = "", suffixes: String = "") {
        self.familyName = familyName
        self.givenName = givenName
        self.additionalNames = additionalNames
        self.prefixes = prefixes
        self.suffixes = suffixes
    }

    init(components: [String]) {
        func part(_ index: Int) -> String {
            return index < components.count ? components[index].trimmedWhitespace : ""
        }
        self.init(familyName: part(0), givenName: part(1), additionalNames: part(2), prefixes: part(3), suffixes: part(4))
    }

    /// The parts in the order "prefixes given additional family suffixes", separated by spaces, or nil if every part is
    /// empty.
    public var formatted: String? {
        return [prefixes, givenName, additionalNames, familyName, suffixes].filter { !$0.isEmpty }.joined(separator: " ").nilIfBlank
    }
}

/// An organization and its units, from `ORG`, such as "Contoso" and ["Finance", "Payables"].
public struct VCardOrganization: Sendable, Hashable {
    public var name: String
    public var units: [String]

    public init(name: String, units: [String] = []) {
        self.name = name
        self.units = units
    }
}

/// An email address, from `EMAIL`.
public struct VCardEmail: Sendable, Hashable {
    public var address: String
    /// The `TYPE` values in upper case, such as ["INTERNET", "WORK"].
    public var types: [String]
    /// 1 for the most preferred address. Nil if the card doesn't say.
    public var preference: Int?
    /// The label Apple's Contacts gives the address, if it has one.
    public var label: String?

    public init(address: String, types: [String] = [], preference: Int? = nil, label: String? = nil) {
        self.address = address
        self.types = types
        self.preference = preference
        self.label = label
    }
}

/// A telephone number, from `TEL`.
public struct VCardTelephone: Sendable, Hashable {
    /// The number as written, without the "tel:" that vCard 4.0 can put before it.
    public var number: String
    /// The `TYPE` values in upper case, such as ["CELL"] or ["WORK", "VOICE"].
    public var types: [String]
    /// 1 for the most preferred number. Nil if the card doesn't say.
    public var preference: Int?
    /// The label Apple's Contacts gives the number, if it has one.
    public var label: String?

    public init(number: String, types: [String] = [], preference: Int? = nil, label: String? = nil) {
        self.number = number
        self.types = types
        self.preference = preference
        self.label = label
    }
}

/// A postal address, from `ADR`. A part that isn't written is empty.
public struct VCardAddress: Sendable, Hashable {
    public var postOfficeBox: String
    /// The apartment or suite number. RFC 6350 recommends leaving it empty and putting it in ``street``.
    public var extendedAddress: String
    /// The street address, which can have several lines.
    public var street: String
    /// The city or town.
    public var locality: String
    /// The state, county or province.
    public var region: String
    public var postalCode: String
    public var country: String
    /// The `TYPE` values in upper case, such as ["HOME"] or ["WORK", "POSTAL"].
    public var types: [String]
    /// 1 for the most preferred address. Nil if the card doesn't say.
    public var preference: Int?
    /// The address as one piece of text to show, from vCard 4.0's `LABEL` parameter, or the label Apple's Contacts gives
    /// it.
    public var label: String?

    public init(postOfficeBox: String = "", extendedAddress: String = "", street: String = "", locality: String = "", region: String = "",
                postalCode: String = "", country: String = "", types: [String] = [], preference: Int? = nil, label: String? = nil) {
        self.postOfficeBox = postOfficeBox
        self.extendedAddress = extendedAddress
        self.street = street
        self.locality = locality
        self.region = region
        self.postalCode = postalCode
        self.country = country
        self.types = types
        self.preference = preference
        self.label = label
    }

    init(components: [String], types: [String], preference: Int?, label: String?) {
        func part(_ index: Int) -> String {
            return index < components.count ? components[index].trimmedWhitespace : ""
        }
        self.init(postOfficeBox: part(0), extendedAddress: part(1), street: part(2), locality: part(3), region: part(4),
                  postalCode: part(5), country: part(6), types: types, preference: preference, label: label)
    }

    /// The parts that aren't empty, as lines: the post office box, the extended address, each line of the street, then
    /// the locality, region and postal code on one line, then the country. Countries order these differently, so a
    /// program that formats addresses for a country should use the parts instead.
    public var lines: [String] {
        var lines = [postOfficeBox, extendedAddress]
        lines += street.split(whereSeparator: \.isNewline).map(String.init)
        lines.append([locality, region, postalCode].filter { !$0.isEmpty }.joined(separator: " "))
        lines.append(country)
        return lines.map { $0.trimmedWhitespace }.filter { !$0.isEmpty }
    }
}

/// A photo or a logo, from `PHOTO` or `LOGO`: the image in the card, or the URL of one stored elsewhere.
public struct VCardMedia: Sendable, Hashable {
    /// The image, when it's in the card.
    public var data: Data?
    /// The image's media type in lower case, such as "image/jpeg", when the card says.
    public var mediaType: String?
    /// The URL of the image, when it isn't in the card.
    public var url: String?

    public init(data: Data? = nil, mediaType: String? = nil, url: String? = nil) {
        self.data = data
        self.mediaType = mediaType
        self.url = url
    }

    init?(property: VCardProperty) {
        let encoding = property.encoding
        if encoding == "B" || encoding == "BASE64" {
            guard let data = property.data else {
                return nil
            }
            self.init(data: data, mediaType: property.parameter("MEDIATYPE")?.lowercased() ?? VCardMedia.mediaType(forType: property.types.first))
        } else if let url = DataURL(property.value) {
            self.init(data: url.data, mediaType: url.mediaType ?? property.parameter("MEDIATYPE")?.lowercased())
        } else if let url = property.text.trimmedWhitespace.nilIfBlank {
            self.init(mediaType: property.parameter("MEDIATYPE")?.lowercased() ?? VCardMedia.mediaType(forType: property.types.first), url: url)
        } else {
            return nil
        }
    }

    /// The media type for vCard 2.1 and 3.0's `TYPE` of an image, such as "JPEG".
    static func mediaType(forType type: String?) -> String? {
        guard let type else {
            return nil
        }
        if type.contains("/") {
            return type.lowercased()
        }
        switch type {
        case "JPEG", "JPG": return "image/jpeg"
        case "PNG": return "image/png"
        case "GIF": return "image/gif"
        case "BMP": return "image/bmp"
        case "TIFF", "TIF": return "image/tiff"
        case "HEIC": return "image/heic"
        case "WEBP": return "image/webp"
        default: return nil
        }
    }
}

/// A date, a time, or both, as vCard writes them, such as the value of `BDAY`. vCard 4.0 can leave parts out, such as the
/// year of a birthday ("--0415"), so each part is optional.
public struct VCardDate: Sendable, Hashable {
    public var year: Int?
    public var month: Int?
    public var day: Int?
    public var hour: Int?
    public var minute: Int?
    public var second: Int?
    /// The offset from UTC in seconds, for a time written with "Z" or an offset such as "-0500".
    public var utcOffset: Int?

    public init(year: Int? = nil, month: Int? = nil, day: Int? = nil, hour: Int? = nil, minute: Int? = nil, second: Int? = nil, utcOffset: Int? = nil) {
        self.year = year
        self.month = month
        self.day = day
        self.hour = hour
        self.minute = minute
        self.second = second
        self.utcOffset = utcOffset
    }

    /// Reads a date such as "1996-04-15", "19960415", "--0415", "---15" or "1996-04", a time such as "T102200Z", or a
    /// date and time such as "1953-10-15T23:10:00Z". Returns nil for text that isn't one of these, or has a part out of
    /// range.
    public init?(_ text: String) {
        let text = text.trimmedWhitespace
        guard !text.isEmpty else {
            return nil
        }
        var datePart = Substring(text)
        var timePart: Substring?
        if let t = text.firstIndex(where: { $0 == "T" || $0 == "t" }) {
            datePart = text[..<t]
            timePart = text[text.index(after: t)...]
        }

        if !datePart.isEmpty {
            let leadingDashes = datePart.prefix { $0 == "-" }.count
            let digits = datePart.dropFirst(leadingDashes).filter { $0 != "-" }
            guard !digits.isEmpty, digits.allSatisfy(\.isASCII), let _ = Int(digits) else {
                return nil
            }
            func number(_ offset: Int, _ length: Int) -> Int? {
                let start = digits.index(digits.startIndex, offsetBy: offset)
                return Int(digits[start..<digits.index(start, offsetBy: length)])
            }
            switch (leadingDashes, digits.count) {
            case (0, 8):
                year = number(0, 4); month = number(4, 2); day = number(6, 2)
            case (0, 6) where datePart.contains("-"):
                year = number(0, 4); month = number(4, 2)
            case (0, 4):
                year = number(0, 4)
            case (2, 4):
                month = number(0, 2); day = number(2, 2)
            case (2, 2):
                month = number(0, 2)
            case (3, 2):
                day = number(0, 2)
            default:
                return nil
            }
        }

        if var time = timePart {
            if time.hasSuffix("Z") || time.hasSuffix("z") {
                utcOffset = 0
                time = time.dropLast()
            } else if let sign = time.lastIndex(where: { $0 == "+" || $0 == "-" }) {
                let offset = time[time.index(after: sign)...].filter { $0 != ":" }
                guard offset.count == 2 || offset.count == 4, let value = Int(offset) else {
                    return nil
                }
                let seconds = offset.count == 2 ? value * 3600 : (value / 100) * 3600 + (value % 100) * 60
                utcOffset = time[sign] == "-" ? -seconds : seconds
                time = time[..<sign]
            }
            // Fractions of a second are left out.
            if let dot = time.firstIndex(where: { $0 == "." || $0 == "," }) {
                time = time[..<dot]
            }
            let digits = time.filter { $0 != ":" }
            guard digits.allSatisfy({ $0.isASCII && $0.isNumber }) else {
                return nil
            }
            let values = stride(from: 0, to: digits.count, by: 2).map { offset -> Int? in
                let start = digits.index(digits.startIndex, offsetBy: offset)
                let end = digits.index(start, offsetBy: 2, limitedBy: digits.endIndex) ?? digits.endIndex
                return Int(digits[start..<end])
            }
            guard (1...3).contains(values.count) || (values.isEmpty && !datePart.isEmpty) else {
                return nil
            }
            hour = values.first ?? nil
            minute = values.count > 1 ? values[1] : nil
            second = values.count > 2 ? values[2] : nil
        }

        if let month, !(1...12).contains(month) { return nil }
        if let day, !(1...31).contains(day) { return nil }
        if let hour, !(0...24).contains(hour) { return nil }
        if let minute, !(0...59).contains(minute) { return nil }
        if let second, !(0...60).contains(second) { return nil }
        if year == nil && month == nil && day == nil && hour == nil {
            return nil
        }
    }

    /// The parts as date components. The time zone is set for a time with a UTC offset.
    public var dateComponents: DateComponents {
        var components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        if let utcOffset {
            components.timeZone = TimeZone(secondsFromGMT: utcOffset)
        }
        return components
    }

    /// The moment the date and time refer to, for a value with a year, month and day. A time with no UTC offset, and a
    /// date with no time, are read in `timeZone`.
    public func date(in timeZone: TimeZone = .current) -> Date? {
        guard year != nil, month != nil, day != nil else {
            return nil
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utcOffset.flatMap { TimeZone(secondsFromGMT: $0) } ?? timeZone
        var components = DateComponents(year: year, month: month, day: day, hour: hour ?? 0, minute: minute ?? 0, second: second ?? 0)
        components.calendar = calendar
        return calendar.date(from: components)
    }
}
