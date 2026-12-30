/// Keep a result and its loading status together. While loading, the previous value
/// is what the person already sees or a saved copy, so a refresh never blanks a page.
enum LoadState<Value> {
    case idle
    case loading(previous: Value? = nil)
    case loaded(Value)
    case failed

    var value: Value? {
        switch self {
        case .loaded(let value): value
        case .loading(let previous): previous
        case .idle, .failed: nil
        }
    }

    var phase: LoadPhase {
        switch self {
        case .idle: .idle
        case .loading: .loading
        case .loaded: .loaded
        case .failed: .failed
        }
    }
}

enum LoadPhase { case idle, loading, loaded, failed }
