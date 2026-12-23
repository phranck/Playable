/// Runs the calls for one kind of card strictly one after another. ActivityKit alone does not keep their order.
@MainActor final class CardQueue {
    /// Latest call. The next one waits for it.
    private var pending: Task<Void, Never>?

    /**
     Appends a call and returns at once.
     - Parameter operation: Starts after all earlier calls have finished.
     */
    func add(_ operation: @escaping @MainActor () async -> Void) {
        let previous = pending
        pending = Task {
            await previous?.value
            await operation()
        }
    }

    /// Waits for every call added so far.
    func finish() async {
        await pending?.value
    }
}
