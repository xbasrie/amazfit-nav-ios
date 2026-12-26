import SwiftUI

struct ContentView: View {
    @StateObject private var engine = NavEngine()
    @State private var query = ""
    @State private var suggestions: [PlaceSuggestion] = []
    @State private var mode: VehicleMode = .motorcycle
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    Circle()
                        .fill(engine.watchConnected ? Color.green : Color.gray)
                        .frame(width: 10, height: 10)
                    Text(engine.watchConnected ? "Jam terhubung" : "Menunggu jam (buka app Amazfit Nav di jam)")
                        .font(.footnote)
                    Spacer()
                    Text("\(engine.speedKmh) km/j").font(.footnote).bold()
                }

                if engine.navigating {
                    VStack(spacing: 4) {
                        Text(engine.instruction).font(.title3).bold()
                        Text("\(engine.distanceToTurn) m • sisa \(formatDistance(engine.remainingDistance)) ke \(engine.destinationName)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Button(role: .destructive) {
                        engine.stopNavigation()
                    } label: {
                        Text("Berhenti").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Picker("Kendaraan", selection: $mode) {
                        ForEach(VehicleMode.allCases) { m in
                            Text(m.label).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)

                    TextField("Cari tujuan…", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .onChange(of: query) { newValue in
                            searchTask?.cancel()
                            guard newValue.count >= 3 else { suggestions = []; return }
                            searchTask = Task {
                                try? await Task.sleep(nanoseconds: 400_000_000)
                                guard !Task.isCancelled else { return }
                                suggestions = await Router.search(query: newValue, bias: engine.location)
                            }
                        }

                    List(suggestions) { s in
                        Button {
                            Task { await engine.startNavigation(to: s, mode: mode) }
                        } label: {
                            VStack(alignment: .leading) {
                                Text(s.name).foregroundStyle(.primary)
                                if !s.subtitle.isEmpty {
                                    Text(s.subtitle).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }

                if let img = engine.mapPreview {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 320)
                        .cornerRadius(12)
                }

                if !engine.diagText.isEmpty {
                    Text(engine.diagText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(engine.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("Amazfit Nav")
        }
    }

    private func formatDistance(_ meters: Int) -> String {
        if meters >= 1000 {
            return String(format: "%.1f km", Double(meters) / 1000)
        }
        return "\(meters) m"
    }
}
