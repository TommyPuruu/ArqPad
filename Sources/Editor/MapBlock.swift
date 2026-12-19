import MapKit
import SwiftUI

#if os(macOS)
import MapKit

struct MapSearchPanel: View {
    let onPick: (String) -> Void
    @StateObject private var search = PlaceSearch()
    @State private var query = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mappa").font(.system(size: 15, weight: .bold))
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondaryText)
                TextField("Cerca un luogo o un indirizzo", text: $query)
                    .textFieldStyle(.plain).focused($focused)
                    .onChange(of: query) { _, q in search.update(q) }
                    .onSubmit { if let first = search.results.first { pick(first) } }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10).frame(height: 30)
            .background(Capsule().fill(Color(nsColor: .quaternarySystemFill)))
            if !search.results.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(search.results.enumerated()), id: \.offset) { _, result in
                        Button { pick(result) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "mappin.circle.fill").font(.system(size: 20)).foregroundStyle(.red)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(result.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
                                    if !result.subtitle.isEmpty {
                                        Text(result.subtitle).font(.system(size: 11)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8).frame(height: 40).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).hoverBackground(cornerRadius: 8)
                    }
                }
            } else {
                Text("Puoi anche incollare un link di Apple Mappe, Google Maps o OpenStreetMap.")
                    .font(.system(size: 11)).foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(14)
        .frame(width: 380)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { focused = true } }
    }

    private func pick(_ result: MKLocalSearchCompletion) {
        Task {
            if let link = await search.link(for: result) { onPick(link) }
        }
    }
}
#endif
