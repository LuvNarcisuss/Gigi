import AVKit
import SwiftUI

// These four Gigi Studio films are distributed with the app for public viewing.
struct StudioFilm: Identifiable, Hashable {
    let id: String
    let title: String
    let style: String
    let resource: String
    let duration: Double

    static let films = [
        StudioFilm(id: "43000000-0000-4000-8000-000000000001", title: "Footwork Exchange", style: "Hip-Hop", resource: "footwork", duration: 7.05),
        StudioFilm(id: "43000000-0000-4000-8000-000000000002", title: "Studio Duet", style: "Contemporary", resource: "studio", duration: 28.00),
        StudioFilm(id: "43000000-0000-4000-8000-000000000003", title: "Neon Floorwork", style: "Contemporary", resource: "neon", duration: 14.64),
        StudioFilm(id: "43000000-0000-4000-8000-000000000004", title: "Cypher Session", style: "Hip-Hop", resource: "cypher", duration: 8.09)
    ]
}

struct StudioLibrary: View {
    let enterCommunity: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                ForEach(StudioFilm.films) { film in
                    NavigationLink {
                        StudioFilmDetail(film: film, enterCommunity: enterCommunity)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Color.clear.aspectRatio(16.0 / 9, contentMode: .fit)
                                .overlay { Artwork(film.resource + "Poster") }
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                .overlay(alignment: .bottomTrailing) {
                                    Text(clipTime(film.duration)).font(.caption.monospacedDigit())
                                        .padding(5).background(.black.opacity(0.75), in: Capsule()).padding(8)
                                }
                            Text(film.title).font(.headline)
                            Text(film.style).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.accessibilityIdentifier("studio." + film.resource)
                }
            }.padding(16)
        }
        .navigationTitle("Gigi Studio").buttonStyle(.plain)
        .toolbar(.visible, for: .navigationBar)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Back") { dismiss() }.accessibilityIdentifier("studio.close")
            }
        }
    }
}

private struct StudioFilmDetail: View {
    let film: StudioFilm
    let enterCommunity: (String) -> Void
    @State private var signingIn = false
    @EnvironmentObject private var app: GigiStore
    @State private var player: AVPlayer?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let player, let item = player.currentItem {
                    VideoPlayer(player: player).aspectRatio(16.0 / 9, contentMode: .fit)
                        .accessibilityLabel(film.title)
                        .onReceive(item.publisher(for: \.status).removeDuplicates()) { status in
                            if status == .failed { app.fail("This film could not be played.") }
                        }
                }
                Text(film.title).font(.largeTitle.bold())
                Text(film.style + " · Gigi Studio").foregroundStyle(.secondary)
                PrimaryButton("Sign in to join the discussion") { player?.pause(); signingIn = true }
            }.padding(16)
        }
        .navigationTitle("Clip").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $signingIn) {
            AccountEntry(enterCommunity: { enterCommunity(film.id) }, close: { signingIn = false })
        }
        .onAppear {
            guard let url = Bundle.main.url(forResource: film.resource, withExtension: "mp4") else {
                app.fail("This film could not be opened.")
                return
            }
            player = AVPlayer(url: url)
        }
        .onDisappear { player?.pause(); player = nil }
    }
}
