import Foundation

struct Access: Codable, Hashable {
    var needsPass: Bool
    var active: Bool
    var ends: String

    enum CodingKeys: String, CodingKey {
        case needsPass = "required"
        case active
        case ends
    }
}

struct Movie: Codable, Identifiable, Hashable {
    let id: Int
    let title: String
    let year: Int
    let rating: Double
    let minutes: Int
    let genres: String
    let desc: String
    let vj: String
    let views: Int
    let added: String
    let series: String
    let seriesKey: String
    let season: Int
    let episode: Int
    let ext: String
    let playable: Bool
    let available: Bool
    let hasPoster: Bool
    let realPoster: Bool
    let hasWide: Bool

    /// Formats the iPhone's own player (AVPlayer) handles.
    static let nativeExts: Set<String> = ["mp4", "m4v", "mov"]
    /// Every format the app can play: the others go through the built-in VLC player.
    static let allExts: [String] = ["mp4", "m4v", "mov", "mkv", "avi", "wmv", "flv", "webm", "mpg", "mpeg", "ts", "m2ts", "3gp"]

    /// The app plays everything now (VLC handles MKV, AVI, WMV...), whatever the PC says.
    var canPlay: Bool {
        return playable || Movie.allExts.contains(ext.lowercased().replacingOccurrences(of: ".", with: ""))
    }

    var needsVLC: Bool {
        return !Movie.nativeExts.contains(ext.lowercased().replacingOccurrences(of: ".", with: ""))
    }

    private static let dateParser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f
    }()

    var addedDate: Date? {
        if added.isEmpty { return nil }
        return Movie.dateParser.date(from: added)
    }

    var genreList: [String] {
        let parts = genres.split(separator: ",")
        var out: [String] = []
        for p in parts {
            let g = p.trimmingCharacters(in: .whitespaces)
            if !g.isEmpty { out.append(g) }
        }
        return out
    }

    /// 119 minutes -> "1h 59m"
    var durationText: String {
        if minutes <= 0 { return "" }
        let h = minutes / 60
        let m = minutes % 60
        if h == 0 { return "\(m)m" }
        if m == 0 { return "\(h)h" }
        return "\(h)h \(m)m"
    }
}

/// One card on a shelf: a movie, or all episodes of one series.
struct Card: Identifiable, Hashable {
    let id: String
    let title: String
    let movie: Movie          // the movie itself, or the newest episode of the series
    let episodes: [Movie]     // empty for a normal movie, otherwise in watching order

    var isSeries: Bool { return !episodes.isEmpty }

    var vj: String {
        if isSeries {
            for e in episodes where !e.vj.isEmpty { return e.vj }
            return ""
        }
        return movie.vj
    }

    var rating: Double {
        if isSeries {
            var best = 0.0
            for e in episodes where e.rating > best { best = e.rating }
            return best
        }
        return movie.rating
    }

    var year: Int {
        if isSeries {
            var first = 0
            for e in episodes where e.year > 0 && (first == 0 || e.year < first) { first = e.year }
            return first
        }
        return movie.year
    }

    var views: Int {
        if isSeries {
            var total = 0
            for e in episodes { total += e.views }
            return total
        }
        return movie.views
    }

    var genres: String { return movie.genres }

    var desc: String {
        if isSeries {
            for e in episodes where !e.desc.isEmpty { return e.desc }
        }
        return movie.desc
    }

    var seasons: [Int] {
        var set = Set<Int>()
        for e in episodes { set.insert(e.season) }
        return set.sorted()
    }

    var allIds: [Int] {
        if isSeries { return episodes.map { $0.id } }
        return [movie.id]
    }

    /// The movie whose poster stands for this card.
    var art: Movie {
        if !isSeries { return movie }
        for e in episodes where e.realPoster { return e }
        for e in episodes where e.hasPoster { return e }
        return movie
    }

    /// The movie whose wide banner picture stands for this card (nil when there is none).
    var wideArt: Movie? {
        if !isSeries { return movie.hasWide ? movie : nil }
        for e in episodes where e.hasWide { return e }
        return nil
    }

    var newEpisodes: Int {
        let cutoff = Date().addingTimeInterval(-7 * 24 * 3600)
        var n = 0
        for e in episodes {
            if let d = e.addedDate, d > cutoff { n += 1 }
        }
        return n
    }

    /// "2 seasons · 20 ep" or the year
    var subtitle: String {
        if isSeries {
            let s = max(1, seasons.count)
            let word = s == 1 ? "season" : "seasons"
            return "\(s) \(word) · \(episodes.count) ep"
        }
        if movie.year > 0 { return String(movie.year) }
        return ""
    }
}

struct Shelf: Identifiable {
    let id: String
    let title: String
    let cards: [Card]
}

// MARK: - answers of the PC

struct LoginResponse: Codable {
    let token: String
    let userId: Int
    let username: String
    let name: String
    let admin: Bool
    let access: Access
}

struct LibraryResponse: Codable {
    let movies: [Movie]
    let list: [Int]
    let progress: [String: Int]
    let nonTranslated: String
    let access: Access
    let name: String
    let admin: Bool
}

struct Plan: Codable, Identifiable, Hashable {
    let name: String
    let caption: String
    let hours: Int
    let price: Int
    let best: Bool

    var id: String { return name }
}

struct PlansResponse: Codable {
    let plans: [Plan]
    let payTo: String
    let phone: String
    let waiting: Bool
    let access: Access
}

struct PayResponse: Codable {
    let ok: Bool
    let reference: String
    let amount: Int
    let payTo: String
}
