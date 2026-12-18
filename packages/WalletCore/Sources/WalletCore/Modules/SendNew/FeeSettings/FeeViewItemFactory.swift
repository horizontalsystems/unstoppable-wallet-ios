import Foundation

class FeeViewItemFactory {
    static let stepDepth = 2
    private let scale: FeePriceScale

    init(scale: FeePriceScale) {
        self.scale = scale
    }
}

extension FeeViewItemFactory {
    func decimalValue(value: Int) -> Decimal {
        Decimal(value) / Decimal(scale.scaleValue)
    }

    func intValue(value: Decimal) -> Int? {
        let scaled = value * Decimal(scale.scaleValue)
        guard !scaled.isNaN, scaled >= 0, scaled <= Decimal(Int.max) else { return nil }
        let result = NSDecimalNumber(decimal: scaled).intValue
        return Decimal(result) == scaled ? result : nil
    }

    func updated(value: Decimal, percent: Decimal, direction: StepChangeButtonsViewDirection) -> Decimal {
        let diff = value * percent / 100
        let result: Decimal

        switch direction {
        case .down: result = max(value - diff, 0)
        case .up: result = value + diff
        }

        return result.rounded(decimal: scale.scaleDecimals)
    }
}
