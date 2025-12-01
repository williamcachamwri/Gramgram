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
    public func removeContacts(userIds: [Int64]) async {
        guard userIds.isEmpty == false else { return }
        _ = try? await engine.send([
            "@type": "removeContacts",
            "user_ids": .array(userIds.map { .int($0) })
        ])
        let removedSet = Set(userIds)
        contacts.removeAll { removedSet.contains($0.id) }
    }

    /// Opens or creates a private 1:1 conversation with `userId` (`createPrivateChat`) and selects it.
    @discardableResult
    public func openPrivateChat(userId: Int64) async -> Int64? {
        guard let chatJson = try? await engine.send([
            "@type": "createPrivateChat",
            "user_id": .int(userId),
            "force": false
        ]),
        let chatId = chatJson["id"].int64Value
        else {
            return nil
        }
        ingestChat(chatJson)
        selectedChatId = chatId
        return chatId
    }

    /// Creates a new basic group chat (`createNewBasicGroupChat`) and selects it.
    @discardableResult
    public func createBasicGroup(title: String, userIds: [Int64]) async throws -> Int64 {
        let resp = try await engine.send([
            "@type": "createNewBasicGroupChat",
            "user_ids": .array(userIds.map { .int($0) }),
            "title": .string(title.trimmingCharacters(in: .whitespacesAndNewlines)),
            "message_auto_delete_time": 0
        ])
        let chatId = resp["chat_id"].int64Value ?? resp["id"].int64Value ?? 0
        if chatId != 0, let chatJson = try? await engine.send(["@type": "getChat", "chat_id": .int(chatId)]) {
            ingestChat(chatJson)
            selectedChatId = chatId
        }
        return chatId
    }

    /// Creates a new supergroup or broadcast channel (`createNewSupergroupChat`) and optionally invites `memberUserIds`.
    @discardableResult

}
