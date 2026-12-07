import SwiftUI

struct ContentView: View {
    @State private var selection = DemoVersion.installed
    @State private var result: [String]?

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("App version")) {
                    HStack {
                        Text("Installed")
                        Spacer()
                        Text(DemoFeatures.installedVersion).foregroundStyle(.secondary)
                    }
                    Picker("Test version", selection: $selection) {
                        ForEach(DemoVersion.allCases, id: \.self) { Text($0.rawValue) }
                    }
                }
                Section(header: Text("Availability")) {
                    Text("Feature A · 2.0.0 and later")
                    Text("Feature B · 2.0.0 up to 3.0.0 (exclusive)")
                    Button("Run both features") { result = DemoFeatures.run(as: selection) }
                }
                if let result {
                    Section(header: Text("Executed")) {
                        if result.isEmpty { Text("Neither feature ran") }
                        ForEach(result, id: \.self) { Text($0) }
                    }
                }
            }
            .navigationTitle("AppVersionKit")
            .onChange(of: selection) { _ in result = nil }
        }
        .navigationViewStyle(.stack)
    }
}
