import Combine
import Foundation
import OSLog
import StoreKit

enum SchedAIProduct: String, CaseIterable, Sendable {
    case weekly = "me.SchedAI.pro.weekly"
    case monthly = "me.SchedAI.pro.monthly"
    case annual = "me.SchedAI.pro.annual"

    static func isPro(_ productID: String) -> Bool {
        allCases.contains { $0.rawValue == productID }
    }
}

enum PaywallContext: String, Identifiable, Sendable {
    case hostedAI
    case removeAds
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hostedAI:
            return "Keep improving with AI"
        case .removeAds:
            return "Plan without ads"
        case .settings:
            return "Upgrade to SchedAI Pro"
        }
    }

    var subtitle: String {
        switch self {
        case .hostedAI:
            return "You used today's free hosted AI improvements. Pro keeps the cloud fallback available when on-device intelligence needs help."
        case .removeAds:
            return "SchedAI Pro removes banner ads and includes expanded hosted AI access."
        case .settings:
            return "Get expanded hosted AI access, remove banner ads, and support continued improvements to SchedAI."
        }
    }
}

struct HostedAIUsage: Codable, Equatable, Sendable {
    private(set) var dayKey: String
    private(set) var count: Int

    init(dayKey: String = "", count: Int = 0) {
        self.dayKey = dayKey
        self.count = max(0, count)
    }

    func remaining(limit: Int, on date: Date, calendar: Calendar = .current) -> Int {
        let usedToday = dayKey == Self.dayKey(for: date, calendar: calendar) ? count : 0
        return max(0, limit - usedToday)
    }

    mutating func recordUse(on date: Date, calendar: Calendar = .current) {
        let currentDay = Self.dayKey(for: date, calendar: calendar)
        if dayKey != currentDay {
            dayKey = currentDay
            count = 0
        }
        count += 1
    }

    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(components.year ?? 0)-\(components.month ?? 0)-\(components.day ?? 0)"
    }
}

@MainActor
final class SubscriptionManager: ObservableObject {
    static let freeHostedAILimit = 3

    private static let logger = Logger(subsystem: "me.SchedAI", category: "StoreKit")

    private enum DefaultsKey {
        static let hostedAIUsage = "hostedAIUsageV1"
    }

    @Published private(set) var products: [Product] = []
    @Published private(set) var isPro = false
    @Published private(set) var activePlan: SchedAIProduct?
    @Published private(set) var expirationDate: Date?
    @Published private(set) var willAutoRenew: Bool?
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingProducts = false
    @Published private(set) var isRestoring = false
    @Published private(set) var productLoadError: String?
    @Published private(set) var statusMessage: String?
    @Published var presentedPaywall: PaywallContext?

    private(set) var entitlementJWS: String?

    private let defaults: UserDefaults
    private var usage: HostedAIUsage
    private var updatesTask: Task<Void, Never>?
    private var hasStarted = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: DefaultsKey.hostedAIUsage),
           let decoded = try? JSONDecoder().decode(HostedAIUsage.self, from: data) {
            self.usage = decoded
        } else {
            self.usage = HostedAIUsage()
        }

        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                guard !Task.isCancelled else { return }
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
                await self?.refreshEntitlements()
            }
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    var remainingFreeHostedImprovements: Int {
        usage.remaining(limit: Self.freeHostedAILimit, on: Date())
    }

    var canUseHostedAI: Bool {
        isPro || remainingFreeHostedImprovements > 0
    }

    var proStatusText: String {
        if isPro {
            return "\(planName) · \(renewalText)"
        }
        let remaining = remainingFreeHostedImprovements
        return "\(remaining) of \(Self.freeHostedAILimit) free AI improvements left today"
    }

    var planName: String {
        switch activePlan {
        case .weekly: return "Weekly plan"
        case .monthly: return "Monthly plan"
        case .annual: return "Annual plan"
        case nil: return "Pro active"
        }
    }

    var renewalText: String {
        guard let expirationDate else { return "Active" }
        let date = expirationDate.formatted(date: .abbreviated, time: .omitted)
        switch willAutoRenew {
        case true: return "Renews \(date)"
        case false: return "Expires \(date)"
        case nil: return "Active through \(date)"
        }
    }

    var planPrice: String? {
        guard let plan = activePlan, let product = products.first(where: { $0.id == plan.rawValue }) else { return nil }
        let period: String
        switch plan {
        case .weekly: period = "week"
        case .monthly: period = "month"
        case .annual: period = "year"
        }
        return "\(product.displayPrice) / \(period)"
    }

    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        await refresh()
    }

    func refresh() async {
        isLoadingProducts = true
        defer { isLoadingProducts = false }

        async let loadedProducts = loadProducts()
        await refreshEntitlements()
        let loaded = await loadedProducts
        // Keep plans that already loaded if a later background refresh fails.
        if !loaded.isEmpty || products.isEmpty {
            products = loaded
        }
    }

    func purchase(_ product: Product) async {
        statusMessage = nil
        isLoading = true
        defer { isLoading = false }

        do {
            switch try await product.purchase() {
            case .success(let result):
                guard case .verified(let transaction) = result else {
                    statusMessage = "The App Store could not verify this purchase."
                    return
                }
                await transaction.finish()
                await refreshEntitlements()
            case .pending:
                statusMessage = "Your purchase is pending approval."
            case .userCancelled:
                break
            @unknown default:
                statusMessage = "The purchase could not be completed."
            }
        } catch {
            statusMessage = "The purchase could not be completed. Please try again."
        }
    }

    func restorePurchases() async {
        statusMessage = nil
        isRestoring = true
        defer { isRestoring = false }

        do {
            try await AppStore.sync()
            await refreshEntitlements()
            statusMessage = isPro ? "SchedAI Pro was restored." : "No active SchedAI Pro subscription was found."
        } catch StoreKitError.userCancelled {
            // The person closed the Apple Account sheet; nothing to report.
        } catch {
            statusMessage = "Purchases could not be restored. Please try again."
        }
    }

    func presentPaywall(_ context: PaywallContext) {
        presentedPaywall = context
    }

    func recordHostedAIUse() {
        guard !isPro else { return }
        usage.recordUse(on: Date())
        persistUsage()
        objectWillChange.send()
    }

    func clearStatusMessage() {
        statusMessage = nil
    }

    private func loadProducts() async -> [Product] {
        let requestedIDs = Set(SchedAIProduct.allCases.map(\.rawValue))

        for attempt in 1...3 {
            do {
                let loaded = try await Product.products(for: requestedIDs)
                guard !loaded.isEmpty else {
                    Self.logger.error("StoreKit returned zero subscription products on attempt \(attempt)")
                    if attempt < 3 {
                        try? await Task.sleep(nanoseconds: UInt64(attempt) * 700_000_000)
                    }
                    continue
                }

                let loadedIDs = Set(loaded.map(\.id))
                let missingIDs = requestedIDs.subtracting(loadedIDs)
                if !missingIDs.isEmpty {
                    Self.logger.error("StoreKit did not return configured products: \(missingIDs.sorted().joined(separator: ", "), privacy: .public)")
                }

                productLoadError = nil
                if statusMessage == Self.productLoadFailureMessage {
                    statusMessage = nil
                }
                return loaded.sorted { lhs, rhs in
                    let lhsDays = Self.periodLengthInDays(lhs)
                    let rhsDays = Self.periodLengthInDays(rhs)
                    if lhsDays == rhsDays { return lhs.id < rhs.id }
                    return lhsDays < rhsDays
                }
            } catch {
                Self.logger.error("StoreKit product request failed on attempt \(attempt): \(error.localizedDescription, privacy: .public)")
                if attempt < 3 {
                    try? await Task.sleep(nanoseconds: UInt64(attempt) * 700_000_000)
                }
            }
        }

        // The paywall shows this inline with a Try Again button; no pop-up alert.
        productLoadError = Self.productLoadFailureMessage
        return []
    }

    private static let productLoadFailureMessage = "Subscription options could not be loaded. Check your connection and try again."

    /// Orders plans weekly, monthly, annual regardless of price.
    private static func periodLengthInDays(_ product: Product) -> Int {
        guard let period = product.subscription?.subscriptionPeriod else { return Int.max }
        switch period.unit {
        case .day: return period.value
        case .week: return period.value * 7
        case .month: return period.value * 30
        case .year: return period.value * 365
        @unknown default: return Int.max
        }
    }

    private func refreshEntitlements() async {
        var activeJWS: String?
        var activeTransaction: Transaction?

        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            guard SchedAIProduct.isPro(transaction.productID) else { continue }
            guard !transaction.isUpgraded else { continue }
            guard transaction.revocationDate == nil else { continue }
            if let expirationDate = transaction.expirationDate, expirationDate <= Date() { continue }
            activeJWS = result.jwsRepresentation
            activeTransaction = transaction
            break
        }

        entitlementJWS = activeJWS
        isPro = activeJWS != nil
        activePlan = activeTransaction.flatMap { SchedAIProduct(rawValue: $0.productID) }
        expirationDate = activeTransaction?.expirationDate
        willAutoRenew = nil
        if isPro {
            presentedPaywall = nil
        }
        if let transaction = activeTransaction,
           let product = try? await Product.products(for: [transaction.productID]).first,
           let statuses = try? await product.subscription?.status {
            for status in statuses {
                guard case .verified(let statusTransaction) = status.transaction,
                      statusTransaction.id == transaction.id,
                      case .verified(let renewal) = status.renewalInfo,
                      activePlan?.rawValue == transaction.productID else { continue }
                willAutoRenew = renewal.willAutoRenew
                break
            }
        }
    }

    private func persistUsage() {
        guard let data = try? JSONEncoder().encode(usage) else { return }
        defaults.set(data, forKey: DefaultsKey.hostedAIUsage)
    }
}
