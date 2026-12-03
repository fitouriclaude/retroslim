import SwiftUI

// MARK: - Game page tab

/// Achievements of a game: progress, filter, sorting by rarity/points, controller focus.
struct AchievementsTab: View {
    @Environment(DetailNav.self) private var nav
    let progress: RAGameProgress?
    let loading: Bool
    @State private var filter = 0
    @State private var sort = 0

    private var items: [RAAchievement] {
        guard let p = progress else { return [] }
        var list = p.achievements
        if filter == 1 { list = list.filter(\.unlocked) }
        if filter == 2 { list = list.filter { !$0.unlocked } }
        if sort == 1 { list.sort { p.rarity($0) < p.rarity($1) } }
        if sort == 2 { list.sort { $0.points > $1.points } }
        return list
    }

    private var countKey: String { "\(filter)-\(sort)-\(progress?.unlocked ?? -1)-\(progress?.total ?? -1)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !AchievementService.loggedIn { LoginHint() }
            if loading && progress == nil {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Looking up RetroAchievements …").foregroundStyle(Theme.secondaryText)
                }
            } else if let p = progress, p.total > 0 {
                AchievementSummary(progress: p)
                HStack(spacing: 14) {
                    Picker("", selection: $filter) {
                        Text("All \(p.total)").tag(0)
                        Text("Unlocked \(p.unlocked)").tag(1)
                        Text("Locked \(p.total - p.unlocked)").tag(2)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 330)
                    Spacer()
                    Picker("Sort", selection: $sort) {
                        Text("Default order").tag(0)
                        Text("Rarest first").tag(1)
                        Text("Most points").tag(2)
                    }
                    .frame(width: 210)
                }
                LazyVStack(spacing: 8) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, a in
                        AchievementRow(achievement: a, rarity: p.rarity(a), focused: nav.tab == .achievements && nav.row == i)
                            .id("row-\(i)")
                    }
                }
                Text("Data: retroachievements.org · rarity = share of players who unlocked it.")
                    .font(Theme.font(12)).foregroundStyle(Theme.secondaryText)
            } else {
                HStack(spacing: 14) {
                    Image(systemName: "trophy").font(.system(size: 22, weight: .light)).foregroundStyle(Theme.secondaryText)
                    Text("No achievement set found for this game. RetroAchievements supports verified dumps – a different revision or region of the ROM may have one.")
                        .foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
                }
                .padding(22).frame(maxWidth: .infinity, alignment: .leading).card(radius: 16)
            }
        }
        .onAppear { nav.rowCount = items.count }
        .onChange(of: countKey) { nav.rowCount = items.count; nav.row = -1 }
    }
}

struct AchievementSummary: View {
    let progress: RAGameProgress

    var body: some View {
        let share: Double = progress.total > 0 ? Double(progress.unlocked) / Double(progress.total) : 0
        HStack(spacing: 24) {
            ZStack {
                Circle().stroke(Theme.text.opacity(0.1), lineWidth: 7)
                Circle().trim(from: 0, to: share).stroke(Theme.accent, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
                Text("\(Int((share * 100).rounded())) %").font(Theme.font(15, .bold)).monospacedDigit()
            }
            .frame(width: 70, height: 70)
            VStack(alignment: .leading, spacing: 5) {
                Text(share >= 1 ? "Mastered!" : "\(progress.unlocked) of \(progress.total) achievements")
                    .font(Theme.font(19, .bold))
                Text("\(progress.earnedPoints) of \(progress.points) points · \(progress.players.formatted()) players")
                    .font(Theme.font(13)).foregroundStyle(Theme.secondaryText)
                if AchievementService.hardcore && AchievementService.loggedIn {
                    Label("Hardcore mode on – no save states, rewind or cheats", systemImage: "flame.fill")
                        .font(Theme.font(12, .medium)).foregroundStyle(.orange)
                }
            }
            Spacer()
        }
        .padding(20)
        .card(radius: 16)
    }
}

struct AchievementRow: View {
    let achievement: RAAchievement
    let rarity: Double
    var focused = false

    var body: some View {
        HStack(spacing: 16) {
            AsyncImage(url: achievement.badgeURL) { image in
                image.resizable().interpolation(.medium)
            } placeholder: {
                RoundedRectangle(cornerRadius: 8).fill(Theme.text.opacity(0.08))
            }
            .frame(width: 54, height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(achievement.unlocked ? 1 : 0.75)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(achievement.title).font(Theme.font(15, .semibold))
                    if achievement.type == "progression" { tag("Progression") }
                    if achievement.type == "win_condition" { tag("Beat the game") }
                    if achievement.type == "missable" { tag("Missable") }
                }
                Text(achievement.description).font(Theme.font(13)).foregroundStyle(Theme.secondaryText).lineLimit(2)
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 4) {
                Text("\(achievement.points) pts").font(Theme.font(13, .bold)).monospacedDigit()
                Text(rarityText).font(Theme.font(11.5, .medium)).foregroundStyle(rarity < 0.05 ? Color.orange : Theme.secondaryText)
                if let when = achievement.earnedHardcore ?? achievement.earned {
                    Label(when.formatted(date: .abbreviated, time: .omitted), systemImage: achievement.earnedHardcore != nil ? "flame.fill" : "checkmark.circle.fill")
                        .font(Theme.font(11.5)).foregroundStyle(Theme.accent)
                } else {
                    Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .padding(12)
        .background(focused ? Theme.accent.opacity(0.16) : Theme.card.opacity(achievement.unlocked ? 0.9 : 0.55),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .controllerFocusable(radius: 12)
    }

    private var rarityText: String {
        let percent: Double = rarity * 100
        let value: String = percent < 10 ? String(format: "%.1f", percent) : String(Int(percent.rounded()))
        return (rarity < 0.05 ? "Rare · " : "") + value + " % of players"
    }

    private func tag(_ text: String) -> some View {
        Text(text.uppercased()).font(.system(size: 9, weight: .bold)).tracking(0.4)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Theme.accent.opacity(0.18), in: Capsule())
            .foregroundStyle(Theme.accent)
    }
}

private struct LoginHint: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.crop.circle.badge.checkmark").font(.system(size: 20)).foregroundStyle(Theme.accent)
            Text("Sign in once under Settings → Achievements, then RetroArch unlocks achievements while you play.")
                .font(Theme.font(13)).fixedSize(horizontal: false, vertical: true)
            Spacer()
            SettingsLink { Text("Open Settings") }
                .buttonStyle(PillButtonStyle(prominent: false))
        }
        .padding(14)
        .card(radius: 14)
    }
}

// MARK: - Badge on tiles

/// "12/40" with a trophy – gold when mastered.
struct AchievementTileBadge: View {
    let game: Game

    var body: some View {
        if let b = AchievementService.shared.badge(for: game), b.1 > 0, b.0 > 0 {
            let got: Int = b.0
            let total: Int = b.1
            let mastered: Bool = got >= total
            HStack(spacing: 3) {
                Image(systemName: "trophy.fill").font(.system(size: 9, weight: .bold))
                Text("\(got)/\(total)").font(.system(size: 10.5, weight: .bold).monospacedDigit())
            }
            .padding(.horizontal, 7).padding(.vertical, 4)
            .foregroundStyle(mastered ? Color.black : Color.white)
            .background(mastered ? Color(red: 1, green: 0.8, blue: 0.25) : Color.black.opacity(0.62), in: Capsule())
            .padding(8)
            .help(mastered ? "Mastered" : "\(got) of \(total) achievements")
        }
    }
}

// MARK: - Profile card (Settings and home)

struct AchievementProfileCard: View {
    var body: some View {
        let service = AchievementService.shared
        HStack(spacing: 16) {
            AsyncImage(url: service.profile?.picURL) { image in
                image.resizable()
            } placeholder: {
                Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.secondary)
            }
            .frame(width: 58, height: 58)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(service.profile?.user ?? AchievementService.user).font(.system(size: 17, weight: .bold))
                if let p = service.profile {
                    HStack(spacing: 14) {
                        Label("\(p.points.formatted()) points", systemImage: "flame.fill")
                        Label("\(p.softcorePoints.formatted()) softcore", systemImage: "star.fill")
                        if let rank = p.rank, rank > 0 {
                            Label("Rank \(rank.formatted())" + (p.totalRanked.map { " of \($0.formatted())" } ?? ""), systemImage: "chart.bar.fill")
                        }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                } else {
                    Text("Loading profile …").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
    }
}

// MARK: - Home section

/// Recently unlocked achievements (last 30 days) – a click opens the game if it's in the library.
struct RecentAchievementsShelf: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.gameActions) private var actions

    var body: some View {
        let service = AchievementService.shared
        if AchievementService.enabled && !service.recent.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                SectionHeader(title: Theme.title("Achievements"), subtitle: "Unlocked in the last 30 days.")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 16) {
                        ForEach(service.recent.prefix(30)) { item in
                            Button { open(item) } label: { RecentAchievementCard(item: item) }
                                .buttonStyle(.plain).controllerFocusable()
                        }
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 4)
                }
            }
        }
    }

    private func open(_ item: RARecent) {
        let service = AchievementService.shared
        guard let local = service.matches.first(where: { $0.value == item.gameID })?.key,
              let game = library.allGames.first(where: { $0.id == local }) else { return }
        actions.details(game)
    }
}

private struct RecentAchievementCard: View {
    let item: RARecent
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: item.badgeURL) { image in image.resizable() } placeholder: {
                RoundedRectangle(cornerRadius: 8).fill(Theme.text.opacity(0.08))
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(Theme.font(14, .semibold)).lineLimit(1)
                Text(item.gameTitle).font(Theme.font(12)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                HStack(spacing: 6) {
                    Text("\(item.points) pts").font(Theme.font(11.5, .bold))
                    if item.hardcore { Image(systemName: "flame.fill").font(.system(size: 10)).foregroundStyle(.orange) }
                    if let d = item.date { Text(d.formatted(.relative(presentation: .named))).font(Theme.font(11.5)).foregroundStyle(Theme.secondaryText) }
                }
            }
            .frame(width: 190, alignment: .leading)
        }
        .padding(12)
        .card(radius: 14)
        .scaleEffect(hovering ? 1.05 : 1)
        .shadow(color: Color.black.opacity(hovering ? 0.3 : 0), radius: 14, y: 8)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: hovering)
        .onHover { hovering = $0 }
        .help(item.description)
    }
}

// MARK: - Settings

struct AchievementSettings: View {
    @State private var user = AchievementService.user
    @State private var password = ""
    @State private var loggedIn = AchievementService.loggedIn
    @AppStorage("raHardcore") private var hardcore = false

    var body: some View {
        let service = AchievementService.shared
        Form {
            Section("Profile") {
                if AchievementService.enabled {
                    AchievementProfileCard()
                    if !service.recent.isEmpty {
                        Text("\(service.recent.count) achievements unlocked in the last 30 days").font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Add “retroAchievementsUser” and “retroAchievementsKey” (Web API key from retroachievements.org/settings) to Support/local-secrets.json.")
                        .foregroundStyle(.secondary)
                }
            }
            Section("RetroArch login") {
                if loggedIn {
                    HStack {
                        Label("Signed in as \(AchievementService.user)", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                        Spacer()
                        Button("Sign out") { service.logout(); loggedIn = false }
                    }
                    Text("Achievements unlock while you play RetroArch games. Unlock pop-ups appear in game, and RetroSlim reports new ones when you quit.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    TextField("Username", text: $user)
                    SecureField("Password", text: $password)
                    HStack {
                        Button("Sign in") {
                            Task {
                                if await service.login(user: user, password: password) { loggedIn = true }
                                password = ""
                            }
                        }
                        .disabled(user.isEmpty || password.isEmpty || service.busy)
                        if service.busy { ProgressView().controlSize(.small) }
                        if let error = service.loginError { Text(error).foregroundStyle(.red).font(.caption) }
                    }
                    Text("The password goes once to retroachievements.org and is never stored – RetroSlim only keeps the login token and hands it to RetroArch.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Mode") {
                Toggle("Hardcore mode", isOn: $hardcore)
                Text("Unlocks count double on your profile. RetroArch then blocks save states, rewind, slow motion and cheats.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task { await service.refreshProfile() }
    }
}
