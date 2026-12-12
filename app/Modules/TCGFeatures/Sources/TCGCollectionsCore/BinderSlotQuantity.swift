package struct BinderSlotQuantity {
    package let maximum: Int

    package init(maximum: Int) { self.maximum = maximum }

    package func clamped(_ quantity: Int) -> Int {
        max(1, min(maximum, quantity))
    }

    package func permits(_ quantity: Int) -> Bool {
        quantity > 0 && quantity <= maximum
    }
}
