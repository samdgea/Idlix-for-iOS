import SwiftUI
import Combine

@MainActor
public final class SearchViewModel: ObservableObject {
    @Published public var query: String = ""
    @Published public var results: [SearchResultItem] = []
    @Published public var isLoading: Bool = false

    private var searchTask: Task<Void, Never>?
    private let repository = IdlixRepository.shared

    public init() {}

    public func onQueryChanged(_ newQuery: String) {
        searchTask?.cancel()
        let trimmed = newQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmed.isEmpty else {
            results = []
            isLoading = false
            return
        }

        searchTask = Task {
            try? await Task.sleep(nanoseconds: 300_000_000) // 300ms debounce
            if Task.isCancelled { return }

            await MainActor.run { self.isLoading = true }
            let searchResults = await repository.search(query: trimmed)
            if !Task.isCancelled {
                await MainActor.run {
                    self.results = searchResults
                    self.isLoading = false
                }
            }
        }
    }
}
