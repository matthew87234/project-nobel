import SwiftUI

enum PreExamEngine {
    static func buildBalancedFallbackDeck(from cards: [Flashcard], limit: Int = 25) -> [Flashcard] {
        let eligible = cards.filter { !$0.isFlagged }
        guard !eligible.isEmpty, limit > 0 else { return [] }
        
        let sortedById = eligible.sorted { $0.id < $1.id }
        let bucketCount = min(5, sortedById.count)
        let targetTotal = min(limit, sortedById.count)
        let perBucketTarget = max(1, Int(ceil(Double(targetTotal) / Double(bucketCount))))
        
        var bucketQueues: [[Flashcard]] = []
        for i in 0..<bucketCount {
            let start = (i * sortedById.count) / bucketCount
            let end = ((i + 1) * sortedById.count) / bucketCount
            guard start < end else { continue }
            let slice = Array(sortedById[start..<end])
            let selected = selectConfidenceBalancedSlice(from: slice, count: perBucketTarget)
            if !selected.isEmpty {
                bucketQueues.append(selected)
            }
        }
        
        var result: [Flashcard] = []
        var seenIds = Set<Int>()
        var index = 0
        while result.count < targetTotal {
            var addedInPass = false
            for queue in bucketQueues {
                if index < queue.count {
                    let card = queue[index]
                    if !seenIds.contains(card.id) {
                        result.append(card)
                        seenIds.insert(card.id)
                        addedInPass = true
                        if result.count == targetTotal { break }
                    }
                }
            }
            if !addedInPass { break }
            index += 1
        }
        
        if result.count < targetTotal {
            for card in sortedById where !seenIds.contains(card.id) {
                result.append(card)
                seenIds.insert(card.id)
                if result.count == targetTotal { break }
            }
        }
        
        return Array(result.prefix(limit))
    }
    
    static func buildAICurationCandidates(
        from cards: [Flashcard],
        bucketCount: Int = 5,
        maxCandidates: Int = 50
    ) -> [(card: Flashcard, bucket: Int)] {
        let nonFlagged = cards.filter { !$0.isFlagged }
        let strict = nonFlagged.filter { card in
            let trimmedFront = card.front.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedBack = card.back.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmedFront.count >= 8 && trimmedBack.count >= 3
        }
        let pool = strict.isEmpty ? nonFlagged : strict
        guard !pool.isEmpty, maxCandidates > 0 else { return [] }
        
        let sortedById = pool.sorted { $0.id < $1.id }
        let effectiveBuckets = min(max(1, bucketCount), sortedById.count)
        
        var bucketSlices: [[Flashcard]] = []
        for i in 0..<effectiveBuckets {
            let start = (i * sortedById.count) / effectiveBuckets
            let end = ((i + 1) * sortedById.count) / effectiveBuckets
            if start < end {
                bucketSlices.append(Array(sortedById[start..<end]))
            }
        }
        
        if sortedById.count <= maxCandidates {
            return bucketSlices.enumerated().flatMap { idx, slice in
                slice.map { (card: $0, bucket: idx + 1) }
            }
        }
        
        let perBucket = max(1, maxCandidates / max(1, bucketSlices.count))
        var candidates: [(card: Flashcard, bucket: Int)] = []
        var seenIds = Set<Int>()
        
        for (idx, slice) in bucketSlices.enumerated() {
            let picked = selectConfidenceBalancedSlice(from: slice, count: perBucket)
            for card in picked where !seenIds.contains(card.id) {
                candidates.append((card: card, bucket: idx + 1))
                seenIds.insert(card.id)
            }
        }
        
        if candidates.count < maxCandidates {
            for (idx, slice) in bucketSlices.enumerated() {
                for card in slice where !seenIds.contains(card.id) {
                    candidates.append((card: card, bucket: idx + 1))
                    seenIds.insert(card.id)
                    if candidates.count == maxCandidates { break }
                }
                if candidates.count == maxCandidates { break }
            }
        }
        
        return Array(candidates.prefix(maxCandidates))
    }
    
    static func sanitizeCuratedCardIds(_ rawIds: [Int], validPool: [Flashcard], limit: Int = 25) -> [Int] {
        let nonFlagged = validPool.filter { !$0.isFlagged }
        let eligiblePool = nonFlagged.isEmpty ? validPool : nonFlagged
        let validSet = Set(eligiblePool.map(\.id))
        let targetCount = min(limit, validSet.count)
        guard targetCount > 0 else { return [] }
        
        var seen = Set<Int>()
        var sanitized: [Int] = []
        
        for id in rawIds {
            if validSet.contains(id) && !seen.contains(id) {
                sanitized.append(id)
                seen.insert(id)
                if sanitized.count == targetCount { break }
            }
        }
        
        if sanitized.count < targetCount {
            let fallback = buildBalancedFallbackDeck(from: eligiblePool, limit: validSet.count)
            for card in fallback where !seen.contains(card.id) {
                sanitized.append(card.id)
                seen.insert(card.id)
                if sanitized.count == targetCount { break }
            }
        }
        
        return sanitized
    }
    
    static func buildPhase2WarmupDeck(
        topics: [Topic],
        problems: [Problem],
        minCount: Int = 8,
        maxCount: Int = 12,
        shuffle: Bool = true
    ) -> [Problem] {
        let eligible = problems.filter { !$0.isFlagged }
        guard !eligible.isEmpty, maxCount > 0 else { return [] }
        
        let grouped = Dictionary(grouping: eligible, by: \.topicId)
        let sortedTopics = topics.sorted {
            if $0.week != $1.week { return $0.week < $1.week }
            return $0.id < $1.id
        }
        let nonEmptyTopics = sortedTopics.filter { !(grouped[$0.id] ?? []).isEmpty }
        
        var selected: [Problem] = []
        var selectedIds = Set<Int>()
        let targetMin = min(minCount, eligible.count)
        
        if !nonEmptyTopics.isEmpty {
            let selectedTopics: [Topic]
            if nonEmptyTopics.count > maxCount {
                if maxCount == 1 {
                    selectedTopics = [nonEmptyTopics[0]]
                } else {
                    var pickedIndices = Set<Int>()
                    var sampled: [Topic] = []
                    for i in 0..<maxCount {
                        let rawIdx = Int((Double(i) * Double(nonEmptyTopics.count - 1) / Double(maxCount - 1)).rounded())
                        var candidateIdx = min(max(0, rawIdx), nonEmptyTopics.count - 1)
                        while pickedIndices.contains(candidateIdx) && candidateIdx + 1 < nonEmptyTopics.count {
                            candidateIdx += 1
                        }
                        if !pickedIndices.contains(candidateIdx) {
                            pickedIndices.insert(candidateIdx)
                            sampled.append(nonEmptyTopics[candidateIdx])
                        }
                    }
                    selectedTopics = sampled
                }
            } else {
                selectedTopics = nonEmptyTopics
            }
            
            for topic in selectedTopics {
                if let best = (grouped[topic.id] ?? [])
                    .filter({ !selectedIds.contains($0.id) })
                    .sorted(by: isBetterWarmupCandidate)
                    .first {
                    selected.append(best)
                    selectedIds.insert(best.id)
                }
            }
            
            while selected.count < targetMin {
                var addedInRound = false
                for topic in nonEmptyTopics {
                    if let nextProb = (grouped[topic.id] ?? [])
                        .filter({ !selectedIds.contains($0.id) })
                        .sorted(by: isBetterWarmupCandidate)
                        .first {
                        selected.append(nextProb)
                        selectedIds.insert(nextProb.id)
                        addedInRound = true
                        if selected.count >= targetMin || selected.count >= maxCount { break }
                    }
                }
                if !addedInRound || selected.count >= maxCount { break }
            }
            
            if selected.count < targetMin {
                for prob in eligible.sorted(by: isBetterWarmupCandidate) where !selectedIds.contains(prob.id) {
                    selected.append(prob)
                    selectedIds.insert(prob.id)
                    if selected.count >= targetMin || selected.count >= maxCount { break }
                }
            }
        } else {
            let sorted = eligible.sorted { $0.id < $1.id }
            let sampleCount = min(maxCount, sorted.count)
            if sampleCount == 1 {
                selected = [sorted[0]]
            } else {
                var pickedIndices = Set<Int>()
                for i in 0..<sampleCount {
                    let rawIdx = Int((Double(i) * Double(sorted.count - 1) / Double(sampleCount - 1)).rounded())
                    var candidateIdx = min(max(0, rawIdx), sorted.count - 1)
                    while pickedIndices.contains(candidateIdx) && candidateIdx + 1 < sorted.count {
                        candidateIdx += 1
                    }
                    if !pickedIndices.contains(candidateIdx) {
                        pickedIndices.insert(candidateIdx)
                        selected.append(sorted[candidateIdx])
                    }
                }
            }
        }
        
        let capped = Array(selected.prefix(maxCount))
        return shuffle ? capped.shuffled() : capped
    }
    
    static func safeLaTeXSnippet(_ text: String, maxChars: Int = 280) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        guard trimmed.count > maxChars else { return trimmed }
        
        if let firstPara = trimmed.components(separatedBy: "\n\n").first?.trimmingCharacters(in: .whitespacesAndNewlines),
           !firstPara.isEmpty,
           firstPara.count <= maxChars,
           hasBalancedMathDelimiters(firstPara) {
            return firstPara
        }
        
        var idx = trimmed.startIndex
        var charCount = 0
        var inDisplayDollar = false
        var inInlineDollar = false
        var openDelimiterStart: String.Index? = nil
        var cutIndexAfterLimit: String.Index? = nil
        
        while idx < trimmed.endIndex {
            let ch = trimmed[idx]
            if ch == "\\" {
                let nextIdx = trimmed.index(after: idx)
                idx = nextIdx < trimmed.endIndex ? trimmed.index(after: nextIdx) : nextIdx
                charCount += 2
            } else if ch == "$" {
                let nextIdx = trimmed.index(after: idx)
                let isDouble = !inInlineDollar && nextIdx < trimmed.endIndex && trimmed[nextIdx] == "$"
                if isDouble {
                    if inDisplayDollar {
                        inDisplayDollar = false
                        openDelimiterStart = nil
                    } else {
                        inDisplayDollar = true
                        openDelimiterStart = idx
                    }
                    idx = trimmed.index(after: nextIdx)
                    charCount += 2
                } else if !inDisplayDollar {
                    if inInlineDollar {
                        inInlineDollar = false
                        openDelimiterStart = nil
                    } else {
                        inInlineDollar = true
                        openDelimiterStart = idx
                    }
                    idx = nextIdx
                    charCount += 1
                } else {
                    idx = nextIdx
                    charCount += 1
                }
            } else {
                idx = trimmed.index(after: idx)
                charCount += 1
            }
            
            if charCount >= maxChars && cutIndexAfterLimit == nil {
                cutIndexAfterLimit = idx
                if openDelimiterStart == nil {
                    break
                }
            }
            
            if cutIndexAfterLimit != nil && openDelimiterStart == nil {
                // Just closed the active math block within grace window
                let extendedSlice = String(trimmed[..<idx]).trimmingCharacters(in: .whitespacesAndNewlines)
                return extendedSlice + "..."
            }
            
            if cutIndexAfterLimit != nil && charCount >= maxChars + 140 {
                break
            }
        }
        
        if let openStart = openDelimiterStart {
            let beforeMath = String(trimmed[..<openStart]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !beforeMath.isEmpty {
                return beforeMath + "..."
            }
            // Text begins with a very long math block; close delimiter cleanly at limit
            let endIdx = cutIndexAfterLimit ?? trimmed.endIndex
            var chunk = String(trimmed[..<endIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            while chunk.hasSuffix("\\") {
                chunk.removeLast()
            }
            let closing = inDisplayDollar ? "\n$$" : "$"
            return chunk + closing
        }
        
        let endIdx = cutIndexAfterLimit ?? trimmed.endIndex
        var prefixStr = String(trimmed[..<endIdx])
        if let lastSpace = prefixStr.lastIndex(where: { $0 == " " || $0 == "\n" }),
           prefixStr.distance(from: lastSpace, to: prefixStr.endIndex) <= 30 {
            prefixStr = String(prefixStr[..<lastSpace])
        }
        return prefixStr.trimmingCharacters(in: .whitespacesAndNewlines) + "..."
    }
    
    static func extractStep1And2(from problem: Problem) -> (step1: String, step2: String, remainderNote: String?) {
        if let data = problem.steps.data(using: .utf8),
           let steps = try? JSONDecoder().decode([String].self, from: data),
           !steps.isEmpty {
            let s1 = steps.count > 0 ? steps[0] : "Classify problem symmetry and determine governing physical law / theorem."
            let s2 = steps.count > 1 ? steps[1] : "Formulate coordinate system, vector decomposition, and initial boundary equation."
            let remainder = steps.count > 2 ? "\(steps.count - 2) additional algebraic steps omitted to preserve exam focus." : nil
            return (s1, s2, remainder)
        }
        
        let rawSteps = problem.steps.components(separatedBy: "\n\n").filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if !rawSteps.isEmpty {
            let s1 = rawSteps.count > 0 ? rawSteps[0] : "Classify problem symmetry and determine governing physical law / theorem."
            let s2 = rawSteps.count > 1 ? rawSteps[1] : "Formulate coordinate system, vector decomposition, and initial boundary equation."
            let remainder = rawSteps.count > 2 ? "\(rawSteps.count - 2) additional algebraic steps omitted to preserve exam focus." : nil
            return (s1, s2, remainder)
        }
        
        let hint = problem.solutionHint.trimmingCharacters(in: .whitespacesAndNewlines)
        let sol = problem.solution.trimmingCharacters(in: .whitespacesAndNewlines)
        
        let s1 = !hint.isEmpty ? hint : "Classify problem archetype and apply governing law."
        let s2 = !sol.isEmpty ? safeLaTeXSnippet(sol, maxChars: 280) : "Substitute initial conditions into governing equation."
        return (s1, s2, nil)
    }
    
    static func formatExamCountdown(to testDate: String, relativeTo now: Date = Date()) -> String? {
        let trimmed = testDate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let examDate = DatabaseManager.dateTimeFormatter.date(from: trimmed) ?? DatabaseManager.dateFormatter.date(from: trimmed)
        guard let examDate = examDate else { return nil }
        let diff = examDate.timeIntervalSince(now)
        guard diff > 0 else { return nil }
        
        let totalMins = Int(diff / 60)
        if totalMins < 60 {
            return "Exam in \(max(1, totalMins))m"
        } else if totalMins < 24 * 60 {
            return "Exam in \(totalMins / 60)h \(totalMins % 60)m"
        } else {
            return "Exam in \(max(1, totalMins / (24 * 60)))d"
        }
    }
    
    private static func selectConfidenceBalancedSlice(from slice: [Flashcard], count: Int) -> [Flashcard] {
        guard !slice.isEmpty, count > 0 else { return [] }
        let solidPool = slice
            .filter { $0.easeFactor >= 2.2 }
            .sorted {
                if $0.repetitions != $1.repetitions { return $0.repetitions > $1.repetitions }
                if $0.easeFactor != $1.easeFactor { return $0.easeFactor > $1.easeFactor }
                return $0.id < $1.id
            }
        let fragilePool = slice
            .filter { $0.easeFactor < 2.2 }
            .sorted {
                if $0.easeFactor != $1.easeFactor { return $0.easeFactor < $1.easeFactor }
                return $0.id < $1.id
            }
        
        let desiredSolid = Int((Double(count) * 0.6).rounded())
        let desiredFragile = count - desiredSolid
        
        var picked: [Flashcard] = []
        var pickedIds = Set<Int>()
        
        for card in solidPool.prefix(desiredSolid) {
            picked.append(card)
            pickedIds.insert(card.id)
        }
        for card in fragilePool.prefix(desiredFragile) where !pickedIds.contains(card.id) {
            picked.append(card)
            pickedIds.insert(card.id)
        }
        
        if picked.count < count {
            for card in fragilePool where !pickedIds.contains(card.id) {
                picked.append(card)
                pickedIds.insert(card.id)
                if picked.count == count { break }
            }
        }
        if picked.count < count {
            for card in solidPool where !pickedIds.contains(card.id) {
                picked.append(card)
                pickedIds.insert(card.id)
                if picked.count == count { break }
            }
        }
        return picked
    }
    
    private static func isBetterWarmupCandidate(_ a: Problem, _ b: Problem) -> Bool {
        let aSetup = (a.lastFailedStep == 1 || a.lastFailedStep == 2)
        let bSetup = (b.lastFailedStep == 1 || b.lastFailedStep == 2)
        if aSetup != bSetup { return aSetup }
        if a.severityLevel != b.severityLevel { return a.severityLevel < b.severityLevel }
        return a.id < b.id
    }
    
    private static func hasBalancedMathDelimiters(_ text: String) -> Bool {
        var inDisplay = false
        var inInline = false
        var idx = text.startIndex
        while idx < text.endIndex {
            let ch = text[idx]
            if ch == "\\" {
                let nextIdx = text.index(after: idx)
                idx = nextIdx < text.endIndex ? text.index(after: nextIdx) : nextIdx
                continue
            }
            if ch == "$" {
                let nextIdx = text.index(after: idx)
                if !inInline && nextIdx < text.endIndex && text[nextIdx] == "$" {
                    inDisplay.toggle()
                    idx = text.index(after: nextIdx)
                    continue
                } else if !inDisplay {
                    inInline.toggle()
                    idx = nextIdx
                    continue
                }
            }
            idx = text.index(after: idx)
        }
        return !inDisplay && !inInline
    }
}

@MainActor
struct PreExamRoutineView: View {
    let activeModule: Module?
    var initialPhase: Int = 1
    var startInEditor: Bool = false
    var navigationNonce: Int = 0
    let onFinishWarmup: () -> Void
    
    @ObservedObject private var aiHelper = AIHelper.shared
    @State private var activePhase: Int = 1
    @State private var currentCardIndex: Int = 0
    @State private var flippedCardKey: String? = nil
    
    private var isFlipped: Bool {
        guard currentCardIndex < curatedCards.count else { return false }
        return flippedCardKey == "\(curatedCards[currentCardIndex].id)_\(currentCardIndex)"
    }
    
    private func toggleCurrentCardFlip() {
        guard currentCardIndex < curatedCards.count else { return }
        let key = "\(curatedCards[currentCardIndex].id)_\(currentCardIndex)"
        if flippedCardKey == key {
            flippedCardKey = nil
        } else {
            flippedCardKey = key
        }
    }
    
    @State private var phaseTimeRemainingSeconds: Int = 2400
    @State private var isPhaseTimerPaused: Bool = false
    @State private var timer: Timer? = nil
    @State private var curatedCards: [Flashcard] = []
    @State private var solidCardIds: Set<Int> = []
    @State private var requeuedCardIds: Set<Int> = []
    @State private var addedToNotesCardIds: Set<Int> = []
    
    // Phase 2 State
    @State private var warmupProblems: [Problem] = []
    @State private var allModuleProblems: [Problem] = []
    @State private var topicsMap: [Int: Topic] = [:]
    @State private var currentProblemIndex: Int = 0
    @State private var showSetupStrategy: Bool = false
    @State private var pinnedProblemIds: Set<Int> = []
    @State private var isBlindMode: Bool = true
    @State private var scratchSecondsRemaining: Int = 30
    @State private var isScratchTimerRunning: Bool = false
    @State private var scratchTimer: Timer? = nil
    
    // Phase 3 State
    @State private var phase3SubTab: Int = 0 // 0: Prepared Notes, 1: Pinned Problems, 2: Mental Reset
    @State private var isEditingNotes: Bool = false
    @State private var preparedNotesText: String = ""
    @State private var loadedNotesModuleId: Int? = nil
    @State private var lastLoadedNotesText: String = ""
    @State private var notesLastSavedFeedback: Bool = false
    @State private var isBrainDumpActive: Bool = false
    @State private var isBrainDumpRevealed: Bool = false
    @State private var brainDumpSecondsRemaining: Int = 60
    @State private var brainDumpTimer: Timer? = nil
    @State private var isDraftingCheatSheet: Bool = false
    @State private var pendingAIDraftText: String? = nil
    @State private var showAIDraftReplaceAlert: Bool = false
    
    @State private var resetTimerSeconds: Int = 900 // 15:00
    @State private var isResetTimerRunning: Bool = false
    @State private var resetTimer: Timer? = nil
    @State private var breathingPhaseIndex: Int = 0 // 0: Inhale, 1: Hold, 2: Exhale, 3: Hold
    @State private var breathingSecondsLeft: Int = 4
    @State private var breathingScale: CGFloat = 1.0
    @State private var breathingTimer: Timer? = nil
    @State private var checklistCompleted: [Bool] = [false, false, false, false]
    @State private var loadedChecklistModuleId: Int? = nil
    
    // LaTeX AI Helper State
    @State private var showLatexHelper: Bool = false
    @StateObject private var latexHelper = LaTeXHelperController()
    
    private var phaseDurationMinutes: Int {
        guard let mod = activeModule, !mod.testDate.isEmpty else { return 40 }
        var parsedDate = DatabaseManager.dateTimeFormatter.date(from: mod.testDate)
        if parsedDate == nil {
            parsedDate = DatabaseManager.dateFormatter.date(from: mod.testDate)
        }
        guard let examDate = parsedDate else { return 40 }
        let timeUntilExamSeconds = examDate.timeIntervalSince(Date())
        let timeUntilExamMinutes = Int(timeUntilExamSeconds / 60)
        
        if timeUntilExamMinutes > 0 && timeUntilExamMinutes < 120 {
            return max(5, timeUntilExamMinutes / 3)
        }
        return 40
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // MARK: - Top Navigation & Pacing Bar
            HStack(spacing: 12) {
                PhaseHeaderTab(
                    phaseNumber: 1,
                    title: "Phase 1: Formula Priming",
                    isActive: activePhase == 1,
                    isCompleted: activePhase > 1
                ) {
                    activePhase = 1
                    resetPhaseTimer()
                }
                
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                PhaseHeaderTab(
                    phaseNumber: 2,
                    title: "Phase 2: Setup Warmup",
                    isActive: activePhase == 2,
                    isCompleted: activePhase > 2
                ) {
                    activePhase = 2
                    resetPhaseTimer()
                }
                
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                PhaseHeaderTab(
                    phaseNumber: 3,
                    title: "Phase 3: Reset & Dump",
                    isActive: activePhase == 3,
                    isCompleted: false
                ) {
                    activePhase = 3
                    resetPhaseTimer()
                }
                
                Spacer()
                
                // Compact Exam & Phase Pacing Cluster
                HStack(spacing: 8) {
                    if let mod = activeModule,
                       let countdown = PreExamEngine.formatExamCountdown(to: mod.testDate) {
                        HStack(spacing: 4) {
                            Image(systemName: "calendar")
                                .font(.system(size: 11))
                            Text(countdown)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.1))
                        .cornerRadius(6)
                    }
                    
                    HStack(spacing: 6) {
                        Image(systemName: "timer")
                            .font(.system(size: 11, weight: .semibold))
                        Text(formattedTime(phaseTimeRemainingSeconds))
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        
                        Button(action: {
                            isPhaseTimerPaused.toggle()
                        }) {
                            Image(systemName: isPhaseTimerPaused ? "play.fill" : "pause.fill")
                                .font(.system(size: 10))
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .help(isPhaseTimerPaused ? "Resume phase timer" : "Pause phase timer")
                        .accessibilityLabel(isPhaseTimerPaused ? "Resume phase timer" : "Pause phase timer")
                        
                        Button(action: {
                            resetPhaseTimer()
                        }) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 10))
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .help("Reset phase timer")
                        .accessibilityLabel("Reset phase timer")
                    }
                    .foregroundColor(phaseTimeRemainingSeconds <= 300 ? .orange : .secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background((phaseTimeRemainingSeconds <= 300 ? Color.orange : Color.secondary).opacity(0.12))
                    .cornerRadius(6)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color(NSColor.windowBackgroundColor).opacity(0.8))
            
            Divider()
            
            // MARK: - Main Phase Body Content
            VStack {
                if activePhase == 1 {
                    phase1View
                } else if activePhase == 2 {
                    phase2View
                } else {
                    phase3View
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(NSColor.textBackgroundColor))
        }
        .sheet(isPresented: $showLatexHelper) {
            LaTeXHelperSheet(
                isPresented: $showLatexHelper,
                controller: latexHelper,
                title: "AI LaTeX Equation & Screenshot Translator",
                subtitle: "Paste an image from your clipboard (e.g. screenshot of a formula or notes) or describe an equation in plain text, and AI will convert it into clean LaTeX code.",
                placeholder: "e.g. divergence of B is zero",
                closeLabel: "Cancel",
                showCopyButton: false,
                actions: [
                    LaTeXTargetAction(
                        id: "insert_notes",
                        title: "Insert into Notes",
                        isProminent: true,
                        preferBlock: true,
                        requiresResolvedResult: true,
                        onComplete: { wrapped in
                            preparedNotesText += (preparedNotesText.isEmpty ? "" : "\n\n") + wrapped
                        }
                    )
                ]
            )
        }
        .alert("Insert AI Cheat Sheet Draft", isPresented: $showAIDraftReplaceAlert) {
            Button("Replace Existing Notes", role: .destructive) {
                if let draft = pendingAIDraftText {
                    preparedNotesText = draft
                    savePreparedNotes(forModuleId: activeModule?.id ?? loadedNotesModuleId)
                }
                pendingAIDraftText = nil
            }
            Button("Append to Bottom") {
                if let draft = pendingAIDraftText {
                    let sep = preparedNotesText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "\n\n---\n\n"
                    preparedNotesText += sep + draft
                    savePreparedNotes(forModuleId: activeModule?.id ?? loadedNotesModuleId)
                }
                pendingAIDraftText = nil
            }
            Button("Cancel", role: .cancel) {
                pendingAIDraftText = nil
            }
        } message: {
            Text("You already have prepared notes for this module. Would you like to replace them with the AI draft or append it at the bottom?")
        }
        .onAppear {
            applyNavigationTarget()
            loadCuratedCards()
            loadPhase2WarmupProblems()
            loadPreparedNotes()
            loadChecklist()
            resetPhaseTimer()
            startTimer()
        }
        .onChange(of: activeModule?.id) { _, _ in
            savePreparedNotes(forModuleId: loadedNotesModuleId)
            stopScratchTimer()
            stopBrainDumpTimer()
            isBrainDumpActive = false
            isBrainDumpRevealed = false
            brainDumpSecondsRemaining = 60
            currentCardIndex = 0
            currentProblemIndex = 0
            flippedCardKey = nil
            showSetupStrategy = false
            solidCardIds.removeAll()
            requeuedCardIds.removeAll()
            addedToNotesCardIds.removeAll()
            loadCuratedCards()
            loadPhase2WarmupProblems()
            loadPreparedNotes()
            loadChecklist()
            resetPhaseTimer()
        }
        .onChange(of: navigationNonce) { _, _ in
            applyNavigationTarget()
        }
        .onChange(of: startInEditor) { _, shouldEdit in
            if shouldEdit {
                activePhase = 3
                phase3SubTab = 0
                isEditingNotes = true
                loadPreparedNotes()
            }
        }
        .onChange(of: initialPhase) { _, phase in
            activePhase = phase
            resetPhaseTimer()
        }
        .onChange(of: preparedNotesText) { _, newValue in
            guard let loadedId = loadedNotesModuleId,
                  loadedId == activeModule?.id,
                  newValue != lastLoadedNotesText else { return }
            savePreparedNotes(forModuleId: loadedId)
            notesLastSavedFeedback = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                notesLastSavedFeedback = false
            }
        }
        .onChange(of: checklistCompleted) { _, newChecklist in
            guard let loadedChecklistId = loadedChecklistModuleId,
                  loadedChecklistId == activeModule?.id else { return }
            UserDefaults.standard.set(newChecklist, forKey: "pre_exam_checklist_\(loadedChecklistId)")
        }
        .onChange(of: aiHelper.aiCuratedCardsVersion) { _, _ in
            loadCuratedCards()
        }
        .onDisappear {
            savePreparedNotes(forModuleId: loadedNotesModuleId)
            stopTimer()
            stopResetTimer()
            stopBreathingGuide()
            stopScratchTimer()
            stopBrainDumpTimer()
        }
    }
    
    // MARK: - Phase 1: Formula Priming (Flashcards)
    @ViewBuilder
    private var phase1View: some View {
        if curatedCards.isEmpty {
            VStack(spacing: 16) {
                Image(systemName: "doc.plaintext")
                    .font(.system(size: 40))
                    .foregroundColor(.secondary)
                Text("No Flashcards Selected for Phase 1")
                    .font(.title2)
                    .bold()
                Text("Add flashcards in this module or run AI Pre-Exam Selection from the bottom-left sidebar to curate your 25 priming cards.")
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
            .padding()
        } else {
            let safeIdx = min(currentCardIndex, curatedCards.count - 1)
            let card = curatedCards[safeIdx]
            let cardKey = "\(card.id)_\(safeIdx)"
            let isCardFlipped = (flippedCardKey == cardKey)
            let wasAddedToNotes = addedToNotesCardIds.contains(card.id)
            
            VStack(spacing: 16) {
                // Header Counter & Progress Bar
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        Text("Card \(safeIdx + 1) of \(curatedCards.count)")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                        
                        if !solidCardIds.isEmpty {
                            Text("\(solidCardIds.count) solid")
                                .font(.caption)
                                .bold()
                                .foregroundColor(.green)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.12))
                                .cornerRadius(4)
                        }
                        
                        if requeuedCardIds.contains(card.id) && safeIdx >= curatedCards.count - requeuedCardIds.count {
                            Text("Retry")
                                .font(.caption)
                                .bold()
                                .foregroundColor(.orange)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.12))
                                .cornerRadius(4)
                        }
                        
                        if aiHelper.isAIBusy {
                            HStack(spacing: 5) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Curating...")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        
                        Spacer()
                        
                        Button(action: {
                            appendCardToPreparedNotes(card)
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: wasAddedToNotes ? "checkmark.circle.fill" : "doc.badge.plus")
                                Text(wasAddedToNotes ? "Added to Cheat Sheet" : "Send to Cheat Sheet")
                            }
                            .font(.caption)
                            .bold()
                            .foregroundColor(wasAddedToNotes ? .green : .purple)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background((wasAddedToNotes ? Color.green : Color.purple).opacity(0.12))
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .help("Append this card's formula/concept to Phase 3 Prepared Notes")
                        
                        if let mod = activeModule {
                            Text(mod.code)
                                .font(.caption)
                                .bold()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.blue.opacity(0.12))
                                .foregroundColor(.blue)
                                .cornerRadius(4)
                        }
                    }
                    
                    ProgressView(value: Double(safeIdx + 1), total: Double(curatedCards.count))
                        .progressViewStyle(.linear)
                }
                .padding(.horizontal, 40)
                .padding(.top, 16)
                
                // Native 3D FlipCardView (Matching main Flashcard Review UI with LaTeX support)
                FlipCardView(
                    front: card.front,
                    back: card.back,
                    isFlipped: isCardFlipped,
                    isFlagged: card.isFlagged,
                    moduleName: activeModule?.name,
                    moduleCode: activeModule?.code
                )
                .id(cardKey)
                .transition(.opacity)
                .frame(maxWidth: 640, minHeight: 300)
                .padding(.horizontal, 40)
                .pointingHandCursor()
                .onTapGesture {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                        toggleCurrentCardFlip()
                    }
                }
                
                // Navigation & Lightweight Active Recall Bar (No SM-2 impact)
                HStack(spacing: 14) {
                    Button(action: {
                        if currentCardIndex > 0 {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                flippedCardKey = nil
                                currentCardIndex -= 1
                            }
                        }
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text("Previous Card")
                        }
                        .frame(minWidth: 120)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .pointingHandCursor()
                    .disabled(currentCardIndex == 0 || showLatexHelper)
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    
                    if !isCardFlipped {
                        Button(action: {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                                toggleCurrentCardFlip()
                            }
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                Text("Flip Card")
                            }
                            .frame(minWidth: 130)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .pointingHandCursor()
                        .disabled(showLatexHelper)
                        .keyboardShortcut(.space, modifiers: [])
                        
                        if safeIdx < curatedCards.count - 1 {
                            Button(action: {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    flippedCardKey = nil
                                    currentCardIndex += 1
                                }
                            }) {
                                HStack(spacing: 4) {
                                    Text("Next Card")
                                    Image(systemName: "chevron.right")
                                }
                                .frame(minWidth: 120)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .pointingHandCursor()
                            .disabled(showLatexHelper)
                            .keyboardShortcut(.rightArrow, modifiers: [])
                        } else {
                            Button(action: {
                                withAnimation {
                                    flippedCardKey = nil
                                    activePhase = 2
                                    resetPhaseTimer()
                                }
                            }) {
                                HStack(spacing: 4) {
                                    Text("Proceed to Phase 2")
                                        .bold()
                                    Image(systemName: "arrow.right")
                                }
                                .frame(minWidth: 150)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                            .controlSize(.large)
                            .pointingHandCursor()
                            .disabled(showLatexHelper)
                            .keyboardShortcut(.rightArrow, modifiers: [])
                        }
                    } else {
                        Button(action: {
                            handleBlankedCard(card)
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.uturn.forward")
                                Text("Blanked (Retry Later)")
                            }
                            .frame(minWidth: 150)
                        }
                        .buttonStyle(.bordered)
                        .tint(.orange)
                        .controlSize(.large)
                        .pointingHandCursor()
                        .disabled(showLatexHelper)
                        .keyboardShortcut("1", modifiers: [])
                        
                        Button(action: {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                                toggleCurrentCardFlip()
                            }
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                Text("Flip Front")
                            }
                            .frame(minWidth: 110)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .pointingHandCursor()
                        .disabled(showLatexHelper)
                        .keyboardShortcut(.space, modifiers: [])
                        
                        Button(action: {
                            handleSolidCard(card)
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark")
                                Text(safeIdx < curatedCards.count - 1 ? "Solid" : "Solid -> Phase 2")
                                    .bold()
                            }
                            .frame(minWidth: 130)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .controlSize(.large)
                        .pointingHandCursor()
                        .disabled(showLatexHelper)
                        .keyboardShortcut(.rightArrow, modifiers: [])
                    }
                }
                .padding(.bottom, 24)
            }
        }
    }
    
    // MARK: - Phase 2: High-Yield Problem Setup Warmup
    @ViewBuilder
    private var phase2View: some View {
        if warmupProblems.isEmpty {
            VStack(spacing: 16) {
                Image(systemName: "hammer.fill")
                    .font(.system(size: 40))
                    .foregroundColor(.orange)
                Text("No Practice Problems for Phase 2")
                    .font(.title2)
                    .bold()
                Text("Add practice problems to your topics in the Problems tab to generate an even-spread setup warmup deck.")
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
                
                Button(action: {
                    withAnimation {
                        activePhase = 3
                        resetPhaseTimer()
                    }
                }) {
                    HStack(spacing: 6) {
                        Text("Proceed to Phase 3: Identity Dump")
                        Image(systemName: "arrow.right")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .padding(.top, 8)
            }
            .padding(40)
        } else {
            let safeIdx = min(currentProblemIndex, warmupProblems.count - 1)
            let problem = warmupProblems[safeIdx]
            let topic = topicsMap[problem.topicId]
            let (step1, step2, remainderNote) = PreExamEngine.extractStep1And2(from: problem)
            let isPinned = pinnedProblemIds.contains(problem.id)
            
            VStack(spacing: 12) {
                // Header Counter & Blind-Mode Controls
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Text("Problem \(safeIdx + 1) of \(warmupProblems.count)")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                        
                        if let t = topic {
                            if !isBlindMode || showSetupStrategy {
                                Text("Week \(t.week): \(t.name)")
                                    .font(.caption)
                                    .bold()
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.orange.opacity(0.12))
                                    .foregroundColor(.orange)
                                    .cornerRadius(4)
                            } else {
                                HStack(spacing: 4) {
                                    Image(systemName: "eye.slash")
                                        .font(.caption2)
                                    Text("Topic Hidden (Blind Mode)")
                                }
                                .font(.caption)
                                .bold()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.secondary.opacity(0.12))
                                .foregroundColor(.secondary)
                                .cornerRadius(4)
                            }
                        }
                        
                        Spacer()
                        
                        Button(action: {
                            isBlindMode.toggle()
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: isBlindMode ? "eye.slash" : "eye")
                                Text("Blind Mode")
                            }
                            .font(.caption)
                            .bold()
                            .foregroundColor(isBlindMode ? .blue : .secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background((isBlindMode ? Color.blue : Color.secondary).opacity(0.12))
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .help("Hide week/topic labels until setup strategy is revealed to train cold exam problem recognition")
                        
                        Button(action: {
                            reshufflePhase2Problems()
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "shuffle")
                                Text("Reshuffle")
                            }
                            .font(.caption)
                            .bold()
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.secondary.opacity(0.1))
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .help("Sample and interleave a fresh setup warmup set across all topics")
                        
                        Button(action: {
                            togglePinProblem(problem.id)
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: isPinned ? "pin.fill" : "pin")
                                Text(isPinned ? "Pinned to Phase 3" : "Pin to Phase 3")
                            }
                            .font(.caption)
                            .bold()
                            .foregroundColor(isPinned ? .purple : .secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(isPinned ? Color.purple.opacity(0.15) : Color.secondary.opacity(0.1))
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .disabled(showLatexHelper)
                        .keyboardShortcut("p", modifiers: [])
                    }
                    
                    ProgressView(value: Double(safeIdx + 1), total: Double(warmupProblems.count))
                        .progressViewStyle(.linear)
                }
                .padding(.horizontal, 40)
                .padding(.top, 12)
                
                // Problem Statement Card + 30s Scratch Prompt & Timer
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        // 30-Second Scratch Guidance & Optional Timer Banner
                        HStack(spacing: 10) {
                            Image(systemName: "pencil.line")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(.orange)
                            Text("30s Scratch Goal: Write Step 1 (Governing Law) and Step 2 (Starting Equation) on scrap paper. Do not solve full algebra.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            
                            Spacer()
                            
                            HStack(spacing: 6) {
                                Text(formattedTime(scratchSecondsRemaining))
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(scratchSecondsRemaining <= 5 ? .red : .orange)
                                
                                Button(action: {
                                    if isScratchTimerRunning {
                                        pauseScratchTimer()
                                    } else {
                                        startScratchTimer()
                                    }
                                }) {
                                    Image(systemName: isScratchTimerRunning ? "pause.fill" : "play.fill")
                                        .font(.system(size: 10))
                                        .foregroundColor(.orange)
                                }
                                .buttonStyle(.plain)
                                .pointingHandCursor()
                                .help(isScratchTimerRunning ? "Pause 30s scratch timer" : "Start 30s scratch timer")
                                
                                Button(action: {
                                    resetScratchTimer()
                                }) {
                                    Image(systemName: "arrow.counterclockwise")
                                        .font(.system(size: 10))
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                                .pointingHandCursor()
                                .help("Reset 30s scratch timer")
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.orange.opacity(0.12))
                            .cornerRadius(6)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.08))
                        .cornerRadius(8)
                        
                        // Problem Statement
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Problem Statement")
                                .font(.caption)
                                .bold()
                                .foregroundColor(.secondary)
                            
                            if isLaTeX(problem.content) {
                                LaTeXView(latex: problem.content)
                                    .frame(minHeight: 70)
                            } else {
                                Text(problem.content)
                                    .font(.system(size: 15, weight: .medium))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color(NSColor.controlBackgroundColor)))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                        )
                        
                        // Setup Strategy Card (Step 1 & Step 2)
                        if showSetupStrategy {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Image(systemName: "lightbulb.fill")
                                        .foregroundColor(.orange)
                                    Text("Setup Strategy (Step 1 & Step 2)")
                                        .font(.headline)
                                    Spacer()
                                }
                                
                                // Step 1
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Step 1: Problem Classification & Governing Law")
                                        .font(.caption)
                                        .bold()
                                        .foregroundColor(.blue)
                                    if isLaTeX(step1) {
                                        LaTeXView(latex: step1)
                                            .frame(minHeight: 40)
                                    } else {
                                        Text(step1)
                                            .font(.body)
                                    }
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.blue.opacity(0.06))
                                .cornerRadius(8)
                                
                                // Step 2
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Step 2: Coordinate Frame & Initial Equation Setup")
                                        .font(.caption)
                                        .bold()
                                        .foregroundColor(.green)
                                    if isLaTeX(step2) {
                                        LaTeXView(latex: step2)
                                            .frame(minHeight: 40)
                                    } else {
                                        Text(step2)
                                            .font(.body)
                                    }
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.green.opacity(0.06))
                                .cornerRadius(8)
                                
                                if let rem = remainderNote {
                                    Text(rem)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                        .italic()
                                        .padding(.top, 2)
                                }
                            }
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color(NSColor.controlBackgroundColor)))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(Color.orange.opacity(0.3), lineWidth: 1)
                            )
                        }
                    }
                    .padding(.horizontal, 40)
                    .padding(.vertical, 4)
                }
                
                // Problem Controls Action Bar
                HStack(spacing: 14) {
                    Button(action: {
                        if currentProblemIndex > 0 {
                            withAnimation {
                                currentProblemIndex -= 1
                                showSetupStrategy = false
                                resetScratchTimer()
                            }
                        }
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text("Previous Problem")
                        }
                        .frame(minWidth: 140)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .pointingHandCursor()
                    .disabled(currentProblemIndex == 0 || showLatexHelper)
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    
                    if !showSetupStrategy {
                        Button(action: {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                                showSetupStrategy = true
                                pauseScratchTimer()
                            }
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: "eye.fill")
                                Text("Reveal Setup Strategy")
                            }
                            .frame(minWidth: 170)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .controlSize(.large)
                        .pointingHandCursor()
                        .disabled(showLatexHelper)
                        .keyboardShortcut(.space, modifiers: [])
                        
                        if safeIdx < warmupProblems.count - 1 {
                            Button(action: {
                                withAnimation {
                                    currentProblemIndex += 1
                                    showSetupStrategy = false
                                    resetScratchTimer()
                                }
                            }) {
                                HStack(spacing: 4) {
                                    Text("Next Problem")
                                    Image(systemName: "chevron.right")
                                }
                                .frame(minWidth: 130)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .pointingHandCursor()
                            .disabled(showLatexHelper)
                            .keyboardShortcut(.rightArrow, modifiers: [])
                        } else {
                            Button(action: {
                                withAnimation {
                                    stopScratchTimer()
                                    activePhase = 3
                                    resetPhaseTimer()
                                }
                            }) {
                                HStack(spacing: 4) {
                                    Text("Proceed to Phase 3")
                                        .bold()
                                    Image(systemName: "arrow.right")
                                }
                                .frame(minWidth: 150)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.green)
                            .controlSize(.large)
                            .pointingHandCursor()
                            .disabled(showLatexHelper)
                            .keyboardShortcut(.rightArrow, modifiers: [])
                        }
                    } else {
                        Button(action: {
                            handleMissedSetup(problem)
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: "pin.fill")
                                Text("Missed Setup (Pin)")
                            }
                            .frame(minWidth: 150)
                        }
                        .buttonStyle(.bordered)
                        .tint(.purple)
                        .controlSize(.large)
                        .pointingHandCursor()
                        .disabled(showLatexHelper)
                        
                        Button(action: {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                                showSetupStrategy = false
                            }
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: "eye.slash.fill")
                                Text("Hide Strategy")
                            }
                            .frame(minWidth: 130)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .pointingHandCursor()
                        .disabled(showLatexHelper)
                        .keyboardShortcut(.space, modifiers: [])
                        
                        Button(action: {
                            advanceAfterSetupJudgment()
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark")
                                Text(safeIdx < warmupProblems.count - 1 ? "Nailed Setup" : "Nailed Setup -> Phase 3")
                                    .bold()
                            }
                            .frame(minWidth: 150)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .controlSize(.large)
                        .pointingHandCursor()
                        .disabled(showLatexHelper)
                        .keyboardShortcut(.rightArrow, modifiers: [])
                    }
                }
                .padding(.bottom, 20)
            }
        }
    }
    
    // MARK: - Phase 3: Core Identity Dump & Mental Reset
    @ViewBuilder
    private var phase3View: some View {
        VStack(spacing: 0) {
            // Phase 3 Sub-Navigation Tabs Bar
            HStack(spacing: 8) {
                Phase3TabButton(
                    title: "Prepared Notes",
                    icon: "doc.text.fill",
                    isSelected: phase3SubTab == 0,
                    action: { phase3SubTab = 0 }
                )
                
                Phase3TabButton(
                    title: "Pinned Problems (\(pinnedProblemIds.count))",
                    icon: "pin.fill",
                    isSelected: phase3SubTab == 1,
                    action: { phase3SubTab = 1 }
                )
                
                Phase3TabButton(
                    title: "Mental Reset",
                    icon: "brain.head.profile",
                    isSelected: phase3SubTab == 2,
                    action: { phase3SubTab = 2 }
                )
                
                Spacer()
                
                if phase3SubTab == 0 {
                    if notesLastSavedFeedback {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption2)
                            Text("Auto-saved")
                        }
                        .font(.caption)
                        .foregroundColor(.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.green.opacity(0.1))
                        .cornerRadius(6)
                    }
                    
                    Button(action: {
                        withAnimation {
                            if isEditingNotes {
                                savePreparedNotes(forModuleId: loadedNotesModuleId)
                            }
                            isEditingNotes.toggle()
                        }
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: isEditingNotes ? "checkmark.circle.fill" : "pencil")
                            Text(isEditingNotes ? "Done Editing" : "Edit Notes")
                        }
                        .font(.caption)
                        .bold()
                        .foregroundColor(isEditingNotes ? .green : .blue)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(isEditingNotes ? Color.green.opacity(0.12) : Color.blue.opacity(0.12))
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .background(Color(NSColor.controlBackgroundColor))
            
            Divider()
            
            // Sub-Tab Body Content
            VStack {
                if phase3SubTab == 0 {
                    preparedNotesView
                } else if phase3SubTab == 1 {
                    pinnedProblemsTabView
                } else {
                    mentalResetTabView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    
    // MARK: - Sub-Tab 0: Prepared Notes (Editor / Viewer / 60s Brain Dump Drill)
    @ViewBuilder
    private var preparedNotesView: some View {
        if isEditingNotes {
            VStack(spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pre-Exam Prepared Notes Editor")
                            .font(.headline)
                        Text("Write down LaTeX formulas and key notes you want fresh before the exam. Saved automatically.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    
                    HStack(spacing: 10) {
                        Button(action: {
                            draftCheatSheetWithAI()
                        }) {
                            HStack(spacing: 5) {
                                if isDraftingCheatSheet {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Image(systemName: "sparkles")
                                }
                                Text(isDraftingCheatSheet ? "Drafting..." : "Draft with AI")
                            }
                            .font(.caption)
                            .bold()
                            .foregroundColor(.blue)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.blue.opacity(0.12))
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .disabled(isDraftingCheatSheet || activeModule == nil)
                        .help("Synthesize a 1-page cheat sheet from your Phase 1 cards and Phase 2 pinned setups")
                        
                        Button(action: {
                            showLatexHelper = true
                        }) {
                            HStack(spacing: 5) {
                                Image(systemName: "textformat.math")
                                Text("AI Help / Paste Screenshot")
                            }
                            .font(.caption)
                            .bold()
                            .foregroundColor(.purple)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.purple.opacity(0.12))
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .help("Describe an equation or paste a screenshot from clipboard to convert into LaTeX code")
                        
                        Button(action: {
                            withAnimation {
                                savePreparedNotes(forModuleId: loadedNotesModuleId)
                                isEditingNotes = false
                            }
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark")
                                Text("Save & Done")
                            }
                            .font(.caption)
                            .bold()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .pointingHandCursor()
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                
                // Text Editor & Live LaTeX Preview Stack
                GeometryReader { geo in
                    VStack(spacing: 10) {
                        // Text Editor
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Editor (Markdown & LaTeX)")
                                .font(.caption2)
                                .bold()
                                .foregroundColor(.secondary)
                            
                            TextEditor(text: $preparedNotesText)
                                .font(.system(.body, design: .monospaced))
                                .padding(8)
                                .background(Color(NSColor.controlBackgroundColor))
                                .cornerRadius(8)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.1), lineWidth: 1))
                        }
                        .frame(height: geo.size.height * 0.52)
                        
                        // Live Preview Panel
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Live Math Preview")
                                .font(.caption2)
                                .bold()
                                .foregroundColor(.secondary)
                            
                            ScrollView {
                                VStack(alignment: .leading, spacing: 8) {
                                    if isLaTeX(preparedNotesText) {
                                        LaTeXView(latex: preparedNotesText)
                                            .frame(minHeight: 80)
                                    } else {
                                        Text(preparedNotesText.isEmpty ? "(Preview will appear here as you type)" : preparedNotesText)
                                            .font(.system(size: 15))
                                            .foregroundColor(preparedNotesText.isEmpty ? .secondary : .primary)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                .padding(12)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color(NSColor.controlBackgroundColor))
                            .cornerRadius(8)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.1), lineWidth: 1))
                        }
                        .frame(height: geo.size.height * 0.44)
                    }
                    .padding(.horizontal, 24)
                }
            }
        } else {
            // Notes Viewer + 60-Second Brain Dump Drill
            let notesTrimmed = preparedNotesText.trimmingCharacters(in: .whitespacesAndNewlines)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("1-Page Formula & Identity Cheat Sheet")
                                .font(.title2)
                                .bold()
                            Text("Rehearse a 60-second blank-page memory dump, then review your notes before entering the 15-minute quiet buffer.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        
                        Button(action: {
                            startBrainDumpDrill()
                        }) {
                            HStack(spacing: 5) {
                                Image(systemName: "brain")
                                Text("60s Brain Dump Drill")
                            }
                            .font(.caption)
                            .bold()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .disabled(notesTrimmed.isEmpty)
                        .pointingHandCursor()
                        .help("Hide your cheat sheet for 60 seconds and write key formulas from memory")
                        
                        Button(action: {
                            draftCheatSheetWithAI()
                        }) {
                            HStack(spacing: 4) {
                                if isDraftingCheatSheet {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Image(systemName: "sparkles")
                                }
                                Text(isDraftingCheatSheet ? "Drafting..." : "Draft with AI")
                            }
                            .font(.caption)
                            .bold()
                        }
                        .buttonStyle(.bordered)
                        .disabled(isDraftingCheatSheet || activeModule == nil)
                        .pointingHandCursor()
                        
                        Button(action: {
                            withAnimation {
                                stopBrainDumpTimer()
                                isBrainDumpActive = false
                                isBrainDumpRevealed = false
                                isEditingNotes = true
                            }
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "pencil")
                                Text("Edit Notes")
                            }
                            .font(.caption)
                            .bold()
                        }
                        .buttonStyle(.bordered)
                        .pointingHandCursor()
                    }
                    
                    if notesTrimmed.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "doc.badge.plus")
                                .font(.system(size: 36))
                                .foregroundColor(.secondary)
                            Text("No Prepared Notes Yet")
                                .font(.headline)
                            Text("Click 'Edit Notes' to write your 1-page formula sheet, send cards from Phase 1, or let AI draft one from your curated cards and pinned setups.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 440)
                            
                            HStack(spacing: 10) {
                                Button("Edit Notes Now") {
                                    withAnimation {
                                        isEditingNotes = true
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .pointingHandCursor()
                                
                                Button(action: {
                                    draftCheatSheetWithAI()
                                }) {
                                    HStack(spacing: 5) {
                                        if isDraftingCheatSheet {
                                            ProgressView()
                                                .controlSize(.small)
                                        } else {
                                            Image(systemName: "sparkles")
                                        }
                                        Text(isDraftingCheatSheet ? "Drafting..." : "Draft with AI")
                                    }
                                }
                                .buttonStyle(.bordered)
                                .disabled(isDraftingCheatSheet || activeModule == nil)
                                .pointingHandCursor()
                            }
                        }
                        .padding(40)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color(NSColor.controlBackgroundColor)))
                    } else if isBrainDumpActive && !isBrainDumpRevealed {
                        VStack(spacing: 16) {
                            Image(systemName: "brain.head.profile")
                                .font(.system(size: 38))
                                .foregroundColor(.orange)
                            
                            Text("60-Second Blank-Page Brain Dump")
                                .font(.title2)
                                .bold()
                            
                            Text("Write your top 5–8 formulas, definitions, and sign conventions on scrap paper from memory.")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 440)
                            
                            Text(formattedTime(brainDumpSecondsRemaining))
                                .font(.system(size: 46, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(brainDumpSecondsRemaining <= 10 ? .red : .orange)
                                .padding(.vertical, 6)
                            
                            HStack(spacing: 12) {
                                Button("Cancel") {
                                    stopBrainDumpTimer()
                                    isBrainDumpActive = false
                                    isBrainDumpRevealed = false
                                }
                                .buttonStyle(.bordered)
                                .pointingHandCursor()
                                
                                Button("Reset 60s") {
                                    startBrainDumpDrill()
                                }
                                .buttonStyle(.bordered)
                                .pointingHandCursor()
                                
                                Button("Reveal & Check Now") {
                                    stopBrainDumpTimer()
                                    isBrainDumpRevealed = true
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.green)
                                .pointingHandCursor()
                            }
                        }
                        .padding(36)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.orange.opacity(0.07)))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(Color.orange.opacity(0.3), lineWidth: 1)
                        )
                    } else {
                        if isBrainDumpActive && isBrainDumpRevealed {
                            HStack(spacing: 10) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                                Text("Compare your scrap paper against your cheat sheet — note anything you missed.")
                                    .font(.caption)
                                    .bold()
                                Spacer()
                                Button("Run 60s Drill Again") {
                                    startBrainDumpDrill()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .pointingHandCursor()
                                
                                Button("Exit Drill") {
                                    stopBrainDumpTimer()
                                    isBrainDumpActive = false
                                    isBrainDumpRevealed = false
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .pointingHandCursor()
                            }
                            .padding(12)
                            .background(Color.green.opacity(0.1))
                            .cornerRadius(8)
                        }
                        
                        VStack(alignment: .leading, spacing: 12) {
                            if isLaTeX(preparedNotesText) {
                                LaTeXView(latex: preparedNotesText)
                                    .frame(minHeight: 180)
                            } else {
                                Text(preparedNotesText)
                                    .font(.system(size: 16, weight: .medium))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color(NSColor.controlBackgroundColor)))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                        )
                    }
                }
                .padding(24)
            }
        }
    }
    
    // MARK: - Sub-Tab 1: Pinned Problems Page (Phase 2 Review)
    @ViewBuilder
    private var pinnedProblemsTabView: some View {
        let allModProblems = activeModule != nil ? allModuleProblems : warmupProblems
        let pinnedList = allModProblems.filter { pinnedProblemIds.contains($0.id) }
        
        if pinnedList.isEmpty {
            VStack(spacing: 16) {
                Image(systemName: "pin.slash")
                    .font(.system(size: 40))
                    .foregroundColor(.secondary)
                Text("No Pinned Problems")
                    .font(.title2)
                    .bold()
                Text("When practicing problems in Phase 2 (Setup Warmup), click 'Pin to Phase 3' or 'Missed Setup (Pin)' on any tricky setups you want to review here.")
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
                
                Button("Go to Phase 2: Setup Warmup") {
                    withAnimation {
                        activePhase = 2
                        resetPhaseTimer()
                    }
                }
                .buttonStyle(.bordered)
                .padding(.top, 8)
            }
            .padding(40)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Phase 2 Pinned Setups (\(pinnedList.count))")
                                .font(.title2)
                                .bold()
                            Text("Tricky problem classifications and starting equations pinned during your Phase 2 warmup.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        
                        Button("Clear All") {
                            clearAllPinnedProblems()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .pointingHandCursor()
                    }
                    
                    ForEach(pinnedList) { prob in
                        let topic = topicsMap[prob.topicId]
                        let (s1, s2, _) = PreExamEngine.extractStep1And2(from: prob)
                        
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                if let t = topic {
                                    Text("Week \(t.week): \(t.name)")
                                        .font(.caption)
                                        .bold()
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.orange.opacity(0.12))
                                        .foregroundColor(.orange)
                                        .cornerRadius(4)
                                }
                                
                                Spacer()
                                
                                Button(action: {
                                    togglePinProblem(prob.id)
                                }) {
                                    HStack(spacing: 4) {
                                        Image(systemName: "pin.slash")
                                        Text("Unpin")
                                    }
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                                .pointingHandCursor()
                            }
                            
                            // Problem Text
                            if isLaTeX(prob.content) {
                                LaTeXView(latex: prob.content)
                                    .frame(minHeight: 50)
                            } else {
                                Text(prob.content)
                                    .font(.system(size: 14, weight: .medium))
                            }
                            
                            Divider()
                            
                            // Step 1
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Step 1: Governing Law & Symmetry")
                                    .font(.caption2)
                                    .bold()
                                    .foregroundColor(.blue)
                                if isLaTeX(s1) {
                                    LaTeXView(latex: s1).frame(minHeight: 35)
                                } else {
                                    Text(s1).font(.callout)
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.blue.opacity(0.06))
                            .cornerRadius(6)
                            
                            // Step 2
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Step 2: Coordinate Frame & Initial Equation Setup")
                                    .font(.caption2)
                                    .bold()
                                    .foregroundColor(.green)
                                if isLaTeX(s2) {
                                    LaTeXView(latex: s2).frame(minHeight: 35)
                                } else {
                                    Text(s2).font(.callout)
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.green.opacity(0.06))
                            .cornerRadius(6)
                        }
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color(NSColor.controlBackgroundColor)))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                        )
                    }
                }
                .padding(24)
            }
        }
    }
    
    // MARK: - Sub-Tab 2: Mental Reset & Quiet Buffer
    @ViewBuilder
    private var mentalResetTabView: some View {
        ScrollView {
            VStack(spacing: 22) {
                // 15-Minute Quiet Buffer Timer Card
                VStack(spacing: 12) {
                    HStack {
                        Image(systemName: "timer")
                            .foregroundColor(.green)
                        Text("Pre-Exam Quiet Buffer")
                            .font(.headline)
                        Spacer()
                    }
                    
                    Text("Step away from notes 15 minutes before the exam to let working memory settle.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    
                    HStack(alignment: .center, spacing: 16) {
                        Text(formattedTime(resetTimerSeconds))
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(resetTimerSeconds == 0 ? .green : .primary)
                        
                        Spacer()
                        
                        Button(action: {
                            if isResetTimerRunning {
                                pauseResetTimer()
                            } else {
                                startResetTimer()
                            }
                        }) {
                            HStack(spacing: 5) {
                                Image(systemName: isResetTimerRunning ? "pause.fill" : "play.fill")
                                Text(isResetTimerRunning ? "Pause" : "Start 15m Buffer")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .pointingHandCursor()
                        
                        Button("Reset") {
                            resetResetTimer()
                        }
                        .buttonStyle(.bordered)
                        .pointingHandCursor()
                    }
                }
                .padding(20)
                .frame(maxWidth: 540)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.green.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.green.opacity(0.22), lineWidth: 1))
                
                // 4-4-4-4 Box Breathing Visualizer
                VStack(spacing: 20) {
                    HStack {
                        Image(systemName: "wind")
                            .foregroundColor(.blue)
                        Text("4-4-4-4 Box Breathing Pacer")
                            .font(.headline)
                        Spacer()
                    }
                    
                    let phaseNames = ["Inhale", "Hold", "Exhale", "Hold"]
                    let currentPhaseName = phaseNames[breathingPhaseIndex]
                    
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(0.15))
                            .frame(width: 130, height: 130)
                            .scaleEffect(breathingScale)
                            .animation(.easeInOut(duration: 4.0), value: breathingScale)
                        
                        Circle()
                            .stroke(Color.blue.opacity(0.4), lineWidth: 2)
                            .frame(width: 130, height: 130)
                        
                        VStack(spacing: 2) {
                            Text(currentPhaseName)
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundColor(.primary)
                            Text("\(breathingSecondsLeft)s")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundColor(.secondary)
                        }
                    }
                    .frame(height: 230)
                    .padding(.vertical, 6)
                    
                    HStack(spacing: 8) {
                        Button(action: {
                            if breathingTimer != nil {
                                stopBreathingGuide()
                            } else {
                                startBreathingGuide()
                            }
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: breathingTimer != nil ? "pause.circle.fill" : "play.circle.fill")
                                Text(breathingTimer != nil ? "Pause Breathing Guide" : "Start Breathing Guide")
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.bordered)
                        .pointingHandCursor()
                    }
                }
                .padding(24)
                .frame(maxWidth: 540)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.blue.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.blue.opacity(0.2), lineWidth: 1))
                
                // Pre-Flight Checklist
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Pre-Flight Exam Checklist")
                            .font(.headline)
                        Spacer()
                        Button("Reset") {
                            checklistCompleted = [false, false, false, false]
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .pointingHandCursor()
                    }
                    
                    ChecklistRow(title: "Calculator in correct Angle Mode (Radian vs Degree)", isChecked: $checklistCompleted[0])
                    ChecklistRow(title: "2 working pens, pencils, ruler, eraser ready", isChecked: $checklistCompleted[1])
                    ChecklistRow(title: "Student ID & water bottle ready on desk", isChecked: $checklistCompleted[2])
                    ChecklistRow(title: "First 60s Strategy: Flip paper & write down 5 key identities immediately", isChecked: $checklistCompleted[3])
                }
                .padding(18)
                .frame(maxWidth: 540)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(NSColor.controlBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.1), lineWidth: 1))
                
                // Action: Finish Warmup & Return to Dashboard
                Button(action: {
                    onFinishWarmup()
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.fill")
                            .font(.title3)
                        Text("Finish Warmup & Return to Dashboard")
                            .font(.headline)
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .pointingHandCursor()
                .padding(.bottom, 20)
            }
            .padding(24)
        }
    }
    
    // MARK: - Helpers
    
    private func applyNavigationTarget() {
        if startInEditor {
            activePhase = 3
            phase3SubTab = 0
            isEditingNotes = true
            loadPreparedNotes()
        } else {
            activePhase = initialPhase
            isEditingNotes = false
            resetPhaseTimer()
        }
    }
    
    private func loadCuratedCards() {
        guard let mod = activeModule else {
            curatedCards = []
            return
        }
        let cardIdsKey = "pre_exam_ai_cards_\(mod.id)"
        let allCards = DatabaseManager.shared.getFlashcards(forModuleId: mod.id).filter { !$0.isFlagged }
        
        if let storedIds = UserDefaults.standard.array(forKey: cardIdsKey) as? [Int], !storedIds.isEmpty {
            let matched = storedIds.compactMap { id in allCards.first(where: { $0.id == id }) }
            if !matched.isEmpty {
                curatedCards = matched
                return
            }
        }
        
        curatedCards = PreExamEngine.buildBalancedFallbackDeck(from: allCards, limit: 25)
    }
    
    private func handleSolidCard(_ card: Flashcard) {
        solidCardIds.insert(card.id)
        if currentCardIndex < curatedCards.count - 1 {
            withAnimation(.easeInOut(duration: 0.15)) {
                flippedCardKey = nil
                currentCardIndex += 1
            }
        } else {
            withAnimation {
                flippedCardKey = nil
                activePhase = 2
                resetPhaseTimer()
            }
        }
    }
    
    private func handleBlankedCard(_ card: Flashcard) {
        if !requeuedCardIds.contains(card.id) {
            curatedCards.append(card)
            requeuedCardIds.insert(card.id)
        }
        if currentCardIndex < curatedCards.count - 1 {
            withAnimation(.easeInOut(duration: 0.15)) {
                flippedCardKey = nil
                currentCardIndex += 1
            }
        } else {
            withAnimation(.easeInOut(duration: 0.15)) {
                flippedCardKey = nil
            }
        }
    }
    
    private func appendCardToPreparedNotes(_ card: Flashcard) {
        let modId = activeModule?.id ?? loadedNotesModuleId
        if loadedNotesModuleId != modId {
            loadPreparedNotes()
        }
        let front = card.front.trimmingCharacters(in: .whitespacesAndNewlines)
        let back = card.back.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = "**\(front)**\n\n\(back)"
        let sep = preparedNotesText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "\n\n"
        preparedNotesText += sep + entry
        savePreparedNotes(forModuleId: modId)
        addedToNotesCardIds.insert(card.id)
    }
    
    private func loadPhase2WarmupProblems() {
        guard let mod = activeModule else {
            allModuleProblems = []
            topicsMap = [:]
            warmupProblems = []
            pinnedProblemIds = []
            return
        }
        let topics = DatabaseManager.shared.getTopics(forModuleId: mod.id).sorted(by: { $0.week < $1.week })
        topicsMap = Dictionary(uniqueKeysWithValues: topics.map { ($0.id, $0) })
        
        let moduleProblems = DatabaseManager.shared.getProblems(forModuleId: mod.id)
        self.allModuleProblems = moduleProblems
        warmupProblems = PreExamEngine.buildPhase2WarmupDeck(topics: topics, problems: moduleProblems, minCount: 8, maxCount: 12, shuffle: true)
        
        let pinnedKey = "pre_exam_pinned_problems_\(mod.id)"
        if let stored = UserDefaults.standard.array(forKey: pinnedKey) as? [Int] {
            pinnedProblemIds = Set(stored)
        } else {
            pinnedProblemIds = []
        }
    }
    
    private func reshufflePhase2Problems() {
        guard let mod = activeModule else { return }
        let topics = DatabaseManager.shared.getTopics(forModuleId: mod.id).sorted(by: { $0.week < $1.week })
        warmupProblems = PreExamEngine.buildPhase2WarmupDeck(topics: topics, problems: allModuleProblems, minCount: 8, maxCount: 12, shuffle: true)
        currentProblemIndex = 0
        showSetupStrategy = false
        resetScratchTimer()
    }
    
    private func handleMissedSetup(_ problem: Problem) {
        pinnedProblemIds.insert(problem.id)
        savePinnedProblems()
        advanceAfterSetupJudgment()
    }
    
    private func advanceAfterSetupJudgment() {
        if currentProblemIndex < warmupProblems.count - 1 {
            withAnimation {
                currentProblemIndex += 1
                showSetupStrategy = false
                resetScratchTimer()
            }
        } else {
            withAnimation {
                stopScratchTimer()
                activePhase = 3
                resetPhaseTimer()
            }
        }
    }
    
    private func togglePinProblem(_ problemId: Int) {
        if pinnedProblemIds.contains(problemId) {
            pinnedProblemIds.remove(problemId)
        } else {
            pinnedProblemIds.insert(problemId)
        }
        savePinnedProblems()
    }
    
    private func clearAllPinnedProblems() {
        pinnedProblemIds.removeAll()
        savePinnedProblems()
    }
    
    private func savePinnedProblems() {
        guard let mod = activeModule else { return }
        let pinnedKey = "pre_exam_pinned_problems_\(mod.id)"
        UserDefaults.standard.set(Array(pinnedProblemIds), forKey: pinnedKey)
        UserDefaults.standard.synchronize()
    }
    
    private func loadPreparedNotes() {
        guard let mod = activeModule else {
            loadedNotesModuleId = nil
            lastLoadedNotesText = ""
            preparedNotesText = ""
            return
        }
        let notesKey = "pre_exam_prepared_notes_\(mod.id)"
        let resolvedText: String
        if let stored = UserDefaults.standard.string(forKey: notesKey) {
            if stored.contains("% 1-Page Core Identities & Formulas") {
                resolvedText = ""
                UserDefaults.standard.removeObject(forKey: notesKey)
            } else {
                resolvedText = stored
            }
        } else {
            resolvedText = ""
        }
        loadedNotesModuleId = mod.id
        lastLoadedNotesText = resolvedText
        preparedNotesText = resolvedText
    }
    
    private func savePreparedNotes(forModuleId moduleId: Int?) {
        guard let modId = moduleId else { return }
        let notesKey = "pre_exam_prepared_notes_\(modId)"
        UserDefaults.standard.set(preparedNotesText, forKey: notesKey)
        UserDefaults.standard.synchronize()
        if modId == loadedNotesModuleId {
            lastLoadedNotesText = preparedNotesText
        }
    }
    
    private func loadChecklist() {
        guard let mod = activeModule else {
            loadedChecklistModuleId = nil
            checklistCompleted = [false, false, false, false]
            return
        }
        let key = "pre_exam_checklist_\(mod.id)"
        loadedChecklistModuleId = mod.id
        if let stored = UserDefaults.standard.array(forKey: key) as? [Bool], stored.count == 4 {
            checklistCompleted = stored
        } else {
            checklistCompleted = [false, false, false, false]
        }
    }
    
    private func draftCheatSheetWithAI() {
        guard let mod = activeModule, !isDraftingCheatSheet else { return }
        isDraftingCheatSheet = true
        let allModProblems = allModuleProblems.isEmpty ? DatabaseManager.shared.getProblems(forModuleId: mod.id) : allModuleProblems
        let pinned = allModProblems.filter { pinnedProblemIds.contains($0.id) }
        let cardsSnapshot = curatedCards
        
        Task {
            let draft = await AIHelper.shared.draftPreExamCheatSheet(
                moduleId: mod.id,
                moduleCode: mod.code,
                moduleName: mod.name,
                curatedCards: cardsSnapshot,
                pinnedProblems: pinned
            )
            await MainActor.run {
                self.isDraftingCheatSheet = false
                guard let draft = draft, !draft.isEmpty else { return }
                let hasExisting = !self.preparedNotesText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if hasExisting {
                    self.pendingAIDraftText = draft
                    self.showAIDraftReplaceAlert = true
                } else {
                    self.preparedNotesText = draft
                    self.savePreparedNotes(forModuleId: mod.id)
                }
            }
        }
    }
    
    // MARK: - Timers
    
    private func startScratchTimer() {
        if scratchSecondsRemaining == 0 {
            scratchSecondsRemaining = 30
        }
        isScratchTimerRunning = true
        scratchTimer?.invalidate()
        scratchTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            Task { @MainActor in
                if self.scratchSecondsRemaining > 0 {
                    self.scratchSecondsRemaining -= 1
                } else {
                    self.pauseScratchTimer()
                }
            }
        }
    }
    
    private func pauseScratchTimer() {
        isScratchTimerRunning = false
        scratchTimer?.invalidate()
        scratchTimer = nil
    }
    
    private func resetScratchTimer() {
        pauseScratchTimer()
        scratchSecondsRemaining = 30
    }
    
    private func stopScratchTimer() {
        pauseScratchTimer()
    }
    
    private func startBrainDumpDrill() {
        stopBrainDumpTimer()
        isBrainDumpActive = true
        isBrainDumpRevealed = false
        brainDumpSecondsRemaining = 60
        brainDumpTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            Task { @MainActor in
                if self.brainDumpSecondsRemaining > 1 {
                    self.brainDumpSecondsRemaining -= 1
                } else {
                    self.brainDumpSecondsRemaining = 0
                    self.stopBrainDumpTimer()
                    self.isBrainDumpRevealed = true
                }
            }
        }
    }
    
    private func stopBrainDumpTimer() {
        brainDumpTimer?.invalidate()
        brainDumpTimer = nil
    }
    
    private func startResetTimer() {
        if resetTimerSeconds == 0 {
            resetTimerSeconds = 900
        }
        isResetTimerRunning = true
        resetTimer?.invalidate()
        resetTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            Task { @MainActor in
                if self.resetTimerSeconds > 0 {
                    self.resetTimerSeconds -= 1
                } else {
                    self.pauseResetTimer()
                }
            }
        }
    }
    
    private func pauseResetTimer() {
        isResetTimerRunning = false
        resetTimer?.invalidate()
        resetTimer = nil
    }
    
    private func resetResetTimer() {
        pauseResetTimer()
        resetTimerSeconds = 900
    }
    
    private func stopResetTimer() {
        resetTimer?.invalidate()
        resetTimer = nil
        isResetTimerRunning = false
    }
    
    private func startBreathingGuide() {
        stopBreathingGuide()
        breathingPhaseIndex = 0
        breathingSecondsLeft = 4
        breathingScale = 1.45
        
        breathingTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            Task { @MainActor in
                if self.breathingSecondsLeft > 1 {
                    self.breathingSecondsLeft -= 1
                } else {
                    self.breathingPhaseIndex = (self.breathingPhaseIndex + 1) % 4
                    self.breathingSecondsLeft = 4
                    if self.breathingPhaseIndex == 0 || self.breathingPhaseIndex == 1 {
                        self.breathingScale = 1.45
                    } else {
                        self.breathingScale = 1.0
                    }
                }
            }
        }
    }
    
    private func stopBreathingGuide() {
        breathingTimer?.invalidate()
        breathingTimer = nil
        breathingScale = 1.0
        breathingPhaseIndex = 0
        breathingSecondsLeft = 4
    }
    
    private func resetPhaseTimer() {
        phaseTimeRemainingSeconds = phaseDurationMinutes * 60
        isPhaseTimerPaused = false
    }
    
    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            Task { @MainActor in
                if !self.isPhaseTimerPaused && self.phaseTimeRemainingSeconds > 0 {
                    self.phaseTimeRemainingSeconds -= 1
                }
            }
        }
    }
    
    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
    
    private func formattedTime(_ seconds: Int) -> String {
        let m = seconds / 60
        let s = seconds % 60
        return String(format: "%02d:%02d", m, s)
    }
}

// MARK: - Phase 3 Sub-Tab Button Component
struct Phase3TabButton: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: isSelected ? .bold : .regular))
                    .foregroundColor(isSelected ? .primary : .secondary)
                
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .bold : .medium))
                    .foregroundColor(isSelected ? .primary : .secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? Color.primary.opacity(0.12) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
    }
}

// MARK: - Checklist Row Component
struct ChecklistRow: View {
    let title: String
    @Binding var isChecked: Bool
    
    var body: some View {
        Button(action: {
            isChecked.toggle()
        }) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                    .font(.system(size: 15))
                    .foregroundColor(isChecked ? .green : .secondary)
                
                Text(title)
                    .font(.subheadline)
                    .foregroundColor(isChecked ? .secondary : .primary)
                    .strikethrough(isChecked, color: .secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
    }
}

// MARK: - Phase Header Tab Component (No Time in Title)
struct PhaseHeaderTab: View {
    let phaseNumber: Int
    let title: String
    let isActive: Bool
    let isCompleted: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(isActive ? Color.blue : (isCompleted ? Color.green : Color.secondary.opacity(0.2)))
                        .frame(width: 22, height: 22)
                    
                    if isCompleted {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                    } else {
                        Text("\(phaseNumber)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(isActive ? .white : .primary)
                    }
                }
                
                Text(title)
                    .font(.system(size: 13, weight: isActive ? .bold : .medium))
                    .foregroundColor(isActive ? .primary : .secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isActive ? Color.blue.opacity(0.12) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
    }
}
