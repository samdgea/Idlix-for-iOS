import SwiftUI

public struct MovieCardView: View {
    public let title: String
    public let posterUrl: String?
    public let rating: String?
    public let year: String?
    public let width: CGFloat
    #if os(macOS)
    @State private var isHovered = false
    #endif

    public init(
        title: String,
        posterUrl: String?,
        rating: String? = nil,
        year: String? = nil,
        width: CGFloat = 120
    ) {
        self.title = title
        self.posterUrl = posterUrl
        self.rating = rating
        self.year = year
        self.width = width
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                CachedAsyncImage(url: posterUrl) { image in
                    image
                        .resizable()
                        .aspectRatio(2/3, contentMode: .fill)
                } placeholder: {
                    Rectangle()
                        .fill(Color(white: 0.15))
                        .aspectRatio(2/3, contentMode: .fill)
                }
                .frame(width: width, height: width * 1.5)
                .cornerRadius(8)
                .clipped()

                // Rating Badge
                if let rating = rating, !rating.isEmpty {
                    HStack(spacing: 2) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9))
                            .foregroundColor(.yellow)
                        Text(rating)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.75)))
                    .padding(4)
                }
            }
            #if os(macOS)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isHovered ? Color.yellow.opacity(0.85) : Color.clear, lineWidth: 1.5)
            )
            .scaleEffect(isHovered ? 1.03 : 1.0)
            .animation(.easeOut(duration: 0.15), value: isHovered)
            #endif

            Text(title)
                .font(.caption.weight(.medium))
                .foregroundColor(.white)
                .lineLimit(1)
                .frame(width: width, alignment: .leading)

            if let year = year, !year.isEmpty {
                Text(year)
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.6))
                    .frame(width: width, alignment: .leading)
            }
        }
        #if os(macOS)
        .onHover { hovering in
            isHovered = hovering
        }
        #endif
    }
}
