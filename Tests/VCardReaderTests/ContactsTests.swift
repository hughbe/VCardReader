#if canImport(Contacts)
import Contacts
import Foundation
import XCTest
import VCardReader

/// Reads vCards that Apple's Contacts framework writes, which a reader on Apple platforms is most likely to be given.
final class ContactsTests: XCTestCase {
    func testReadsWhatContactsWrites() throws {
        let contact = CNMutableContact()
        contact.namePrefix = "Dr."
        contact.givenName = "Zoë"
        contact.familyName = "O'Neill; Smith"
        contact.organizationName = "Contoso, Ltd."
        contact.departmentName = "Payables"
        contact.jobTitle = "Head of Payables"
        contact.emailAddresses = [
            CNLabeledValue(label: CNLabelWork, value: "zoe@contoso.example"),
            CNLabeledValue(label: "Gym", value: "zoe@gym.example"),
        ]
        contact.phoneNumbers = [CNLabeledValue(label: CNLabelPhoneNumberMobile, value: CNPhoneNumber(stringValue: "+44 7700 900123"))]
        let address = CNMutablePostalAddress()
        address.street = "1 Market Street\nFloor 2"
        address.city = "London"
        address.postalCode = "EC1A 1BB"
        address.country = "United Kingdom"
        contact.postalAddresses = [CNLabeledValue(label: CNLabelWork, value: address)]
        contact.birthday = DateComponents(month: 4, day: 15)
        contact.urlAddresses = [CNLabeledValue(label: CNLabelURLAddressHomePage, value: "https://contoso.example")]

        let data = try CNContactVCardSerialization.data(with: [contact])
        let card = try VCard(data: data)
        XCTAssertEqual(card.issues, [])
        XCTAssertEqual(card.name?.givenName, "Zoë")
        XCTAssertEqual(card.name?.familyName, "O'Neill; Smith")
        XCTAssertEqual(card.name?.prefixes, "Dr.")
        XCTAssertEqual(card.organization, VCardOrganization(name: "Contoso, Ltd.", units: ["Payables"]))
        XCTAssertEqual(card.title, "Head of Payables")
        XCTAssertEqual(card.emails.map(\.address), ["zoe@contoso.example", "zoe@gym.example"])
        XCTAssertEqual(card.emails.last?.label, "Gym")
        XCTAssertTrue(card.emails.first?.types.contains("WORK") ?? false)
        XCTAssertEqual(card.telephones.map(\.number), ["+44 7700 900123"])
        XCTAssertTrue(card.telephones.first?.types.contains("CELL") ?? false)
        XCTAssertEqual(card.addresses.first?.street, "1 Market Street\nFloor 2")
        XCTAssertEqual(card.addresses.first?.locality, "London")
        XCTAssertEqual(card.addresses.first?.country, "United Kingdom")
        // Contacts writes a birthday with no year as 1604-04-15 with X-APPLE-OMIT-YEAR=1604.
        XCTAssertEqual(card.birthday, VCardDate(month: 4, day: 15))
        XCTAssertEqual(card.urls, ["https://contoso.example"])
    }
}
#endif
