import SwiftData
import SwiftUI

@main
struct JarvisApp: App {
    var body: some Scene {
        WindowGroup { RootView() }
            .modelContainer(for: [MemoryItem.self, ExpenseEntry.self])
    }
}
