import SwiftUI

struct ContentView: View {
    @State private var output = "Tap to test"

    var body: some View {
        VStack {
            Button("Look up Spiridon II") {
                Task {
                    do { output = try await GFWClient().searchVessel(imo: "7311329") }
                    catch { output = "Error: \(error.localizedDescription)" }
                }
            }
            ScrollView { Text(output).font(.caption.monospaced()).textSelection(.enabled) }
        }
        .padding()
    }
}
