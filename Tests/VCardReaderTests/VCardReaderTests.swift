import Foundation
import XCTest
@testable import VCardReader

final class VCardReaderTests: XCTestCase {
    /// A contact as Outlook exports one: vCard 2.1, parameters written as values alone, quoted-printable text in
    /// Windows-1252 with soft line breaks, and a photo in base64 that ends with a blank line.
    static let outlook = """
    BEGIN:VCARD\r
    VERSION:2.1\r
    N;LANGUAGE=en-gb:Okafor;Bob\r
    FN:Bob Okafor\r
    ORG:Contoso;Finance;Payables\r
    TITLE:Head of Payables\r
    TEL;WORK;VOICE:+44 20 7946 0000\r
    TEL;CELL;VOICE:+44 7700 900123\r
    ADR;WORK;PREF:;;1 Market Street;London;;EC1A 1BB;United Kingdom\r
    LABEL;WORK;PREF;ENCODING=QUOTED-PRINTABLE:1 Market Street=0D=0A=\r
    London EC1A 1BB\r
    NOTE;ENCODING=QUOTED-PRINTABLE;CHARSET=Windows-1252:Met at the conference in Z=FCrich. Prefers=\r
     email.\r
    EMAIL;PREF;INTERNET:bob@contoso.example\r
    PHOTO;TYPE=JPEG;ENCODING=BASE64:\r
     aGVsbG8gcGhvdG8g\r
     Ynl0ZXM=\r
    \r
    X-MS-OL-DEFAULT-POSTAL-ADDRESS:2\r
    BDAY:19800102\r
    REV:20261216T100000Z\r
    END:VCARD\r

    """

    /// A contact as Apple's Contacts exports one: vCard 3.0, lower-case parameters, groups with labels, and escapes.
    static let apple = """
    BEGIN:VCARD
    VERSION:3.0
    PRODID:-//Apple Inc.//macOS 15.0//EN
    N:Moreau;Alice;;;
    FN:Alice Moreau
    ORG:Northwind Traders;
    item1.EMAIL;type=INTERNET;type=pref:alice@northwind.example
    item1.X-ABLabel:_$!<Other>!$_
    EMAIL;type=INTERNET;type=WORK:alice.moreau@northwind.example
    TEL;type=CELL;type=VOICE;type=pref:+33 6 12 34 56 78
    item2.TEL:+33 1 23 45 67 89
    item2.X-ABLabel:Office
    item3.ADR;type=HOME;type=pref:;;12 Rue de la Paix\\n2nd floor;Paris;;75002;France
    item3.X-ABADR:fr
    NOTE:Line one\\nLine two\\, with a comma\\; and a semi
     colon
    BDAY;value=date:1985-06-01
    PHOTO;ENCODING=b;TYPE=JPEG:aGVsbG8
    CATEGORIES:Suppliers,France
    X-SKYPE:alice.moreau
    END:VCARD
    """

    /// A vCard 4.0 card, with a URI telephone number, PREF and LABEL parameters, a partial date and a data: URL.
    static let version4 = """
    BEGIN:VCARD
    VERSION:4.0
    KIND:individual
    FN:Dr. Carol Jones
    N:Jones;Carol;Ann;Dr.;PhD
    NICKNAME:CJ,Caz
    TEL;VALUE=uri;TYPE="voice,work";PREF=1:tel:+1-555-555-0100;ext=102
    EMAIL;TYPE=work;PREF=2:carol@fabrikam.example
    ADR;TYPE=work;LABEL="100 Main St^nSpringfield, IL 62701^nUSA":;;100 Main St;Springfield;IL;62701;USA
    BDAY:--0415
    ANNIVERSARY:20090808T1430-0500
    PHOTO:data:image/png;base64,aGVsbG8=
    LOGO:https://fabrikam.example/logo.png
    UID:urn:uuid:4fbe8971-0bc3-424c-9c26-36c3e1eff6b1
    END:VCARD
    """

    func testOutlook() throws {
        let card = try VCard(string: Self.outlook)
        XCTAssertEqual(card.issues, [])
        XCTAssertEqual(card.version, "2.1")
        XCTAssertEqual(card.formattedName, "Bob Okafor")
        XCTAssertEqual(card.name, VCardName(familyName: "Okafor", givenName: "Bob"))
        XCTAssertEqual(card.organization, VCardOrganization(name: "Contoso", units: ["Finance", "Payables"]))
        XCTAssertEqual(card.title, "Head of Payables")
        XCTAssertEqual(card.telephones, [
            VCardTelephone(number: "+44 20 7946 0000", types: ["WORK", "VOICE"]),
            VCardTelephone(number: "+44 7700 900123", types: ["CELL", "VOICE"]),
        ])
        XCTAssertEqual(card.emails, [VCardEmail(address: "bob@contoso.example", types: ["INTERNET"], preference: 1)])
        XCTAssertEqual(card.addresses.first?.lines, ["1 Market Street", "London EC1A 1BB", "United Kingdom"])
        XCTAssertEqual(card.addresses.first?.types, ["WORK"])
        XCTAssertEqual(card.addresses.first?.preference, 1)
        XCTAssertEqual(card["LABEL"]?.text, "1 Market Street\r\nLondon EC1A 1BB")
        XCTAssertEqual(card.note, "Met at the conference in Zürich. Prefers email.")
        XCTAssertEqual(card.photo?.data, Data("hello photo bytes".utf8))
        XCTAssertEqual(card.photo?.mediaType, "image/jpeg")
        XCTAssertEqual(card["X-MS-OL-DEFAULT-POSTAL-ADDRESS"]?.value, "2")
        XCTAssertEqual(card.birthday, VCardDate(year: 1980, month: 1, day: 2))
        XCTAssertEqual(card.revision, VCardDate(year: 2026, month: 12, day: 16, hour: 10, minute: 0, second: 0, utcOffset: 0))
    }

    func testApple() throws {
        let card = try VCard(string: Self.apple)
        XCTAssertEqual(card.issues, [])
        XCTAssertEqual(card.productID, "-//Apple Inc.//macOS 15.0//EN")
        XCTAssertEqual(card.displayName, "Alice Moreau")
        XCTAssertEqual(card.organization, VCardOrganization(name: "Northwind Traders"))
        XCTAssertEqual(card.emails, [
            VCardEmail(address: "alice@northwind.example", types: ["INTERNET"], preference: 1, label: "Other"),
            VCardEmail(address: "alice.moreau@northwind.example", types: ["INTERNET", "WORK"]),
        ])
        XCTAssertEqual(card.telephones.map(\.label), [nil, "Office"])
        XCTAssertEqual(card.telephones.first?.preference, 1)
        XCTAssertEqual(card.addresses.first?.street, "12 Rue de la Paix\n2nd floor")
        XCTAssertEqual(card.addresses.first?.lines, ["12 Rue de la Paix", "2nd floor", "Paris 75002", "France"])
        XCTAssertEqual(card.note, "Line one\nLine two, with a comma; and a semicolon")
        XCTAssertEqual(card.birthday?.date(in: TimeZone(identifier: "UTC")!), Date(timeIntervalSince1970: 486_432_000))
        XCTAssertEqual(card.photo?.data, Data("hello".utf8))
        XCTAssertEqual(card.categories, ["Suppliers", "France"])
        XCTAssertEqual(card.instantMessaging, ["alice.moreau"])
        XCTAssertEqual(card.properties(named: "X-ABLABEL").count, 2)
        XCTAssertEqual(card["item3.X-ABADR"], nil)
        XCTAssertEqual(card.properties.first { $0.name == "X-ABADR" }?.group, "item3")
    }

    func testVersion4() throws {
        let card = try VCard(string: Self.version4)
        XCTAssertEqual(card.issues, [])
        XCTAssertEqual(card.kind, "individual")
        XCTAssertEqual(card.name?.formatted, "Dr. Carol Ann Jones PhD")
        XCTAssertEqual(card.nicknames, ["CJ", "Caz"])
        XCTAssertEqual(card.telephones, [VCardTelephone(number: "+1-555-555-0100;ext=102", types: ["VOICE", "WORK"], preference: 1)])
        XCTAssertEqual(card.emails.first?.preference, 2)
        XCTAssertEqual(card.addresses.first?.label, "100 Main St\nSpringfield, IL 62701\nUSA")
        XCTAssertEqual(card.birthday, VCardDate(month: 4, day: 15))
        XCTAssertNil(card.birthday?.date())
        XCTAssertEqual(card.anniversary, VCardDate(year: 2009, month: 8, day: 8, hour: 14, minute: 30, utcOffset: -5 * 3600))
        XCTAssertEqual(card.photo, VCardMedia(data: Data("hello".utf8), mediaType: "image/png"))
        XCTAssertEqual(card.logo, VCardMedia(url: "https://fabrikam.example/logo.png"))
        XCTAssertEqual(card.uid, "urn:uuid:4fbe8971-0bc3-424c-9c26-36c3e1eff6b1")
    }

    func testSeveralCards() throws {
        let cards = try VCard.cards(in: Self.outlook + Self.apple + "\n" + Self.version4)
        XCTAssertEqual(cards.map(\.displayName), ["Bob Okafor", "Alice Moreau", "Dr. Carol Jones"])
        XCTAssertEqual(cards.map(\.version), ["2.1", "3.0", "4.0"])
    }

    func testDisplayNameFallsBack() throws {
        XCTAssertEqual(try VCard(string: "BEGIN:VCARD\nVERSION:2.1\nN:Smith;Jo\nEND:VCARD").displayName, "Jo Smith")
        XCTAssertEqual(try VCard(string: "BEGIN:VCARD\nVERSION:3.0\nFN:\nORG:Tailspin Toys\nEND:VCARD").displayName, "Tailspin Toys")
        XCTAssertEqual(try VCard(string: "BEGIN:VCARD\nEMAIL:x@example.com\nEND:VCARD").displayName, "x@example.com")
    }

    func testCharacterSets() throws {
        // A value in Windows-1252 that says so, one that doesn't, and one in UTF-8.
        var data = Data("BEGIN:VCARD\r\nVERSION:2.1\r\nFN;CHARSET=Windows-1252:Z".utf8)
        data.append(0xFC)
        data.append(contentsOf: Array("rich\r\nTITLE:Caf".utf8))
        data.append(0xE9)
        data.append(contentsOf: Array("\r\nNOTE:Caf\u{e9}\r\nEND:VCARD\r\n".utf8))
        let card = try VCard(data: data)
        XCTAssertEqual(card.formattedName, "Zürich")
        XCTAssertEqual(card.title, "Café")
        XCTAssertEqual(card.note, "Café")
    }

    func testUTF16AndByteOrderMarks() throws {
        let text = "BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Zoë\r\nEND:VCARD\r\n"
        XCTAssertEqual(try VCard(data: text.data(using: .utf16)!).formattedName, "Zoë")
        XCTAssertEqual(try VCard(data: Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)).formattedName, "Zoë")
    }

    func testFolding() throws {
        // vCard 3.0 and 4.0 remove the space that starts a folded line. vCard 2.1 keeps it.
        XCTAssertEqual(try VCard(string: "BEGIN:VCARD\nVERSION:3.0\nNOTE:one two thr\n ee\nEND:VCARD").note, "one two three")
        XCTAssertEqual(try VCard(string: "BEGIN:VCARD\nVERSION:2.1\nNOTE:one two\n three\nEND:VCARD").note, "one two three")
    }

    func testVersion21Base64WithoutIndentation() throws {
        let card = try VCard(string: "BEGIN:VCARD\nVERSION:2.1\nPHOTO;JPEG;BASE64:aGVsbG8g\ncGhvdG8g\nYnl0ZXM=\n\nFN:Bob\nEND:VCARD")
        XCTAssertEqual(card.photo?.data, Data("hello photo bytes".utf8))
        XCTAssertEqual(card.photo?.mediaType, "image/jpeg")
        XCTAssertEqual(card.formattedName, "Bob")
    }

    func testVersion21Backslashes() throws {
        let card = try VCard(string: "BEGIN:VCARD\nVERSION:2.1\nNOTE:C:\\new\\folder\nN:O\\;Neill;Pat\nEND:VCARD")
        XCTAssertEqual(card.note, "C:\\new\\folder")
        XCTAssertEqual(card.name?.familyName, "O;Neill")
    }

    func testDamagedData() throws {
        let card = try VCard(string: """
        junk before
        BEGIN:VCARD
        VERSION:2.1
        FN:Bob
        not a property
        AGENT:
        BEGIN:VCARD
        FN:Assistant
        END:VCARD
        END:VCALENDAR
        TEL:123
        """)
        XCTAssertEqual(card.formattedName, "Bob")
        XCTAssertEqual(card.telephones.map(\.number), ["123"])
        XCTAssertEqual(card.issues, [
            "Line 5 isn't a property and was skipped.",
            "Line 7 begins a VCARD inside a VCARD, which was skipped.",
            "Line 10 ends a VCALENDAR that wasn't begun.",
            "A VCARD has no END line and was ended at the end of the data.",
        ])
        XCTAssertThrowsError(try VCard(string: "BEGIN:VCALENDAR\nEND:VCALENDAR")) { error in
            XCTAssertEqual(error as? VCardError, .noCard)
        }
        XCTAssertThrowsError(try VCard(data: Data()))
    }

    func testDates() {
        XCTAssertEqual(VCardDate("1996-04-15"), VCardDate(year: 1996, month: 4, day: 15))
        XCTAssertEqual(VCardDate("19960415"), VCardDate(year: 1996, month: 4, day: 15))
        XCTAssertEqual(VCardDate("1996-04"), VCardDate(year: 1996, month: 4))
        XCTAssertEqual(VCardDate("1996"), VCardDate(year: 1996))
        XCTAssertEqual(VCardDate("--04-15"), VCardDate(month: 4, day: 15))
        XCTAssertEqual(VCardDate("---15"), VCardDate(day: 15))
        XCTAssertEqual(VCardDate("1953-10-15T23:10:00Z"), VCardDate(year: 1953, month: 10, day: 15, hour: 23, minute: 10, second: 0, utcOffset: 0))
        XCTAssertEqual(VCardDate("T102200+0130"), VCardDate(hour: 10, minute: 22, second: 0, utcOffset: 5400))
        XCTAssertEqual(VCardDate("2026-12-16T10:00:00.123-05:00")?.utcOffset, -18000)
        XCTAssertNil(VCardDate(""))
        XCTAssertNil(VCardDate("1996-13-01"))
        XCTAssertNil(VCardDate("next Tuesday"))
        XCTAssertEqual(VCardDate("1985-06-01")?.date(in: TimeZone(identifier: "UTC")!), Date(timeIntervalSince1970: 486_432_000))
    }

    func testProperties() throws {
        let property = try XCTUnwrap(Array("item1.TEL;TYPE=\"work,voice\";X-Note=\"a;b:c\":+1 555".utf8).withUnsafeBufferPointer { VCardParser.parseLine($0, isVersion21: false) })
        XCTAssertEqual(property.group, "item1")
        XCTAssertEqual(property.name, "TEL")
        XCTAssertEqual(property.types, ["WORK", "VOICE"])
        XCTAssertEqual(property.parameter("x-note"), "a;b:c")
        XCTAssertEqual(property.value, "+1 555")
        XCTAssertNil(Array("no colon".utf8).withUnsafeBufferPointer { VCardParser.parseLine($0, isVersion21: false) })
    }
}
