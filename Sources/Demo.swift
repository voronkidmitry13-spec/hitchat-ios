import Foundation

/// Fixture data for screenshots in CI (launch argument -demo): no network, no login.
enum Demo {
    @MainActor static func load(_ st: Store) {
        let now = ISO8601DateFormatter().string(from: Date())
        let me: J = ["id": "me", "name": "Дмитрий Воронков", "username": "dmitry", "badge": true, "verified": true, "nameEmoji": "🔥", "email": "me@example.com", "color": "#6D4FE0", "avatar": "", "giftCount": 3, "usernameCount": 1, "about": "Делаю hitchat", "gifts": [
            ["id": "g1", "name": "Лис", "number": 12, "pinned": true, "backdrop": ["c1": "#FFB74D", "c2": "#E65100", "name": "Закат", "pct": 4], "model": ["emoji": "🦊", "name": "Рыжий", "pct": 2], "symbol": ["emoji": "⭐", "name": "Звезда", "pct": 6]] as J,
            ["id": "g2", "name": "Панда", "number": 77, "pinned": true, "backdrop": ["c1": "#81C784", "c2": "#1B5E20", "name": "Лес", "pct": 5], "model": ["emoji": "🐼", "name": "Бамбук", "pct": 3], "symbol": ["emoji": "🍃", "name": "Лист", "pct": 8]] as J,
            ["id": "g3", "name": "Кит", "number": 5, "pinned": false, "backdrop": ["c1": "#64B5F6", "c2": "#0D47A1", "name": "Океан", "pct": 3], "model": ["emoji": "🐳", "name": "Синий", "pct": 1], "symbol": ["emoji": "🌊", "name": "Волна", "pct": 5]] as J
        ] as [J]]
        st.me = me
        func chat(_ id: String, _ title: String, _ type: String, _ color: String, _ last: String, unread: Int = 0, pinned: Bool = false) -> J {
            ["id": id, "title": title, "type": type, "color": color, "initials": initialsOf(title), "avatar": "", "unread": unread, "pinned": pinned, "muted": false, "archived": false,
             "memberCount": 5, "createdAt": now, "lastMessage": ["id": "l" + id, "from": "u1", "text": last, "createdAt": now, "attachment": NSNull()] as J]
        }
        st.chats = [
            chat("c1", "Алиса (прошитая)", "private", "#C2185B", "Предлагаю начать огонёк", pinned: true),
            chat("c2", "Избранное", "saved", "#1E88E5", "Заметки и ссылки"),
            chat("c3", "Эрик Мороз", "private", "#F9A825", "Окей, договорились", unread: 3),
            chat("c4", "Команда hitchat", "group", "#006A6A", "Саша: выкатил обновление", unread: 12),
            chat("c5", "Новости", "channel", "#1E6FD9", "Вышла версия 3.83"),
            chat("c6", "Саша Гельм", "private", "#7B1FA2", "Привет!")
        ]
        st.messages["c1"] = [
            ["id": "m1", "from": "u1", "text": "Привет! Как дела?", "createdAt": now, "reactions": [:] as J],
            ["id": "m2", "from": "me", "text": "Отлично, делаю iOS-версию", "createdAt": now, "reactions": ["❤️": ["u1"]] as J],
            ["id": "m3", "from": "u1", "text": "Предлагаю начать огонёк", "createdAt": now, "replyTo": "m2", "reactions": [:] as J],
            ["id": "m4", "from": "me", "text": "Давай", "createdAt": now, "edited": true, "reactions": [:] as J],
            ["id": "m5", "from": "u1", "text": "Пропущенный аудиозвонок", "createdAt": now, "call": ["mode": "audio", "status": "missed", "duration": 0] as J, "reactions": [:] as J],
            ["id": "m6", "from": "me", "text": "Аудиозвонок · 2:41", "createdAt": now, "call": ["mode": "audio", "status": "ended", "duration": 161] as J, "reactions": [:] as J],
            ["id": "m7", "from": "u1", "text": "", "createdAt": now, "attachment": ["name": "договор аренды.pdf", "url": "/uploads/x.pdf", "size": 245760, "type": "application/pdf"] as J, "reactions": [:] as J]
        ]
        st.contacts = [
            ["id": "u1", "name": "Алиса", "username": "alice", "verified": true, "nameEmoji": "🌸", "color": "#C2185B", "avatar": ""],
            ["id": "u2", "name": "Эрик Мороз", "username": "erik", "color": "#F9A825", "avatar": ""],
            ["id": "u3", "name": "Саша Гельм", "username": "sasha", "color": "#7B1FA2", "avatar": ""]
        ]
        func story(_ id: String, _ uid: String, _ name: String, _ color: String, _ text: String, viewed: Bool) -> J {
            ["id": id, "userId": uid, "text": text, "media": NSNull(), "color": color, "color2": "#B06CF0", "createdAt": now, "viewCount": 3, "likeCount": 1, "viewed": viewed, "liked": false,
             "author": ["id": uid, "name": name, "avatar": "", "color": color] as J]
        }
        st.stories = [story("s1", "u1", "Алиса", "#C2185B", "Привет из истории!", viewed: false), story("s2", "u2", "Эрик Мороз", "#F9A825", "Закат", viewed: true), story("s3", "me", "Дмитрий Воронков", "#6D4FE0", "Моя первая история", viewed: true)]
        st.folders = [["id": "f_work", "name": "Работа", "emoji": "💼", "hidden": false, "types": ["group"], "unreadOnly": false, "chats": [] as [String]] as J,
                      ["id": "f_friends", "name": "Друзья", "emoji": "", "hidden": false, "types": ["private"], "unreadOnly": false, "chats": [] as [String]] as J]
        st.loggedIn = true
    }

    static let profileContent: J = [
        "stories": [["id": "ps1", "userId": "me", "text": "Моя первая история", "media": NSNull(), "color": "#6D4FE0", "color2": "#B06CF0", "createdAt": ISO8601DateFormatter().string(from: Date()), "viewed": true, "viewCount": 3, "likeCount": 1] as J] as [J],
        "media": [] as [J], "voice": [] as [J], "files": [["name": "договор.pdf", "size": 120000, "url": "/uploads/x.pdf"] as J] as [J], "links": [["url": "https://hitchat.fun"] as J] as [J]
    ]

    static let mining: J = [
        "coin": ["id": "c1", "symbol": "DEMO", "name": "Демо монета", "logo": "", "color": NSNull(), "price": 2.5] as J,
        "coins": [["id": "c1", "symbol": "DEMO", "name": "Демо монета", "logo": "", "color": NSNull(), "price": 2.5] as J] as [J],
        "rate": 0, "cap": 0, "tap": 0.01389, "tapNew": 0.002778, "energy": 566, "maxEnergy": 1000, "regen": 0.5, "pending": 0.3473, "total": 8.6, "held": 8.6,
        "miners": [["id": "m1", "level": 1, "rate": 5, "tap": 0.002778, "upCost": 150] as J, ["id": "m2", "level": 2, "rate": 7, "tap": 0.004, "upCost": 300] as J] as [J],
        "minerPrice": 400, "maxMiners": 25, "maxLevel": 10, "balance": 1000.0
    ]

    static let stickerPacks: [J] = [
        ["id": "builtin-classic", "title": "Классика hitchat", "kind": "sticker", "installed": true,
         "items": ["🐸", "🦊", "🐼", "🦄", "🐙", "🦖", "🐳", "🐯", "🐵", "🐧", "🦉", "🐰"].enumerated().map { ["id": "b\($0.offset)", "e": $0.element] as J }]
    ]
}
