import Foundation

/// Decodes the subset of yt-dlp's `--dump-single-json` output Penguin needs.
/// Every string is treated as untrusted and sanitized before it reaches state.
enum ProbeJSON {
    static func decode(_ data: Data, fallbackURL: String) throws -> ProbeResult {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProbeDecodingError.invalidJSON
        }
        return try decode(object: object, fallbackURL: fallbackURL)
    }

    static func decode(object: [String: Any], fallbackURL: String) throws -> ProbeResult {
        let type = object["_type"] as? String
        let entries = (object["entries"] as? [[String: Any]]) ?? []
        let formats = (object["formats"] as? [[String: Any]]) ?? []
        let isCollection = type == "playlist" || (type != "video" && !entries.isEmpty && formats.isEmpty)

        let title = Sanitize.displayText((object["title"] as? String) ?? (object["playlist_title"] as? String) ?? "Untitled", maxLength: 500)
        let mediaID = Sanitize.displayText((object["id"] as? String) ?? UUID().uuidString, maxLength: 200)
        let webpageURL = (object["webpage_url"] as? String) ?? (object["original_url"] as? String) ?? fallbackURL
        let thumbnail = (object["thumbnail"] as? String) ?? bestThumbnail(object["thumbnails"] as? [[String: Any]])

        let playlistCount = int(object["playlist_count"])
        let nEntries = int(object["n_entries"])
        let entryCount = playlistCount ?? nEntries ?? (entries.isEmpty ? nil : entries.count)
        let truncated = isCollection && (entryCount ?? 0) > entries.count

        let liveState = liveState(from: object)
        let extractorKey = (object["extractor_key"] as? String) ?? (object["extractor"] as? String)
        let playbackEntries: [ProbeEntry] = entries.compactMap { entry in
            guard let entryID = entry["id"] as? String else { return nil }
            let urlString = entryURL(entry: entry, extractor: extractorKey)
            let entryTitle = (entry["title"] as? String).map { Sanitize.displayText($0, maxLength: 500) }
            return ProbeEntry(
                id: Sanitize.displayText(entryID, maxLength: 200),
                urlString: urlString,
                title: entryTitle,
                duration: double(entry["duration"]),
                thumbnailURLString: (entry["thumbnail"] as? String) ?? bestThumbnail(entry["thumbnails"] as? [[String: Any]])
            )
        }

        let mediaFormats: [MediaFormat] = formats.compactMap { format in
            guard let formatID = format["format_id"].map({ String(describing: $0) }) else { return nil }
            return MediaFormat(
                formatID: formatID,
                ext: (format["ext"] as? String) ?? "unknown",
                width: int(format["width"]),
                height: int(format["height"]),
                vcodec: nilIfNone(format["vcodec"] as? String),
                acodec: nilIfNone(format["acodec"] as? String),
                filesize: int64(format["filesize"]),
                filesizeApprox: int64(format["filesize_approx"]),
                tbr: double(format["tbr"]),
                protocolName: format["protocol"] as? String,
                formatNote: (format["format_note"] as? String).map { Sanitize.displayText($0, maxLength: 200) }
            )
        }

        let playlistID = (object["playlist_id"] as? String).map { Sanitize.displayText($0, maxLength: 200) }
        let hasPlaylistContainer = !isCollection && (playlistID != nil || (object["playlist"] as? String) != nil)

        let scheduled: Date? = {
            guard liveState == .upcoming else { return nil }
            let timestamp = double(object["release_timestamp"]) ?? double(object["timestamp"])
            return timestamp.map { Date(timeIntervalSince1970: $0) }
        }()

        return ProbeResult(
            title: title,
            mediaID: mediaID,
            extractor: (object["extractor_key"] as? String) ?? (object["extractor"] as? String),
            uploader: (object["uploader"] as? String).map { Sanitize.displayText($0, maxLength: 300) },
            webpageURLString: webpageURL,
            duration: double(object["duration"]),
            thumbnailURLString: thumbnail,
            liveState: liveState,
            availability: object["availability"] as? String,
            ageLimit: int(object["age_limit"]),
            formats: mediaFormats,
            isCollection: isCollection,
            entryCount: entryCount,
            entriesTruncated: truncated,
            entries: playbackEntries,
            playlistID: playlistID,
            playlistCount: playlistCount,
            hasPlaylistContainer: hasPlaylistContainer,
            scheduledStartTime: scheduled
        )
    }

    private static func liveState(from object: [String: Any]) -> LiveState {
        switch (object["live_status"] as? String)?.lowercased() {
        case "is_live": return .live
        case "is_upcoming": return .upcoming
        case "post_live": return .postLive
        case "was_live": return .wasLive
        case "not_live": return .notLive
        default: break
        }
        if let isLive = object["is_live"] as? Bool, isLive { return .live }
        if let isUpcoming = object["is_upcoming"] as? Bool, isUpcoming { return .upcoming }
        if let wasLive = object["was_live"] as? Bool, wasLive { return .wasLive }
        return .unknown
    }

    /// Flat-playlist entries sometimes carry only an ID. Resolve a usable watch
    /// URL where the extractor is known; never guess for unknown sites.
    private static func entryURL(entry: [String: Any], extractor: String?) -> String? {
        if let webpage = entry["webpage_url"] as? String, webpage.hasPrefix("http") {
            return webpage
        }
        if let url = entry["url"] as? String, url.hasPrefix("http") {
            return url
        }
        guard let id = entry["id"] as? String, !id.isEmpty,
              id.rangeOfCharacter(from: CharacterSet(charactersIn: "/ ")) == nil else { return nil }
        let key = ((entry["ie_key"] as? String) ?? extractor ?? "").lowercased()
        if key.contains("youtube") {
            return "https://www.youtube.com/watch?v=\(id)"
        }
        if key.contains("vimeo") {
            return "https://vimeo.com/\(id)"
        }
        return nil
    }

    private static func bestThumbnail(_ thumbnails: [[String: Any]]?) -> String? {        guard let thumbnails, !thumbnails.isEmpty else { return nil }
        let sorted = thumbnails.sorted { lhs, rhs in
            let l = (int(lhs["width"]) ?? 0) * (int(lhs["height"]) ?? 0)
            let r = (int(rhs["width"]) ?? 0) * (int(rhs["height"]) ?? 0)
            return l < r
        }
        return sorted.last?["url"] as? String
    }

    private static func nilIfNone(_ value: String?) -> String? {
        guard let value, value != "none", !value.isEmpty else { return nil }
        return value
    }

    private static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    private static func int64(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber { return number.int64Value }
        if let string = value as? String { return Int64(string) }
        return nil
    }

    private static func double(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }
}

enum ProbeDecodingError: Error, Sendable {
    case invalidJSON
}
