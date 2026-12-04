import Foundation

/// Which invoice to pay.
public struct InvoiceCheckoutRequest: Identifiable, Hashable, Sendable {
    public enum Source: Hashable, Sendable {
        case message(chatId: Int64, messageId: Int64)
        case link(name: String)
    }

    public let source: Source
    public var id: String {
        switch source {
        case .message(let c, let m): "invoice-\(c)-\(m)"
        case .link(let n): "invoice-link-\(n)"
        }
    }

    public init(source: Source) { self.source = source }
}

/// Loaded payment form, reduced to what the checkout sheet shows.
public struct InvoiceCheckoutForm: Sendable {
    public let formId: String
    public let title: String
    public let details: String
    public let sellerName: String
    public let photoFileId: Int32?
    public let starCount: Int64
    /// `false` for card payments, which need a payment provider page.
    public let isStarsPayment: Bool
    public let currency: String
    public let totalAmount: Int64
}

extension GramgramStore {
    private func inputInvoice(for request: InvoiceCheckoutRequest) -> TDJSON {
        switch request.source {
        case .message(let chatId, let messageId):
            .object(["@type": "inputInvoiceMessage", "chat_id": .int(chatId), "message_id": .int(messageId)])
        case .link(let name):
            .object(["@type": "inputInvoiceName", "name": .string(name)])
        }
    }

    public func loadCheckoutForm(for request: InvoiceCheckoutRequest) async throws -> InvoiceCheckoutForm {
        let resp = try await engine.send([
            "@type": "getPaymentForm",
            "input_invoice": inputInvoice(for: request),
            "theme": .object(["@type": "themeParameters"])
        ])
        let type = resp["type"]
        let isStars = type.typeName == "paymentFormTypeStars"
        let info = resp["product_info"]
        var sellerName = ""
        if let sellerId = resp["seller_bot_user_id"].int64Value,
           let user = try? await engine.send(["@type": "getUser", "user_id": .int(sellerId)]) {
            sellerName = [user["first_name"].stringValue, user["last_name"].stringValue]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        }
        return InvoiceCheckoutForm(
            formId: resp["id"].stringValue ?? "0",
            title: info["title"].stringValue ?? "Invoice",
            details: info["description"]["text"].stringValue ?? "",
            sellerName: sellerName,
            photoFileId: info["photo"]["sizes"].arrayValue?.last?["photo"]["id"].int32Value,
            starCount: isStars ? (type["star_count"].int64Value ?? 0) : 0,
            isStarsPayment: isStars,
            currency: resp["invoice"]["currency"].stringValue ?? "XTR",
            totalAmount: (resp["invoice"]["price_parts"].arrayValue ?? []).reduce(0) { $0 + ($1["amount"].int64Value ?? 0) }
        )
    }

    /// Pays a Telegram Stars invoice. Returns an optional verification URL for extra confirmation.
    public func payCheckout(request: InvoiceCheckoutRequest, form: InvoiceCheckoutForm) async throws -> String? {
        let resp = try await engine.send([
            "@type": "sendPaymentForm",
            "input_invoice": inputInvoice(for: request),
            "payment_form_id": .string(form.formId),
            "order_info_id": "",
            "shipping_option_id": "",
            "tip_amount": 0
        ])
        let success = resp["success"].boolValue ?? true
        if !success { throw TDLibError(code: 402, message: "Payment was not completed.") }
        return resp["verification_url"].stringValue.flatMap { $0.isEmpty ? nil : $0 }
    }
}
