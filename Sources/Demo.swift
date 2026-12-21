import Foundation

/// Fixture data for screenshots in CI (launch argument -demo): no network, no login.
enum Demo {
    @MainActor static func load(_ st: Store) {
        let now = ISO8601DateFormatter().string(from: Date())
        let me: J = ["id": "me", "name": "Дмитрий Воронков", "username": "dmitry", "email": "me@example.com", "color": "#6D4FE0", "avatar": "", "giftCount": 2, "usernameCount": 1]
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
            ["id": "m4", "from": "me", "text": "Давай", "createdAt": now, "edited": true, "reactions": [:] as J]
        ]
        st.contacts = [
            ["id": "u1", "name": "Алиса", "username": "alice", "color": "#C2185B", "avatar": ""],
            ["id": "u2", "name": "Эрик Мороз", "username": "erik", "color": "#F9A825", "avatar": ""],
            ["id": "u3", "name": "Саша Гельм", "username": "sasha", "color": "#7B1FA2", "avatar": ""]
        ]
        st.loggedIn = true
    }
}
