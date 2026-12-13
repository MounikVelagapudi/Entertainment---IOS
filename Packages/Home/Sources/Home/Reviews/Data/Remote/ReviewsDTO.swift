// DATA › Remote: JSON exactly as TMDB sends it. Never leaves the Data layer; `ReviewsDataMapper` converts it.

// JSON shapes ≈ `ReviewsDTO.kt`. All optional, like Android's `= null` defaults.
struct ReviewsDTO: Codable, Sendable, Equatable {
    var id: Int?
    var page: Int?
    var results: [ReviewResultDTO?]?
    var totalPages: Int?
    var totalResults: Int?

    enum CodingKeys: String, CodingKey {
        case id, page, results
        case totalPages = "total_pages"
        case totalResults = "total_results"
    }
}

struct ReviewResultDTO: Codable, Sendable, Equatable {
    var author: String?
    var authorDetails: AuthorDetailsDTO?
    var content: String?
    var createdAt: String?
    var id: String?
    var updatedAt: String?
    var url: String?

    enum CodingKeys: String, CodingKey {
        case author, content, id, url
        case authorDetails = "author_details"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

struct AuthorDetailsDTO: Codable, Sendable, Equatable {
    var name: String?
    var username: String?
    var avatarPath: String?
    var rating: Double?

    enum CodingKeys: String, CodingKey {
        case name, username, rating
        case avatarPath = "avatar_path"
    }
}
