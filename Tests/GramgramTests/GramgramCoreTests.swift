import Foundation
import Testing
@testable import Gramgram

@Suite("Gramgram Core Tests")
struct GramgramCoreTests {
    @Test("TDLibJSONValue decodes nested primitives and arrays")
    func tdlibJSONDecoding() throws {
        let json = """
        {
          "@type": "message",
          "id": 42001,
          "is_outgoing": true,
          "nested": { "title": "Gramgram", "items": [1, 2, 3] }
        }
        """
        let decoded = try #require(TDJSON.parse(utf8String: json))
        #expect(decoded.typeName == "message")
        #expect(decoded["id"].int64Value == 42001)
        #expect(decoded["is_outgoing"].boolValue == true)
        #expect(decoded["nested"]["title"].stringValue == "Gramgram")
        #expect(decoded["nested"]["items"].arrayValue?.count == 3)

        let utf8Buffer = Data(json.utf8)
        let zeroCopyDecoded = try #require(TDJSON.parse(utf8Data: utf8Buffer))
        #expect(zeroCopyDecoded == decoded)
    }

    @Test("TDLibMapper.parseFormattedText fast-paths empty and entity-free payloads")
    func formattedTextFastPath() throws {
        let plainJson = try #require(TDJSON.parse(utf8String: #"{"@type":"formattedText","text":"Hello channel","entities":[]}"#))
        let parsedPlain = TDLibMapper.parseFormattedText(plainJson)
        #expect(parsedPlain.text == "Hello channel")
        #expect(parsedPlain.entities.isEmpty)

        let emptyJson = try #require(TDJSON.parse(utf8String: #"{"@type":"formattedText","text":"","entities":[]}"#))
        #expect(TDLibMapper.parseFormattedText(emptyJson) == .empty)
    }

    @Test("ConversationTimelineBuilder inserts unread divider before first unread incoming message")
    func unreadDividerPlacement() {
        let now = Date()
        let m1 = ChatMessage(
            id: 100,
            chatId: 1,
            senderName: "Alice",
            isOutgoing: false,
            content: .text(FormattedTextContent(text: "Old"), webPage: nil),
            formattedText: FormattedTextContent(text: "Old"),
            timestamp: now.addingTimeInterval(-60),
            deliveryStatus: .read
        )
        let m2 = ChatMessage(
            id: 200,
            chatId: 1,
            senderName: "Alice",
            isOutgoing: false,
            content: .text(FormattedTextContent(text: "New"), webPage: nil),
            formattedText: FormattedTextContent(text: "New"),
            timestamp: now,
            deliveryStatus: .read
        )

        let items = ConversationTimelineBuilder.build(
            from: [m1, m2],
            lastReadInboxMessageId: 100,
            unreadCount: 1
        )
        #expect(items.count == 3)
        if case .unreadDivider(_, let count) = items[1] {
            #expect(count == 1)
        } else {
            Issue.record("Expected unreadDivider at index 1")
        }
    }

    @MainActor
    @Test("Optimistic outgoing messages sort after positive server message IDs")
    func optimisticMessageOrdering() {
        let now = Date()
        let serverMsg = ChatMessage(
            id: 5000,
            chatId: 1,
            senderName: "Me",
            isOutgoing: true,
            content: .text(FormattedTextContent(text: "Server"), webPage: nil),
            formattedText: FormattedTextContent(text: "Server"),
            timestamp: now.addingTimeInterval(-5),
            deliveryStatus: .sent
        )
        let optimisticMsg = ChatMessage(
            id: -1000,
            chatId: 1,
            senderName: "Me",
            isOutgoing: true,
            content: .text(FormattedTextContent(text: "Pending"), webPage: nil),
            formattedText: FormattedTextContent(text: "Pending"),
            timestamp: now,
            deliveryStatus: .sending
        )

        #expect(GramgramStore.isMessageOrderedBefore(serverMsg, optimisticMsg))
        #expect(!GramgramStore.isMessageOrderedBefore(optimisticMsg, serverMsg))
    }
}
