import SwiftUI
import AppKit
import WebKit
import Charts
@preconcurrency import UserNotifications

private func sendAppNotification(title: String, body: String) {
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
        guard granted else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        center.add(request)
    }
}

enum ActiveChartPopup: String, Identifiable {
    case weeklyAvgTime = "Weekly Average Time Distribution"
    case dueProjection = "7-Day Due Cards Workload Projection"
    case easeDistribution = "Ease Factor & Mastery Distribution"
    case cumulativeCreated = "Cumulative Flashcards Growth"
    
    var id: String { rawValue }
}

enum FlashcardMode {
    case start
    case review
    case add
    case manage
}

enum SessionPreset: String, CaseIterable, Identifiable {
    case short = "Short"
    case optimal = "Optimal"
    case long = "Long"
    case custom = "Custom"
    
    var id: String { rawValue }
    
    var baseCardCount: Int {
        switch self {
        case .short: return 10
        case .optimal: return 30
        case .long: return 60
        case .custom: return 25
        }
    }
}

enum SessionFocusFilter: String, CaseIterable, Identifiable {
    case allDue = "All Due Cards"
    case lowEase = "Weak Cards"
    
    var id: String { rawValue }
}

enum FlashcardSortOption: String, CaseIterable, Identifiable {
    case newestFirst = "Newest First"
    case oldestFirst = "Oldest First"
    case dueDateSoonest = "Due Date (Soonest)"
    case dueDateLatest = "Due Date (Latest)"
    case hardestFirst = "Hardest (Lowest Ease)"
    case easiestFirst = "Easiest (Highest Ease)"
    case intervalShortest = "Shortest Interval"
    case intervalLongest = "Longest Interval"
    case alphabeticalAZ = "Question (A–Z)"
    case alphabeticalZA = "Question (Z–A)"
    case flaggedFirst = "Flagged First"
    case moduleCode = "Module (A–Z)"
    
    var id: String { rawValue }
}

enum FlashcardStatusFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case flagged = "Flagged"
    case due = "Due"
    case untouched = "New"
    
    var id: String { rawValue }
}

struct FlashcardDeckOrganizer {
    static func plainPreviewText(_ raw: String) -> String {
        let cleaned = AILatexPlaceholder.cleanText(raw)
            .replacingOccurrences(of: "$$", with: " ")
        let collapsed = cleaned
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    static func plainSortKey(_ raw: String) -> String {
        var text = plainPreviewText(raw)
        let trimChars = CharacterSet(charactersIn: "$\\{}[]()\"' ")
        while let first = text.unicodeScalars.first, trimChars.contains(first) {
            text.unicodeScalars.removeFirst()
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    static func filterAndSort(
        _ cards: [Flashcard],
        query: String,
        statusFilter: FlashcardStatusFilter,
        sort: FlashcardSortOption,
        today: String,
        modulesDict: [Int: Module]
    ) -> [Flashcard] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        
        let filtered = cards.filter { card in
            switch statusFilter {
            case .all:
                break
            case .flagged:
                if !card.isFlagged { return false }
            case .due:
                if !card.nextReviewDate.isEmpty && card.nextReviewDate > today { return false }
            case .untouched:
                if !(card.repetitions == 0 && card.interval == 0) { return false }
            }
            
            if !trimmedQuery.isEmpty {
                let mod = modulesDict[card.moduleId]
                let matchesFront = card.front.localizedCaseInsensitiveContains(trimmedQuery)
                let matchesBack = card.back.localizedCaseInsensitiveContains(trimmedQuery)
                let matchesCode = mod?.code.localizedCaseInsensitiveContains(trimmedQuery) ?? false
                let matchesName = mod?.name.localizedCaseInsensitiveContains(trimmedQuery) ?? false
                if !(matchesFront || matchesBack || matchesCode || matchesName) {
                    return false
                }
            }
            return true
        }
        
        return filtered.sorted { lhs, rhs in
            switch sort {
            case .newestFirst:
                if lhs.createdDate != rhs.createdDate {
                    return lhs.createdDate > rhs.createdDate
                }
                return lhs.id > rhs.id
                
            case .oldestFirst:
                if lhs.createdDate != rhs.createdDate {
                    return lhs.createdDate < rhs.createdDate
                }
                return lhs.id < rhs.id
                
            case .dueDateSoonest:
                let ld = lhs.nextReviewDate.isEmpty ? "0000-00-00" : lhs.nextReviewDate
                let rd = rhs.nextReviewDate.isEmpty ? "0000-00-00" : rhs.nextReviewDate
                if ld != rd {
                    return ld < rd
                }
                if lhs.easeFactor != rhs.easeFactor {
                    return lhs.easeFactor < rhs.easeFactor
                }
                return lhs.id < rhs.id
                
            case .dueDateLatest:
                let ld = lhs.nextReviewDate.isEmpty ? "0000-00-00" : lhs.nextReviewDate
                let rd = rhs.nextReviewDate.isEmpty ? "0000-00-00" : rhs.nextReviewDate
                if ld != rd {
                    return ld > rd
                }
                return lhs.id > rhs.id
                
            case .hardestFirst:
                if lhs.easeFactor != rhs.easeFactor {
                    return lhs.easeFactor < rhs.easeFactor
                }
                if lhs.interval != rhs.interval {
                    return lhs.interval < rhs.interval
                }
                return lhs.id < rhs.id
                
            case .easiestFirst:
                if lhs.easeFactor != rhs.easeFactor {
                    return lhs.easeFactor > rhs.easeFactor
                }
                if lhs.interval != rhs.interval {
                    return lhs.interval > rhs.interval
                }
                return lhs.id < rhs.id
                
            case .intervalShortest:
                if lhs.interval != rhs.interval {
                    return lhs.interval < rhs.interval
                }
                if lhs.easeFactor != rhs.easeFactor {
                    return lhs.easeFactor < rhs.easeFactor
                }
                return lhs.id < rhs.id
                
            case .intervalLongest:
                if lhs.interval != rhs.interval {
                    return lhs.interval > rhs.interval
                }
                if lhs.easeFactor != rhs.easeFactor {
                    return lhs.easeFactor > rhs.easeFactor
                }
                return lhs.id < rhs.id
                
            case .alphabeticalAZ:
                let cmp = plainSortKey(lhs.front).localizedStandardCompare(plainSortKey(rhs.front))
                if cmp != .orderedSame {
                    return cmp == .orderedAscending
                }
                return lhs.id < rhs.id
                
            case .alphabeticalZA:
                let cmp = plainSortKey(lhs.front).localizedStandardCompare(plainSortKey(rhs.front))
                if cmp != .orderedSame {
                    return cmp == .orderedDescending
                }
                return lhs.id < rhs.id
                
            case .flaggedFirst:
                if lhs.isFlagged != rhs.isFlagged {
                    return lhs.isFlagged && !rhs.isFlagged
                }
                if lhs.createdDate != rhs.createdDate {
                    return lhs.createdDate > rhs.createdDate
                }
                return lhs.id > rhs.id
                
            case .moduleCode:
                let lc = modulesDict[lhs.moduleId]?.code ?? ""
                let rc = modulesDict[rhs.moduleId]?.code ?? ""
                let cmp = lc.localizedStandardCompare(rc)
                if cmp != .orderedSame {
                    return cmp == .orderedAscending
                }
                if lhs.createdDate != rhs.createdDate {
                    return lhs.createdDate > rhs.createdDate
                }
                return lhs.id < rhs.id
            }
        }
    }
    
    static func formatCardDate(_ rawDate: String, fallbackDate: String) -> String {
        let trimmed = rawDate.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = trimmed.isEmpty ? fallbackDate.trimmingCharacters(in: .whitespacesAndNewlines) : trimmed
        guard !candidate.isEmpty else { return "Today" }
        if let parsed = DatabaseManager.dateFormatter.date(from: candidate) {
            return DatabaseManager.fullDisplayFormatter.string(from: parsed)
        }
        return candidate
    }
    
    static func modulesForYear(_ modulesDict: [Int: Module], year: Int) -> [Module] {
        return modulesDict.values
            .filter { $0.year == year }
            .sorted { $0.code.localizedStandardCompare($1.code) == .orderedAscending }
    }
}

@MainActor
struct FlashcardRenderedPreviewBox: View {
    let rawText: String
    var isGenerating: Bool = false
    var placeholder: String = "Preview will appear here as you type."
    
    var body: some View {
        let clean = AILatexPlaceholder.cleanText(rawText)
        let showsPending = isGenerating || AILatexPlaceholder.hasPlaceholder(rawText)
        
        VStack(alignment: .leading, spacing: 8) {
            if !clean.isEmpty {
                if isLaTeX(clean) {
                    LaTeXView(latex: clean)
                } else {
                    Text(clean)
                        .font(.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            
            if showsPending {
                AILaTeXGeneratingView()
            } else if clean.isEmpty {
                Text(placeholder)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 4)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(NSColor.windowBackgroundColor))
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.secondary.opacity(0.16), lineWidth: 1)
        )
        .clipped()
    }
}

struct FlashcardScheduler {
    /// Shuffles cards while interleaving across modules in randomized round-robin waves
    /// so cards from the same module do not clump together in multi-module study mode.
    static func interleavedShuffle(_ cards: [Flashcard]) -> [Flashcard] {
        guard cards.count > 1 else { return cards }
        var byModule: [Int: [Flashcard]] = [:]
        for card in cards {
            byModule[card.moduleId, default: []].append(card)
        }
        if byModule.count <= 1 {
            return cards.shuffled()
        }
        for modId in byModule.keys {
            byModule[modId]?.shuffle()
        }
        var result: [Flashcard] = []
        result.reserveCapacity(cards.count)
        while !byModule.isEmpty {
            let activeModIds = Array(byModule.keys).shuffled()
            for modId in activeModIds {
                if var list = byModule[modId], !list.isEmpty {
                    result.append(list.removeFirst())
                    if list.isEmpty {
                        byModule.removeValue(forKey: modId)
                    } else {
                        byModule[modId] = list
                    }
                }
            }
        }
        return result
    }
    
    /// Builds a prioritized, randomized session deck that prevents 1-day interval cards
    /// from starving brand-new untouched cards (`repetitions == 0 && interval == 0`)
    /// and oldest overdue cards, then shuffles the chosen deck across modules.
    static func buildSessionDeck(
        candidates: [Flashcard],
        targetCount: Int,
        today: String,
        studyAhead: Bool,
        recentlyReviewedIds: Set<Int> = []
    ) -> [Flashcard] {
        guard !candidates.isEmpty else { return [] }
        let limit = targetCount > 0 ? min(targetCount, candidates.count) : candidates.count
        
        let freshPool = candidates.filter { !recentlyReviewedIds.contains($0.id) }
        let recentPool = candidates.filter { recentlyReviewedIds.contains($0.id) }
        
        var selected = selectPrioritizedCards(from: freshPool, count: limit, today: today, studyAhead: studyAhead)
        if selected.count < limit && !recentPool.isEmpty {
            let needed = limit - selected.count
            let fallback = selectPrioritizedCards(from: recentPool, count: needed, today: today, studyAhead: studyAhead)
            selected.append(contentsOf: fallback)
        }
        
        return interleavedShuffle(selected)
    }
    
    private static func selectPrioritizedCards(
        from pool: [Flashcard],
        count: Int,
        today: String,
        studyAhead: Bool
    ) -> [Flashcard] {
        guard !pool.isEmpty, count > 0 else { return [] }
        if pool.count <= count {
            return pool
        }
        
        if studyAhead {
            // Prioritize cards with fewer repetitions and earlier review dates, randomized within repetition tiers
            let groupedByReps = Dictionary(grouping: pool) { $0.repetitions }
            var ordered: [Flashcard] = []
            for reps in groupedByReps.keys.sorted() {
                if let tier = groupedByReps[reps] {
                    ordered.append(contentsOf: interleavedShuffle(tier))
                }
                if ordered.count >= count { break }
            }
            return Array(ordered.prefix(count))
        }
        
        // 1. Brand-new untouched cards (never reviewed once: repetitions == 0 && interval == 0)
        var untouched = interleavedShuffle(pool.filter { $0.repetitions == 0 && $0.interval == 0 })
        
        // 2. Overdue cards (already reviewed or scheduled in the past: nextReviewDate < today)
        let overdueRaw = pool.filter {
            !($0.repetitions == 0 && $0.interval == 0) &&
            !$0.nextReviewDate.isEmpty &&
            $0.nextReviewDate < today
        }
        // Group overdue cards by their due date (oldest first) and shuffle within each date bucket
        let overdueByDate = Dictionary(grouping: overdueRaw) { $0.nextReviewDate }
        var overdue: [Flashcard] = []
        for dateKey in overdueByDate.keys.sorted() {
            if let bucket = overdueByDate[dateKey] {
                overdue.append(contentsOf: interleavedShuffle(bucket))
            }
        }
        
        // 3. Due today (including yesterday's 1-day interval cards whose nextReviewDate == today)
        var dueToday = interleavedShuffle(pool.filter {
            !($0.repetitions == 0 && $0.interval == 0) &&
            ($0.nextReviewDate.isEmpty || $0.nextReviewDate >= today)
        })
        
        var chosen: [Flashcard] = []
        chosen.reserveCapacity(count)
        
        // Allocate up to 50% of session to untouched cards first so unseen cards are never starved
        let untouchedQuota = min(untouched.count, max(1, Int(ceil(Double(count) * 0.5))))
        if untouchedQuota > 0 {
            chosen.append(contentsOf: untouched.prefix(untouchedQuota))
            untouched.removeFirst(untouchedQuota)
        }
        
        // Next, fill from oldest overdue cards
        let remainingAfterUntouched = count - chosen.count
        if remainingAfterUntouched > 0 && !overdue.isEmpty {
            let takeOverdue = min(remainingAfterUntouched, overdue.count)
            chosen.append(contentsOf: overdue.prefix(takeOverdue))
            overdue.removeFirst(takeOverdue)
        }
        
        // Next, fill from cards due today
        let remainingAfterOverdue = count - chosen.count
        if remainingAfterOverdue > 0 && !dueToday.isEmpty {
            let takeToday = min(remainingAfterOverdue, dueToday.count)
            chosen.append(contentsOf: dueToday.prefix(takeToday))
            dueToday.removeFirst(takeToday)
        }
        
        // Finally, if slots still remain (e.g. >50% of due pool is brand-new untouched cards), top up from remaining untouched/overdue
        if chosen.count < count && !untouched.isEmpty {
            let needed = min(count - chosen.count, untouched.count)
            chosen.append(contentsOf: untouched.prefix(needed))
        }
        if chosen.count < count && !overdue.isEmpty {
            let needed = min(count - chosen.count, overdue.count)
            chosen.append(contentsOf: overdue.prefix(needed))
        }
        
        return chosen
    }
    
    private static func round1(_ value: Double) -> Double {
        return (value * 10.0).rounded() / 10.0
    }
    
    /// Calculates the next SM-2 review interval in days (to 1 decimal place) for the 5-button scale.
    /// Uses the card's ease factor directly on every review so no two cards with different ease/intervals show identical flat numbers.
    static func calculateNextInterval(card: Flashcard, quality: Int) -> Double {
        if quality == 1 {
            return 1.0
        }
        
        let effectiveReps = (card.repetitions == 0 && card.interval > 0) ? 1 : card.repetitions
        let ease = max(1.3, card.easeFactor)
        
        if effectiveReps == 0 {
            switch quality {
            case 2: return round1(max(1.2, 0.8 * ease)) // Hard (~2.0d at ease 2.5)
            case 3: return round1(max(2.0, 1.5 * ease)) // Good (~3.8d at ease 2.5)
            case 4: return round1(max(3.5, 2.5 * ease)) // Easy (~6.3d at ease 2.5)
            case 5: return round1(max(5.0, 3.8 * ease)) // Perfect (~9.5d at ease 2.5)
            default: return 1.0
            }
        }
        
        let base = max(card.interval, 1.8 + 0.6 * Double(effectiveReps))
        switch quality {
        case 2: // Hard
            return round1(max(card.interval + 0.8, base * 1.25))
        case 3: // Good
            return round1(max(card.interval + 1.5, base * ease))
        case 4: // Easy
            return round1(max(card.interval + 3.0, base * ease * 1.3))
        case 5: // Perfect
            return round1(max(card.interval + 5.0, base * ease * 1.6))
        default:
            return 1.0
        }
    }
    
    static func calculateNextRepetitions(card: Flashcard, quality: Int) -> Int {
        let effectiveReps = (card.repetitions == 0 && card.interval > 0) ? 1 : card.repetitions
        if quality >= 3 {
            return effectiveReps + 1
        } else if quality == 2 {
            // Hard means recalled with effort; keep progress at >= 1 so it does not reset like Again (1)
            return max(1, effectiveReps)
        } else {
            return 0
        }
    }
    
    /// Updates ease factor calibrated for a 5-button scale (where 3 = Good is neutral +0.00, not -0.14).
    static func calculateNextEaseFactor(currentEase: Double, quality: Int) -> Double {
        let delta: Double
        switch quality {
        case 1: delta = -0.20 // Again
        case 2: delta = -0.15 // Hard
        case 3: delta = 0.00  // Good (neutral — do not penalize ease on Good recall)
        case 4: delta = 0.10  // Easy
        case 5: delta = 0.15  // Perfect
        default: delta = 0.00
        }
        return max(1.3, currentEase + delta)
    }
}

struct FlipCardEffect<Back: View>: AnimatableModifier {
    var angle: Double
    let backView: Back
    
    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }
    
    func body(content: Content) -> some View {
        let normalizedAngle = angle.truncatingRemainder(dividingBy: 360)
        let positiveAngle = normalizedAngle < 0 ? normalizedAngle + 360 : normalizedAngle
        let isShowingFront = positiveAngle < 90 || positiveAngle > 270
        let lift = abs(sin(positiveAngle * .pi / 180.0))
        
        ZStack {
            content
                .opacity(isShowingFront ? 1.0 : 0.0)
                .allowsHitTesting(isShowingFront)
                .rotation3DEffect(
                    .degrees(angle),
                    axis: (x: 0.0, y: 1.0, z: 0.0),
                    perspective: 0.55
                )
            
            backView
                .opacity(isShowingFront ? 0.0 : 1.0)
                .allowsHitTesting(!isShowingFront)
                .rotation3DEffect(
                    .degrees(angle - 180.0),
                    axis: (x: 0.0, y: 1.0, z: 0.0),
                    perspective: 0.55
                )
        }
        .scaleEffect(1.0 + 0.025 * lift)
        .shadow(
            color: Color.black.opacity(0.08 + 0.07 * lift),
            radius: 6.0 + 9.0 * lift,
            x: 0,
            y: 3.0 + 6.0 * lift
        )
    }
}

struct FlipCardView: View {
    let front: String
    let back: String
    var isFlipped: Bool
    var isFlagged: Bool = false
    var moduleName: String? = nil
    var moduleCode: String? = nil
    var onToggleFlag: (() -> Void)? = nil
    
    @State private var isHoveringBadge: Bool = false
    
    private var moduleTooltip: String {
        if let code = moduleCode, !code.isEmpty, let name = moduleName, !name.isEmpty {
            return "\(code): \(name)"
        }
        return moduleName ?? moduleCode ?? "Module Context"
    }
    
    @ViewBuilder
    private var moduleBadge: some View {
        if let name = moduleName, !name.isEmpty {
            HStack(spacing: 5) {
                Image(systemName: "book.closed")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary)
                
                Text(name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.secondary.opacity(isHoveringBadge ? 0.16 : 0.08))
            .cornerRadius(6)
            .onHover { hovering in
                isHoveringBadge = hovering
            }
            .help(moduleTooltip)
        }
    }
    
    @ViewBuilder
    private var frontCard: some View {
        VStack {
            HStack(alignment: .center) {
                moduleBadge
                
                Spacer()
                
                if isFlagged {
                    Image(systemName: "flag.fill")
                        .foregroundColor(.purple)
                        .font(.system(size: 12))
                        .padding(.trailing, 2)
                }
            }
            .padding(.top, 12)
            .padding(.horizontal, 14)
            
            Spacer()
            ScrollView(.vertical, showsIndicators: false) {
                VStack {
                    if isLaTeX(front) {
                        LaTeXView(latex: front)
                            .padding(.horizontal, 20)
                    } else {
                        Text(front)
                            .font(.system(size: 20, weight: .medium))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 25)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 160, alignment: .center)
            }
            .frame(maxHeight: 190)
            Spacer()
            Text("Click to Flip")
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(NSColor.windowBackgroundColor))
        )
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(NSColor.controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
    
    @ViewBuilder
    private var backCard: some View {
        VStack {
            HStack(alignment: .center) {
                moduleBadge
                
                Spacer()
                
                if let onToggleFlag = onToggleFlag {
                    Button(action: onToggleFlag) {
                        HStack(spacing: 4) {
                            Image(systemName: isFlagged ? "flag.fill" : "flag")
                                .foregroundColor(isFlagged ? .purple : .secondary)
                            Text(isFlagged ? "Flagged" : "Flag")
                                .font(.caption)
                                .bold()
                                .foregroundColor(isFlagged ? .purple : .secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.purple.opacity(isFlagged ? 0.15 : 0.06))
                        .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                }
            }
            .padding(.top, 12)
            .padding(.horizontal, 14)
            
            Spacer()
            ScrollView(.vertical, showsIndicators: false) {
                VStack {
                    if isLaTeX(back) {
                        LaTeXView(latex: back)
                            .padding(.horizontal, 20)
                    } else {
                        Text(back)
                            .font(.system(size: 20, weight: .medium))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 25)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 160, alignment: .center)
            }
            .frame(maxHeight: 190)
            Spacer()
            Text("Click to Flip")
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(NSColor.windowBackgroundColor))
        )
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(NSColor.controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
    
    var body: some View {
        frontCard
            .modifier(
                FlipCardEffect(
                    angle: isFlipped ? 180.0 : 0.0,
                    backView: backCard
                )
            )
            .frame(height: 280)
            .frame(maxWidth: 520)
            .pointingHandCursor()
    }
}

struct MetricCardView: View {
    let title: String
    let value: String
    let subtitle: String
    let color: Color
    let onClick: (() -> Void)?
    
    @State private var isHovered: Bool = false
    
    init(title: String, value: String, subtitle: String, color: Color, onClick: (() -> Void)? = nil) {
        self.title = title
        self.value = value
        self.subtitle = subtitle
        self.color = color
        self.onClick = onClick
    }
    
    var body: some View {
        Button(action: {
            onClick?()
        }) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(title)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    
                    Spacer()
                    
                    if onClick != nil {
                        Image(systemName: "chart.bar.fill")
                            .font(.caption)
                            .foregroundColor(isHovered ? color : .secondary.opacity(0.6))
                    }
                }
                
                Text(value)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundColor(color)
                
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isHovered && onClick != nil ? color.opacity(0.5) : Color.secondary.opacity(0.12), lineWidth: isHovered && onClick != nil ? 1.5 : 1)
            )
            .shadow(color: isHovered && onClick != nil ? color.opacity(0.15) : Color.clear, radius: 4, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .onHover { hover in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hover
            }
        }
    }
}
struct PresetCardView: View {
    let cardCount: Int
    let estimatedMinutes: Int
    let isSelected: Bool
    let isRecommended: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("\(cardCount) Cards")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(isSelected ? .blue : .primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    
                    Spacer()
                    
                    if isRecommended {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10, weight: .bold))
                            .padding(4)
                            .background(Color.blue.opacity(0.18))
                            .foregroundColor(.blue)
                            .clipShape(Circle())
                            .help("Recommended Target")
                    }
                }
                
                Text("Est: ~\(estimatedMinutes) Mins")
                    .font(.system(.subheadline, design: .monospaced))
                    .bold()
                    .foregroundColor(isSelected ? .blue : .secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Color.blue.opacity(0.08) : Color(NSColor.controlBackgroundColor))
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isSelected ? Color.blue : Color.secondary.opacity(0.15), lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
    }
}

@MainActor
struct FlashcardsView: View {
    let activeModuleId: Int?
    var activeYear: Int = 1
    let mode: FlashcardMode
    let isExamMode: Bool
    var isActive: Bool = true
    var onClose: (() -> Void)? = nil
    
    @State private var currentMode: FlashcardMode = .start
    
    // Add Card State
    @State private var frontText: String = ""
    @State private var backText: String = ""
    @State private var showLatexHelper: Bool = false
    @StateObject private var latexHelper = LaTeXHelperController()
    @State private var isGeneratingFrontLatex: Bool = false
    @State private var isGeneratingBackLatex: Bool = false
    
    enum FocusField: Hashable {
        case front
        case back
    }
    @FocusState private var focusedField: FocusField?
    
    // Review State
    @State private var dueCards: [Flashcard] = []
    @State private var sessionCards: [Flashcard] = []
    @State private var currentCardIdx: Int = 0
    @State private var flippedCardKey: String? = nil
    
    private var isFlipped: Bool {
        guard currentCardIdx < sessionCards.count else { return false }
        return flippedCardKey == "\(sessionCards[currentCardIdx].id)_\(currentCardIdx)"
    }
    
    private func toggleCurrentCardFlip() {
        guard currentCardIdx < sessionCards.count else { return }
        let key = "\(sessionCards[currentCardIdx].id)_\(currentCardIdx)"
        if flippedCardKey == key {
            flippedCardKey = nil
        } else {
            flippedCardKey = key
        }
    }
    
    private func setCurrentCardFlipped(_ flipped: Bool) {
        guard currentCardIdx < sessionCards.count else { return }
        let key = "\(sessionCards[currentCardIdx].id)_\(currentCardIdx)"
        if flipped {
            flippedCardKey = key
        } else if flippedCardKey == key {
            flippedCardKey = nil
        }
    }
    @State private var fcTimerSeconds: Int = 0
    @State private var fcTimer: Timer?
    @State private var requeuedCount: Int = 0
    @State private var cardRequeueCounts: [Int: Int] = [:]
    @State private var recentSessionCardIds: Set<Int> = []
    
    // Session Presets & Settings State
    @State private var selectedPreset: SessionPreset = .optimal
    @State private var customCardCount: Int = 25
    @State private var targetCardCount: Int = 30
    @State private var targetSessionMinutes: Int = 15
    @State private var sessionFocusFilter: SessionFocusFilter = .allDue
    @State private var cardsReviewedInSession: Int = 0
    @State private var isSessionComplete: Bool = false
    @State private var allCards: [Flashcard] = []
    @State private var modulesDict: [Int: Module] = [:]
    
    // Idle 5-Minute Prompt & Graph Popups State
    @State private var secondsSinceLastCard: Int = 0
    @State private var showIdlePrompt: Bool = false
    @State private var activeChartPopup: ActiveChartPopup? = nil
    
    // Manage & Edit State
    @AppStorage("flashcard_manage_sort") private var manageSortRaw: String = FlashcardSortOption.newestFirst.rawValue
    @State private var selectedCards = Set<Flashcard.ID>()
    @State private var searchField: String = ""
    
    @State private var activeEditingCardId: Int? = nil
    @State private var editFrontText: String = ""
    @State private var editBackText: String = ""
    @State private var originalFrontText: String = ""
    @State private var originalBackText: String = ""
    @State private var justSavedFeedback: Bool = false
    
    @State private var showDeleteConfirmAlert: Bool = false
    @State private var pendingDeleteIds: [Int] = []
    @State private var batchTargetModuleId: Int = 0
    
    @State private var showManageLatexHelper: Bool = false
    @StateObject private var manageLatexHelper = LaTeXHelperController()
    @State private var isGeneratingManageFrontLatex: Bool = false
    @State private var isGeneratingManageBackLatex: Bool = false
    @FocusState private var manageFocusedField: FocusField?
    
    // Flagged Correction Queue State
    @State private var flaggedCorrectionQueue: [Flashcard] = []
    @State private var flaggedCardIdx: Int = 0
    @State private var isCorrectingFlaggedCards: Bool = false
    
    var body: some View {
        VStack(spacing: 0) {
            switch currentMode {
            case .start:
                startBody
            case .review:
                reviewBody
            case .add:
                addBody
            case .manage:
                manageBody
            }
        }
        .onAppear {
            loadModules()
            if currentMode != .review || sessionCards.isEmpty || isSessionComplete {
                currentMode = mode
            }
            if isActive {
                if currentMode == .review && !sessionCards.isEmpty && !isSessionComplete {
                    startTimer()
                } else {
                    loadInitialData()
                    if currentMode == .add {
                        setupFlaggedCorrectionQueue()
                        focusedField = .front
                    }
                }
            }
        }
        .onChange(of: currentMode) { _, newMode in
            if newMode != .review {
                loadInitialData()
            }
            if newMode == .add {
                setupFlaggedCorrectionQueue()
            }
        }
        .onChange(of: activeModuleId) { oldValue, newValue in
            if currentMode == .manage {
                commitPendingEditsIfValid()
                if isActive {
                    loadInitialData()
                }
            } else {
                currentMode = mode
                dueCards.removeAll()
                sessionCards.removeAll()
                isSessionComplete = false
                currentCardIdx = 0
                if isActive {
                    loadInitialData()
                }
            }
        }
        .onChange(of: activeYear) { oldValue, newValue in
            loadModules()
            if currentMode == .manage {
                commitPendingEditsIfValid()
            }
            if isActive {
                loadInitialData()
            }
        }
        .onChange(of: isActive) { oldValue, newValue in
            if newValue {
                if currentMode == .review && !sessionCards.isEmpty && !isSessionComplete {
                    startTimer()
                } else {
                    loadInitialData()
                    if mode == .add {
                        focusedField = .front
                    }
                }
            } else {
                fcTimer?.invalidate()
                logActiveSeconds()
            }
        }
        .onChange(of: sessionFocusFilter) { _, _ in
            if currentMode == .start {
                loadDueCards()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .modulesDidChange)) { _ in
            loadModules()
            if isActive && currentMode != .review {
                loadInitialData()
            }
        }
        .onDisappear {
            fcTimer?.invalidate()
            logActiveSeconds()
        }
    }
    
    private func loadModules() {
        let all = DatabaseManager.shared.getModules()
        self.modulesDict = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    }
    
    private func loadInitialData() {
        loadModules()
        if currentMode == .manage {
            loadAllCards()
            syncManageSelectionAfterDataChange()
        } else if currentMode == .review {
            // Already initialized in startNewSession; do not reload/wipe session cards
            if sessionCards.isEmpty && !isSessionComplete {
                loadDueCards()
            }
        } else {
            loadAllCards()
            loadDueCards()
        }
    }
    
    private func startTimer() {
        fcTimer?.invalidate()
        fcTimerSeconds = 0
        secondsSinceLastCard = 0
        showIdlePrompt = false
        
        fcTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            Task { @MainActor in
                guard !showIdlePrompt else { return }
                
                fcTimerSeconds += 1
                secondsSinceLastCard += 1
                
                if fcTimerSeconds % 10 == 0 {
                    DatabaseManager.shared.addStudyTime(flashcardsDelta: 10, problemsDelta: 0)
                    let modId = (currentCardIdx < sessionCards.count) ? sessionCards[currentCardIdx].moduleId : activeModuleId
                    if let modId = modId {
                        DatabaseManager.shared.addModuleStudyTime(moduleId: modId, flashcardsDelta: 10, problemsDelta: 0)
                    }
                }
                
                if secondsSinceLastCard >= 300 && !showIdlePrompt {
                    showIdlePrompt = true
                }
            }
        }
    }
    
    private func deductIdleTime(seconds: Int) {
        fcTimerSeconds = max(0, fcTimerSeconds - seconds)
        DatabaseManager.shared.addStudyTime(flashcardsDelta: -seconds, problemsDelta: 0)
        let modId = (currentCardIdx < sessionCards.count) ? sessionCards[currentCardIdx].moduleId : activeModuleId
        if let modId = modId {
            DatabaseManager.shared.addModuleStudyTime(moduleId: modId, flashcardsDelta: -seconds, problemsDelta: 0)
        }
    }
    
    private func logActiveSeconds() {
        let remainder = fcTimerSeconds % 10
        if remainder > 0 {
            DatabaseManager.shared.addStudyTime(flashcardsDelta: remainder, problemsDelta: 0)
            let modId = (currentCardIdx < sessionCards.count) ? sessionCards[currentCardIdx].moduleId : activeModuleId
            if let modId = modId {
                DatabaseManager.shared.addModuleStudyTime(moduleId: modId, flashcardsDelta: remainder, problemsDelta: 0)
            }
        }
    }
    
    private var weeklyAverageSecondsPerCard: Double {
        let calendar = Calendar.current
        let sevenDaysAgo = calendar.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        let dateStr = DatabaseManager.dateFormatter.string(from: sevenDaysAgo)
        
        let (avgFc, _) = DatabaseManager.shared.getAvgSolveTimes(timeframeStartDate: dateStr, moduleId: nil)
        return avgFc
    }
    
    private var weeklyAverageTimeFormatted: String {
        let avg = weeklyAverageSecondsPerCard
        if avg <= 0.0 {
            return "N/A"
        } else if avg < 60.0 {
            return String(format: "%.1fs", avg)
        } else {
            let mins = Int(avg) / 60
            let secs = Int(avg) % 60
            return "\(mins)m \(secs)s"
        }
    }
    
    private var averageSecondsPerCard: Double {
        let calendar = Calendar.current
        let thirtyDaysAgo = calendar.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        let dateStr = DatabaseManager.dateFormatter.string(from: thirtyDaysAgo)
        
        let (avgFc, _) = DatabaseManager.shared.getAvgSolveTimes(timeframeStartDate: dateStr, moduleId: nil)
        if avgFc >= 5.0 && avgFc <= 120.0 {
            return avgFc
        }
        return 30.0 // Default 30 seconds fallback per card
    }
    
    private func estimatedMinutes(forCardCount count: Int) -> Int {
        let seconds = Double(count) * averageSecondsPerCard
        return max(1, Int(ceil(seconds / 60.0)))
    }
    
    private func startNewSession(studyAhead: Bool = false) {
        if modulesDict.isEmpty {
            loadModules()
        }
        let cardCount = (selectedPreset == .custom) ? customCardCount : selectedPreset.baseCardCount
        targetCardCount = cardCount
        targetSessionMinutes = estimatedMinutes(forCardCount: cardCount)
        
        let targetModId = isExamMode ? activeModuleId : nil
        let targetYear = isExamMode ? nil : activeYear
        let today = formatDate(Date())
        var pool: [Flashcard] = []
        
        switch sessionFocusFilter {
        case .allDue:
            if studyAhead {
                pool = DatabaseManager.shared.getFlashcards(forYear: targetYear, forModuleId: targetModId, excludeCompletedExams: true)
            } else {
                pool = DatabaseManager.shared.getDueFlashcards(forYear: targetYear, forModuleId: targetModId, today: today, excludeCompletedExams: true)
            }
        case .lowEase:
            if studyAhead {
                let all = DatabaseManager.shared.getFlashcards(forYear: targetYear, forModuleId: targetModId, excludeCompletedExams: true)
                pool = all.filter { $0.easeFactor < 2.3 }
            } else {
                let due = DatabaseManager.shared.getDueFlashcards(forYear: targetYear, forModuleId: targetModId, today: today, excludeCompletedExams: true)
                pool = due.filter { $0.easeFactor < 2.3 }
            }
        }
        
        pool = FlashcardScheduler.buildSessionDeck(
            candidates: pool,
            targetCount: cardCount,
            today: today,
            studyAhead: studyAhead,
            recentlyReviewedIds: recentSessionCardIds
        )
        
        self.sessionCards = pool
        self.currentCardIdx = 0
        self.flippedCardKey = nil
        self.cardRequeueCounts.removeAll()
        self.cardsReviewedInSession = 0
        self.requeuedCount = 0
        self.isSessionComplete = false
        self.currentMode = .review
        startTimer()
    }
    
    private func formatSessionTime(_ totalSeconds: Int) -> String {
        let mins = totalSeconds / 60
        let secs = totalSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }
    
    // MARK: - Start Landing View
    
    private var excludedCompletedExamModules: [Module] {
        if isExamMode {
            if let modId = activeModuleId, let mod = modulesDict[modId], mod.isExamDone {
                return [mod]
            }
            return []
        }
        return modulesDict.values
            .filter { $0.year == activeYear && $0.isExamDone }
            .sorted { $0.code < $1.code }
    }
    
    private var startBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Flashcards")
                        .font(.title2)
                        .bold()
                    if !excludedCompletedExamModules.isEmpty {
                        HStack(spacing: 5) {
                            Image(systemName: isExamMode ? "checkmark.circle.fill" : "checkmark.circle")
                                .font(.caption2)
                                .foregroundColor(.green)
                            if isExamMode, let mod = excludedCompletedExamModules.first {
                                Text("Exam completed for \(mod.code) — excluded from practice")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            } else {
                                let codes = excludedCompletedExamModules.map(\.code).joined(separator: ", ")
                                Text("Excluding \(excludedCompletedExamModules.count) completed exam\(excludedCompletedExamModules.count == 1 ? "" : "s"): \(codes)")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                
                RatioTrackerBar(isExamMode: isExamMode)
                
                // Statistics Grid
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                    MetricCardView(
                        title: "Weekly Avg / Card",
                        value: weeklyAverageTimeFormatted,
                        subtitle: "7-day avg pace",
                        color: .blue,
                        onClick: { activeChartPopup = .weeklyAvgTime }
                    )
                    MetricCardView(
                        title: "Due for Review",
                        value: "\(dueCards.count)",
                        subtitle: "Ready for practice",
                        color: .orange,
                        onClick: { activeChartPopup = .dueProjection }
                    )
                    MetricCardView(
                        title: "Mastery Level",
                        value: calculateMasteryPercentage(),
                        subtitle: "Ease \u{2265} 2.2 & reps \u{2265} 1",
                        color: .green,
                        onClick: { activeChartPopup = .easeDistribution }
                    )
                    MetricCardView(
                        title: "Total Cards",
                        value: "\(allCards.count)",
                        subtitle: isExamMode ? "Selected module" : "Across Year \(activeYear) modules",
                        color: .purple,
                        onClick: { activeChartPopup = .cumulativeCreated }
                    )
                }
                
                // Session Setup & Target Duration Configurator
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Session Target Presets")
                            .font(.title3)
                            .bold()
                        
                        Spacer()
                        
                        Text("Pace: ~\(Int(averageSecondsPerCard))s / card")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    VStack(alignment: .leading, spacing: 14) {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                            ForEach(SessionPreset.allCases) { preset in
                                let count = (preset == .custom) ? customCardCount : preset.baseCardCount
                                let estMins = estimatedMinutes(forCardCount: count)
                                PresetCardView(
                                    cardCount: count,
                                    estimatedMinutes: estMins,
                                    isSelected: selectedPreset == preset,
                                    isRecommended: preset == .optimal
                                ) {
                                    selectedPreset = preset
                                }
                            }
                        }
                        
                        if selectedPreset == .custom {
                            HStack {
                                Text("Custom Card Target:")
                                    .font(.subheadline)
                                    .bold()
                                
                                Stepper("\(customCardCount) Cards", value: $customCardCount, in: 5...200, step: 5)
                                    .frame(width: 160)
                                
                                Text("Est: ~\(estimatedMinutes(forCardCount: customCardCount)) Mins")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.top, 4)
                        }
                        
                        HStack {
                            Text("Focus Filter:")
                                .font(.subheadline)
                                .bold()
                            
                            Picker("", selection: $sessionFocusFilter) {
                                ForEach(SessionFocusFilter.allCases) { filter in
                                    Text(filter.rawValue).tag(filter)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 260)
                        }
                        .padding(.top, 4)
                        
                        Divider()
                            .padding(.vertical, 4)
                        
                        let activeCount = (selectedPreset == .custom) ? customCardCount : selectedPreset.baseCardCount
                        
                        if dueCards.isEmpty {
                            VStack(spacing: 12) {
                                if allCards.isEmpty {
                                    HStack(spacing: 8) {
                                        Image(systemName: excludedCompletedExamModules.isEmpty ? "rectangle.stack" : "checkmark.circle.fill")
                                            .foregroundColor(excludedCompletedExamModules.isEmpty ? .secondary : .green)
                                            .font(.title3)
                                        Text(excludedCompletedExamModules.isEmpty ? "No Active Cards in Scope" : "Exam Completed — Module Excluded")
                                            .font(.headline)
                                            .foregroundColor(excludedCompletedExamModules.isEmpty ? .secondary : .primary)
                                        Spacer()
                                        Text("0 Active Cards")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    .padding(12)
                                    .background(Color.secondary.opacity(0.08))
                                    .cornerRadius(8)
                                } else {
                                    HStack(spacing: 8) {
                                        Image(systemName: "checkmark.seal.fill")
                                            .foregroundColor(.green)
                                            .font(.title3)
                                        Text("All Caught Up for Today")
                                            .font(.headline)
                                            .foregroundColor(.green)
                                        Spacer()
                                        Text("\(allCards.count) Total Cards In Deck")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    .padding(12)
                                    .background(Color.green.opacity(0.1))
                                    .cornerRadius(8)
                                }
                                
                                HStack(spacing: 12) {
                                    Button(action: {
                                        startNewSession(studyAhead: true)
                                    }) {
                                        HStack {
                                            Image(systemName: "bolt.fill")
                                            Text("Study Ahead (\(min(activeCount, allCards.count)) Cards • Extra Practice)")
                                                .font(.headline)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.large)
                                    .disabled(allCards.isEmpty)
                                    .pointingHandCursor()
                                }
                            }
                        } else {
                            Button(action: {
                                startNewSession(studyAhead: false)
                            }) {
                                HStack {
                                    Image(systemName: "play.circle.fill")
                                        .font(.title2)
                                    Text("Start Review Session (\(min(activeCount, dueCards.count)) of \(dueCards.count) Due • Est: ~\(estimatedMinutes(forCardCount: min(activeCount, dueCards.count))) Mins)")
                                        .font(.headline)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .pointingHandCursor()
                        }
                    }
                    .padding(16)
                    .background(Color(NSColor.controlBackgroundColor))
                    .cornerRadius(10)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.secondary.opacity(0.12), lineWidth: 1)
                    )
                }
            }
            .padding(24)
        }
        .sheet(item: $activeChartPopup) { popup in
            chartPopupSheet(for: popup)
        }
    }
    
    private func calculateMasteryPercentage() -> String {
        guard !allCards.isEmpty else { return "0%" }
        let mastered = allCards.filter { $0.repetitions >= 1 && $0.easeFactor >= 2.2 }.count
        let pct = Int(Double(mastered) / Double(allCards.count) * 100.0)
        return "\(pct)%"
    }
    
    // MARK: - Review Body
    
    private var reviewBody: some View {
        VStack(spacing: 15) {
            // 80/20 ratio tracker bar (above Back button)
            RatioTrackerBar(isExamMode: isExamMode)
                .padding(.horizontal)
                .padding(.top, 10)
            
            // Header Bar: Navigation & Progress
            HStack {
                Button(action: {
                    fcTimer?.invalidate()
                    logActiveSeconds()
                    sessionCards.removeAll()
                    currentMode = .start
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("Back")
                    }
                }
                .buttonStyle(.bordered)
                .pointingHandCursor()
                
                Spacer()
                
                Text("Cards Reviewed: \(cardsReviewedInSession)")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal)
            
            if isSessionComplete {
                sessionCompleteView
            } else if sessionCards.isEmpty {
                VStack {
                    Spacer()
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 64))
                        .foregroundColor(.green)
                        .padding(.bottom, 12)
                    
                    Text("All Caught Up!")
                        .font(.title2)
                        .bold()
                    
                    Text("No flashcards found for the selected session filter. Great job!")
                        .foregroundColor(.secondary)
                        .padding(.top, 4)
                    
                    Button("Return to Flashcard Centre") {
                        sessionCards.removeAll()
                        currentMode = .start
                    }
                    .buttonStyle(.borderedProminent)
                    .pointingHandCursor()
                    .padding(.top, 16)
                    
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if currentCardIdx < sessionCards.count {
                let card = sessionCards[currentCardIdx]
                VStack(spacing: 16) {
                    HStack {
                        Spacer()
                        
                        Text("Card \(currentCardIdx + 1) of \(sessionCards.count)")
                            .font(.headline)
                            .foregroundColor(.secondary)
                        
                        if requeuedCount > 0 {
                            Text("(+\(requeuedCount) re-queued)")
                                .font(.caption)
                                .bold()
                                .foregroundColor(.orange)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.12))
                                .cornerRadius(4)
                        }
                        
                        Spacer()
                    }
                    
                    let currentMod = modulesDict[card.moduleId]
                    let cardKey = "\(card.id)_\(currentCardIdx)"
                    let isCardFlipped = (flippedCardKey == cardKey)
                    
                    FlipCardView(
                        front: card.front,
                        back: card.back,
                        isFlipped: isCardFlipped,
                        isFlagged: card.isFlagged,
                        moduleName: currentMod?.name,
                        moduleCode: currentMod?.code,
                        onToggleFlag: { toggleCurrentCardFlag() }
                    )
                    .id(cardKey)
                    .transition(.opacity)
                    .pointingHandCursor()
                    .onTapGesture {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                            toggleCurrentCardFlip()
                        }
                    }
                    
                    if isFlipped {
                        // Rating buttons with next review estimate intervals
                        VStack(spacing: 10) {
                            Text("How well did you remember this?")
                                .font(.subheadline)
                                .bold()
                                .foregroundColor(.secondary)
                            
                            HStack(spacing: 8) {
                                Button(action: { rateRecall(quality: 1) }) {
                                    VStack(spacing: 2) {
                                        Text("1. Again").bold()
                                        Text(estimateNextReviewText(card: card, quality: 1))
                                            .font(.caption2)
                                            .opacity(0.85)
                                    }
                                    .frame(minWidth: 70)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                                .tint(.red)
                                .pointingHandCursor()
                                
                                Button(action: { rateRecall(quality: 2) }) {
                                    VStack(spacing: 2) {
                                        Text("2. Hard").bold()
                                        Text(estimateNextReviewText(card: card, quality: 2))
                                            .font(.caption2)
                                            .opacity(0.85)
                                    }
                                    .frame(minWidth: 70)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                                .tint(.orange)
                                .pointingHandCursor()
                                
                                Button(action: { rateRecall(quality: 3) }) {
                                    VStack(spacing: 2) {
                                        Text("3. Good").bold()
                                        Text(estimateNextReviewText(card: card, quality: 3))
                                            .font(.caption2)
                                            .opacity(0.85)
                                    }
                                    .frame(minWidth: 70)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                                .tint(.yellow)
                                .pointingHandCursor()
                                
                                Button(action: { rateRecall(quality: 4) }) {
                                    VStack(spacing: 2) {
                                        Text("4. Easy").bold()
                                        Text(estimateNextReviewText(card: card, quality: 4))
                                            .font(.caption2)
                                            .opacity(0.85)
                                    }
                                    .frame(minWidth: 70)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                                .tint(.blue)
                                .pointingHandCursor()
                                
                                Button(action: { rateRecall(quality: 5) }) {
                                    VStack(spacing: 2) {
                                        Text("5. Perfect").bold()
                                        Text(estimateNextReviewText(card: card, quality: 5))
                                            .font(.caption2)
                                            .opacity(0.85)
                                    }
                                    .frame(minWidth: 70)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                                .tint(.green)
                                .pointingHandCursor()
                            }
                        }
                        .transition(.opacity)
                    } else {
                        Button("Show Answer") {
                            withAnimation(.spring()) {
                                setCurrentCardFlipped(true)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .pointingHandCursor()
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(
            ZStack {
                if !sessionCards.isEmpty && currentCardIdx < sessionCards.count && !isSessionComplete {
                    Button("") {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                            toggleCurrentCardFlip()
                        }
                    }
                    .keyboardShortcut(.space, modifiers: [])
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    
                    if isFlipped {
                        Button("") { rateRecall(quality: 1) }
                            .keyboardShortcut("1", modifiers: [])
                            .opacity(0).frame(width: 0, height: 0)
                        
                        Button("") { rateRecall(quality: 2) }
                            .keyboardShortcut("2", modifiers: [])
                            .opacity(0).frame(width: 0, height: 0)
                        
                        Button("") { rateRecall(quality: 3) }
                            .keyboardShortcut("3", modifiers: [])
                            .opacity(0).frame(width: 0, height: 0)
                        
                        Button("") { rateRecall(quality: 4) }
                            .keyboardShortcut("4", modifiers: [])
                            .opacity(0).frame(width: 0, height: 0)
                        
                        Button("") { rateRecall(quality: 5) }
                            .keyboardShortcut("5", modifiers: [])
                            .opacity(0).frame(width: 0, height: 0)
                        
                        Button("") { toggleCurrentCardFlag() }
                            .keyboardShortcut("f", modifiers: [])
                            .opacity(0).frame(width: 0, height: 0)
                    }
                }
            }
        )
        .alert("Are you still there?", isPresented: $showIdlePrompt) {
            Button("I'm Still Here (Keep 5 Mins)") {
                secondsSinceLastCard = 0
                showIdlePrompt = false
            }
            Button("Deduct 5 Mins & Resume", role: .destructive) {
                deductIdleTime(seconds: 300)
                secondsSinceLastCard = 0
                showIdlePrompt = false
            }
            Button("Return to Flashcard Centre", role: .cancel) {
                deductIdleTime(seconds: 300)
                fcTimer?.invalidate()
                logActiveSeconds()
                showIdlePrompt = false
                sessionCards.removeAll()
                currentMode = .start
            }
        } message: {
            Text("You haven't reviewed a flashcard in 5 minutes. The timer is currently paused.")
        }
    }
    
    private var sessionCompleteView: some View {
        VStack(spacing: 20) {
            Spacer()
            
            Image(systemName: "star.fill")
                .font(.system(size: 64))
                .foregroundColor(.yellow)
            
            Text("Session Complete!")
                .font(.system(size: 28, weight: .bold))
            
            Text("Great job on completing your flashcard study session.")
                .foregroundColor(.secondary)
            
            VStack(spacing: 12) {
                HStack {
                    Text("Cards Reviewed:")
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("\(cardsReviewedInSession)").bold()
                }
                Divider()
                HStack {
                    Text("Total Session Time:")
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(formatSessionTime(fcTimerSeconds)).bold()
                }
                Divider()
                HStack {
                    Text("Session Goal:")
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(targetSessionMinutes == 0 ? "Unlimited" : "\(targetSessionMinutes) minutes").bold()
                }
            }
            .padding()
            .frame(maxWidth: 360)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.secondary.opacity(0.15), lineWidth: 1)
            )
            
            Button("Return to Flashcard Centre") {
                fcTimer?.invalidate()
                logActiveSeconds()
                sessionCards.removeAll()
                currentMode = .start
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(NSColor.windowBackgroundColor))
    }
    
    private func ratingButtonColor(_ score: Int) -> Color? {
        switch score {
        case 1: return .red
        case 2: return .orange
        case 3: return .yellow
        case 4: return .blue
        case 5: return .green
        default: return nil
        }
    }
    
    private func loadDueCards(limit: Int? = nil, studyAhead: Bool = false) {
        let today = formatDate(Date())
        let targetModId = isExamMode ? activeModuleId : nil
        let targetYear = isExamMode ? nil : activeYear
        var cards: [Flashcard] = []
        
        switch sessionFocusFilter {
        case .allDue:
            if studyAhead {
                cards = DatabaseManager.shared.getFlashcards(forYear: targetYear, forModuleId: targetModId, excludeCompletedExams: true)
            } else {
                cards = DatabaseManager.shared.getDueFlashcards(forYear: targetYear, forModuleId: targetModId, today: today, excludeCompletedExams: true)
            }
        case .lowEase:
            if studyAhead {
                let all = DatabaseManager.shared.getFlashcards(forYear: targetYear, forModuleId: targetModId, excludeCompletedExams: true)
                cards = all.filter { $0.easeFactor < 2.3 }
            } else {
                let due = DatabaseManager.shared.getDueFlashcards(forYear: targetYear, forModuleId: targetModId, today: today, excludeCompletedExams: true)
                cards = due.filter { $0.easeFactor < 2.3 }
            }
        }
        
        cards = FlashcardScheduler.buildSessionDeck(
            candidates: cards,
            targetCount: limit ?? cards.count,
            today: today,
            studyAhead: studyAhead,
            recentlyReviewedIds: recentSessionCardIds
        )
        
        self.dueCards = cards
    }
    
    private func calculateNextInterval(card: Flashcard, quality: Int) -> Double {
        return FlashcardScheduler.calculateNextInterval(card: card, quality: quality)
    }
    
    private func rateRecall(quality: Int) {
        guard currentCardIdx < sessionCards.count else { return }
        let card = sessionCards[currentCardIdx]
        
        // SM-2 Spaced Repetition Algorithm (5-button scale, 1-decimal-place interval)
        let interval = calculateNextInterval(card: card, quality: quality)
        let easeFactor = FlashcardScheduler.calculateNextEaseFactor(
            currentEase: card.easeFactor,
            quality: quality
        )
        let repetitions = FlashcardScheduler.calculateNextRepetitions(
            card: card,
            quality: quality
        )
        
        let calendar = Calendar.current
        let daysToAdd = max(1, Int(interval.rounded()))
        let nextReview = calendar.date(byAdding: .day, value: daysToAdd, to: Date()) ?? Date()
        let nextReviewStr = formatDate(nextReview)
        
        _ = DatabaseManager.shared.updateFlashcardReview(
            id: card.id,
            interval: interval,
            easeFactor: easeFactor,
            repetitions: repetitions,
            nextReviewDate: nextReviewStr
        )
        
        recentSessionCardIds.insert(card.id)
        
        // Log study activity with per-card solve duration
        let cardDuration = max(1, secondsSinceLastCard)
        DatabaseManager.shared.logActivity("flashcard", moduleId: card.moduleId, durationSeconds: cardDuration)
        secondsSinceLastCard = 0
        
        // If rating is 1 (Again), re-queue card into the latter portion of the remaining deck max 2 times (3 total views)
        if quality == 1 {
            let previousRequeues = cardRequeueCounts[card.id, default: 0]
            if previousRequeues < 2 {
                cardRequeueCounts[card.id] = previousRequeues + 1
                var updatedCard = card
                updatedCard.interval = interval
                updatedCard.easeFactor = easeFactor
                updatedCard.repetitions = repetitions
                updatedCard.nextReviewDate = nextReviewStr
                
                let remaining = sessionCards.count - (currentCardIdx + 1)
                if remaining >= 4 {
                    let minOffset = max(3, remaining / 2)
                    let insertIdx = Int.random(in: (currentCardIdx + 1 + minOffset)...sessionCards.count)
                    sessionCards.insert(updatedCard, at: insertIdx)
                } else {
                    sessionCards.append(updatedCard)
                }
                requeuedCount += 1
            }
        }
        
        // Advance: Card N stays on its answer while smoothly fading out, Card N+1 enters on its question
        withAnimation(.easeInOut(duration: 0.15)) {
            cardsReviewedInSession += 1
            if currentCardIdx + 1 < sessionCards.count {
                currentCardIdx += 1
            } else {
                isSessionComplete = true
                flippedCardKey = nil
                fcTimer?.invalidate()
                logActiveSeconds()
            }
        }
    }
    
    private func estimateNextReviewText(card: Flashcard, quality: Int) -> String {
        if quality == 1 {
            return "< 10m"
        }
        
        let interval = calculateNextInterval(card: card, quality: quality)
        if interval < 30.0 {
            return String(format: "%.1fd", interval)
        } else {
            let months = String(format: "%.1f", interval / 30.0)
            return "\(months)mo"
        }
    }
    
    private func toggleCurrentCardFlag() {
        guard currentCardIdx < sessionCards.count else { return }
        let card = sessionCards[currentCardIdx]
        let newFlag = !card.isFlagged
        _ = DatabaseManager.shared.setFlashcardFlag(id: card.id, isFlagged: newFlag)
        sessionCards[currentCardIdx].isFlagged = newFlag
        if let idx = dueCards.firstIndex(where: { $0.id == card.id }) {
            dueCards[idx].isFlagged = newFlag
        }
    }
    
    private func setupFlaggedCorrectionQueue() {
        let flagged = DatabaseManager.shared.getFlaggedFlashcards(
            forYear: activeModuleId == nil ? activeYear : nil,
            forModuleId: activeModuleId
        )
        self.flaggedCorrectionQueue = flagged
        self.flaggedCardIdx = 0
        if !flagged.isEmpty {
            self.isCorrectingFlaggedCards = true
            self.frontText = flagged[0].front
            self.backText = flagged[0].back
        } else {
            self.isCorrectingFlaggedCards = false
            self.frontText = ""
            self.backText = ""
        }
    }
    
    private func saveAndAdvanceFlaggedCard(unflag: Bool, cardId: Int) {
        _ = DatabaseManager.shared.updateFlashcard(
            id: cardId,
            front: frontText.trimmingCharacters(in: .whitespacesAndNewlines),
            back: backText.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        if unflag {
            _ = DatabaseManager.shared.setFlashcardFlag(id: cardId, isFlagged: false)
        }
        loadAllCards()
        
        let flaggedRemaining = DatabaseManager.shared.getFlaggedFlashcards(
            forYear: activeModuleId == nil ? activeYear : nil,
            forModuleId: activeModuleId
        )
        self.flaggedCorrectionQueue = flaggedRemaining
        
        if flaggedCardIdx < flaggedRemaining.count {
            self.frontText = flaggedRemaining[flaggedCardIdx].front
            self.backText = flaggedRemaining[flaggedCardIdx].back
        } else if !flaggedRemaining.isEmpty {
            self.flaggedCardIdx = 0
            self.frontText = flaggedRemaining[0].front
            self.backText = flaggedRemaining[0].back
        } else {
            self.isCorrectingFlaggedCards = false
            self.frontText = ""
            self.backText = ""
            self.focusedField = .front
        }
    }
    
    // MARK: - Add Card Body
    
    private var addBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if isCorrectingFlaggedCards && flaggedCardIdx < flaggedCorrectionQueue.count {
                    let card = flaggedCorrectionQueue[flaggedCardIdx]
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 8) {
                            Image(systemName: "flag.fill").foregroundColor(.purple)
                            Text("Correcting Flagged Card (\(flaggedCardIdx + 1) of \(flaggedCorrectionQueue.count))").font(.headline)
                            
                            if flaggedCorrectionQueue.count > 1 {
                                HStack(spacing: 4) {
                                    Button(action: {
                                        flaggedCardIdx = (flaggedCardIdx - 1 + flaggedCorrectionQueue.count) % flaggedCorrectionQueue.count
                                        frontText = flaggedCorrectionQueue[flaggedCardIdx].front
                                        backText = flaggedCorrectionQueue[flaggedCardIdx].back
                                    }) {
                                        Image(systemName: "chevron.left")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .pointingHandCursor()
                                    .accessibilityLabel("Previous flagged card")
                                    
                                    Button(action: {
                                        flaggedCardIdx = (flaggedCardIdx + 1) % flaggedCorrectionQueue.count
                                        frontText = flaggedCorrectionQueue[flaggedCardIdx].front
                                        backText = flaggedCorrectionQueue[flaggedCardIdx].back
                                    }) {
                                        Image(systemName: "chevron.right")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .pointingHandCursor()
                                    .accessibilityLabel("Next flagged card")
                                }
                            }
                            
                            Spacer()
                            Button("Skip to Create New Cards") {
                                isCorrectingFlaggedCards = false
                                frontText = ""
                                backText = ""
                                focusedField = .front
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .pointingHandCursor()
                        }
                        .padding(.bottom, 4)
                        
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Question (Front):").bold()
                                if isGeneratingFrontLatex {
                                    Spacer()
                                    HStack(spacing: 5) {
                                        ProgressView().controlSize(.small)
                                        Text("Generating LaTeX...")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                            
                            TextEditor(text: $frontText)
                                .font(.body)
                                .focused($focusedField, equals: .front)
                                .onKeyPress(.tab) {
                                    focusedField = .back
                                    return .handled
                                }
                                .frame(height: 80)
                                .padding(6)
                                .background(Color(NSColor.controlBackgroundColor))
                                .cornerRadius(6)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(Color.purple.opacity(0.4), lineWidth: 1)
                                )
                        }
                        
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Answer (Back):").bold()
                                if isGeneratingBackLatex {
                                    Spacer()
                                    HStack(spacing: 5) {
                                        ProgressView().controlSize(.small)
                                        Text("Generating LaTeX...")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                            
                            TextEditor(text: $backText)
                                .font(.body)
                                .focused($focusedField, equals: .back)
                                .onKeyPress(.tab) {
                                    focusedField = .front
                                    return .handled
                                }
                                .frame(height: 80)
                                .padding(6)
                                .background(Color(NSColor.controlBackgroundColor))
                                .cornerRadius(6)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(Color.purple.opacity(0.4), lineWidth: 1)
                                )
                        }
                        
                        // Live LaTeX Preview
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Live LaTeX Preview:").bold()
                            VStack(alignment: .leading, spacing: 10) {
                                if !frontText.isEmpty || !backText.isEmpty || isGeneratingFrontLatex || isGeneratingBackLatex {
                                    if !frontText.isEmpty || isGeneratingFrontLatex {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("Front:")
                                                .font(.caption)
                                                .bold()
                                                .foregroundColor(.secondary)
                                            FlashcardRenderedPreviewBox(
                                                rawText: frontText,
                                                isGenerating: isGeneratingFrontLatex
                                            )
                                        }
                                    }
                                    if !backText.isEmpty || isGeneratingBackLatex {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("Back:")
                                                .font(.caption)
                                                .bold()
                                                .foregroundColor(.secondary)
                                            FlashcardRenderedPreviewBox(
                                                rawText: backText,
                                                isGenerating: isGeneratingBackLatex
                                            )
                                        }
                                    }
                                } else {
                                    Text("Preview will appear here as you type.")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .padding(.vertical, 5)
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(NSColor.controlBackgroundColor).opacity(0.6))
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color.secondary.opacity(0.15), lineWidth: 1)
                            )
                        }
                        
                        HStack {
                            Button(action: {
                                showLatexHelper = true
                            }) {
                                 Label("LaTeX Helper", systemImage: "textformat.math")
                            }
                            .buttonStyle(.bordered)
                            .pointingHandCursor()
                            
                            Spacer()
                            
                            Button("Keep Flagged & Next") {
                                saveAndAdvanceFlaggedCard(unflag: false, cardId: card.id)
                            }
                            .buttonStyle(.bordered)
                            .pointingHandCursor()
                            
                            Button("Save & Unflag") {
                                saveAndAdvanceFlaggedCard(unflag: true, cardId: card.id)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.purple)
                            .pointingHandCursor()
                            .disabled(frontText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || backText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isGeneratingFrontLatex || isGeneratingBackLatex)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Create Flashcard")
                                .font(.title2)
                                .bold()
                            Spacer()
                            let flaggedRemaining = allCards.filter { $0.isFlagged }
                            if !flaggedRemaining.isEmpty {
                                Button("Review Flagged Cards (\(flaggedRemaining.count))") {
                                    setupFlaggedCorrectionQueue()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .pointingHandCursor()
                            }
                        }
                        
                        if activeModuleId == nil {
                            Text("Select a module in the sidebar first before adding cards.")
                                .foregroundColor(.red)
                                .padding(.vertical, 8)
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("Front Content:").bold()
                                    if isGeneratingFrontLatex {
                                        Spacer()
                                        HStack(spacing: 5) {
                                            ProgressView().controlSize(.small)
                                            Text("Generating LaTeX...")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                }
                                
                                TextEditor(text: $frontText)
                                    .font(.body)
                                    .focused($focusedField, equals: .front)
                                    .onKeyPress(.tab) {
                                        focusedField = .back
                                        return .handled
                                    }
                                    .frame(height: 80)
                                    .padding(6)
                                    .background(Color(NSColor.controlBackgroundColor))
                                    .cornerRadius(6)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
                                     )
                            }
                            
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("Back Content:").bold()
                                    if isGeneratingBackLatex {
                                        Spacer()
                                        HStack(spacing: 5) {
                                            ProgressView().controlSize(.small)
                                            Text("Generating LaTeX...")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                }
                                
                                TextEditor(text: $backText)
                                    .font(.body)
                                    .focused($focusedField, equals: .back)
                                    .onKeyPress(.tab) {
                                        focusedField = .front
                                        return .handled
                                    }
                                    .frame(height: 80)
                                    .padding(6)
                                    .background(Color(NSColor.controlBackgroundColor))
                                    .cornerRadius(6)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
                                     )
                            }
                            
                            // Live LaTeX Preview
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Live LaTeX Preview:").bold()
                                VStack(alignment: .leading, spacing: 10) {
                                    if !frontText.isEmpty || !backText.isEmpty || isGeneratingFrontLatex || isGeneratingBackLatex {
                                        if !frontText.isEmpty || isGeneratingFrontLatex {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text("Front:")
                                                    .font(.caption)
                                                    .bold()
                                                    .foregroundColor(.secondary)
                                                FlashcardRenderedPreviewBox(
                                                    rawText: frontText,
                                                    isGenerating: isGeneratingFrontLatex
                                                )
                                            }
                                        }
                                        if !backText.isEmpty || isGeneratingBackLatex {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text("Back:")
                                                    .font(.caption)
                                                    .bold()
                                                    .foregroundColor(.secondary)
                                                FlashcardRenderedPreviewBox(
                                                    rawText: backText,
                                                    isGenerating: isGeneratingBackLatex
                                                )
                                            }
                                        }
                                    } else {
                                        Text("Preview will appear here as you type.")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .padding(.vertical, 5)
                                    }
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(NSColor.controlBackgroundColor).opacity(0.6))
                                .cornerRadius(8)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color.secondary.opacity(0.15), lineWidth: 1)
                                )
                            }
                            
                            HStack {
                                Button(action: {
                                    showLatexHelper = true
                                }) {
                                     Label("LaTeX Helper", systemImage: "textformat.math")
                                }
                                .buttonStyle(.bordered)
                                .pointingHandCursor()
                                
                                Spacer()
                                
                                Button(action: {
                                    saveCard()
                                }) {
                                    Text("Add Flashcard")
                                        .padding(.horizontal, 15)
                                }
                                .buttonStyle(.borderedProminent)
                                .pointingHandCursor()
                                .disabled(frontText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || backText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isGeneratingFrontLatex || isGeneratingBackLatex)
                            }
                        }
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 800, alignment: .leading)
        }
        .sheet(isPresented: $showLatexHelper) {
            LaTeXHelperSheet(
                isPresented: $showLatexHelper,
                controller: latexHelper,
                actions: [
                    LaTeXTargetAction(
                        id: "front",
                        title: "Paste to Front Content",
                        pendingTitle: "Paste to Front & Continue",
                        isProminent: false,
                        onWillQueueInBackground: {
                            isGeneratingFrontLatex = true
                            focusedField = .front
                        },
                        onComplete: { wrapped in
                            AILatexPlaceholder.replaceOrAppend(in: &frontText, with: wrapped)
                            isGeneratingFrontLatex = false
                            sendAppNotification(title: "LaTeX Ready", body: "AI generated equation inserted into flashcard.")
                        },
                        onFailure: { isMissingVision in
                            cleanUpPendingPlaceholders()
                            if isMissingVision {
                                sendAppNotification(title: "Vision Model Missing", body: "Please configure or pull a vision model on your AI server.")
                            } else {
                                sendAppNotification(title: "LaTeX Failed", body: "Could not translate equation. Check AI connection.")
                            }
                        }
                    ),
                    LaTeXTargetAction(
                        id: "back",
                        title: "Paste to Back Content",
                        pendingTitle: "Paste to Back & Continue",
                        isProminent: true,
                        onWillQueueInBackground: {
                            isGeneratingBackLatex = true
                            focusedField = .back
                        },
                        onComplete: { wrapped in
                            AILatexPlaceholder.replaceOrAppend(in: &backText, with: wrapped)
                            isGeneratingBackLatex = false
                            sendAppNotification(title: "LaTeX Ready", body: "AI generated equation inserted into flashcard.")
                        },
                        onFailure: { isMissingVision in
                            cleanUpPendingPlaceholders()
                            if isMissingVision {
                                sendAppNotification(title: "Vision Model Missing", body: "Please configure or pull a vision model on your AI server.")
                            } else {
                                sendAppNotification(title: "LaTeX Failed", body: "Could not translate equation. Check AI connection.")
                            }
                        }
                    )
                ]
            )
        }
    }
    
    private func saveCard() {
        guard let modId = activeModuleId else { return }
        let success = DatabaseManager.shared.addFlashcard(moduleId: modId, front: frontText, back: backText)
        if success {
            frontText = ""
            backText = ""
            focusedField = .front
            // Trigger feedback
            sendAppNotification(title: "Flashcard Added", body: "Successfully created new flashcard.")
        }
    }
    
    private func cleanUpPendingPlaceholders() {
        self.isGeneratingFrontLatex = false
        self.isGeneratingBackLatex = false
        self.frontText = AILatexPlaceholder.cleanText(self.frontText)
        self.backText = AILatexPlaceholder.cleanText(self.backText)
    }
    
    // MARK: - Manage Body
    
    private var manageSortOption: FlashcardSortOption {
        FlashcardSortOption(rawValue: manageSortRaw) ?? .newestFirst
    }
    
    private var currentYearModules: [Module] {
        FlashcardDeckOrganizer.modulesForYear(modulesDict, year: activeYear)
    }
    
    private var activeManageModuleId: Int? {
        guard let modId = activeModuleId,
              currentYearModules.contains(where: { $0.id == modId }) else {
            return nil
        }
        return modId
    }
    
    private var displayedManageCards: [Flashcard] {
        FlashcardDeckOrganizer.filterAndSort(
            allCards,
            query: searchField,
            statusFilter: .all,
            sort: manageSortOption,
            today: formatDate(Date()),
            modulesDict: modulesDict
        )
    }
    
    private var activeEditingCard: Flashcard? {
        guard let id = activeEditingCardId else { return nil }
        return allCards.first(where: { $0.id == id })
    }
    
    private var hasUnsavedEditChanges: Bool {
        guard activeEditingCardId != nil else { return false }
        return editFrontText != originalFrontText ||
               editBackText != originalBackText
    }
    
    private var isManageEditValid: Bool {
        !editFrontText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !editBackText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !isGeneratingManageFrontLatex &&
        !isGeneratingManageBackLatex
    }
    
    private var manageBody: some View {
        let cards = displayedManageCards
        let allSelected = !cards.isEmpty && cards.allSatisfy { selectedCards.contains($0.id) }
        
        return VStack(spacing: 0) {
            // Master-Detail Split View
            HStack(spacing: 0) {
                // Left Pane: Search, Sort, Question-Only Rendered LaTeX List & Footer
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        if onClose == nil && mode != .manage {
                            Button(action: {
                                commitPendingEditsIfValid()
                                currentMode = .start
                            }) {
                                Image(systemName: "chevron.left")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .pointingHandCursor()
                            .help("Back to Flashcards")
                            .accessibilityLabel("Back to Flashcards")
                        }
                        
                        // Search Field
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                            
                            TextField("Search flashcards...", text: $searchField)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12.5))
                            
                            if !searchField.isEmpty {
                                Button(action: { searchField = "" }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                                .pointingHandCursor()
                                .accessibilityLabel("Clear search")
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(6)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
                        )
                        
                        Menu {
                            ForEach(FlashcardSortOption.allCases) { opt in
                                Button(action: {
                                    manageSortRaw = opt.rawValue
                                }) {
                                    HStack {
                                        Text(opt.rawValue)
                                        if manageSortOption == opt {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.arrow.down")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("Sort")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color(NSColor.controlBackgroundColor))
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
                            )
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help("Sort: \(manageSortOption.rawValue)")
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 46)
                    .background(Color(NSColor.controlBackgroundColor).opacity(0.45))
                    
                    Divider()
                    
                    if cards.isEmpty {
                        VStack(spacing: 10) {
                            Spacer()
                            Image(systemName: "rectangle.stack.badge.minus")
                                .font(.system(size: 32))
                                .foregroundColor(.secondary.opacity(0.7))
                            Text(allCards.isEmpty ? "No flashcards in this scope" : "No matching flashcards")
                                .font(.subheadline)
                                .bold()
                                .foregroundColor(.secondary)
                            if !searchField.isEmpty {
                                Button("Clear Search") {
                                    searchField = ""
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .pointingHandCursor()
                            }
                            Spacer()
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding()
                    } else {
                        ScrollViewReader { proxy in
                            ScrollView {
                                LazyVStack(spacing: 6) {
                                    ForEach(cards) { card in
                                        FlashcardManagerRowView(
                                            card: card,
                                            module: modulesDict[card.moduleId],
                                            showModulePill: activeManageModuleId == nil,
                                            isSelected: selectedCards.contains(card.id),
                                            today: formatDate(Date()),
                                            onSelect: {
                                                handleManageRowClick(cardId: card.id, in: cards)
                                            },
                                            onToggleFlag: {
                                                toggleFlagInManage(card: card)
                                            },
                                            onExport: {
                                                exportCardsAsCSV([card])
                                            },
                                            onRequestDelete: {
                                                pendingDeleteIds = [card.id]
                                                showDeleteConfirmAlert = true
                                            }
                                        )
                                        .id(card.id)
                                    }
                                }
                                .padding(10)
                            }
                            .onChange(of: activeEditingCardId) { _, newId in
                                if let targetId = newId {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        proxy.scrollTo(targetId, anchor: .center)
                                    }
                                }
                            }
                        }
                    }
                    
                    Divider()
                    
                    // Left Pane Footer
                    HStack(spacing: 8) {
                        Button(allSelected ? "Deselect All" : "Select All") {
                            if allSelected {
                                selectedCards.removeAll()
                            } else {
                                commitPendingEditsIfValid()
                                selectedCards = Set(cards.map(\.id))
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(cards.isEmpty)
                        .pointingHandCursor()
                        
                        Spacer()
                        
                        Button(action: {
                            let exportPool = selectedCards.count > 1
                                ? cards.filter { selectedCards.contains($0.id) }
                                : cards
                            exportCardsAsCSV(exportPool)
                        }) {
                            Label(selectedCards.count > 1 ? "Export (\(selectedCards.count))" : "Export CSV", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(cards.isEmpty)
                        .pointingHandCursor()
                        
                        Button(action: {
                            let targets = selectedCards.isEmpty
                                ? (activeEditingCardId.map { [$0] } ?? [])
                                : Array(selectedCards)
                            guard !targets.isEmpty else { return }
                            pendingDeleteIds = targets
                            showDeleteConfirmAlert = true
                        }) {
                            Image(systemName: "trash")
                                .foregroundColor(selectedCards.isEmpty && activeEditingCardId == nil ? .secondary : .red)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(selectedCards.isEmpty && activeEditingCardId == nil)
                        .pointingHandCursor()
                        .help("Delete selected flashcard(s)")
                        .accessibilityLabel("Delete selected flashcards")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color(NSColor.controlBackgroundColor).opacity(0.4))
                }
                .frame(width: 340)
                
                Divider()
                
                // Right Pane: Inline Editor / Batch Actions / Empty State
                Group {
                    if selectedCards.count > 1 {
                        FlashcardBatchActionsPane(
                            selectedCount: selectedCards.count,
                            modules: currentYearModules,
                            targetModuleId: $batchTargetModuleId,
                            onFlagAll: {
                                setFlagForSelectedCards(true)
                            },
                            onUnflagAll: {
                                setFlagForSelectedCards(false)
                            },
                            onMoveToModule: {
                                moveSelectedCardsToModule(batchTargetModuleId)
                            },
                            onExportCSV: {
                                let exportList = cards.filter { selectedCards.contains($0.id) }
                                exportCardsAsCSV(exportList)
                            },
                            onRequestDelete: {
                                pendingDeleteIds = Array(selectedCards)
                                showDeleteConfirmAlert = true
                            },
                            onEditFirst: {
                                if let firstCard = cards.first(where: { selectedCards.contains($0.id) }) {
                                    selectedCards = [firstCard.id]
                                }
                            },
                            onDone: { closeManageEditor() }
                        )
                    } else if let editing = activeEditingCard,
                              let currentIndex = cards.firstIndex(where: { $0.id == editing.id }) {
                        FlashcardInlineEditorPane(
                            card: editing,
                            cardIndex: currentIndex,
                            totalCount: cards.count,
                            frontText: $editFrontText,
                            backText: $editBackText,
                            focusedField: $manageFocusedField,
                            hasUnsavedChanges: hasUnsavedEditChanges,
                            justSaved: justSavedFeedback,
                            isEditValid: isManageEditValid,
                            isGeneratingFrontLatex: isGeneratingManageFrontLatex,
                            isGeneratingBackLatex: isGeneratingManageBackLatex,
                            today: formatDate(Date()),
                            onPrev: { navigateManageCard(delta: -1) },
                            onNext: { navigateManageCard(delta: 1) },
                            onToggleFlag: { toggleFlagInManage(card: editing) },
                            onRequestDelete: {
                                pendingDeleteIds = [editing.id]
                                showDeleteConfirmAlert = true
                            },
                            onOpenLatexHelper: { showManageLatexHelper = true },
                            onRevert: { revertCurrentManageCard() },
                            onSave: { saveCurrentManageCard() },
                            onDone: { closeManageEditor() }
                        )
                    } else {
                        VStack(spacing: 0) {
                            Spacer()
                            
                            VStack(spacing: 12) {
                                Image(systemName: "square.and.pencil")
                                    .font(.system(size: 40))
                                    .foregroundColor(.secondary.opacity(0.7))
                                Text("Select a flashcard to edit")
                                    .font(.headline)
                                    .foregroundColor(.secondary)
                                Text("Choose a card from the list on the left.")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                            .padding()
                            
                            Spacer()
                            
                            Divider()
                            
                            HStack {
                                Spacer()
                                Button("Done", action: closeManageEditor)
                                    .buttonStyle(.borderedProminent)
                                    .pointingHandCursor()
                                    .keyboardShortcut(.return, modifiers: .command)
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
                            .background(Color(NSColor.controlBackgroundColor).opacity(0.45))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(NSColor.windowBackgroundColor))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onChange(of: manageSortRaw) { _, _ in
            guard currentMode == .manage else { return }
            syncManageSelectionAfterDataChange()
        }
        .onChange(of: searchField) { _, _ in
            guard currentMode == .manage else { return }
            syncManageSelectionAfterDataChange()
        }
        .onChange(of: selectedCards) { _, newSelection in
            guard currentMode == .manage else { return }
            if newSelection.count == 1, let targetId = newSelection.first {
                if targetId != activeEditingCardId {
                    commitPendingEditsIfValid()
                    loadCardIntoEditor(id: targetId)
                }
            } else if newSelection.count > 1 {
                commitPendingEditsIfValid()
                activeEditingCardId = nil
                if batchTargetModuleId == 0 || !currentYearModules.contains(where: { $0.id == batchTargetModuleId }) {
                    batchTargetModuleId = (activeModuleId.flatMap { id in currentYearModules.contains(where: { $0.id == id }) ? id : nil }) ?? currentYearModules.first?.id ?? 0
                }
            } else {
                commitPendingEditsIfValid()
                activeEditingCardId = nil
            }
        }
        .alert(
            pendingDeleteIds.count == 1 ? "Delete Flashcard?" : "Delete \(pendingDeleteIds.count) Flashcards?",
            isPresented: $showDeleteConfirmAlert
        ) {
            Button("Delete", role: .destructive) {
                performPendingDeletes()
            }
            Button("Cancel", role: .cancel) {
                pendingDeleteIds.removeAll()
            }
        } message: {
            Text("This permanently removes the selected flashcard\(pendingDeleteIds.count == 1 ? "" : "s") and cannot be undone.")
        }
        .sheet(isPresented: $showManageLatexHelper) {
            LaTeXHelperSheet(
                isPresented: $showManageLatexHelper,
                controller: manageLatexHelper,
                showCopyButton: false,
                actions: [
                    LaTeXTargetAction(
                        id: "front",
                        title: "Paste to Front Content",
                        pendingTitle: "Paste to Front & Continue",
                        isProminent: false,
                        onWillQueueInBackground: {
                            isGeneratingManageFrontLatex = true
                            manageFocusedField = .front
                        },
                        onComplete: { wrapped in
                            AILatexPlaceholder.replaceOrAppend(in: &editFrontText, with: wrapped)
                            isGeneratingManageFrontLatex = false
                            sendAppNotification(title: "LaTeX Ready", body: "AI generated equation inserted into flashcard.")
                        },
                        onFailure: { isMissingVision in
                            cleanUpPendingManagePlaceholders()
                            if isMissingVision {
                                sendAppNotification(title: "Vision Model Missing", body: "Please configure or pull a vision model on your AI server.")
                            } else {
                                sendAppNotification(title: "LaTeX Failed", body: "Could not translate equation. Check AI connection.")
                            }
                        }
                    ),
                    LaTeXTargetAction(
                        id: "back",
                        title: "Paste to Back Content",
                        pendingTitle: "Paste to Back & Continue",
                        isProminent: true,
                        onWillQueueInBackground: {
                            isGeneratingManageBackLatex = true
                            manageFocusedField = .back
                        },
                        onComplete: { wrapped in
                            AILatexPlaceholder.replaceOrAppend(in: &editBackText, with: wrapped)
                            isGeneratingManageBackLatex = false
                            sendAppNotification(title: "LaTeX Ready", body: "AI generated equation inserted into flashcard.")
                        },
                        onFailure: { isMissingVision in
                            cleanUpPendingManagePlaceholders()
                            if isMissingVision {
                                sendAppNotification(title: "Vision Model Missing", body: "Please configure or pull a vision model on your AI server.")
                            } else {
                                sendAppNotification(title: "LaTeX Failed", body: "Could not translate equation. Check AI connection.")
                            }
                        }
                    )
                ]
            )
        }
    }
    
    private func handleManageRowClick(cardId: Int, in cards: [Flashcard]) {
        let modifiers = NSEvent.modifierFlags
        if modifiers.contains(.command) {
            if selectedCards.contains(cardId) {
                selectedCards.remove(cardId)
            } else {
                selectedCards.insert(cardId)
            }
        } else if modifiers.contains(.shift),
                  let anchorId = activeEditingCardId ?? selectedCards.first,
                  let anchorIdx = cards.firstIndex(where: { $0.id == anchorId }),
                  let targetIdx = cards.firstIndex(where: { $0.id == cardId }) {
            let lower = min(anchorIdx, targetIdx)
            let upper = max(anchorIdx, targetIdx)
            selectedCards = Set(cards[lower...upper].map(\.id))
        } else {
            selectedCards = [cardId]
        }
    }
    
    private func loadAllCards() {
        if currentMode == .manage {
            if let modId = activeManageModuleId {
                self.allCards = DatabaseManager.shared.getFlashcards(forYear: nil, forModuleId: modId)
            } else {
                self.allCards = DatabaseManager.shared.getFlashcards(forYear: activeYear, forModuleId: nil)
            }
        } else {
            let targetModId = isExamMode ? activeModuleId : nil
            let targetYear = isExamMode ? nil : activeYear
            self.allCards = DatabaseManager.shared.getFlashcards(forYear: targetYear, forModuleId: targetModId, excludeCompletedExams: true)
        }
    }
    
    private func loadCardIntoEditor(id: Int) {
        guard let card = allCards.first(where: { $0.id == id }) else {
            activeEditingCardId = nil
            return
        }
        activeEditingCardId = card.id
        editFrontText = card.front
        editBackText = card.back
        originalFrontText = card.front
        originalBackText = card.back
        justSavedFeedback = false
    }
    
    private func syncManageSelectionAfterDataChange() {
        let cards = displayedManageCards
        let visibleIds = Set(cards.map(\.id))
        let filteredSelection = selectedCards.intersection(visibleIds)
        
        if filteredSelection != selectedCards {
            selectedCards = filteredSelection
        }
        
        if selectedCards.isEmpty {
            if let firstId = cards.first?.id {
                selectedCards = [firstId]
                loadCardIntoEditor(id: firstId)
            } else {
                activeEditingCardId = nil
            }
        } else if selectedCards.count == 1, let onlyId = selectedCards.first {
            if activeEditingCardId != onlyId {
                loadCardIntoEditor(id: onlyId)
            }
        }
    }
    
    private func commitPendingEditsIfValid() {
        guard let cardId = activeEditingCardId,
              hasUnsavedEditChanges,
              isManageEditValid else { return }
        let trimmedFront = editFrontText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBack = editBackText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedFront.isEmpty, !trimmedBack.isEmpty else { return }
        
        if DatabaseManager.shared.updateFlashcard(id: cardId, front: trimmedFront, back: trimmedBack) {
            originalFrontText = trimmedFront
            originalBackText = trimmedBack
            editFrontText = trimmedFront
            editBackText = trimmedBack
            loadAllCards()
        }
    }
    
    private func saveCurrentManageCard() {
        guard let cardId = activeEditingCardId, isManageEditValid else { return }
        let trimmedFront = editFrontText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBack = editBackText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedFront.isEmpty, !trimmedBack.isEmpty else { return }
        
        if hasUnsavedEditChanges {
            _ = DatabaseManager.shared.updateFlashcard(id: cardId, front: trimmedFront, back: trimmedBack)
            originalFrontText = trimmedFront
            originalBackText = trimmedBack
            editFrontText = trimmedFront
            editBackText = trimmedBack
            loadAllCards()
        }
        
        justSavedFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            justSavedFeedback = false
        }
    }
    
    private func revertCurrentManageCard() {
        editFrontText = originalFrontText
        editBackText = originalBackText
        justSavedFeedback = false
    }
    
    private func navigateManageCard(delta: Int) {
        let cards = displayedManageCards
        guard !cards.isEmpty else { return }
        commitPendingEditsIfValid()
        
        let currentIdx = cards.firstIndex(where: { $0.id == activeEditingCardId }) ?? 0
        let nextIdx = max(0, min(cards.count - 1, currentIdx + delta))
        let targetId = cards[nextIdx].id
        selectedCards = [targetId]
        loadCardIntoEditor(id: targetId)
    }
    
    private func closeManageEditor() {
        commitPendingEditsIfValid()
        if let onClose = onClose {
            onClose()
        } else {
            currentMode = .start
        }
    }
    
    private func toggleFlagInManage(card: Flashcard) {
        _ = DatabaseManager.shared.setFlashcardFlag(id: card.id, isFlagged: !card.isFlagged)
        loadAllCards()
        syncManageSelectionAfterDataChange()
    }
    
    private func setFlagForSelectedCards(_ flagged: Bool) {
        for cardId in selectedCards {
            _ = DatabaseManager.shared.setFlashcardFlag(id: cardId, isFlagged: flagged)
        }
        loadAllCards()
        syncManageSelectionAfterDataChange()
    }
    
    private func moveSelectedCardsToModule(_ moduleId: Int) {
        guard moduleId != 0 else { return }
        for cardId in selectedCards {
            _ = DatabaseManager.shared.updateFlashcardModule(id: cardId, moduleId: moduleId)
        }
        loadAllCards()
        syncManageSelectionAfterDataChange()
    }
    
    private func performPendingDeletes() {
        let idsToDelete = pendingDeleteIds
        pendingDeleteIds.removeAll()
        guard !idsToDelete.isEmpty else { return }
        
        let currentCards = displayedManageCards
        let nextCandidateId: Int? = {
            if idsToDelete.count == 1, let singleId = idsToDelete.first,
               let idx = currentCards.firstIndex(where: { $0.id == singleId }) {
                if idx + 1 < currentCards.count {
                    return currentCards[idx + 1].id
                } else if idx - 1 >= 0 {
                    return currentCards[idx - 1].id
                }
            }
            return nil
        }()
        
        for cardId in idsToDelete {
            _ = DatabaseManager.shared.deleteFlashcard(id: cardId)
            selectedCards.remove(cardId)
            if activeEditingCardId == cardId {
                activeEditingCardId = nil
            }
        }
        
        loadAllCards()
        if let candidate = nextCandidateId, displayedManageCards.contains(where: { $0.id == candidate }) {
            selectedCards = [candidate]
            loadCardIntoEditor(id: candidate)
        } else {
            syncManageSelectionAfterDataChange()
        }
    }
    
    private func cleanUpPendingManagePlaceholders() {
        self.isGeneratingManageFrontLatex = false
        self.isGeneratingManageBackLatex = false
        self.editFrontText = AILatexPlaceholder.cleanText(self.editFrontText)
        self.editBackText = AILatexPlaceholder.cleanText(self.editBackText)
    }
    
    private func exportCardsAsCSV(_ cardsToExport: [Flashcard]) {
        guard !cardsToExport.isEmpty else { return }
        
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.commaSeparatedText]
        savePanel.nameFieldStringValue = "flashcards_export.csv"
        savePanel.title = "Export Flashcards as CSV"
        
        savePanel.begin { response in
            if response == .OK, let url = savePanel.url {
                var csvText = ""
                for card in cardsToExport {
                    let front = card.front.replacingOccurrences(of: "\"", with: "\"\"")
                    let back = card.back.replacingOccurrences(of: "\"", with: "\"\"")
                    csvText += "\"\(front)\",\"\(back)\"\n"
                }
                try? csvText.write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }
    
    func wrapInLaTeXDelimiters(_ text: String) -> String {
        return LaTeXDelimiterHelper.wrap(text)
    }
    
    private func formatDate(_ date: Date) -> String {
        return DatabaseManager.dateFormatter.string(from: date)
    }
    
    @ViewBuilder
    private func chartPopupSheet(for popup: ActiveChartPopup) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(popup.rawValue)
                        .font(.title2)
                        .bold()
                    Text("Interactive visual analytics for your flashcard deck")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                Button("Done") {
                    activeChartPopup = nil
                }
                .buttonStyle(.borderedProminent)
            }
            
            Divider()
            
            let targetModId = isExamMode ? activeModuleId : nil
            let targetYear = isExamMode ? nil : activeYear
            switch popup {
            case .weeklyAvgTime:
                WeeklyAvgTimeChartView(moduleId: targetModId)
            case .dueProjection:
                DueProjectionChartView(year: targetYear, moduleId: targetModId, excludeCompletedExams: true)
            case .easeDistribution:
                EaseDistributionChartView(allCards: allCards)
            case .cumulativeCreated:
                CumulativeCreatedChartView(year: targetYear, moduleId: targetModId, excludeCompletedExams: true, allCards: allCards)
            }
        }
        .padding(24)
        .frame(width: 680, height: 500)
    }
}

// MARK: - Flashcard Metric Chart Views

@MainActor
struct WeeklyAvgTimeChartView: View {
    let moduleId: Int?
    
    @State private var timeBins: [(rangeLabel: String, count: Int)] = []
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Card Completion Time Distribution")
                        .font(.headline)
                }
                Spacer()
            }
            
            if timeBins.allSatisfy({ $0.count == 0 }) {
                VStack(spacing: 8) {
                    Image(systemName: "timer")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("No completion time logs recorded in the last 7 days.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
                .cornerRadius(10)
            } else {
                Chart {
                    ForEach(timeBins, id: \.rangeLabel) { bin in
                        BarMark(
                            x: .value("Time Range", bin.rangeLabel),
                            y: .value("Frequency", bin.count)
                        )
                        .foregroundStyle(Color.blue.gradient)
                        .cornerRadius(4)
                        .annotation(position: .top) {
                            if bin.count > 0 {
                                Text("\(bin.count)")
                                    .font(.caption2)
                                    .bold()
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
                .chartYAxisLabel("Frequency (Cards)")
                .chartXAxisLabel("Time per Flashcard")
                .padding()
                .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
                .cornerRadius(10)
            }
        }
        .onAppear {
            timeBins = DatabaseManager.shared.getWeeklyTimeDistribution(moduleId: moduleId)
        }
    }
}

@MainActor
struct DueProjectionChartView: View {
    var year: Int? = nil
    let moduleId: Int?
    var excludeCompletedExams: Bool = true
    
    @State private var projections: [(dayLabel: String, dateString: String, count: Int)] = []
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("7-Day Review Workload Projection")
                        .font(.headline)
                }
                Spacer()
            }
            
            Chart {
                ForEach(projections, id: \.dateString) { item in
                    BarMark(
                        x: .value("Day", item.dayLabel),
                        y: .value("Due Cards", item.count)
                    )
                    .foregroundStyle(Color.orange.gradient)
                    .cornerRadius(4)
                    .annotation(position: .top) {
                        Text("\(item.count)")
                            .font(.caption2)
                            .bold()
                            .foregroundColor(.orange)
                    }
                    
                    LineMark(
                        x: .value("Day", item.dayLabel),
                        y: .value("Due Cards", item.count)
                    )
                    .foregroundStyle(Color.orange)
                    .symbol(Circle())
                }
            }
            .chartYAxisLabel("Count of Due Cards")
            .chartXAxisLabel("Forecast Date")
            .padding()
            .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
            .cornerRadius(10)
        }
        .onAppear {
            projections = DatabaseManager.shared.getDueProjection(forYear: year, moduleId: moduleId, excludeCompletedExams: excludeCompletedExams)
        }
    }
}

@MainActor
struct EaseDistributionChartView: View {
    let allCards: [Flashcard]
    
    struct EaseBinItem: Identifiable {
        let id = UUID()
        let label: String
        let count: Int
        let color: Color
    }
    
    private var easeBins: [EaseBinItem] {
        let b1 = allCards.filter { $0.easeFactor < 1.5 }.count
        let b2 = allCards.filter { $0.easeFactor >= 1.5 && $0.easeFactor < 1.8 }.count
        let b3 = allCards.filter { $0.easeFactor >= 1.8 && $0.easeFactor < 2.1 }.count
        let b4 = allCards.filter { $0.easeFactor >= 2.1 && $0.easeFactor < 2.4 }.count
        let b5 = allCards.filter { $0.easeFactor >= 2.4 && $0.easeFactor < 2.7 }.count
        let b6 = allCards.filter { $0.easeFactor >= 2.7 }.count
        
        return [
            EaseBinItem(label: "< 1.5", count: b1, color: .red),
            EaseBinItem(label: "1.5 - 1.8", count: b2, color: .orange),
            EaseBinItem(label: "1.8 - 2.1", count: b3, color: .yellow),
            EaseBinItem(label: "2.1 - 2.4", count: b4, color: .teal),
            EaseBinItem(label: "2.4 - 2.7", count: b5, color: .green),
            EaseBinItem(label: "2.7+", count: b6, color: .blue)
        ]
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ease Factor & Mastery Breakdown")
                        .font(.headline)
                }
                Spacer()
            }
            
            Chart(easeBins) { bin in
                BarMark(
                    x: .value("Ease Level", bin.label),
                    y: .value("Cards", bin.count)
                )
                .foregroundStyle(bin.color.gradient)
                .cornerRadius(4)
                .annotation(position: .top) {
                    if bin.count > 0 {
                        Text("\(bin.count)")
                            .font(.caption2)
                            .bold()
                            .foregroundColor(.secondary)
                    }
                }
            }
            .chartYAxisLabel("Frequency (Cards)")
            .chartXAxisLabel("Ease Level Factor")
            .padding()
            .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
            .cornerRadius(10)
        }
    }
}

@MainActor
struct CumulativeCreatedChartView: View {
    var year: Int? = nil
    let moduleId: Int?
    var excludeCompletedExams: Bool = true
    let allCards: [Flashcard]
    
    @State private var cumulativeData: [(dateLabel: String, count: Int)] = []
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cumulative Flashcard Growth")
                        .font(.headline)
                }
                Spacer()
            }
            
            if cumulativeData.isEmpty {
                VStack {
                    Spacer()
                    Text("No creation history recorded.")
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Chart {
                    ForEach(cumulativeData, id: \.dateLabel) { item in
                        AreaMark(
                            x: .value("Date", item.dateLabel),
                            y: .value("Total Cards", item.count)
                        )
                        .foregroundStyle(LinearGradient(colors: [Color.purple.opacity(0.5), Color.purple.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                        
                        LineMark(
                            x: .value("Date", item.dateLabel),
                            y: .value("Total Cards", item.count)
                        )
                        .foregroundStyle(Color.purple)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                        .symbol(Circle())
                    }
                }
                .chartYAxisLabel("Cumulative Total Cards")
                .chartXAxisLabel("Creation Date")
                .padding()
                .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
                .cornerRadius(10)
            }
        }
        .onAppear {
            cumulativeData = DatabaseManager.shared.getCumulativeCardsCreated(forYear: year, moduleId: moduleId, excludeCompletedExams: excludeCompletedExams)
        }
    }
}

// MARK: - Flashcard Manager Split-Pane Subviews

@MainActor
struct FlashcardManagerRowView: View {
    let card: Flashcard
    let module: Module?
    let showModulePill: Bool
    let isSelected: Bool
    let today: String
    let onSelect: () -> Void
    let onToggleFlag: () -> Void
    let onExport: () -> Void
    let onRequestDelete: () -> Void
    
    var body: some View {
        let cleanFront = AILatexPlaceholder.cleanText(card.front)
        
        VStack(alignment: .leading, spacing: 6) {
            if (showModulePill && module != nil) || card.isFlagged {
                HStack(spacing: 6) {
                    if showModulePill, let mod = module {
                        Text(mod.code)
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.12))
                            .cornerRadius(4)
                    }
                    
                    if card.isFlagged {
                        Image(systemName: "flag.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.purple)
                    }
                    
                    Spacer()
                }
            }
            
            if cleanFront.isEmpty {
                Text("(Empty question)")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            } else if isLaTeX(cleanFront) {
                LaTeXView(latex: cleanFront)
                    .allowsHitTesting(false)
            } else {
                Text(cleanFront)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            
            Text("Created: \(FlashcardDeckOrganizer.formatCardDate(card.createdDate, fallbackDate: today))")
                .font(.system(size: 10))
                .monospacedDigit()
                .foregroundColor(.secondary.opacity(0.85))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isSelected ? Color.accentColor.opacity(0.14) : Color(NSColor.controlBackgroundColor).opacity(0.55))
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isSelected ? Color.accentColor.opacity(0.55) : Color.secondary.opacity(0.14), lineWidth: isSelected ? 1.5 : 1)
        )
        .clipped()
        .contentShape(Rectangle())
        .pointingHandCursor()
        .onTapGesture {
            onSelect()
        }
        .contextMenu {
            Button(card.isFlagged ? "Unflag Card" : "Flag Card") {
                onToggleFlag()
            }
            Button("Export as CSV") {
                onExport()
            }
            Divider()
            Button("Delete Card...", role: .destructive) {
                onRequestDelete()
            }
        }
    }
}

@MainActor
struct FlashcardInlineEditorPane: View {
    let card: Flashcard
    let cardIndex: Int
    let totalCount: Int
    @Binding var frontText: String
    @Binding var backText: String
    var focusedField: FocusState<FlashcardsView.FocusField?>.Binding
    let hasUnsavedChanges: Bool
    let justSaved: Bool
    let isEditValid: Bool
    let isGeneratingFrontLatex: Bool
    let isGeneratingBackLatex: Bool
    let today: String
    let onPrev: () -> Void
    let onNext: () -> Void
    let onToggleFlag: () -> Void
    let onRequestDelete: () -> Void
    let onOpenLatexHelper: () -> Void
    let onRevert: () -> Void
    let onSave: () -> Void
    let onDone: () -> Void
    
    var body: some View {
        VStack(spacing: 0) {
            // Pinned Editor Header
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Button(action: onPrev) {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(cardIndex <= 0)
                    .pointingHandCursor()
                    .keyboardShortcut("[", modifiers: .command)
                    .help("Previous card (Cmd+[)")
                    .accessibilityLabel("Previous card")
                    
                    Text("Card \(cardIndex + 1) of \(totalCount)")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 6)
                    
                    Button(action: onNext) {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(cardIndex >= totalCount - 1)
                    .pointingHandCursor()
                    .keyboardShortcut("]", modifiers: .command)
                    .help("Next card (Cmd+])")
                    .accessibilityLabel("Next card")
                }
                
                if hasUnsavedChanges {
                    Text("Unsaved")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundColor(.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(0.14))
                        .cornerRadius(6)
                } else if justSaved {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                        Text("Saved")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                    }
                    .foregroundColor(.green)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.green.opacity(0.14))
                    .cornerRadius(6)
                }
                
                Spacer()
                
                Button(action: onToggleFlag) {
                    HStack(spacing: 4) {
                        Image(systemName: card.isFlagged ? "flag.fill" : "flag")
                        Text(card.isFlagged ? "Flagged" : "Flag")
                    }
                    .foregroundColor(card.isFlagged ? .purple : .secondary)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(card.isFlagged ? .purple : nil)
                .pointingHandCursor()
                .accessibilityLabel(card.isFlagged ? "Unflag flashcard" : "Flag flashcard")
                
                Button(action: onRequestDelete) {
                    Image(systemName: "trash")
                        .foregroundColor(.red)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .pointingHandCursor()
                .help("Delete this flashcard")
                .accessibilityLabel("Delete flashcard")
            }
            .padding(.horizontal, 18)
            .frame(height: 46)
            .background(Color(NSColor.controlBackgroundColor).opacity(0.45))
            
            Divider()
            
            // Scrollable Editor Body
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Compact Card Metadata Strip
                    HStack(spacing: 14) {
                        Text("Next Review: \(FlashcardDeckOrganizer.formatCardDate(card.nextReviewDate, fallbackDate: today))")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                        
                        Text(String(format: "Interval: %.1fd", card.interval))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                        
                        Text(String(format: "Ease: %.2f", card.easeFactor))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                        
                        Text("Reviews: \(card.repetitions)")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                        
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(NSColor.controlBackgroundColor).opacity(0.6))
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.12), lineWidth: 1)
                    )
                    
                    // Question (Front) Section
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Question (Front)")
                                .font(.headline)
                            Spacer()
                            if isGeneratingFrontLatex {
                                HStack(spacing: 5) {
                                    ProgressView().controlSize(.small)
                                    Text("Generating LaTeX...")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        
                        TextEditor(text: $frontText)
                            .font(.system(.body, design: .monospaced))
                            .focused(focusedField, equals: .front)
                            .onKeyPress(.tab) {
                                focusedField.wrappedValue = .back
                                return .handled
                            }
                            .frame(height: 84)
                            .padding(6)
                            .background(Color(NSColor.controlBackgroundColor))
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(focusedField.wrappedValue == .front ? Color.blue.opacity(0.6) : Color.secondary.opacity(0.22), lineWidth: 1)
                            )
                        
                        Text("Rendered Preview")
                            .font(.caption)
                            .bold()
                            .foregroundColor(.secondary)
                        
                        FlashcardRenderedPreviewBox(
                            rawText: frontText,
                            isGenerating: isGeneratingFrontLatex
                        )
                    }
                    .padding(14)
                    .background(Color(NSColor.controlBackgroundColor).opacity(0.35))
                    .cornerRadius(10)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.secondary.opacity(0.12), lineWidth: 1)
                    )
                    
                    // Answer (Back) Section
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Answer (Back)")
                                .font(.headline)
                            Spacer()
                            if isGeneratingBackLatex {
                                HStack(spacing: 5) {
                                    ProgressView().controlSize(.small)
                                    Text("Generating LaTeX...")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        
                        TextEditor(text: $backText)
                            .font(.system(.body, design: .monospaced))
                            .focused(focusedField, equals: .back)
                            .onKeyPress(.tab) {
                                focusedField.wrappedValue = .front
                                return .handled
                            }
                            .frame(height: 110)
                            .padding(6)
                            .background(Color(NSColor.controlBackgroundColor))
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(focusedField.wrappedValue == .back ? Color.blue.opacity(0.6) : Color.secondary.opacity(0.22), lineWidth: 1)
                            )
                        
                        Text("Rendered Preview")
                            .font(.caption)
                            .bold()
                            .foregroundColor(.secondary)
                        
                        FlashcardRenderedPreviewBox(
                            rawText: backText,
                            isGenerating: isGeneratingBackLatex
                        )
                    }
                    .padding(14)
                    .background(Color(NSColor.controlBackgroundColor).opacity(0.35))
                    .cornerRadius(10)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.secondary.opacity(0.12), lineWidth: 1)
                    )
                }
                .padding(18)
            }
            .background(Color(NSColor.windowBackgroundColor))
            
            Divider()
            
            // Pinned Action Footer
            HStack(spacing: 10) {
                Button(action: onOpenLatexHelper) {
                    Label("LaTeX Helper", systemImage: "textformat.math")
                }
                .buttonStyle(.bordered)
                .pointingHandCursor()
                
                Spacer()
                
                if hasUnsavedChanges {
                    Button("Revert", action: onRevert)
                        .buttonStyle(.bordered)
                        .pointingHandCursor()
                }
                
                Button("Save", action: onSave)
                    .buttonStyle(.bordered)
                    .disabled(!hasUnsavedChanges || !isEditValid)
                    .pointingHandCursor()
                    .keyboardShortcut("s", modifiers: .command)
                
                Button("Done", action: onDone)
                    .buttonStyle(.borderedProminent)
                    .pointingHandCursor()
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(Color(NSColor.controlBackgroundColor).opacity(0.45))
        }
    }
}

@MainActor
struct FlashcardBatchActionsPane: View {
    let selectedCount: Int
    let modules: [Module]
    @Binding var targetModuleId: Int
    let onFlagAll: () -> Void
    let onUnflagAll: () -> Void
    let onMoveToModule: () -> Void
    let onExportCSV: () -> Void
    let onRequestDelete: () -> Void
    let onEditFirst: () -> Void
    let onDone: () -> Void
    
    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 20) {
                Spacer()
                
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 44))
                    .foregroundColor(.blue)
                
                Text("\(selectedCount) Flashcards Selected")
                    .font(.title2)
                    .bold()
                
                Text("Perform batch actions on all selected cards or jump back to editing a single card.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
                
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        Button(action: onFlagAll) {
                            Label("Flag All", systemImage: "flag.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.purple)
                        .pointingHandCursor()
                        
                        Button(action: onUnflagAll) {
                            Label("Unflag All", systemImage: "flag.slash")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .pointingHandCursor()
                    }
                    
                    if !modules.isEmpty {
                        HStack(spacing: 8) {
                            Picker("Move to Module", selection: $targetModuleId) {
                                ForEach(modules) { mod in
                                    Text("\(mod.code) • \(mod.name)").tag(mod.id)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            
                            Button("Move", action: onMoveToModule)
                                .buttonStyle(.bordered)
                                .disabled(targetModuleId == 0)
                                .pointingHandCursor()
                        }
                    }
                    
                    HStack(spacing: 10) {
                        Button(action: onExportCSV) {
                            Label("Export Selected CSV", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .pointingHandCursor()
                        
                        Button(role: .destructive, action: onRequestDelete) {
                            Label("Delete Selected...", systemImage: "trash")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .foregroundColor(.red)
                        .pointingHandCursor()
                    }
                    
                    Button("Edit First Selected Card", action: onEditFirst)
                        .buttonStyle(.plain)
                        .foregroundColor(.blue)
                        .font(.subheadline)
                        .padding(.top, 4)
                        .pointingHandCursor()
                }
                .frame(maxWidth: 380)
                .padding(20)
                .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
                .cornerRadius(12)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.secondary.opacity(0.15), lineWidth: 1)
                )
                
                Spacer()
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            
            Divider()
            
            HStack {
                Spacer()
                Button("Done", action: onDone)
                    .buttonStyle(.borderedProminent)
                    .pointingHandCursor()
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(Color(NSColor.controlBackgroundColor).opacity(0.45))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(NSColor.windowBackgroundColor))
    }
}
