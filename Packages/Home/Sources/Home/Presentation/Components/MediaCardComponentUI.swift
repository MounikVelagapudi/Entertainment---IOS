import SwiftUI

/// A titled, horizontally scrolling row of movie cards ≈ `@Composable fun MediaCardComponentUI(...)`.
struct MediaCardComponentUI: View {
    let title: String
    let uiModel: MediaUIModel
    let isTappable: Bool
    let onEvent: @MainActor (MediaUiEvents) -> Void
    var onScrollToEnd: @MainActor () -> Void = {}

    var body: some View {
        let key = sectionKey(title)
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 20))
                .padding(.horizontal)
                .accessibilityAddTraits(.isHeader) // VoiceOver can jump between sections ≈ Modifier.semantics { heading() }
                .accessibilityIdentifier("section_title_\(key)") // ≈ testTag
            // **`ScrollView(.horizontal)` + `LazyHStack`** ≈ `LazyRow`: cards are only built when about to show.
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(uiModel.results) { item in
                        MediaMovieItem(result: item, isTappable: isTappable, onEvent: onEvent)
                            // The last card appearing = scrolled to the end ≈ the `derivedStateOf { lastVisibleIndex >= total - 1 }`.
                            .onAppear { if item.id == uiModel.results.last?.id { onScrollToEnd() } }
                    }
                }
                .padding(.horizontal)
            }
            .accessibilityIdentifier("media_row_\(key)")
        }
    }
}

/// One movie card ≈ `@Composable fun MediaMovieItem(...)`.
struct MediaMovieItem: View {
    let result: MediaResults
    let isTappable: Bool
    let onEvent: @MainActor (MediaUiEvents) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            PosterImage(path: result.imageUrl)
                .frame(width: 120, height: 180)
                .clipped()
            Text(result.title)
                .font(.system(size: 11))
                .foregroundStyle(.black)
                .lineLimit(1) // ≈ maxLines = 1
                .padding(.horizontal, 2)
                .padding(.top, 4)
            Text(result.releaseDate)
                .font(.system(size: 8))
                .foregroundStyle(.blue)
                .padding(.horizontal, 2)
            Spacer(minLength: 2)
            HStack {
                RatingBadge(voteAverage: result.ratings, onEvent: onEvent)
                Spacer()
                Button { onEvent(.onTapOfDisclosure(result)) } label: { InfoIcon() }
                    .buttonStyle(.plain)
                    .accessibilityLabel("About \(result.title)")
            }
            .padding(4)
        }
        .frame(width: 120, height: 250)
        .background(.white, in: RoundedRectangle(cornerRadius: 12))
        .overlay { if isTappable { RoundedRectangle(cornerRadius: 12).stroke(Color(white: 0.83), lineWidth: 1) } } // ≈ .conditional { border }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
        // ≈ `.clickable(enabled = isTappable) { onEvent(OnTapOfMovieCard(result)) }`.
        .onTapGesture { if isTappable { onEvent(.onTapOfMovieCard(result)) } }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isTappable ? .isButton : [])
        .accessibilityIdentifier("movie_card_\(sectionKey(result.title))")
    }
}

/// Poster from TMDB ≈ Coil's `AsyncImage(model = posterUrl, contentScale = Crop)`.
/// **`AsyncImage`** is built into SwiftUI: it downloads and shows an image (no Coil/Glide needed).
struct PosterImage: View {
    let path: String

    var body: some View {
        AsyncImage(url: MediaUiFormatterUtils.posterURL(path)) { phase in
            switch phase {
            case .success(let image): image.resizable().scaledToFill() // ≈ ContentScale.Crop
            case .failure: Color.gray.opacity(0.2).overlay(Image(systemName: "film").foregroundStyle(.secondary))
            default: Color.gray.opacity(0.1) // loading
            }
        }
        .accessibilityLabel("Movie Poster")
    }
}

/// Yellow-on-black score, tappable ≈ `@Composable fun RatingBadge(voteAverage, onEvent)`.
struct RatingBadge: View {
    let voteAverage: Double
    let onEvent: @MainActor (MediaUiEvents) -> Void

    var body: some View {
        Button { onEvent(.onTapOfRating(id: voteAverage)) } label: {
            Text(MediaUiFormatterUtils.rating(voteAverage))
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color(red: 0.98, green: 0.75, blue: 0.18)) // 0xFFFBC02D
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(.black, in: RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Rating \(MediaUiFormatterUtils.rating(voteAverage))")
    }
}

/// The "i" icon. Android draws it on a `Canvas`; iOS has it built in as the SF Symbol `info.circle`.
struct InfoIcon: View {
    var body: some View {
        Image(systemName: "info.circle")
            .font(.system(size: 20))
            .foregroundStyle(Color(red: 0.01, green: 0.53, blue: 0.82)) // 0xFF0288D1
    }
}

/// Contents of the info bottom sheet ≈ `@Composable fun MediaDetailBottomSheetContent(media)`.
struct MediaDetailBottomSheetContent: View {
    let media: MediaResults

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PosterImage(path: media.imageUrl)
                    .frame(maxWidth: .infinity)
                    .frame(height: 320)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                Text(media.title).font(.system(size: 18, weight: .bold)).padding(.top, 12)
                Text("\(media.releaseDate)  •  \(MediaUiFormatterUtils.rating(media.ratings))")
                    .font(.system(size: 12)).foregroundStyle(.gray).padding(.top, 4)
                let overview = media.overview?.trimmingCharacters(in: .whitespaces) ?? ""
                Text(overview.isEmpty ? "No description available." : overview) // ≈ orEmpty().ifBlank { }
                    .font(.system(size: 14)).padding(.top, 12)
            }
            .padding()
        }
    }
}

enum PreviewConstants {
    static let previewMovie = MediaResults(title: "Dune: Part Two", releaseDate: "2024-02-27", imageUrl: "/1pdfLvkbY9ohJlCjQH2CZjjYVvJ.jpg",
                                           id: 693134, ratings: 8.2, overview: "Paul Atreides unites with the Fremen.", mediaSource: .popular)
    static let previewMediaUiModel = MediaUIModel(totalResults: 2, totalPages: 1, results: [
        previewMovie,
        MediaResults(title: "Oppenheimer", releaseDate: "2023-07-19", imageUrl: "/8Gxv8gSFCU0XGDykEGv7zR1n2ua.jpg", id: 872585, ratings: 8.1, mediaSource: .popular),
    ])
}

#Preview("Row") {
    MediaCardComponentUI(title: "Trending this week", uiModel: PreviewConstants.previewMediaUiModel, isTappable: true, onEvent: { _ in })
}

#Preview("Sheet") {
    MediaDetailBottomSheetContent(media: PreviewConstants.previewMovie)
}
