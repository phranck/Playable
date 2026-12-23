extension Task where Success == Void, Failure == Never {
    /**
     Waits for the end of the task and cancels it when it takes too long.
     - Parameter limit: Longest time to wait, provided that the task reacts to its cancellation.
     */
    func finish(within limit: Duration) async {
        let alarm = Task {
            if (try? await Task<Never, Never>.sleep(for: limit)) != nil { cancel() }
        }
        await value
        alarm.cancel()
    }
}
