import SwiftUI

/// Checkout for bot invoices. Telegram Stars invoices are paid here; card invoices need the provider page.
public struct InvoiceCheckoutSheet: View {
    @Bindable public var store: GramgramStore
    public let request: InvoiceCheckoutRequest

    @Environment(\.dismiss) private var dismiss
    @State private var form: InvoiceCheckoutForm?
    @State private var errorMessage: String?
    @State private var isPaying = false
    @State private var isPaid = false

    public init(store: GramgramStore, request: InvoiceCheckoutRequest) {
        self.store = store
        self.request = request
    }

    public var body: some View {
        VStack(spacing: 16) {
            HStack {
                Spacer()
                Button { close() } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).frame(width: 28, height: 28)
                }
                .buttonStyle(.glass).buttonBorderShape(.circle)
                .keyboardShortcut(.cancelAction)
            }

            if let form {
                content(form)
            } else if let errorMessage {
                Text(errorMessage).foregroundStyle(.red).multilineTextAlignment(.center)
            } else {
                ProgressView().padding(.vertical, 60)
            }
        }
        .padding(20)
        .frame(width: 360)
        .task {
            do { form = try await store.loadCheckoutForm(for: request) }
            catch let e as TDLibError { errorMessage = e.message }
            catch { errorMessage = error.localizedDescription }
        }
    }

    @ViewBuilder
    private func content(_ form: InvoiceCheckoutForm) -> some View {
        VStack(spacing: 10) {
            if let id = form.photoFileId, let url = store.fileURL(for: id) {
                AsyncImage(url: url) { if let i = $0.image { i.resizable().scaledToFill() } }
                    .frame(width: 96, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            } else {
                Image(systemName: "bag.fill").font(.system(size: 40)).foregroundStyle(.secondary).frame(height: 96)
            }
            Text(form.title).font(.system(size: 18, weight: .bold)).multilineTextAlignment(.center)
            if !form.details.isEmpty {
                Text(form.details).font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(5)
            }
            if !form.sellerName.isEmpty {
                Text("from \(form.sellerName)").font(.system(size: 12)).foregroundStyle(.tertiary)
            }
        }
        .onAppear { if let id = form.photoFileId { store.downloadFile(fileId: id, priority: 30) } }

        if isPaid {
            Label("Paid", systemImage: "checkmark.circle.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(.green)
            Button("Done") { close() }.buttonStyle(.borderedProminent)
        } else if form.isStarsPayment {
            Button {
                pay(form)
            } label: {
                HStack(spacing: 6) {
                    if isPaying { ProgressView().controlSize(.small) }
                    Text("Pay ⭐ \(form.starCount.formatted())").font(.system(size: 15, weight: .semibold))
                }
                .frame(maxWidth: .infinity).frame(height: 36)
            }
            .buttonStyle(.glassProminent).buttonBorderShape(.capsule)
            .tint(SubsystemTahoeStyle.messagesBlue)
            .disabled(isPaying)
            if let errorMessage { Text(errorMessage).foregroundStyle(.red).font(.footnote) }
        } else {
            Text("This purchase uses a card payment (\(form.currency)), which needs the payment provider's page. Complete it in the Telegram mobile app.")
                .font(.system(size: 12.5)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }

    private func pay(_ form: InvoiceCheckoutForm) {
        isPaying = true
        errorMessage = nil
        Task {
            do {
                let verification = try await store.payCheckout(request: request, form: form)
                if let verification, let url = URL(string: verification) { NSWorkspace.shared.open(url) }
                isPaid = true
            } catch let e as TDLibError {
                errorMessage = e.message
            } catch {
                errorMessage = error.localizedDescription
            }
            isPaying = false
        }
    }

    private func close() {
        store.pendingCheckout = nil
        dismiss()
    }
}
