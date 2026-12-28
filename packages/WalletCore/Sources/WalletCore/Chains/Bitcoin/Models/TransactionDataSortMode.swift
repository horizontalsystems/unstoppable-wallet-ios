/// The order of a transaction's inputs and outputs. The raw values are stored.
public enum TransactionDataSortMode: String, CaseIterable, Identifiable {
    case shuffle
    case bip69

    public var id: Self {
        self
    }
}
