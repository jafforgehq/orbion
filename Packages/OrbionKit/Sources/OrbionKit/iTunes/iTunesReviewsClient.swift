//
//  iTunesReviewsClient.swift
//  Orbion
//
//  Public iTunes RSS reviews feed:
//    https://itunes.apple.com/{cc}/rss/customerreviews/page={n}/id={id}/sortby=mostrecent/json
//

import Foundation

public struct FetchedReview: Sendable, Hashable {
    public let sourceReviewId: String
    public let title: String?
    public let body: String
    public let rating: Int
    public let authorName: String?
    public let appVersion: String?
    public let submittedAt: Date
}

public actor iTunesReviewsClient {
    public static let shared = iTunesReviewsClient()

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Fetch up to `pageCount * 50` most-recent reviews for an app in a country.
    /// Apple caps page count at 10 per feed.
    public func fetchRecent(
        appStoreId: String,
        country: String = "us",
        pageCount: Int = 10
    ) async throws -> [FetchedReview] {
        var all: [FetchedReview] = []
        var seenIds = Set<String>()
        let pages = max(1, min(pageCount, 10))

        for page in 1...pages {
            let urlString = "https://itunes.apple.com/\(country.lowercased())/rss/customerreviews/page=\(page)/id=\(appStoreId)/sortby=mostrecent/json"
            guard let url = URL(string: urlString) else { continue }

            var request = URLRequest(url: url)
            request.setValue(ItunesUserAgent.value, forHTTPHeaderField: "User-Agent")
            request.cachePolicy = .reloadIgnoringLocalCacheData

            let (data, response): (Data, URLResponse)
            do {
                (data, response) = try await AppleRequestRetry.data(for: request, session: session)
            } catch {
                throw ItunesError.network(underlying: error)
            }
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                if http.statusCode == 403 || http.statusCode == 404 { break }
                throw ItunesError.http(status: http.statusCode, message: HTTPURLResponse.localizedString(forStatusCode: http.statusCode))
            }

            let parsed = decodePage(data)
            guard !parsed.isEmpty else { break }
            for review in parsed where !seenIds.contains(review.sourceReviewId) {
                all.append(review)
                seenIds.insert(review.sourceReviewId)
            }
        }
        return all
    }

    // MARK: - Decoding the RSS JSON

    private func decodePage(_ data: Data) -> [FetchedReview] {
        guard
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let feed = json["feed"] as? [String: Any]
        else { return [] }

        // The first entry of `feed.entry` is the app metadata, not a review.
        // The remaining entries are reviews.
        let entries = (feed["entry"] as? [[String: Any]]) ?? []
        var out: [FetchedReview] = []
        for entry in entries {
            guard let review = parseReview(entry) else { continue }
            out.append(review)
        }
        return out
    }

    private func parseReview(_ entry: [String: Any]) -> FetchedReview? {
        // Reviews carry `author`, `im:rating`, `content`. App metadata entries
        // carry `im:image`, `im:price`, `category` etc. - skip those.
        guard
            let id = label(entry["id"]),
            let ratingString = label(entry["im:rating"]),
            let rating = Int(ratingString),
            let body = label(entry["content"])
        else { return nil }
        let title = label(entry["title"])
        let version = label(entry["im:version"])
        let updated = label(entry["updated"]).flatMap(Self.parseISODate)
        let authorName = (entry["author"] as? [String: Any])
            .flatMap { label($0["name"]) }

        return FetchedReview(
            sourceReviewId: id,
            title: title,
            body: body,
            rating: rating,
            authorName: authorName,
            appVersion: version,
            submittedAt: updated ?? .now
        )
    }

    /// Reviews use the `{ "label": "value" }` pattern almost everywhere.
    private func label(_ raw: Any?) -> String? {
        if let s = raw as? String { return s }
        if let dict = raw as? [String: Any], let v = dict["label"] as? String { return v }
        return nil
    }

    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static func parseISODate(_ string: String) -> Date? {
        if let d = isoFormatter.date(from: string) { return d }
        let plainFormatter = ISO8601DateFormatter()
        return plainFormatter.date(from: string)
    }
}
