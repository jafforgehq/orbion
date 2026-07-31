import Foundation

public struct AppleChartFeed: Sendable {
    public init(
        country: String,
        kind: AppleChartKind,
        sourceURL: URL,
        updatedAt: Date?,
        entries: [Entry],
        raw: Data
    ) {
        self.country = country
        self.kind = kind
        self.sourceURL = sourceURL
        self.updatedAt = updatedAt
        self.entries = entries
        self.raw = raw
    }

    public struct Entry: Sendable, Hashable {
        public let appStoreId: String
        public let position: Int
        public let name: String
        public let developerName: String?
        public let artworkURL: URL?
        public let appStoreURL: URL?
        public let releaseDate: Date?
    }

    public let country: String
    public let kind: AppleChartKind
    public let sourceURL: URL
    public let updatedAt: Date?
    public let entries: [Entry]
    public let raw: Data
}

public enum AppleChartsError: Error, LocalizedError {
    case unsupportedCountry(String)
    case http(Int)
    case decoding(Error)
    case network(Error)

    public var errorDescription: String? {
        switch self {
        case .unsupportedCountry(let country):
            "Apple Charts are not configured for storefront \(country.uppercased())."
        case .http(let status):
            "Apple Marketing Tools returned HTTP \(status)."
        case .decoding(let error):
            "Could not read the Apple chart response: \(error.localizedDescription)"
        case .network(let error):
            "Could not reach Apple Marketing Tools: \(error.localizedDescription)"
        }
    }
}

public actor AppleChartsClient {
    public static let shared = AppleChartsClient()

    private let session: URLSession
    private let baseURL = URL(string: "https://rss.marketingtools.apple.com/api/v2")!

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetch(country: String, kind: AppleChartKind, limit: Int = 50) async throws -> AppleChartFeed {
        let country = country.lowercased()
        guard country.utf8.count == 2,
              country.utf8.allSatisfy({ (97...122).contains($0) }) else {
            throw AppleChartsError.unsupportedCountry(country)
        }
        let safeLimit = [10, 25, 50].contains(limit) ? limit : 50
        let url = baseURL
            .appendingPathComponent(country)
            .appendingPathComponent("apps")
            .appendingPathComponent(kind.rawValue)
            .appendingPathComponent(String(safeLimit))
            .appendingPathComponent("apps.json")

        var request = URLRequest(url: url)
        request.setValue("Orbion/0.1 (+https://orbion.app)", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await AppleRequestRetry.data(for: request, session: session)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw AppleChartsError.network(error)
        }

        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw AppleChartsError.http(http.statusCode)
        }

        do {
            let decoded = try JSONDecoder().decode(Response.self, from: data)
            let entries = decoded.feed.results.enumerated().map { index, item in
                AppleChartFeed.Entry(
                    appStoreId: item.id,
                    position: index + 1,
                    name: item.name,
                    developerName: item.artistName,
                    artworkURL: item.artworkUrl100.flatMap(URL.init(string:)),
                    appStoreURL: item.url.flatMap(URL.init(string:)),
                    releaseDate: item.releaseDate.flatMap(Self.releaseDateFormatter.date(from:))
                )
            }
            return AppleChartFeed(
                country: country,
                kind: kind,
                sourceURL: url,
                updatedAt: Self.feedDateFormatter.date(from: decoded.feed.updated),
                entries: entries,
                raw: data
            )
        } catch {
            throw AppleChartsError.decoding(error)
        }
    }

    private struct Response: Decodable {
        let feed: Feed
    }

    private struct Feed: Decodable {
        let updated: String
        let results: [Result]
    }

    private struct Result: Decodable {
        let artistName: String?
        let id: String
        let name: String
        let releaseDate: String?
        let artworkUrl100: String?
        let url: String?
    }

    private nonisolated static let feedDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return formatter
    }()

    private nonisolated static let releaseDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}
