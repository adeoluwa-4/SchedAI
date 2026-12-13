import StoreKit
import SwiftUI

struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var subscriptions: SubscriptionManager

    let context: PaywallContext

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    header
                    benefits
                    subscriptionOptions
                    purchaseHelp
                }
                .frame(maxWidth: 620)
                .padding(.horizontal, 24)
                .padding(.vertical, 22)
            }
            .background(paywallBackground.ignoresSafeArea())
            .navigationTitle("SchedAI Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not Now") { dismiss() }
                }
            }
            .onChange(of: subscriptions.isPro) { _, isPro in
                if isPro { dismiss() }
            }
            .task {
                if subscriptions.products.isEmpty {
                    await subscriptions.refresh()
                }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 14) {
            paywallIcon

            VStack(spacing: 8) {
                Text(context.title)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)

                Text(context.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var benefits: some View {
        VStack(spacing: 12) {
            PaywallBenefitRow(
                icon: "sparkles",
                title: "Expanded hosted AI",
                subtitle: "Keep Improve available after the daily free allowance."
            )
            PaywallBenefitRow(
                icon: "rectangle.slash",
                title: "No banner ads",
                subtitle: "Use Today, Tasks, and Settings without advertising."
            )
            PaywallBenefitRow(
                icon: "lock.shield",
                title: "Local first",
                subtitle: "Offline parsing and on-device intelligence remain available without sending task text."
            )
        }
    }

    @ViewBuilder
    private var subscriptionOptions: some View {
        if subscriptions.products.isEmpty {
            VStack(spacing: 14) {
                if subscriptions.isLoadingProducts {
                    ProgressView("Loading subscription options…")
                } else {
                    Image(systemName: "arrow.clockwise.circle")
                        .font(.system(size: 30))
                        .foregroundStyle(Color.brandBlue)

                    Text(subscriptions.productLoadError ?? "Subscription options are temporarily unavailable.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Button("Try Again") {
                        Task { await subscriptions.refresh() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.brandBlue)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(22)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else {
            VStack(spacing: 12) {
                ForEach(subscriptions.products, id: \.id) { product in
                    Button {
                        Task { await subscriptions.purchase(product) }
                    } label: {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(product.displayName)
                                    .font(.headline)
                                    .foregroundStyle(.primary)

                                Text(product.description)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                            }

                            Spacer(minLength: 12)

                            Text("\(product.displayPrice)\n/ \(periodName(for: product))")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.brandBlue)
                                .multilineTextAlignment(.trailing)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(Color.brandBlue.opacity(0.35), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(subscriptions.isLoading)
                    .accessibilityLabel("Subscribe to \(product.displayName) for \(product.displayPrice) per \(periodName(for: product))")
                }

                if subscriptions.isLoading {
                    ProgressView("Contacting the App Store…")
                        .font(.footnote)
                }

                if let message = subscriptions.statusMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }

    private var purchaseHelp: some View {
        VStack(spacing: 12) {
            Button {
                Task { await subscriptions.restorePurchases() }
            } label: {
                Label(
                    subscriptions.isRestoring ? "Restoring Purchases…" : "Restore Purchases",
                    systemImage: "arrow.clockwise"
                )
            }
            .disabled(subscriptions.isRestoring)

            Text("Payment is charged to your Apple Account. Subscriptions renew automatically unless canceled at least 24 hours before the end of the current period.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 18) {
                Link("Terms of Use", destination: LegalLinks.terms)
                Link("Privacy Policy", destination: LegalLinks.privacy)
            }
            .font(.caption)
        }
    }

    private func periodName(for product: Product) -> String {
        switch SchedAIProduct(rawValue: product.id) {
        case .weekly: return "week"
        case .monthly: return "month"
        case .annual: return "year"
        case nil: return "period"
        }
    }

    private var paywallIcon: some View {
        ZStack {
            Circle()
                .fill(Color.brandBlue.opacity(scheme == .dark ? 0.2 : 0.12))
                .frame(width: 86, height: 86)

            Image(systemName: "crown.fill")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(Color.brandBlue)
        }
        .accessibilityHidden(true)
    }

    private var paywallBackground: some View {
        LinearGradient(
            colors: scheme == .dark
                ? [Color.black, Color(white: 0.06)]
                : [Color(red: 0.95, green: 0.97, blue: 1), Color.white],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

private struct PaywallBenefitRow: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.brandBlue)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color.brandBlue.opacity(0.12)))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
