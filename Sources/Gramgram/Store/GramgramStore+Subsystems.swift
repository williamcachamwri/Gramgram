import Foundation

extension GramgramStore {
    // MARK: - 1. Contacts & Group / Channel Creation

    /// Loads the user's real Telegram contacts (`getContacts`).
    public func loadContacts() async {
        guard authState.isReady,
              let resp = try? await engine.send(["@type": "getContacts"])
        else {
            return
        }
        let ids = resp["user_ids"].arrayValue?.compactMap(\.int64Value) ?? []
        var resolved: [TelegramUserProfile] = []
        for uid in ids {
            if let existing = usersById[uid] {
                resolved.append(existing)
            } else if let uJson = try? await engine.send(["@type": "getUser", "user_id": .int(uid)]),
                      let parsed = TDLibMapper.parseUser(uJson) {
                usersById[uid] = parsed
                resolved.append(parsed)
            }
        }
        contacts = resolved.sorted { $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending }
    }

    /// Imports / adds a contact by phone number (`importContacts`).
    public func addContact(phoneNumber: String, firstName: String, lastName: String = "") async throws {
        _ = try await engine.send([
            "@type": "importContacts",
            "contacts": .array([
                [
                    "@type": "contact",
                    "phone_number": .string(phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "first_name": .string(firstName.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "last_name": .string(lastName.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "vcard": "",
                    "user_id": 0
                ]
            ])
        ])
        await loadContacts()
    }

    /// Removes contacts (`removeContacts`).

}
