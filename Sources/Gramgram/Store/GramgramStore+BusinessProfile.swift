import Foundation

// MARK: - Telegram Business Profile (own account)

/// One weekday of the weekly schedule. Minutes are measured from local midnight of that day.
public struct BusinessWeekdayHours: Equatable, Sendable, Identifiable {
    /// 0 = Monday … 6 = Sunday (TDLib's week starts on Monday).
    public let weekday: Int
    public var isOpen: Bool
    public var openMinute: Int
    public var closeMinute: Int

    public var id: Int { weekday }

    public init(weekday: Int, isOpen: Bool = false, openMinute: Int = 9 * 60, closeMinute: Int = 18 * 60) {
        self.weekday = weekday
        self.isOpen = isOpen
        self.openMinute = openMinute
        self.closeMinute = closeMinute
    }

    public static let dayNames = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    public var name: String { Self.dayNames[weekday] }
}

public struct BusinessProfileDraft: Equatable, Sendable {
    public var address: String = ""
    public var latitude: Double?
    public var longitude: Double?
    public var hoursEnabled: Bool = false
    public var timeZoneId: String = TimeZone.current.identifier
    public var days: [BusinessWeekdayHours] = (0..<7).map { BusinessWeekdayHours(weekday: $0, isOpen: $0 < 5) }
    public var startPageTitle: String = ""
    public var startPageMessage: String = ""

    public init() {}

    /// True when the account already carries any business data.
    public var hasAnyContent: Bool {
        !address.isEmpty || hoursEnabled || !startPageTitle.isEmpty || !startPageMessage.isEmpty
    }
}

extension GramgramStore {
    /// Parses `userFullInfo.business_info` into an editable draft.
    nonisolated static func parseBusinessInfo(_ biz: TDJSON) -> BusinessProfileDraft {
        var draft = BusinessProfileDraft()
        guard biz != .null else { return draft }

        let loc = biz["location"]
        if loc != .null {
            draft.address = loc["address"].stringValue ?? ""
            draft.latitude = loc["location"]["latitude"].doubleValue
            draft.longitude = loc["location"]["longitude"].doubleValue
        }

        let hours = biz["opening_hours"]
        if hours != .null {
            let intervals = hours["opening_hours"].arrayValue ?? []
            if !intervals.isEmpty {
                draft.hoursEnabled = true
                if let tz = hours["time_zone_id"].stringValue, !tz.isEmpty { draft.timeZoneId = tz }
                for i in draft.days.indices { draft.days[i].isOpen = false }
                for interval in intervals {
                    let start = interval["start_minute"].intValue ?? 0
                    let end = interval["end_minute"].intValue ?? 0
                    let day = min(max(start / 1440, 0), 6)
                    guard draft.days[day].isOpen == false else { continue }
                    draft.days[day].isOpen = true
                    draft.days[day].openMinute = start - day * 1440
                    draft.days[day].closeMinute = min(max(end - day * 1440, 1), 1440)
                }
            }
        }

        let page = biz["start_page"]
        if page != .null {
            draft.startPageTitle = page["title"].stringValue ?? ""
            draft.startPageMessage = page["message"].stringValue ?? ""
        }
        return draft
    }

    /// Loads the current user's business profile. Returns an empty draft on failure.
    public func loadMyBusinessProfile() async -> BusinessProfileDraft {
        guard let me = currentUser?.id,
              let full = try? await engine.send(["@type": "getUserFullInfo", "user_id": .int(me)])
        else { return BusinessProfileDraft() }
        return Self.parseBusinessInfo(full["business_info"])
    }

    /// Whether the business section should be offered (Business requires Telegram Premium).
    public var canEditBusinessProfile: Bool {
        currentUser?.isPremium == true
    }

    /// Saves location, weekly hours and start page. Throws the first `TDLibError`.
    public func saveMyBusinessProfile(_ draft: BusinessProfileDraft) async throws {
        // Location
        let address = draft.address.trimmingCharacters(in: .whitespacesAndNewlines)
        if address.isEmpty {
            _ = try await engine.send(["@type": "setBusinessLocation"])
        } else {
            var location: [String: TDJSON] = ["@type": "businessLocation", "address": .string(address)]
            if let lat = draft.latitude, let lon = draft.longitude {
                location["location"] = .object([
                    "@type": "location",
                    "latitude": .double(lat),
                    "longitude": .double(lon),
                    "horizontal_accuracy": .double(0)
                ])
            }
            _ = try await engine.send(["@type": "setBusinessLocation", "location": .object(location)])
        }

        // Opening hours
        if draft.hoursEnabled {
            let intervals: [TDJSON] = draft.days.filter(\.isOpen).compactMap { day in
                guard day.closeMinute > day.openMinute else { return nil }
                return .object([
                    "@type": "businessOpeningHoursInterval",
                    "start_minute": .int(Int64(day.weekday * 1440 + day.openMinute)),
                    "end_minute": .int(Int64(day.weekday * 1440 + day.closeMinute))
                ])
            }
            _ = try await engine.send([
                "@type": "setBusinessOpeningHours",
                "opening_hours": .object([
                    "@type": "businessOpeningHours",
                    "time_zone_id": .string(draft.timeZoneId),
                    "opening_hours": .array(intervals)
                ])
            ])
        } else {
            _ = try await engine.send(["@type": "setBusinessOpeningHours"])
        }

        // Start page
        let title = draft.startPageTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let message = draft.startPageMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty && message.isEmpty {
            _ = try await engine.send(["@type": "setBusinessStartPage"])
        } else {
            _ = try await engine.send([
                "@type": "setBusinessStartPage",
                "start_page": .object([
                    "@type": "inputBusinessStartPage",
                    "title": .string(title),
                    "message": .string(message)
                ])
            ])
        }
    }
}
