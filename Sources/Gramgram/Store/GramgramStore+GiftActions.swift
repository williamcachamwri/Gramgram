import Foundation

extension GramgramStore {
    /// Converts a regular received gift into Stars.
    public func convertGiftToStars(receivedGiftId: String) async throws {
        _ = try await engine.send([
            "@type": "sellGift",
            "business_connection_id": "",
            "received_gift_id": .string(receivedGiftId)
        ])
    }

    /// Upgrades a regular gift into a unique collectible.
    public func upgradeGift(receivedGiftId: String, keepOriginalDetails: Bool, starCount: Int64) async throws {
        _ = try await engine.send([
            "@type": "upgradeGift",
            "business_connection_id": "",
            "received_gift_id": .string(receivedGiftId),
            "keep_original_details": .bool(keepOriginalDetails),
            "star_count": .int(starCount)
        ])
    }

    /// Lists a collectible for resale at `stars`, or cancels the listing when `stars` is `0`.
    public func setGiftResalePrice(receivedGiftId: String, stars: Int64) async throws {
        var request: [String: TDJSON] = [
            "@type": "setGiftResalePrice",
            "received_gift_id": .string(receivedGiftId)
        ]
        if stars > 0 {
            request["price"] = .object(["@type": "giftResalePriceStar", "star_count": .int(stars)])
        }
        _ = try await engine.send(request)
    }

    /// Public link for a collectible, if it has one.
    public func giftAvailabilityPreview(giftId: Int64) async -> (models: Int, symbols: Int, backdrops: Int)? {
        guard let resp = try? await engine.send(["@type": "getGiftUpgradePreview", "gift_id": .int(giftId)]) else { return nil }
        return (
            resp["models"].arrayValue?.count ?? 0,
            resp["symbols"].arrayValue?.count ?? 0,
            resp["backdrops"].arrayValue?.count ?? 0
        )
    }
}
