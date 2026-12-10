import Foundation
import PDFKit

extension AIHelper {
    // MARK: - Background Processor
    
    func isOllamaRunning() async -> Bool {
        let provider = UserDefaults.standard.string(forKey: "ai_provider") ?? "local"
        if provider == "local" || provider == "tailscale" {
            let host: String
            if provider == "tailscale" {
                host = UserDefaults.standard.string(forKey: "tailscale_host") ?? ""
            } else {
                host = UserDefaults.standard.string(forKey: "local_host") ?? "http://localhost:11434"
            }
            guard !host.isEmpty, let bURL = AIHelper.normalizedOllamaURL(from: host, defaultHost: "http://localhost:11434") else { return false }
            let url = bURL.appendingPathComponent("api/tags")
            var request = URLRequest(url: url)
            request.timeoutInterval = provider == "tailscale" ? 3.0 : 2.0
            do {
                let (_, response) = try await session.data(for: request)
                if let httpResp = response as? HTTPURLResponse, httpResp.statusCode == 200 {
                    return true
                }
                return false
            } catch {
                return false
            }
        } else {
            // For cloud/hermes/openai/groq/anthropic/gemini providers, check the cloud API base URL
            let baseUrl = UserDefaults.standard.string(forKey: "cloud_api_base_url") ?? ""
            let cleanBase = baseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            let isAnthropic = cleanBase.contains("anthropic.com") || provider == "anthropic"
            let isGemini = cleanBase.contains("generativelanguage.googleapis.com") || provider == "gemini"
            
            let modelsUrlString: String
            if isAnthropic {
                modelsUrlString = "https://api.anthropic.com/v1/models"
            } else if isGemini {
                modelsUrlString = "https://generativelanguage.googleapis.com/v1beta/openai/models"
            } else if cleanBase.hasSuffix("/v1") || cleanBase.hasSuffix("/v1beta") {
                modelsUrlString = "\(cleanBase)/models"
            } else if cleanBase.isEmpty {
                modelsUrlString = "https://api.openai.com/v1/models"
            } else {
                modelsUrlString = "\(cleanBase)/v1/models"
            }
            guard let url = URL(string: modelsUrlString) else { return false }
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.timeoutInterval = 3.0
            let apiKey = KeychainHelper.get(account: "cloud_api_key")
            if isAnthropic {
                if !apiKey.isEmpty {
                    request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
                }
                request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            } else {
                if !apiKey.isEmpty {
                    request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                }
            }
            do {
                let (_, response) = try await session.data(for: request)
                if let httpResp = response as? HTTPURLResponse, httpResp.statusCode < 500 {
                    return true
                }
                return false
            } catch {
                return false
            }
        }
    }
    

    /// Ensures local Ollama is running safely without blocking MainActor or spawning duplicate processes.
    func ensureLocalOllamaRunning() async {
        let url = baseURL.appendingPathComponent("api/tags")
        var request = URLRequest(url: url)
        request.timeoutInterval = 2.5
        if let _ = try? await session.data(for: request) {
            return // Running and healthy
        }
        
        guard !Self.isStartingLocalOllama else { return }
        Self.isStartingLocalOllama = true
        defer { Self.isStartingLocalOllama = false }
        
        let alreadyActive = await Task.detached(priority: .utility) { () -> Bool in
            let pgrep = Process()
            pgrep.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
            pgrep.arguments = ["-x", "ollama"]
            pgrep.standardOutput = FileHandle.nullDevice
            pgrep.standardError = FileHandle.nullDevice
            guard (try? pgrep.run()) != nil else { return false }
            pgrep.waitUntilExit()
            return pgrep.terminationStatus == 0
        }.value
        
        if alreadyActive {
            self.logToFile("[AI Helper LOG] Ollama process already active in system, awaiting readiness...")
            for _ in 0..<5 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                var checkReq = URLRequest(url: url)
                checkReq.timeoutInterval = 2.0
                if let _ = try? await session.data(for: checkReq) {
                    return
                }
            }
            return
        }
        
        let fm = FileManager.default
        let launchSpec: (executable: String, arguments: [String])? = {
            if fm.fileExists(atPath: "/Applications/Ollama.app") {
                return ("/usr/bin/open", ["-a", "Ollama", "--background"])
            } else if fm.fileExists(atPath: "/usr/local/bin/ollama") {
                return ("/usr/local/bin/ollama", ["serve"])
            } else if fm.fileExists(atPath: "/opt/homebrew/bin/ollama") {
                return ("/opt/homebrew/bin/ollama", ["serve"])
            }
            return nil
        }()
        
        guard let spec = launchSpec else {
            self.logToFile("[AI Helper LOG] Ollama binary not installed in standard paths.")
            return
        }
        
        self.logToFile("[AI Helper LOG] Launching Ollama application...")
        let launchError: Error? = await Task.detached(priority: .utility) {
            let openTask = Process()
            openTask.executableURL = URL(fileURLWithPath: spec.executable)
            openTask.arguments = spec.arguments
            openTask.standardOutput = FileHandle.nullDevice
            openTask.standardError = FileHandle.nullDevice
            do {
                try openTask.run()
                return nil
            } catch {
                return error
            }
        }.value
        
        if let launchError {
            self.logToFile("[AI Helper LOG] Failed to launch Ollama: \(launchError.localizedDescription)")
            return
        }
        
        for _ in 0..<10 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            var checkReq = URLRequest(url: url)
            checkReq.timeoutInterval = 1.5
            if let _ = try? await session.data(for: checkReq) {
                self.logToFile("[AI Helper LOG] Local Ollama is now ready.")
                return
            }
        }
        self.logToFile("[AI Helper LOG] Local Ollama did not respond within 10s.")
    }
    
    func startBackgroundProcessor() {
        guard !isBackgroundProcessorStarted else { return }
        isBackgroundProcessorStarted = true
        Task {
            print("[AI Helper] Background processor manager started.")

            while true {
                do {
                    let bgEnabled = await MainActor.run { self.isBackgroundAIEnabled }
                    if !bgEnabled {
                        await MainActor.run {
                            self.activeJobDescription = "Background AI Disabled"
                        }
                        try await Task.sleep(nanoseconds: 10_000_000_000) // Sleep 10s when disabled
                        continue
                    }
                    
                    // Check if any interactive user request is active. If so, yield.
                    let isUserBusy = await MainActor.run { self.activeUserRequestsCount > 0 }
                    if isUserBusy {
                        try await Task.sleep(nanoseconds: 2_000_000_000) // Sleep 2s
                        continue
                    }
                    
                    let pendingJob = await self.getNextPendingJob()
                    let provider = UserDefaults.standard.string(forKey: "ai_provider") ?? "local"
                    let isLocalProvider = (provider == "local")
                    
                    if let job = pendingJob {
                        // If remote provider is disconnected and all 3 auto-retries are exhausted, wait for manual Retry
                        if !isLocalProvider && self.autoReconnectExhausted {
                            await MainActor.run {
                                self.isProcessing = false
                                self.activeJobDescription = "AI Server Offline"
                            }
                            try await Task.sleep(nanoseconds: 5_000_000_000)
                            continue
                        }
                        
                        // Pending work found! Make sure power saving mode is disengaged
                        await MainActor.run {
                            if self.isPowerSavingMode {
                                self.isPowerSavingMode = false
                                print("[AI Helper] Pending AI tasks detected — exiting Power Saving Mode.")
                                if isLocalProvider {
                                    PhysicsStudyApp.startOllamaServer()
                                }
                            }
                        }
                        
                        let online = await self.isOllamaRunning()
                        if online {
                            await MainActor.run {
                                if self.isAIDisconnected {
                                    self.isAIDisconnected = false
                                    self.disconnectionMessage = ""
                                    self.autoReconnectAttempts = 0
                                    self.autoReconnectExhausted = false
                                }
                            }
                            if self.awakeActivityToken == nil {
                                self.awakeActivityToken = ProcessInfo.processInfo.beginActivity(
                                    options: [.background, .idleSystemSleepDisabled],
                                    reason: "Processing AI summaries and primers overnight"
                                )
                                print("[AI Helper] System sleep disabled while processing queue.")
                            }
                            
                            self.isProcessing = true
                            self.activeJobDescription = job.description
                            
                            let task = Task {
                                await job.task()
                            }
                            await MainActor.run {
                                self.currentBackgroundTask = task
                            }
                            
                            await task.value
                            
                            await MainActor.run {
                                self.currentBackgroundTask = nil
                            }
                            
                            self.isProcessing = false
                            self.activeJobDescription = "Idle"
                            try await Task.sleep(nanoseconds: 2_000_000_000) // 2s cooldown
                            continue
                        } else {
                            await MainActor.run {
                                self.isAIDisconnected = true
                                self.disconnectionMessage = isLocalProvider ? "Local Ollama Offline" : "\(self.remoteEngineName) Disconnected"
                                self.isProcessing = false
                                self.isAIBusy = false
                                self.activeJobDescription = "AI Server Offline"
                            }
                            if !isLocalProvider && !self.autoReconnectExhausted {
                                _ = await self.attemptAutoReconnect(manualRetry: false)
                            }
                            try await Task.sleep(nanoseconds: 5_000_000_000)
                            continue
                        }
                    } else {
                        // No pending jobs in the queue
                        if let token = self.awakeActivityToken {
                            ProcessInfo.processInfo.endActivity(token)
                            self.awakeActivityToken = nil
                            print("[AI Helper] System sleep re-enabled (queue idle).")
                        }
                        
                        // Check for power saver (only when queue is empty and provider is local)
                        await MainActor.run {
                            if isLocalProvider && self.isAutoPowerSaverEnabled {
                                let idleTime = Date().timeIntervalSince(self.lastAIAccessTimestamp)
                                if idleTime > 300 && !self.isPowerSavingMode {
                                    self.isPowerSavingMode = true
                                    self.activeJobDescription = "Power Saving Mode"
                                    print("[AI Helper] 5 minutes of AI inactivity reached — entering Power Saving Mode.")
                                    PhysicsStudyApp.stopOllamaServer()
                                }
                            }
                            if !self.isPowerSavingMode {
                                self.activeJobDescription = "Idle"
                            }
                        }
                        
                        try await Task.sleep(nanoseconds: 8_000_000_000) // 8s idle sleep
                    }
                } catch {
                    print("[AI Helper] Error in background processor: \(error)")
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                }
            }
        }
    }
    
    struct PendingJob {
        let description: String
        let task: () async -> Void
    }
    
    func getNextPendingJob() async -> PendingJob? {
        let allModules = DatabaseManager.shared.getModules()
        
        // Pass 1: Prioritize missing note summaries across ALL modules first!
        for module in allModules {
            let notes = DatabaseManager.shared.getNotes(forModuleId: module.id)
            for note in notes {
                guard !note.filePath.isEmpty else { continue }
                if (note.aiSummary == nil || note.aiSummary?.isEmpty == true || note.aiSummary?.contains("Unable to generate summary") == true) && !self.isNoteFailed(noteId: note.id) {
                    return PendingJob(description: "Analyze Note (Note ID \(note.id))") {
                        await self.processNoteSync(noteId: note.id)
                    }
                }
            }
        }
        
        // Pass 2: Rename generic lecture titles across all modules
        for module in allModules {
            let notes = DatabaseManager.shared.getNotes(forModuleId: module.id)
            for note in notes {
                guard !note.filePath.isEmpty else { continue }
                if self.isDefaultTitle(note.title, moduleName: module.name) && !self.isNoteFailed(noteId: note.id) {
                    return PendingJob(description: "Rename Title (Note ID \(note.id))") {
                        await self.generateDescriptiveTitle(noteId: note.id)
                    }
                }
            }
        }
        
        // Pass 3: Missing pre-lecture primers across all modules
        for module in allModules {
            let notes = DatabaseManager.shared.getNotes(forModuleId: module.id)
            for (idx, note) in notes.enumerated() {
                guard !note.filePath.isEmpty else { continue }
                if (note.preLecturePrimer == nil || note.preLecturePrimer?.isEmpty == true || note.preLecturePrimer?.contains("Unable to generate pre-lecture primer") == true) && !self.isNoteFailed(noteId: note.id) {
                    let prevNoteId = idx > 0 ? notes[idx - 1].id : nil
                    return PendingJob(description: "Primer (Note ID \(note.id))") {
                        _ = await self.generatePreLecturePrimer(currentNoteId: note.id, prevNoteId: prevNoteId)
                    }
                }
            }
        }
        
        return nil
    }
    
    // MARK: - Problem Solution & Steps Generation
    
    func generateProblemSolution(content: String) async -> String {
        await withUserPriority {
            let provider = taskProvider(for: "route_math", defaultProvider: "tailscale")
            let model = await getOllamaModel(forProvider: provider, forceLocal: provider == "local")
            let prompt = """
            You are an expert physics solver. Solve the following practice problem step-by-step:
            ---
            \(content)
            ---
            Provide a clean, precise, and accurate solution. Use LaTeX formatting for all mathematical equations.
            ALWAYS wrap all inline math variables, formulas, and math symbols in single dollar signs (e.g. $x_i$, $\theta$), and all block equations in double dollar signs (e.g. $$E = mc^2$$) on their own lines. Never output naked equations or symbols without delimiters.
            Output ONLY the final solution and explanation. Do not include conversational introduction or general filler.
            """
            return await callOllama(prompt: prompt, model: model, timeout: 120.0, overrideProvider: provider) ?? ""
        }
    }
    
    func generateProblemSteps(content: String, solution: String) async -> [String] {
        await withUserPriority {
            let provider = taskProvider(for: "route_steps", defaultProvider: "tailscale")
            let model = await getOllamaModel(forProvider: provider, forceLocal: provider == "local")
            self.logToFile("[AI Helper LOG] generateProblemSteps called for content: '\(content.prefix(60))...' with solution: '\(solution.prefix(60))...'")
            let prompt = """
            You are a physics teaching assistant. Break down the following practice problem and its solution into a sequence of simple, clear step-by-step instructions or scaffolding questions.
            
            Problem:
            \(content)
            
            Full Solution:
            \(solution)
            
            Break it down into at least 2 and at most 6 distinct, sequential, and actionable steps.
            CRITICAL FIDELITY RULE: Follow the exact mathematical method, proof strategy, intermediate equations, notations, physical/dimensional checks, and numerical values in the Full Solution above. Do NOT substitute an alternative derivation method or invent unstated assumptions.
            ALWAYS wrap all math formulas, variables, and math symbols inside each step in standard single dollar signs (e.g. $F = ma$, $q$, $\\theta$). Never leave them without delimiters.
            Format the output strictly as a list with each step starting with 'Step X:' (e.g. 'Step 1: Calculate the charge...', 'Step 2: Find the electric field...').
            Do NOT include introduction, general filler, or raw markdown lists. Output only the steps.
            """
            self.logToFile("[AI Helper LOG] Sending prompt to Ollama (\(model), provider: \(provider))...")
            guard let res = await callOllama(prompt: prompt, model: model, timeout: 120.0, overrideProvider: provider) else {
                self.logToFile("[AI Helper LOG] callOllama returned nil in generateProblemSteps")
                return []
            }
            self.logToFile("[AI Helper LOG] Received response from Ollama. Length: \(res.count)")
            let steps = self.parseStepsFromLLMResponse(res)
            self.logToFile("[AI Helper LOG] Returning \(steps.count) steps.")
            return steps
        }
    }
    
    func curatePreExamFlashcards(moduleId: Int, moduleCode: String) async {
        await withUserPriority {
            let provider = isLocalOnlyMode ? "local" : (UserDefaults.standard.string(forKey: "ai_provider") ?? "local")
            startAITask(description: "Curating Phase 1 Cards for \(moduleCode)...", forceLocal: provider == "local", provider: provider)
            defer {
                finishAITask(force: true)
            }
            self.logToFile("[AI Helper LOG] curatePreExamFlashcards started for module ID \(moduleId) (\(moduleCode)).")
            
            let allCards = DatabaseManager.shared.getFlashcards(forModuleId: moduleId)
            // Strict exclusion: exclude flagged cards (reserved for QA/editing) and trivial/overly basic cards
            let nonFlaggedPool = allCards.filter { !$0.isFlagged }
            let candidatePool = nonFlaggedPool.isEmpty ? allCards : nonFlaggedPool
            let candidatePairs = PreExamEngine.buildAICurationCandidates(from: allCards, bucketCount: 5, maxCandidates: 50)
            self.logToFile("[AI Helper LOG] Total eligible non-flagged cards found for module \(moduleCode): \(candidatePool.count); sampled \(candidatePairs.count) candidates across semester buckets.")
            
            guard !candidatePairs.isEmpty else {
                return
            }
            
            var cardSummaries: [[String: Any]] = []
            for pair in candidatePairs {
                let c = pair.card
                cardSummaries.append([
                    "id": c.id,
                    "semesterBucket": pair.bucket,
                    "front": String(c.front.prefix(150)),
                    "back": String(c.back.prefix(150)),
                    "easeFactor": c.easeFactor,
                    "repetitions": c.repetitions
                ])
            }
            
            guard let jsonData = try? JSONSerialization.data(withJSONObject: cardSummaries, options: []),
                  let jsonString = String(data: jsonData, encoding: .utf8) else {
                let fallback = PreExamEngine.buildBalancedFallbackDeck(from: candidatePool, limit: 25).map(\.id)
                UserDefaults.standard.set(fallback, forKey: "pre_exam_ai_cards_\(moduleId)")
                self.aiCuratedCardsVersion += 1
                return
            }
            
            let model = await getOllamaModel(forProvider: provider, forceLocal: provider == "local")
            self.logToFile("[AI Helper LOG] Dispatching pre-exam card curation to provider: \(provider), model: \(model)...")
            
            let prompt = """
            You are a STEM exam coach for module \(moduleCode). Select the 25 BEST flashcards for a 40-minute pre-exam memory priming session from the candidates below.
            
            UNIFORM SEMESTER COVERAGE REQUIREMENT:
            Each candidate includes `"semesterBucket"` from 1 (earliest lectures) to 5 (latest lectures).
            Select 25 cards that provide BALANCED, EVEN COVERAGE across ALL buckets 1 through 5.
            DO NOT cluster selections in early buckets — ensure middle and late buckets (3, 4, 5) are equally well represented!
            
            CONFIDENCE-PRESERVING DIFFICULTY MIX:
            Aim for ~60% core high-yield formulas/definitions (even if easeFactor is higher) and ~40% fragile/boundary-condition traps (lower easeFactor) so the student enters the exam sharp and confident without panicking.
            
            Categorize and pick cards representing:
            1. Core Definitions and Theorems
            2. Validity and Applicability Constraints
            3. Boundary Conditions and Limiting Cases
            4. Notation and Sign Conventions
            
            STRICT EXCLUSION RULES:
            1. EXCLUDE any trivial, elementary, or overly basic flashcards (e.g. basic unit definitions or single-word trivial facts).
            2. EXCLUDE cards requiring long multi-step calculations or multi-page derivations.
            3. Focus ONLY on high-yield, non-trivial core concepts, validity conditions, boundary cases, and notation traps.
            
            Candidates JSON:
            \(jsonString)
            
            OUTPUT REQUIREMENT:
            Return ONLY a raw JSON array of up to 25 unique integer card IDs from the candidates above, e.g. [12, 45, 3, 19, 88]. Do NOT include any markdown formatting, code block markers, or commentary text.
            """
            
            var rawSelectedIds: [Int] = []
            if let response = await callOllama(prompt: prompt, model: model, forceLocal: provider == "local", overrideProvider: provider) {
                self.logToFile("[AI Helper LOG] Response received (length \(response.count)): '\(response.prefix(150))...'")
                
                let strippedResponse = response.replacingOccurrences(of: #"(?s)<think>.*?</think>"#, with: "", options: .regularExpression)
                let arrayPattern = #"\[\s*\d+(?:\s*,\s*\d+)*\s*\]"#
                if let range = strippedResponse.range(of: arrayPattern, options: .regularExpression) {
                    let jsonSubstring = String(strippedResponse[range])
                    if let data = jsonSubstring.data(using: .utf8),
                       let ids = try? JSONSerialization.jsonObject(with: data, options: []) as? [Int],
                       !ids.isEmpty {
                        rawSelectedIds = ids
                        self.logToFile("[AI Helper LOG] Successfully parsed \(ids.count) AI-selected card IDs: \(ids)")
                    } else {
                        self.logToFile("[AI Helper LOG] Substring JSON array extraction failed for string: '\(jsonSubstring.prefix(100))'")
                    }
                } else {
                    self.logToFile("[AI Helper LOG] No integer JSON array found in response.")
                }
            } else {
                self.logToFile("[AI Helper LOG] callOllama returned nil during pre-exam curation.")
            }
            
            let selectedIds = PreExamEngine.sanitizeCuratedCardIds(rawSelectedIds, validPool: candidatePool, limit: 25)
            if rawSelectedIds.isEmpty {
                self.logToFile("[AI Helper LOG] AI curation returned 0 valid IDs — used balanced semester fallback deck (\(selectedIds.count) IDs).")
            }
            
            UserDefaults.standard.set(selectedIds, forKey: "pre_exam_ai_cards_\(moduleId)")
            UserDefaults.standard.synchronize()
            self.aiCuratedCardsVersion += 1
            self.logToFile("[AI Helper LOG] Pre-exam card curation completed for module \(moduleCode). Saved \(selectedIds.count) sanitized card IDs to persistent UserDefaults.")
        }
    }
    
    func draftPreExamCheatSheet(
        moduleId: Int,
        moduleCode: String,
        moduleName: String,
        curatedCards: [Flashcard],
        pinnedProblems: [Problem]
    ) async -> String? {
        await withUserPriority {
            let provider = isLocalOnlyMode ? "local" : (UserDefaults.standard.string(forKey: "ai_provider") ?? "local")
            startAITask(description: "Drafting Phase 3 Cheat Sheet for \(moduleCode)...", forceLocal: provider == "local", provider: provider)
            defer {
                finishAITask(force: true)
            }
            self.logToFile("[AI Helper LOG] draftPreExamCheatSheet started for module ID \(moduleId) (\(moduleCode)).")
            
            let cardsBlock: String = curatedCards.prefix(25).enumerated().map { idx, card in
                let f = card.front.trimmingCharacters(in: .whitespacesAndNewlines)
                let b = card.back.trimmingCharacters(in: .whitespacesAndNewlines)
                return "\(idx + 1). Q: \(f)\n   A: \(b)"
            }.joined(separator: "\n")
            
            let pinnedBlock: String = pinnedProblems.prefix(8).enumerated().map { idx, prob in
                let (s1, s2, _) = PreExamEngine.extractStep1And2(from: prob)
                let stmt = PreExamEngine.safeLaTeXSnippet(prob.content, maxChars: 180)
                return "\(idx + 1). Problem: \(stmt)\n   Step 1: \(s1)\n   Step 2: \(s2)"
            }.joined(separator: "\n")
            
            let model = await getOllamaModel(forProvider: provider, forceLocal: provider == "local")
            
            let prompt = """
            You are a physics and mathematics exam coach preparing a concise 1-page pre-exam cheat sheet for module \(moduleCode): \(moduleName).
            
            Synthesize ONLY from the source material below into a tight, scannable Markdown + LaTeX reference sheet that can be memorized and dumped onto scrap paper during the first 60 seconds of the exam.
            
            FORMATTING RULES:
            - Use Markdown headings (`### ...`) and bullet points.
            - Use `$ ... $` for inline LaTeX and `$$ ... $$` for key display equations.
            - Do NOT use any emojis anywhere.
            - Keep each bullet short, crisp, and high-yield (omit long derivations and fluff).
            - Use exactly these 4 sections (omit "### Key Problem Setups" only if no pinned problems are provided):
              ### Core Formulas & Definitions
              ### Validity Conditions & Limiting Cases
              ### Sign Conventions & Common Traps
              ### Key Problem Setups
            
            CURATED FLASHCARDS (\(min(curatedCards.count, 25))):
            \(cardsBlock.isEmpty ? "(None provided)" : cardsBlock)
            
            PINNED TRICKY PROBLEM SETUPS (\(min(pinnedProblems.count, 8))):
            \(pinnedBlock.isEmpty ? "(None pinned)" : pinnedBlock)
            
            Return ONLY the formatted Markdown/LaTeX cheat sheet text with no outer code-fence wrapper or commentary.
            """
            
            guard let response = await callOllama(prompt: prompt, model: model, forceLocal: provider == "local", overrideProvider: provider) else {
                self.logToFile("[AI Helper LOG] draftPreExamCheatSheet returned nil for module \(moduleCode).")
                return nil
            }
            
            var cleaned = response.replacingOccurrences(of: #"(?s)<think>.*?</think>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if cleaned.hasPrefix("```") {
                if let firstNewline = cleaned.firstIndex(of: "\n") {
                    cleaned = String(cleaned[cleaned.index(after: firstNewline)...])
                }
                if cleaned.hasSuffix("```") {
                    cleaned = String(cleaned.dropLast(3))
                }
                cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            self.logToFile("[AI Helper LOG] draftPreExamCheatSheet generated \(cleaned.count) chars for \(moduleCode).")
            return cleaned.isEmpty ? nil : cleaned
        }
    }
}
