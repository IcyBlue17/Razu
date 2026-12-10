import Foundation

/// Response shapes of NeteaseCloudMusicApi. Only the fields Razu reads are declared.
enum NetEaseDTO {
    struct Status: Decodable {
        var code: Int
        var message: String?
        var msg: String?
    }

    struct LoginStatus: Decodable {
        struct Payload: Decodable {
            var code: Int
            var profile: Profile?
        }

        struct Profile: Decodable {
            var userId: Int
            var nickname: String
        }

        var data: Payload
    }

    struct UserPlaylists: Decodable {
        var playlist: [Playlist]
    }

    struct Playlist: Decodable {
        struct Creator: Decodable {
            var userId: Int
        }

        var id: Int
        var name: String
        var trackCount: Int?
        var coverImgUrl: URL?
        var creator: Creator?
        var subscribed: Bool?
    }

    struct PlaylistDetail: Decodable {
        var playlist: Playlist
    }

    struct PlaylistTracks: Decodable {
        var songs: [Song]
        var privileges: [Privilege]?
    }

    struct SearchResult: Decodable {
        struct Result: Decodable {
            var songs: [Song]?
        }

        var result: Result?
    }

    struct Song: Decodable {
        struct Artist: Decodable {
            var name: String?
        }

        struct Album: Decodable {
            var name: String?
            var picUrl: URL?
        }

        var id: Int
        var name: String
        var ar: [Artist]
        var al: Album?
        /// Duration in milliseconds.
        var dt: Int?
        var privilege: Privilege?
    }

    struct Privilege: Decodable {
        var id: Int
        /// Negative when the song is taken down.
        var st: Int?
        /// Highest bitrate the account can play now; 0 when it cannot play the song.
        var pl: Int?
        var maxbr: Int?
        var maxBrLevel: String?
        var fee: Int?
    }

    struct SongURLs: Decodable {
        struct Item: Decodable {
            var id: Int
            var url: URL?
            var br: Int?
            var level: String?
            var freeTrialInfo: FreeTrial?
        }

        struct FreeTrial: Decodable {
            var start: Int?
            var end: Int?
        }

        var data: [Item]
    }

    struct Lyric: Decodable {
        struct Body: Decodable {
            var lyric: String?
        }

        var lrc: Body?
        var tlyric: Body?
        var yrc: Body?
        var ytlrc: Body?
    }

    struct QRKey: Decodable {
        struct Payload: Decodable {
            var unikey: String
        }

        var data: Payload
    }

    struct QRCreate: Decodable {
        struct Payload: Decodable {
            var qrurl: String
        }

        var data: Payload
    }

    struct QRCheck: Decodable {
        var code: Int
        var cookie: String?
        var nickname: String?
    }
}

extension NetEaseDTO {
    struct DailySongs: Decodable {
        struct Payload: Decodable {
            var dailySongs: [Song]
        }

        var data: Payload
    }

    struct RecommendedPlaylists: Decodable {
        struct Item: Decodable {
            var id: Int
            var name: String
            var picUrl: URL?
            var copywriter: String?
        }

        var recommend: [Item]?
    }

    struct HotSearches: Decodable {
        struct Item: Decodable {
            var searchWord: String
        }

        var data: [Item]
    }
}
