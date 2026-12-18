import Foundation
import SwiftUI

/// The movie list of the PC, arranged like the shelves of CineVault on the PC.
@MainActor
final class Library: ObservableObject {
    @Published var cards: [Card] = []
    @Published var shelves: [Shelf] = []
    @Published var hero: [Card] = []
    @Published var genres: [String] = []
    @Published var vjs: [String] = []
    @Published var list: Set<Int> = []
    @Published var progress: [Int: Int] = [:]
    @Published var access = Access(needsPass: false, active: true, ends: "")
    @Published var loaded = false
    @Published var error: String?
    @Published var nonTranslatedName = "Non-translated"
    @Published var offline = false          // the PC could not be reached: only movies saved on the iPhone are shown
    @Published var allMovies: [Movie] = []

    func clear() {
        cards = []
        shelves = []
        hero = []
        genres = []
        vjs = []
        list = []
        progress = [:]
        loaded = false
        error = nil
        offline = false
        allMovies = []
    }

    func load(_ session: Session) async {
        if !session.signedIn { return }
        do {
            let data = try await session.send("/api/library", method: "GET", body: nil, expireOn401: true)
            let r = try JSONDecoder().decode(LibraryResponse.self, from: data)
            try? data.write(to: LocalFiles.libraryFile, options: .atomic)
            self.offline = false
            self.error = nil
            session.sessionExpired = false
            apply(r, onlyIds: nil)
        } catch {
            if !session.signedIn { return }
            if let data = try? Data(contentsOf: LocalFiles.libraryFile),
               let r = try? JSONDecoder().decode(LibraryResponse.self, from: data) {
                self.offline = true
                self.error = nil
                apply(r, onlyIds: LocalFiles.downloadedIds())
            } else {
                self.error = error.localizedDescription
            }
        }
    }

    private func apply(_ r: LibraryResponse, onlyIds: Set<Int>?) {
        list = Set(r.list)
        var p: [Int: Int] = [:]
        for (k, v) in r.progress {
            if let id = Int(k) { p[id] = v }
        }
        if onlyIds != nil,
           let local = UserDefaults.standard.dictionary(forKey: "cv.localprogress") as? [String: Int] {
            for (k, v) in local {
                if let id = Int(k) { p[id] = v }
            }
        }
        progress = p
        access = r.access
        nonTranslatedName = r.nonTranslated
        allMovies = r.movies
        var shown = r.movies
        if let ids = onlyIds {
            shown = r.movies.filter { ids.contains($0.id) }
        }
        cards = Library.collapse(shown)
        refreshShelves()
        loaded = true
    }

    /// All episodes of one series become ONE card (like on the PC). A title with a single episode stays as it is.
    static func collapse(_ movies: [Movie]) -> [Card] {
        var groups: [String: [Movie]] = [:]
        for m in movies where !m.seriesKey.isEmpty {
            groups[m.seriesKey, default: []].append(m)
        }
        var seen = Set<String>()
        var result: [Card] = []
        for m in movies {
            if m.seriesKey.isEmpty {
                result.append(Card(id: "m" + String(m.id), title: m.title, movie: m, episodes: []))
            } else if let g = groups[m.seriesKey], g.count >= 2 {
                if seen.insert(m.seriesKey).inserted {
                    let eps = g.sorted { (a: Movie, b: Movie) -> Bool in
                        if a.season != b.season { return a.season < b.season }
                        return a.episode < b.episode
                    }
                    result.append(Card(id: "s" + m.seriesKey, title: m.series, movie: m, episodes: eps))
                }
            } else {
                result.append(Card(id: "m" + String(m.id), title: m.title, movie: m, episodes: []))
            }
        }
        return result
    }

    func isFinished(_ m: Movie, seconds: Int) -> Bool {
        if m.minutes <= 0 { return false }
        return Double(seconds) >= Double(m.minutes * 60) * 0.95
    }

    private func continueWatching() -> [Card] {
        var found: [Card] = []
        for c in cards {
            let parts: [Movie] = c.isSeries ? c.episodes : [c.movie]
            for m in parts {
                let s = progress[m.id] ?? 0
                if s >= 30 && !isFinished(m, seconds: s) {
                    found.append(c)
                    break
                }
            }
            if found.count >= 15 { break }
        }
        return found
    }

    /// Rebuilds the shelves: Continue watching, Recently added, Most watched, one per genre, one per VJ, Non-translated.
    func refreshShelves() {
        var out: [Shelf] = []
        var anyVj = false
        for c in cards where !c.vj.isEmpty {
            anyVj = true
            break
        }
        let translated: [Card] = anyVj ? cards.filter { !$0.vj.isEmpty } : cards
        let plain: [Card] = anyVj ? cards.filter { $0.vj.isEmpty } : []

        let resume = continueWatching()
        if !resume.isEmpty {
            out.append(Shelf(id: "continue", title: "Continue watching", cards: resume))
        }
        if !translated.isEmpty {
            out.append(Shelf(id: "recent", title: "Recently added", cards: Array(translated.prefix(20))))
        }
        let popular = translated.filter { $0.views > 0 }.sorted { $0.views > $1.views }
        if !popular.isEmpty {
            out.append(Shelf(id: "popular", title: "Most watched", cards: Array(popular.prefix(20))))
        }

        var genreSet = Set<String>()
        for c in translated {
            for g in c.movie.genreList { genreSet.insert(g) }
        }
        let genreNames = genreSet.sorted()
        for g in genreNames {
            let inGenre = translated.filter { $0.movie.genreList.contains(g) }
            if !inGenre.isEmpty {
                out.append(Shelf(id: "g-" + g, title: g, cards: Array(inGenre.prefix(30))))
            }
        }

        var vjSet = Set<String>()
        for c in cards where !c.vj.isEmpty {
            vjSet.insert(c.vj)
        }
        let vjNames = vjSet.sorted()
        for v in vjNames {
            let byVj = cards.filter { $0.vj == v }
            if !byVj.isEmpty {
                out.append(Shelf(id: "v-" + v, title: v, cards: Array(byVj.prefix(30))))
            }
        }
        if !plain.isEmpty {
            out.append(Shelf(id: "plain", title: nonTranslatedName, cards: Array(plain.prefix(40))))
        }

        let allGenres = Set(cards.flatMap { $0.movie.genreList })
        genres = allGenres.sorted()
        vjs = vjNames
        shelves = out

        var banner: [Card] = []
        for c in translated + plain where c.wideArt != nil {
            banner.append(c)
            if banner.count >= 8 { break }
        }
        hero = banner
    }

    // MARK: My List and resume

    func isInList(_ card: Card) -> Bool {
        for id in card.allIds where list.contains(id) {
            return true
        }
        return false
    }

    func toggleList(_ card: Card, session: Session) {
        var present: [Int] = []
        for id in card.allIds where list.contains(id) {
            present.append(id)
        }
        if present.isEmpty {
            list.insert(card.movie.id)
            session.postQuiet("/api/list", ["id": card.movie.id])
        } else {
            for id in present {
                list.remove(id)
                session.postQuiet("/api/list", ["id": id])
            }
        }
    }

    func saveProgress(movieId: Int, seconds: Int, session: Session) {
        progress[movieId] = seconds
        var local = UserDefaults.standard.dictionary(forKey: "cv.localprogress") as? [String: Int] ?? [:]
        local[String(movieId)] = seconds
        UserDefaults.standard.set(local, forKey: "cv.localprogress")
        session.postQuiet("/api/progress", ["id": movieId, "seconds": seconds])
    }
}
