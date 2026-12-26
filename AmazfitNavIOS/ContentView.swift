import SwiftUI

struct ContentView: View {
    @StateObject private var engine = NavEngine()
    @State private var query = ""
    @State private var suggestions: [PlaceSuggestion] = []
    @State private var mode: VehicleMode = .motorcycle
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .top) {
            NavMapView(
                route: engine.route?.geometry ?? [],
                destination: engine.destinationCoordinate,
                navigating: engine.navigating
            )
            .ignoresSafeArea()

            VStack(spacing: 10) {
                if engine.navigating {
                    instructionCard
                } else {
                    searchCard
                }
                Spacer()
                bottomBar
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
    }

    private var searchCard: some View {
        VStack(spacing: 10) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Cari tujuan…", text: $query)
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
                if !query.isEmpty {
                    Button {
                        query = ""
                        suggestions = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))

            Picker("Kendaraan", selection: $mode) {
                ForEach(VehicleMode.allCases) { m in
                    Text(m.label).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))

            if !suggestions.isEmpty {
                VStack(spacing: 0) {
                    ForEach(suggestions) { s in
                        Button {
                            suggestions = []
                            query = s.name
                            Task { await engine.startNavigation(to: s, mode: mode) }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "mappin.circle.fill")
                                    .foregroundStyle(.red)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.name)
                                        .foregroundStyle(.primary)
                                        .multilineTextAlignment(.leading)
                                    if !s.subtitle.isEmpty {
                                        Text(s.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .multilineTextAlignment(.leading)
                                    }
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                        }
                        if s.id != suggestions.last?.id {
                            Divider().padding(.leading, 44)
                        }
                    }
                }
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private var instructionCard: some View {
        HStack(spacing: 14) {
            Image(systemName: maneuverSymbol)
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 2) {
                Text(formatDistance(engine.distanceToTurn))
                    .font(.title2).bold()
                    .foregroundStyle(.white)
                Text(engine.instruction)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(2)
            }
            Spacer()
        }
        .padding(16)
        .background(Color(red: 0.05, green: 0.35, blue: 0.25), in: RoundedRectangle(cornerRadius: 16))
        .shadow(radius: 6, y: 2)
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(engine.watchConnected ? Color.green : Color.gray)
                    .frame(width: 9, height: 9)
                Text(engine.watchConnected ? "Jam terhubung" : "Menunggu jam")
                    .font(.caption)
                Spacer()
                Text("\(engine.speedKmh) km/j")
                    .font(.caption).bold()
            }

            if engine.navigating {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(formatDuration(engine.etaSeconds))
                            .font(.headline)
                            .foregroundStyle(.green)
                        Text("\(formatDistance(engine.remainingDistance)) • ke \(engine.destinationName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button(role: .destructive) {
                        engine.stopNavigation()
                    } label: {
                        Text("Berhenti")
                            .font(.headline)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }
            } else {
                HStack {
                    Text(engine.statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                }
            }

            if !engine.diagText.isEmpty {
                Text(engine.diagText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .shadow(radius: 6, y: 2)
    }

    private var maneuverSymbol: String {
        let text = engine.instruction.lowercased()
        if text.contains("tiba") { return "flag.fill" }
        if text.contains("putar balik") { return "arrow.uturn.left" }
        if text.contains("bundaran") { return "arrow.triangle.2.circlepath" }
        if text.contains("kiri") { return "arrow.turn.up.left" }
        if text.contains("kanan") { return "arrow.turn.up.right" }
        return "arrow.up"
    }

    private func formatDistance(_ meters: Int) -> String {
        if meters >= 1000 {
            return String(format: "%.1f km", Double(meters) / 1000)
        }
        return "\(meters) m"
    }

    private func formatDuration(_ seconds: Int) -> String {
        let minutes = seconds / 60
        if minutes >= 60 {
            return "\(minutes / 60) j \(minutes % 60) mnt"
        }
        return "\(max(minutes, 1)) mnt"
    }
}
