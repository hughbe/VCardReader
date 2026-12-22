import Foundation
import XCTest
@testable import VCardReader

final class WritingTests: XCTestCase {
    /// Cards of each version give the same values after they're written.
    func testCardsThatWereReadAreWrittenBack() throws {
        for text in [VCardReaderTests.outlook, VCardReaderTests.apple, VCardReaderTests.version4] {
            let card = try VCard(string: text)
            let read = try VCard(data: card.data())
            XCTAssertEqual(read.issues, card.issues)
            XCTAssertEqual(read.version, card.version)
            XCTAssertEqual(read.properties.map(\.name), card.properties.map(\.name))
            for (new, old) in zip(read.properties, card.properties) {
                XCTAssertEqual(new.group, old.group)
                XCTAssertEqual(new.types, old.types)
                if old.data != nil {
                    XCTAssertEqual(new.data, old.data, old.name)
                } else {
                    XCTAssertEqual(new.text, old.text, old.name)
                    XCTAssertEqual(new.components, old.components, old.name)
                }
            }
            XCTAssertEqual(read.emails, card.emails)
            XCTAssertEqual(read.addresses, card.addresses)
            XCTAssertEqual(read.birthday, card.birthday)
        }
    }

    func testCardIsReadBack() throws {
        let note = "Met in Zürich; likes a, b\\c.\r\n" + String(repeating: "é😀", count: 60)
        let photo = Data((0..<500).map { UInt8($0 % 251) })
        let card = VCard(formattedName: "Dr. Bob Okafor", name: VCardName(familyName: "Okafor", givenName: "Bob", prefixes: "Dr."), productID: "-//Test//EN", properties: [
            VCardProperty(VCardOrganization(name: "Contoso; Ltd", units: ["Finance"])),
            VCardProperty(VCardEmail(address: "bob@contoso.example", types: ["INTERNET"], preference: 1)),
            VCardProperty(VCardTelephone(number: "+44 20 7946 0000", types: ["WORK", "VOICE"])),
            VCardProperty(VCardAddress(street: "1 Market Street\nFloor 2", locality: "London", postalCode: "EC1A 1BB", country: "United Kingdom", types: ["WORK"])),
            VCardProperty(name: "CATEGORIES", texts: ["a,b", "c"]),
            VCardProperty(name: "NOTE", text: note),
            try XCTUnwrap(VCardProperty(name: "BDAY", date: VCardDate(month: 4, day: 15))),
            try XCTUnwrap(VCardProperty(name: "X-ANNIVERSARY", date: VCardDate(year: 2001, month: 2, day: 3))),
            VCardProperty(name: "PHOTO", data: photo, type: "PNG"),
        ])
        let data = card.data()
        for line in String(decoding: data, as: UTF8.self).components(separatedBy: "\r\n") {
            XCTAssertLessThanOrEqual(line.utf8.count, 75)
        }
        let read = try VCard(data: data)
        XCTAssertEqual(read.issues, [])
        XCTAssertEqual(read.version, "3.0")
        XCTAssertEqual(read.formattedName, "Dr. Bob Okafor")
        XCTAssertEqual(read.name, card.name)
        XCTAssertEqual(read.organization, VCardOrganization(name: "Contoso; Ltd", units: ["Finance"]))
        XCTAssertEqual(read.emails, card.emails)
        XCTAssertEqual(read.emails.first?.preference, 1)
        XCTAssertEqual(read.telephones.first?.types, ["WORK", "VOICE"])
        XCTAssertEqual(read.addresses.first?.street, "1 Market Street\nFloor 2")
        XCTAssertEqual(read.categories, ["a,b", "c"])
        XCTAssertEqual(read.note, note.replacingOccurrences(of: "\r\n", with: "\n"))
        XCTAssertEqual(read.birthday, VCardDate(month: 4, day: 15))
        XCTAssertEqual(read.anniversary?.year, 2001)
        XCTAssertEqual(read.photo?.data, photo)
    }

    func testSeveralCards() throws {
        let cards = ["Alice", "Bob"].map { VCard(formattedName: $0) }
        XCTAssertEqual(try VCard.cards(in: VCard.data(of: cards)).map(\.formattedName), ["Alice", "Bob"])
    }

    /// Text from a message can't add a line to the file.
    func testLineBreaksCannotAddProperties() throws {
        for version in ["2.1", "3.0"] {
            let card = VCard(properties: [VCardProperty(name: "VERSION", value: version),
                                          VCardProperty(group: "a\r\nX:1", name: "NOTE\r\nX", parameters: [.init(name: "TYPE", values: ["a\nURL:b"])], value: "a\r\nURL:b\u{0}")])
            let read = try VCard(data: card.data())
            XCTAssertEqual(read.issues, [])
            XCTAssertEqual(read.properties.map(\.name), ["VERSION", "NOTEX"])
            XCTAssertEqual(read.properties.last?.text, version == "2.1" ? "a URL:b" : "a\nURL:b")
        }
    }
}
