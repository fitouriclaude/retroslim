import AppKit
import SwiftUI

// Bonus Round: one of six simple games everyone knows, played on one card above the window, then the
// game page opens right away – no finale. Win and you get your game; lose and the house picks.
// Look: soft, plastic, muted (like the first style samples): candy buttons with a pressed edge,
// little squash-and-stretch bounces, no glare, no fairy lights.

enum BonusKind: Int, CaseIterable, Sendable {
    case rps, coin, cups, dice, higherLower, wheel

    var title: String {
        switch self {
        case .rps: return "Rock, Paper, Scissors"
        case .coin: return "Coin Toss"
        case .cups: return "Shell Game"
        case .dice: return "Dice Duel"
        case .higherLower: return "Earlier or Later"
        case .wheel: return "Lucky Wheel"
        }
    }

    var subtitle: String {
        switch self {
        case .rps: return "One move against the house. The winner picks the game."
        case .coin: return "Heads or tails. Call it right and your game is on."
        case .cups: return "The ball is under one cup. Follow it."
        case .dice: return "One die each. The higher number wins."
        case .higherLower: return "Did the second game come out earlier or later?"
        case .wheel: return "One spin. Where it stops, that’s what you play."
        }
    }

    /// Deals the games like a shuffled deck: each once before any repeats, never twice in a row.
    @MainActor static func next(available: (BonusKind) -> Bool) -> BonusKind {
        let deckKey = "bonusRoundDeck", lastKey = "bonusRoundLast"
        let defaults = UserDefaults.standard
        let last: Int = defaults.object(forKey: lastKey) as? Int ?? -1
        var deck: [Int] = (defaults.array(forKey: deckKey) as? [Int] ?? []).filter { BonusKind(rawValue: $0) != nil }
        func playable(_ raw: Int) -> Bool { raw != last && BonusKind(rawValue: raw).map(available) == true }
        if !deck.contains(where: playable) { deck = allCases.map(\.rawValue).shuffled() }
        let index: Int = deck.firstIndex(where: playable) ?? 0
        let pick: BonusKind = deck.indices.contains(index) ? BonusKind(rawValue: deck.remove(at: index)) ?? .coin : .coin
        defaults.set(deck, forKey: deckKey)
        defaults.set(pick.rawValue, forKey: lastKey)
        return pick
    }
}

struct BonusRoundShow: Identifiable, Equatable {
    let id = UUID()
    let kind: BonusKind
    /// What you play for
    let yours: Game
    /// What the house hands you when you lose
    let house: Game
    /// Six games for the wheel (yours first)
    let wheel: [Game]
    /// Earlier or later: the shown game and the one to guess, with their years
    let pair: (a: Game, aYear: Int, b: Game, bYear: Int)?

    @MainActor
    init(yours: Game, house: Game, lineup: [Game]) {
        self.yours = yours
        self.house = house
        var six: [Game] = [yours] + lineup.filter { $0.id != yours.id && $0.id != house.id }
        if six.count < 6 { six.append(house) }
        self.wheel = Array(six.prefix(6))
        var dated: [(Game, Int)] = []
        for game in lineup where game.id != yours.id {
            if let y = MetadataService.stored(for: game)?.year?.prefix(4), let year = Int(y), year > 1950,
               !dated.contains(where: { $0.1 == year }) { dated.append((game, year)) }
        }
        pair = dated.count >= 2 ? (dated[0].0, dated[0].1, dated[1].0, dated[1].1) : nil
        let hasPair: Bool = pair != nil
        let wheelFull: Bool = wheel.count >= 3
        kind = BonusKind.next { kind in
            switch kind {
            case .higherLower: return hasPair
            case .wheel: return wheelFull
            default: return true
            }
        }
    }

    static func == (a: BonusRoundShow, b: BonusRoundShow) -> Bool { a.id == b.id }
}

/// Outcome of one game: which game opens, and the line under the stage.
struct BonusOutcome: Equatable {
    let game: Game
    let won: Bool
    let line: String
}

// MARK: Palette (muted, plastic)

enum BonusLook {
    static func rgb(_ hex: UInt32, _ alpha: Double = 1) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
              blue: Double(hex & 0xff) / 255, opacity: alpha)
    }
    static let night = rgb(0x15121e)
    static let cardTop = rgb(0x221e2e)
    static let cardBottom = rgb(0x1c1927)
    static let stage = rgb(0x17141f)
    static let muted = rgb(0xa59fb8)
    static let label = rgb(0x8a849c)
    static let brass = rgb(0xc9b88a)

    enum Candy: CaseIterable {
        case coral, blue, purple, green
        var top: Color { switch self { case .coral: rgb(0xd98a72); case .blue: rgb(0x8aa3c8); case .purple: rgb(0xa497dc); case .green: rgb(0x8dbaa2) } }
        var bottom: Color { switch self { case .coral: rgb(0xc46a54); case .blue: rgb(0x6a85ad); case .purple: rgb(0x8476c4); case .green: rgb(0x6b9c83) } }
        var edge: Color { switch self { case .coral: rgb(0x8e4a3a); case .blue: rgb(0x475d80); case .purple: rgb(0x574b8e); case .green: rgb(0x466b58) } }
    }

    static func font(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .system(size: size, weight: weight, design: .rounded) }
}

/// Candy button: soft gradient, light top edge, a darker ledge it sinks onto when pressed.
struct CandyButtonStyle: ButtonStyle {
    var candy: BonusLook.Candy = .coral
    var focused = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed: Bool = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return configuration.label
            .font(BonusLook.font(17))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background {
                ZStack {
                    shape.fill(candy.edge).offset(y: pressed ? 1 : 3)
                    shape.fill(LinearGradient(colors: [candy.top, candy.bottom], startPoint: .top, endPoint: .bottom))
                    shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.3), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
                }
            }
            .overlay { if focused { shape.strokeBorder(.white, lineWidth: 3).padding(-4) } }
            .offset(y: pressed ? 2 : 0)
            .saturation(enabled ? 1 : 0.35)
            .brightness(enabled ? 0 : -0.12)
            .animation(.easeOut(duration: 0.08), value: pressed)
            .contentShape(shape)
    }
}

// MARK: Layer

struct BonusRoundLayer: View {
    let show: BonusRoundShow
    /// The game that opens, and how long the layer still needs to fade (the game page opens behind it)
    let onDone: (Game, Double) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var outcome: BonusOutcome?
    @State private var finished = false
    @State private var appeared = false
    @State private var keys: Any?
    /// Keyboard / controller: which action has the focus, and presses forwarded to the game
    @State private var focus = 0
    @State private var press = BonusPress()

    var body: some View {
        ZStack {
            BonusLook.night.opacity(0.9)
            RadialGradient(colors: [BonusLook.rgb(0x6e5ab4, 0.2), .clear], center: UnitPoint(x: 0.5, y: 0.3), startRadius: 10, endRadius: 700)
            card
                .scaleEffect(appeared ? 1 : 0.94)
                .opacity(appeared ? 1 : 0)
            VStack {
                Spacer()
                Text("Esc to skip")
                    .font(BonusLook.font(12))
                    .foregroundStyle(.white.opacity(0.3))
                    .padding(.bottom, 24)
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture {}
        .onAppear {
            listenToKeys()
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.72)) { appeared = true }
        }
        .onDisappear { if let keys { NSEvent.removeMonitor(keys) }; keys = nil }
        .onChange(of: RevealInput.shared.tick) { nav(RevealInput.shared.last) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Bonus Round: \(show.kind.title)")
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("BONUS ROUND")
                    .font(BonusLook.font(12, .bold))
                    .tracking(1.2)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom)))
                Spacer()
            }
            Text(show.kind.title)
                .font(BonusLook.font(30, .bold))
                .foregroundStyle(.white)
            Text(show.kind.subtitle)
                .font(BonusLook.font(15))
                .foregroundStyle(BonusLook.muted)
                .padding(.top, -8)
            game
            BRBonusStakes(show: show, outcome: outcome)
        }
        .padding(26)
        .frame(width: 580)
        .background {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(LinearGradient(colors: [BonusLook.cardTop, BonusLook.cardBottom], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.white.opacity(0.07), lineWidth: 1))
                .shadow(color: BonusLook.rgb(0x060314, 0.5), radius: 30, y: 16)
        }
    }

    @ViewBuilder private var game: some View {
        let done: (BonusOutcome) -> Void = { settle($0) }
        switch show.kind {
        case .rps: BRRPSGame(show: show, focus: $focus, press: press, onResult: done)
        case .coin: BRCoinGame(show: show, focus: $focus, press: press, onResult: done)
        case .cups: BRCupsGame(show: show, focus: $focus, press: press, onResult: done)
        case .dice: BRDiceGame(show: show, focus: $focus, press: press, onResult: done)
        case .higherLower: BREarlierLaterGame(show: show, focus: $focus, press: press, onResult: done)
        case .wheel: BRWheelGame(show: show, focus: $focus, press: press, onResult: done)
        }
    }

    /// Decided: show the result a moment, then straight to the game page.
    private func settle(_ result: BonusOutcome) {
        guard outcome == nil else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { outcome = result }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { finish(result.game) }
    }

    private func finish(_ game: Game) {
        guard !finished else { return }
        finished = true
        onDone(game, 0.35)
    }

    private func listenToKeys() {
        guard keys == nil else { return }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window == nil || event.window === PageScroller.mainWindow else { return event }
            switch event.keyCode {
            case 123: nav(.left)
            case 124: nav(.right)
            case 125: nav(.down)
            case 126: nav(.up)
            case 36, 76, 49: nav(.confirm)
            case 53: nav(.back)
            default: return event
            }
            return nil
        }
    }

    private func nav(_ event: NavEvent) {
        switch event {
        case .back: finish(outcome?.game ?? show.yours)
        case .left, .up: focus = max(focus - 1, 0)
        case .right, .down: focus += 1   // each game clamps to its own buttons
        case .confirm: press = BonusPress(tick: press.tick + 1)
        default: break
        }
    }
}

/// A press of Return / Space / the controller's confirm button (the game acts on its focused button).
struct BonusPress: Equatable {
    var tick = 0
}

/// What you play for and what the house holds – after the result the winner lights up, the other one fades.
private struct BRBonusStakes: View {
    let show: BonusRoundShow
    let outcome: BonusOutcome?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // the line has its place from the start: the card never jumps when the result comes in
            Text(outcome?.line ?? " ")
                .font(BonusLook.font(17, .bold))
                .foregroundStyle(outcome?.won == false ? BonusLook.Candy.coral.top : BonusLook.Candy.green.top)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .opacity(outcome == nil ? 0 : 1)
                .offset(y: outcome == nil ? 8 : 0)
            if show.kind == .wheel {
                HStack(spacing: 10) {
                    chip(outcome?.game ?? show.yours, label: outcome == nil ? "ON THE WHEEL" : "THE WHEEL PICKS", lit: outcome != nil, dim: false)
                }
            } else {
                HStack(spacing: 10) {
                    chip(show.yours, label: "YOU PLAY FOR", lit: outcome?.won == true, dim: outcome?.won == false)
                    chip(show.house, label: "HOUSE PICKS", lit: outcome?.won == false, dim: outcome?.won == true)
                }
            }
        }
    }

    private func chip(_ game: Game, label: String, lit: Bool, dim: Bool) -> some View {
        HStack(spacing: 10) {
            CoverArt(game: game, style: .plain, compact: true)
                .frame(width: 40, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(BonusLook.font(10, .bold)).tracking(1).foregroundStyle(BonusLook.label)
                Text(game.title).font(BonusLook.font(14, .bold)).foregroundStyle(.white).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(lit ? 0.12 : 0.04)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(lit ? 0.5 : 0), lineWidth: 2))
        .scaleEffect(lit ? 1.03 : 1)
        .opacity(dim ? 0.4 : 1)
        .saturation(dim ? 0.2 : 1)
    }
}

/// The dark, slightly sunken stage every game plays on.
private struct BRBonusStage<Content: View>: View {
    var height: CGFloat = 200
    @ViewBuilder let content: Content

    var body: some View {
        ZStack { content }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(BonusLook.stage)
                    .overlay(RadialGradient(colors: [BonusLook.rgb(0x8c78dc, 0.12), .clear], center: UnitPoint(x: 0.5, y: 1.2), startRadius: 0, endRadius: 260))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.black.opacity(0.35), lineWidth: 2).blur(radius: 3).offset(y: 2))
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
    }
}

/// Soft shadow blob under a prop.
private struct BRBlobShadow: View {
    var width: CGFloat = 90
    var body: some View {
        Ellipse().fill(.black.opacity(0.35)).frame(width: width, height: 14).blur(radius: 3)
    }
}

/// Buttons in a row with keyboard focus; `focus` is clamped to the row.
private struct BRCandyRow: View {
    struct Item { let title: String; let candy: BonusLook.Candy; let action: () -> Void }
    let items: [Item]
    @Binding var focus: Int
    let press: BonusPress
    var disabled = false
    var showFocus = true

    var body: some View {
        HStack(spacing: 10) {
            ForEach(items.indices, id: \.self) { i in
                Button(items[i].title, action: items[i].action)
                    .buttonStyle(CandyButtonStyle(candy: items[i].candy, focused: showFocus && !disabled && i == clamped))
            }
        }
        .disabled(disabled)
        .onChange(of: focus) { if focus != clamped { focus = clamped } }
        .onChange(of: press) { if !disabled, items.indices.contains(clamped) { items[clamped].action() } }
    }

    private var clamped: Int { min(max(focus, 0), items.count - 1) }
}

/// Squash-and-stretch hop, triggered by changing `trigger`.
private struct BRBoing: ViewModifier {
    let trigger: Int
    var height: CGFloat = 14

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: BRBoingPose(), trigger: trigger) { view, pose in
            view.scaleEffect(x: pose.sx, y: pose.sy, anchor: .bottom).offset(y: pose.y)
        } keyframes: { _ in
            KeyframeTrack(\.y) {
                CubicKeyframe(-height, duration: 0.21)
                CubicKeyframe(0, duration: 0.18)
                CubicKeyframe(-height * 0.3, duration: 0.14)
                CubicKeyframe(0, duration: 0.17)
            }
            KeyframeTrack(\.sx) {
                CubicKeyframe(0.94, duration: 0.21)
                CubicKeyframe(1.1, duration: 0.18)
                CubicKeyframe(0.98, duration: 0.14)
                CubicKeyframe(1, duration: 0.17)
            }
            KeyframeTrack(\.sy) {
                CubicKeyframe(1.08, duration: 0.21)
                CubicKeyframe(0.9, duration: 0.18)
                CubicKeyframe(1.02, duration: 0.14)
                CubicKeyframe(1, duration: 0.17)
            }
        }
    }
}

private struct BRBoingPose {
    var y: CGFloat = 0
    var sx: CGFloat = 1
    var sy: CGFloat = 1
}

private extension View {
    func boing(_ trigger: Int, height: CGFloat = 14) -> some View { modifier(BRBoing(trigger: trigger, height: height)) }
}

// MARK: 1 · Rock, paper, scissors

enum BRMove: Int, CaseIterable {
    case rock, paper, scissors
    var name: String { ["Rock", "Paper", "Scissors"][rawValue] }
    var beats: BRMove { [.scissors, .rock, .paper][rawValue] }
}

/// The three symbols: a grey stone, a sheet with a folded corner, scissors with coloured handles.
private struct BRRPSSymbol: View {
    let move: BRMove
    let handle: Color

    var body: some View {
        Canvas { c, size in
            let s: CGFloat = min(size.width / 100, size.height / 88)
            c.scaleBy(x: s, y: s)
            let ink = GraphicsContext.Shading.color(BonusLook.rgb(0x3a3448))
            let line = StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
            let detail = GraphicsContext.Shading.color(BonusLook.rgb(0x5a5468, 0.55))
            c.fill(Ellipse().path(in: CGRect(x: 24, y: 75, width: 56, height: 10)), with: .color(.black.opacity(0.28)))
            switch move {
            case .rock:
                var p = Path()
                p.move(to: CGPoint(x: 22, y: 58))
                p.addQuadCurve(to: CGPoint(x: 26, y: 30), control: CGPoint(x: 14, y: 44))
                p.addQuadCurve(to: CGPoint(x: 52, y: 22), control: CGPoint(x: 36, y: 18))
                p.addQuadCurve(to: CGPoint(x: 76, y: 34), control: CGPoint(x: 68, y: 20))
                p.addQuadCurve(to: CGPoint(x: 74, y: 60), control: CGPoint(x: 86, y: 48))
                p.addQuadCurve(to: CGPoint(x: 44, y: 68), control: CGPoint(x: 62, y: 70))
                p.addQuadCurve(to: CGPoint(x: 22, y: 58), control: CGPoint(x: 28, y: 68))
                p.closeSubpath()
                c.fill(p, with: .linearGradient(Gradient(colors: [BonusLook.rgb(0xb9b4c4), BonusLook.rgb(0x7f7a90)]),
                                                startPoint: CGPoint(x: 50, y: 20), endPoint: CGPoint(x: 50, y: 70)))
                c.stroke(p, with: ink, style: line)
                var shine = Path()
                shine.move(to: CGPoint(x: 34, y: 32))
                shine.addQuadCurve(to: CGPoint(x: 52, y: 29), control: CGPoint(x: 42, y: 27))
                c.stroke(shine, with: .color(.white.opacity(0.45)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                var cracks = Path()
                cracks.move(to: CGPoint(x: 58, y: 50))
                cracks.addQuadCurve(to: CGPoint(x: 70, y: 50), control: CGPoint(x: 64, y: 54))
                cracks.move(to: CGPoint(x: 36, y: 52))
                cracks.addLine(to: CGPoint(x: 42, y: 55))
                c.stroke(cracks, with: detail, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            case .paper:
                var sheet = Path()
                sheet.move(to: CGPoint(x: 28, y: 16))
                sheet.addLine(to: CGPoint(x: 62, y: 16))
                sheet.addLine(to: CGPoint(x: 76, y: 30))
                sheet.addLine(to: CGPoint(x: 76, y: 72))
                sheet.addLine(to: CGPoint(x: 28, y: 72))
                sheet.closeSubpath()
                c.fill(sheet, with: .linearGradient(Gradient(colors: [BonusLook.rgb(0xf4f1ea), BonusLook.rgb(0xdcd6c9)]),
                                                    startPoint: CGPoint(x: 50, y: 16), endPoint: CGPoint(x: 50, y: 72)))
                c.stroke(sheet, with: ink, style: line)
                var fold = Path()
                fold.move(to: CGPoint(x: 62, y: 16))
                fold.addLine(to: CGPoint(x: 62, y: 30))
                fold.addLine(to: CGPoint(x: 76, y: 30))
                fold.closeSubpath()
                c.fill(fold, with: .color(BonusLook.rgb(0xd6cfc0)))
                c.stroke(fold, with: ink, style: line)
                var lines = Path()
                for (y, end) in [(38.0, 66.0), (47.0, 68.0), (56.0, 60.0)] {
                    lines.move(to: CGPoint(x: 36, y: y))
                    lines.addLine(to: CGPoint(x: end, y: y))
                }
                c.stroke(lines, with: detail, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            case .scissors:
                let steel = GraphicsContext.Shading.linearGradient(Gradient(colors: [BonusLook.rgb(0xe2e4ea), BonusLook.rgb(0xa3a8b5)]),
                                                                    startPoint: CGPoint(x: 60, y: 20), endPoint: CGPoint(x: 60, y: 68))
                var upper = Path()
                upper.move(to: CGPoint(x: 40, y: 46))
                upper.addLine(to: CGPoint(x: 82, y: 22))
                upper.addQuadCurve(to: CGPoint(x: 84, y: 26), control: CGPoint(x: 86, y: 22))
                upper.addLine(to: CGPoint(x: 46, y: 50))
                upper.closeSubpath()
                var lower = Path()
                lower.move(to: CGPoint(x: 40, y: 42))
                lower.addLine(to: CGPoint(x: 82, y: 66))
                lower.addQuadCurve(to: CGPoint(x: 84, y: 62), control: CGPoint(x: 86, y: 66))
                lower.addLine(to: CGPoint(x: 46, y: 38))
                lower.closeSubpath()
                for blade in [upper, lower] {
                    c.fill(blade, with: steel)
                    c.stroke(blade, with: ink, style: line)
                }
                for y in [32.0, 56.0] {
                    c.stroke(Circle().path(in: CGRect(x: 21, y: y - 10, width: 20, height: 20)), with: .color(handle), lineWidth: 6)
                    c.stroke(Circle().path(in: CGRect(x: 18, y: y - 13, width: 26, height: 26)), with: ink, lineWidth: 2)
                    c.stroke(Circle().path(in: CGRect(x: 24, y: y - 7, width: 14, height: 14)), with: ink, lineWidth: 2)
                }
                c.fill(Circle().path(in: CGRect(x: 41, y: 41, width: 6, height: 6)), with: .color(BonusLook.rgb(0x4a4560)))
            }
        }
        .frame(width: 120, height: 106)
    }
}

private struct BRRPSGame: View {
    let show: BonusRoundShow
    @Binding var focus: Int
    let press: BonusPress
    let onResult: (BonusOutcome) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mine: BRMove?
    @State private var theirs: BRMove = .rock
    @State private var shaking = false
    @State private var pumps = 0
    @State private var hop = 0
    @State private var revealed = false
    @State private var tie = false

    var body: some View {
        VStack(spacing: 16) {
            BRBonusStage {
                HStack(spacing: 6) {
                    side("YOU", move: revealed ? mine ?? .rock : .rock, handle: BonusLook.rgb(0x8fa9cf), mirrored: false, result: result(me: true))
                    Text(shaking ? "…" : (tie ? "TIE" : "VS"))
                        .font(BonusLook.font(19, .bold))
                        .foregroundStyle(BonusLook.brass)
                        .frame(width: 60)
                    side("HOUSE", move: revealed ? theirs : .rock, handle: BonusLook.rgb(0xb4605d), mirrored: true, result: result(me: false))
                }
            }
            BRCandyRow(items: [
                .init(title: "Rock", candy: .purple) { play(.rock) },
                .init(title: "Paper", candy: .blue) { play(.paper) },
                .init(title: "Scissors", candy: .coral) { play(.scissors) }
            ], focus: $focus, press: press, disabled: shaking || decided)
        }
    }

    private var decided: Bool { revealed && mine != nil && mine != theirs }

    /// true = this side won, false = lost, nil = open or a draw
    private func result(me: Bool) -> Bool? {
        guard decided, let mine else { return nil }
        let iWon: Bool = mine.beats == theirs
        return me ? iWon : !iWon
    }

    private func side(_ who: String, move: BRMove, handle: Color, mirrored: Bool, result: Bool?) -> some View {
        VStack(alignment: mirrored ? .trailing : .leading, spacing: 4) {
            Text(who).font(BonusLook.font(12, .bold)).tracking(1.4).foregroundStyle(BonusLook.label)
                .padding(.horizontal, 8)
            BRRPSSymbol(move: move, handle: handle)
                .scaleEffect(x: mirrored ? -1 : 1, y: 1)
                .boing(pumps, height: 14)
                .boing(result == true ? hop : 0, height: 16)
                .grayscale(result == false ? 0.85 : 0)
                .brightness(result == false ? -0.12 : 0)
                .opacity(result == false ? 0.6 : 1)
                .animation(.easeOut(duration: 0.3), value: result)
        }
    }

    private func play(_ move: BRMove) {
        guard !shaking, !decided else { return }
        mine = move
        theirs = BRMove.allCases.randomElement() ?? .rock
        revealed = false
        tie = false
        shaking = true
        // three shakes (“rock … paper … scissors”), then both show
        let beat: Double = reduceMotion ? 0.05 : 0.4
        for k in 0..<3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + beat * Double(k)) { pumps += 1 }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + beat * 3 + 0.05) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { revealed = true; shaking = false }
            if move == theirs {
                // a tie: both show the same, “TIE” for a moment, then you go again
                tie = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                    withAnimation(.easeOut(duration: 0.2)) { revealed = false; mine = nil; tie = false }
                }
                return
            }
            hop += 1
            let won: Bool = move.beats == theirs
            let line: String = won ? "\(move.name) beats \(theirs.name.lowercased())." : "\(theirs.name) beats \(move.name.lowercased())."
            onResult(BonusOutcome(game: won ? show.yours : show.house, won: won, line: line))
        }
    }
}

// MARK: 2 · Coin toss

/// Brass coin that shows the face turned to the viewer while it spins.
private struct BRCoinFace: View, Animatable {
    var angle: Double
    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        let front: Bool = cos(angle * .pi / 180) >= 0
        let squeeze: CGFloat = CGFloat(max(abs(cos(angle * .pi / 180)), 0.04))
        ZStack {
            Circle().fill(RadialGradient(colors: [BonusLook.rgb(0xefe6cc), BonusLook.rgb(0xd9c08a), BonusLook.rgb(0xbf9c5c), BonusLook.rgb(0x94743c)],
                                         center: UnitPoint(x: 0.34, y: 0.28), startRadius: 0, endRadius: 70))
            Circle().strokeBorder(BonusLook.rgb(0xc9a868), lineWidth: 7)
            Circle().strokeBorder(BonusLook.rgb(0xe6d4a6), lineWidth: 2).padding(7)
            Text(front ? "H" : "T")
                .font(BonusLook.font(46, .bold))
                .foregroundStyle(BonusLook.rgb(0x8a6a34))
                .shadow(color: BonusLook.rgb(0xefe2bd), radius: 0, y: 1)
        }
        .frame(width: 104, height: 104)
        .scaleEffect(x: squeeze, y: 1)
        .shadow(color: BonusLook.rgb(0x46321a, 0.5), radius: 0, y: 4)
    }
}

private struct BRCoinGame: View {
    let show: BonusRoundShow
    @Binding var focus: Int
    let press: BonusPress
    let onResult: (BonusOutcome) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var angle: Double = 0
    @State private var lift: CGFloat = 0
    @State private var busy = false
    @State private var done = false

    var body: some View {
        VStack(spacing: 16) {
            BRBonusStage {
                BRBlobShadow(width: 90 - lift * 0.6).offset(y: 70).opacity(1 - Double(lift) / 120)
                BRCoinFace(angle: angle).offset(y: -lift)
            }
            BRCandyRow(items: [
                .init(title: "Heads", candy: .coral) { flip(heads: true) },
                .init(title: "Tails", candy: .blue) { flip(heads: false) }
            ], focus: $focus, press: press, disabled: busy || done)
        }
    }

    private func flip(heads call: Bool) {
        guard !busy, !done else { return }
        busy = true
        let heads: Bool = Bool.random()
        let duration: Double = reduceMotion ? 0.3 : 1.4
        let target: Double = (ceil(angle / 360) * 360) + 1800 + (heads ? 0 : 180)
        withAnimation(.timingCurve(0.2, 0.7, 0.2, 1, duration: duration)) { angle = target }
        if !reduceMotion {
            withAnimation(.easeOut(duration: 0.6)) { lift = 46 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.55)) { lift = 0 }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.05) {
            busy = false
            done = true
            let won: Bool = heads == call
            onResult(BonusOutcome(game: won ? show.yours : show.house, won: won,
                                  line: "\(heads ? "Heads" : "Tails"). \(won ? "Called it." : "Wrong call.")"))
        }
    }
}

// MARK: 3 · Shell game

private struct BRCupsGame: View {
    let show: BonusRoundShow
    @Binding var focus: Int
    let press: BonusPress
    let onResult: (BonusOutcome) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum Phase { case idle, peek, shuffle, pick, done }
    @State private var phase: Phase = .idle
    /// Slot of each cup; the ball is under cup 0
    @State private var slots: [Int] = [0, 1, 2]
    @State private var picked: Int?
    @State private var hover: Int?

    var body: some View {
        VStack(spacing: 16) {
            BRBonusStage {
                GeometryReader { geo in
                    let slotWidth: CGFloat = geo.size.width / 3
                    ForEach(0..<3, id: \.self) { cup in
                        cupView(cup, highlighted: phase == .pick && (hover == cup || cupAtFocus == cup))
                            .frame(width: slotWidth, height: geo.size.height)
                            .position(x: slotWidth * (CGFloat(slots[cup]) + 0.5), y: geo.size.height / 2)
                            .onTapGesture { choose(cup) }
                            .onHover { hover = $0 ? cup : (hover == cup ? nil : hover) }
                    }
                }
            }
            Button { shuffle() } label: { Text(buttonTitle).transaction { $0.animation = nil } }
                .buttonStyle(CandyButtonStyle(candy: .purple, focused: phase == .idle))
                .disabled(phase != .idle)
                .onChange(of: press) {
                    if phase == .idle { shuffle() } else if phase == .pick, let cup = cupAtFocus { choose(cup) }
                }
        }
    }

    private var buttonTitle: String {
        switch phase {
        case .idle: return "Shuffle"
        case .peek, .shuffle: return "Watch closely …"
        case .pick: return "Where’s the ball?"
        case .done: return "Where’s the ball?"
        }
    }

    /// Arrow keys pick the cup in that slot while choosing.
    private var cupAtFocus: Int? {
        guard phase == .pick else { return nil }
        let slot: Int = min(max(focus, 0), 2)
        return slots.firstIndex(of: slot)
    }

    private func cupView(_ cup: Int, highlighted: Bool) -> some View {
        let lifted: Bool = phase == .peek || (phase == .done && (cup == 0 || cup == picked))
        return ZStack(alignment: .bottom) {
            BRBlobShadow(width: 70).offset(y: -12)
            if cup == 0 {
                Circle()
                    .fill(RadialGradient(colors: [BonusLook.rgb(0xf4ead0), BonusLook.rgb(0xd9bd7c), BonusLook.rgb(0xb08c48)],
                                         center: UnitPoint(x: 0.35, y: 0.28), startRadius: 0, endRadius: 16))
                    .frame(width: 26, height: 26)
                    .shadow(color: BonusLook.rgb(0x7a5f2e), radius: 0, y: 2)
                    .offset(y: -18)
            }
            BRCupShape()
                .fill(LinearGradient(stops: [
                    .init(color: BonusLook.rgb(0x7f3a3c), location: 0),
                    .init(color: BonusLook.rgb(0xb4605d), location: 0.32),
                    .init(color: BonusLook.rgb(0xc47c77), location: 0.42),
                    .init(color: BonusLook.rgb(0xa65250), location: 0.62),
                    .init(color: BonusLook.rgb(0x6d3133), location: 1)
                ], startPoint: .leading, endPoint: .trailing))
                .overlay(alignment: .bottom) {
                    BRCupShape().fill(BonusLook.rgb(0x5c2a2c)).frame(height: 10).mask(alignment: .bottom) { Rectangle().frame(height: 9) }
                }
                .overlay(BRCupShape().stroke(.white.opacity(highlighted ? 0.7 : 0), lineWidth: 3).padding(-3))
                .shadow(color: BonusLook.rgb(0x0a061e, 0.25), radius: 0, y: 6)
                .frame(width: 100, height: 92)
                .offset(y: -16 - (lifted ? 34 : 0))
                .scaleEffect(highlighted ? 1.03 : 1, anchor: .bottom)
                .animation(.spring(response: 0.4, dampingFraction: 0.6), value: lifted)
        }
        .contentShape(Rectangle())
    }

    private func shuffle() {
        guard phase == .idle else { return }
        withAnimation { phase = .peek }
        let swap: Double = reduceMotion ? 0.12 : 0.32
        var t: Double = 0.8
        DispatchQueue.main.asyncAfter(deadline: .now() + t) { withAnimation { phase = .shuffle } }
        t += 0.25
        for _ in 0..<7 {
            t += swap
            DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                let i: Int = Int.random(in: 0..<3)
                let j: Int = (i + Int.random(in: 1...2)) % 3
                withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: swap * 0.9)) { slots.swapAt(i, j) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + t + 0.35) {
            focus = 1
            phase = .pick
        }
    }

    private func choose(_ cup: Int) {
        guard phase == .pick else { return }
        picked = cup
        withAnimation { phase = .done }
        let won: Bool = cup == 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            onResult(BonusOutcome(game: won ? show.yours : show.house, won: won, line: won ? "Found it." : "Empty. The ball was elsewhere."))
        }
    }
}

/// A cup: rounded dome, straight sides.
private struct BRCupShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let dome: CGFloat = r.height * 0.34
        p.move(to: CGPoint(x: r.minX, y: r.maxY - 12))
        p.addLine(to: CGPoint(x: r.minX + 4, y: r.minY + dome))
        p.addQuadCurve(to: CGPoint(x: r.midX, y: r.minY), control: CGPoint(x: r.minX + 6, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - 4, y: r.minY + dome), control: CGPoint(x: r.maxX - 6, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - 12))
        p.addQuadCurve(to: CGPoint(x: r.maxX - 12, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + 12, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - 12), control: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: 4 · Dice duel

private struct BRDieView: View {
    let value: Int
    var body: some View {
        let pips: [Int: [Int]] = [1: [4], 2: [0, 8], 3: [0, 4, 8], 4: [0, 2, 6, 8], 5: [0, 2, 4, 6, 8], 6: [0, 2, 3, 5, 6, 8]]
        let on: [Int] = pips[value] ?? []
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return ZStack {
            shape.fill(BonusLook.rgb(0x0a061e, 0.3)).offset(y: 7)
            shape.fill(RadialGradient(colors: [BonusLook.rgb(0xf6f4f8), BonusLook.rgb(0xe9e6ef), BonusLook.rgb(0xcfcad9)],
                                      center: UnitPoint(x: 0.3, y: 0.22), startRadius: 0, endRadius: 100))
            shape.strokeBorder(LinearGradient(colors: [.white, .clear, BonusLook.rgb(0x50466e, 0.2)], startPoint: .top, endPoint: .bottom), lineWidth: 2)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(0..<3, id: \.self) { row in
                    GridRow {
                        ForEach(0..<3, id: \.self) { col in
                            let hit: Bool = on.contains(row * 3 + col)
                            Circle()
                                .fill(hit ? AnyShapeStyle(RadialGradient(colors: value == 1 ? [BonusLook.rgb(0xd98580), BonusLook.rgb(0xb0504c)] : [BonusLook.rgb(0x5a5470), BonusLook.rgb(0x2e2a3c)],
                                                                         center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 9))
                                           : AnyShapeStyle(Color.clear))
                                .frame(width: 15, height: 15)
                        }
                    }
                }
            }
        }
        .frame(width: 88, height: 88)
    }
}

private struct BRDiceGame: View {
    let show: BonusRoundShow
    @Binding var focus: Int
    let press: BonusPress
    let onResult: (BonusOutcome) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dice: [Int] = [5, 2]
    @State private var spin: Double = 0
    @State private var rolling = false
    @State private var done = false
    @State private var hop = [0, 0]
    @State private var draw = false

    var body: some View {
        VStack(spacing: 16) {
            BRBonusStage {
                HStack(spacing: 56) {
                    ForEach(0..<2, id: \.self) { k in
                        VStack(spacing: 14) {
                            BRDieView(value: dice[k])
                                .rotationEffect(.degrees(rolling ? spin * (k == 0 ? 1 : -1) : 0))
                                .offset(y: rolling ? -10 * CGFloat(abs(sin(spin / 57))) : 0)
                                .boing(hop[k], height: 16)
                            Text(k == 0 ? "YOU" : "HOUSE").font(BonusLook.font(12, .bold)).tracking(1.4).foregroundStyle(BonusLook.label)
                        }
                    }
                }
                if draw {
                    Text("Tie – roll again")
                        .font(BonusLook.font(14, .bold)).foregroundStyle(BonusLook.brass)
                        .offset(y: 86)
                        .transition(.opacity)
                }
            }
            BRCandyRow(items: [.init(title: "Roll", candy: .green) { roll() }], focus: $focus, press: press, disabled: rolling || done)
        }
    }

    private func roll() {
        guard !rolling, !done else { return }
        rolling = true
        withAnimation { draw = false }
        let ticks: Int = reduceMotion ? 2 : 8
        for n in 0..<ticks {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09 * Double(n)) {
                dice = [Int.random(in: 1...6), Int.random(in: 1...6)]
                withAnimation(.linear(duration: 0.09)) { spin += 48 }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09 * Double(ticks) + 0.1) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { rolling = false; spin = 0 }
            if dice[0] == dice[1] {
                withAnimation { draw = true }
                return
            }
            done = true
            let won: Bool = dice[0] > dice[1]
            hop[won ? 0 : 1] += 1
            onResult(BonusOutcome(game: won ? show.yours : show.house, won: won, line: "\(dice[0]) against \(dice[1])."))
        }
    }
}

// MARK: 5 · Earlier or later

private struct BREarlierLaterGame: View {
    let show: BonusRoundShow
    @Binding var focus: Int
    let press: BonusPress
    let onResult: (BonusOutcome) -> Void
    @State private var answered = false

    var body: some View {
        VStack(spacing: 16) {
            if let pair = show.pair {
                HStack(spacing: 12) {
                    tile(pair.a, year: String(pair.aYear), hidden: false)
                    tile(pair.b, year: answered ? String(pair.bYear) : "?", hidden: !answered)
                }
                .frame(height: 200)
                BRCandyRow(items: [
                    .init(title: "↓ Earlier", candy: .blue) { answer(later: false) },
                    .init(title: "↑ Later", candy: .coral) { answer(later: true) }
                ], focus: $focus, press: press, disabled: answered)
            }
        }
    }

    private func tile(_ game: Game, year: String, hidden: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        // the tile decides its size; the cover only fills it (and is cut to it)
        return Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { CoverArt(game: game, style: .plain) }
            .overlay(LinearGradient(colors: [.black.opacity(hidden ? 0.45 : 0.2), .black.opacity(0.8)], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .topLeading) {
            VStack(alignment: .leading) {
                Text(game.title).font(BonusLook.font(14, .bold)).foregroundStyle(.white.opacity(0.92)).lineLimit(2)
                Spacer()
                Text(year)
                    .font(BonusLook.font(48, .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.3), radius: 0, y: 3)
                    // the “?” bobs gently while it waits (keyframes, no repeating state animation)
                    .keyframeAnimator(initialValue: CGFloat(0), repeating: hidden) { view, y in
                        view.offset(y: y)
                    } keyframes: { _ in
                        CubicKeyframe(-6, duration: 0.8)
                        CubicKeyframe(0, duration: 0.8)
                    }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.18), lineWidth: 1))
        .shadow(color: BonusLook.rgb(0x0a061e, 0.3), radius: 0, y: 5)
    }

    private func answer(later: Bool) {
        guard !answered, let pair = show.pair else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { answered = true }
        let won: Bool = later == (pair.bYear > pair.aYear)
        onResult(BonusOutcome(game: won ? show.yours : show.house, won: won,
                              line: "\(pair.b.title) came out in \(pair.bYear). \(won ? "Right." : "Missed.")"))
    }
}

// MARK: 6 · Lucky wheel

private struct BRWheelGame: View {
    let show: BonusRoundShow
    @Binding var focus: Int
    let press: BonusPress
    let onResult: (BonusOutcome) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var angle: Double = 0
    @State private var spinning = false
    @State private var landed: Int?

    static let colors: [Color] = [0xb8615d, 0xc9a05a, 0x6f9e84, 0x6a8db8, 0x8a7cc0, 0xb07898].map { BonusLook.rgb($0) }

    var body: some View {
        let count: Int = show.wheel.count
        VStack(spacing: 16) {
            BRBonusStage(height: 230) {
                HStack(spacing: 22) {
                    ZStack {
                        BRBlobShadow(width: 130).offset(y: 92)
                        wheel(count)
                            .rotationEffect(.degrees(angle))
                        Circle().fill(RadialGradient(colors: [.white.opacity(0.18), .clear], center: UnitPoint(x: 0.35, y: 0.25), startRadius: 0, endRadius: 80))
                            .frame(width: 166, height: 166).allowsHitTesting(false)
                        Circle()
                            .fill(RadialGradient(colors: [BonusLook.rgb(0xefe6cc), BonusLook.rgb(0xd0b37a), BonusLook.rgb(0xa5844a)],
                                                 center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 20))
                            .frame(width: 32, height: 32)
                            .shadow(color: BonusLook.rgb(0x6e5428), radius: 0, y: 2)
                        BRPointer()
                            .fill(RadialGradient(colors: [BonusLook.rgb(0xd4908b), BonusLook.rgb(0xb4605d), BonusLook.rgb(0x8f4442)],
                                                 center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: 22))
                            .frame(width: 28, height: 34)
                            .shadow(color: BonusLook.rgb(0x5c2a2c), radius: 0, y: 2)
                            .offset(y: -94)
                    }
                    .frame(width: 190, height: 200)
                    // the six games on the wheel, by colour
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(0..<count, id: \.self) { i in
                            HStack(spacing: 8) {
                                Circle().fill(Self.colors[i % Self.colors.count]).frame(width: 10, height: 10)
                                Text(show.wheel[i].title)
                                    .font(BonusLook.font(13, landed == i ? .bold : .semibold))
                                    .foregroundStyle(landed == nil || landed == i ? .white : .white.opacity(0.35))
                                    .lineLimit(1)
                            }
                        }
                    }
                    .frame(maxWidth: 220, alignment: .leading)
                }
            }
            BRCandyRow(items: [.init(title: "Spin", candy: .coral) { spin(count) }], focus: $focus, press: press, disabled: spinning || landed != nil)
        }
    }

    private func wheel(_ count: Int) -> some View {
        Canvas { c, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius: CGFloat = size.width / 2
            let step: Double = 360 / Double(count)
            for i in 0..<count {
                var slice = Path()
                slice.move(to: center)
                slice.addArc(center: center, radius: radius, startAngle: .degrees(-90 + step * Double(i)),
                             endAngle: .degrees(-90 + step * Double(i + 1)), clockwise: false)
                slice.closeSubpath()
                c.fill(slice, with: .color(Self.colors[i % Self.colors.count]))
                var edge = Path()
                edge.move(to: center)
                edge.addLine(to: CGPoint(x: center.x + radius * CGFloat(cos((-90 + step * Double(i)) * .pi / 180)),
                                         y: center.y + radius * CGFloat(sin((-90 + step * Double(i)) * .pi / 180))))
                c.stroke(edge, with: .color(BonusLook.rgb(0xf0ecf6, 0.85)), lineWidth: 1.5)
            }
            c.fill(Circle().path(in: CGRect(origin: .zero, size: size)), with: .radialGradient(
                Gradient(colors: [.clear, .black.opacity(0.25)]), center: center, startRadius: radius * 0.55, endRadius: radius))
        }
        .frame(width: 166, height: 166)
        .overlay(Circle().strokeBorder(BonusLook.rgb(0xe6e2ee), lineWidth: 5).padding(-5))
        .shadow(color: BonusLook.rgb(0x0a061e, 0.3), radius: 0, y: 6)
    }

    private func spin(_ count: Int) {
        guard !spinning, landed == nil, count > 0 else { return }
        spinning = true
        let k: Int = Int.random(in: 0..<count)
        let step: Double = 360 / Double(count)
        // slice k's middle under the pointer at the top
        let target: Double = ceil(angle / 360) * 360 + 360 * 5 + (360 - (Double(k) * step + step / 2))
        let duration: Double = reduceMotion ? 0.5 : 3
        withAnimation(.timingCurve(0.15, 0.75, 0.1, 1, duration: duration)) { angle = target }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.05) {
            spinning = false
            withAnimation(.easeOut(duration: 0.3)) { landed = k }
            onResult(BonusOutcome(game: show.wheel[k], won: true, line: "The wheel has spoken."))
        }
    }
}

/// Teardrop pointer, tip down.
private struct BRPointer: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w: CGFloat = r.width
        p.move(to: CGPoint(x: r.midX, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.minX, y: r.minY + w / 2), control1: CGPoint(x: r.midX - w * 0.2, y: r.maxY - 6), control2: CGPoint(x: r.minX, y: r.minY + w * 0.85))
        p.addArc(center: CGPoint(x: r.midX, y: r.minY + w / 2), radius: w / 2, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addCurve(to: CGPoint(x: r.midX, y: r.maxY), control1: CGPoint(x: r.maxX, y: r.minY + w * 0.85), control2: CGPoint(x: r.midX + w * 0.2, y: r.maxY - 6))
        p.closeSubpath()
        return p
    }
}
