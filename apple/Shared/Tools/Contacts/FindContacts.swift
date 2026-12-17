#if os(iOS)
    import Contacts

    struct FindContacts: Tool {
        let name = "find_contacts"
        let needs = [Access.contacts]
        private let most = 20

        func run(_ args: [String: Any]) throws -> [String: Any] {
            guard let name = args["name"] as? String else {
                throw ToolError(word: "tools.missing", ["name": "name"])
            }
            let keys =
                [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactPhoneNumbersKey, CNContactEmailAddressesKey] as [CNKeyDescriptor]
            let found = try CNContactStore().unifiedContacts(
                matching: CNContact.predicateForContacts(matchingName: name), keysToFetch: keys)
            var contacts: [[String: Any]] = []
            for contact in found.prefix(most) {
                contacts.append([
                    "name": "\(contact.givenName) \(contact.familyName)".trimmingCharacters(in: .whitespaces),
                    "phones": contact.phoneNumbers.map { $0.value.stringValue },
                    "emails": contact.emailAddresses.map { $0.value as String },
                ])
            }
            return ["contacts": contacts]
        }
    }
#endif
