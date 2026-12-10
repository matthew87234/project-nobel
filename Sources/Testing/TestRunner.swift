#if DEBUG
import Foundation

public struct TestRunner {
    private static let totalSuites = 21
    private static var assertionCount = 0
    private static var failureCount = 0
    private static var lastSuiteFailureCount = 0
    
    private static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: @autoclosure () -> String = "Assertion failed",
        file: StaticString = #fileID,
        line: UInt = #line
    ) {
        assertionCount += 1
        if !condition() {
            failureCount += 1
            print("  [FAIL] \(file):\(line): \(message())")
        }
    }
    
    private static func reportSuite(_ index: Int, _ name: String) {
        if failureCount == lastSuiteFailureCount {
            print("  [PASS] [\(index)/\(totalSuites)] \(name) passed")
        } else {
            let newFailures = failureCount - lastSuiteFailureCount
            print("  [FAIL] [\(index)/\(totalSuites)] \(name) FAILED (\(newFailures) failure(s))")
            lastSuiteFailureCount = failureCount
        }
    }
    
    @MainActor
    public static func runTests() {
        assertionCount = 0
        failureCount = 0
        lastSuiteFailureCount = 0
        
        print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
        print("[TEST] Executing Project Nobel Built-in Test Suite...")
        print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
        let helper = AIHelper.shared
        
        // 1. isStepHeader tests
        expect(helper.isStepHeader("Step 1: Calculate force"))
        expect(helper.isStepHeader("Step 2. Calculate energy"))
        expect(helper.isStepHeader("**Step 3:** Calculate charge"))
        expect(helper.isStepHeader("### Step 4: Solve"))
        expect(helper.isStepHeader("1. Convert units"))
        expect(helper.isStepHeader("2) Substitute values"))
        expect(helper.isStepHeader("- Use Coulomb's law"))
        expect(helper.isStepHeader("* Compute the integral"))
        expect(!helper.isStepHeader("Here is the step-by-step solution:"))
        expect(!helper.isStepHeader("To solve this, we can follow these steps:"))
        expect(!helper.isStepHeader("$$E = mc^2$$"))
        expect(!helper.isStepHeader("This is not a step."))
        expect(!helper.isStepHeader("2026-07-14"))
        reportSuite(1, "testIsStepHeader")
        
        // 2. cleanStepText tests
        expect(helper.cleanStepText("Step 1: Calculate force") == "Calculate force")
        expect(helper.cleanStepText("**Step 2:** Find potential") == "Find potential")
        expect(helper.cleanStepText("### Step 3. Solve integration") == "Solve integration")
        expect(helper.cleanStepText("1. Convert to SI units") == "Convert to SI units")
        expect(helper.cleanStepText("2) Substitute $x=5$") == "Substitute $x=5$")
        expect(helper.cleanStepText("- Compute the final value") == "Compute the final value")
        expect(helper.cleanStepText("**Heaviest boson:** **Higgs**") == "Heaviest boson: Higgs")
        expect(helper.cleanStepText("- **Reaction 1:** **Forbidden**") == "Reaction 1: Forbidden")
        reportSuite(2, "testCleanStepText")
        
        // 3. parseStepsFromLLMResponse tests
        let response1 = """
        Here is the step-by-step solution to the physics problem:
        
        Step 1: Identify the given quantities.
        We have $m = 2\\text{ kg}$ and $a = 5\\text{ m/s}^2$.
        
        Step 2: Apply Newton's second law.
        $$F = ma$$
        
        Step 3: Calculate the force.
        $$F = 2 \\times 5 = 10\\text{ N}$$
        
        I hope this helps! Let me know if you need more details.
        """
        let steps1 = helper.parseStepsFromLLMResponse(response1)
        expect(steps1.count == 3)
        expect(steps1[0] == "Identify the given quantities.\nWe have $m = 2\\text{ kg}$ and $a = 5\\text{ m/s}^2$.")
        expect(steps1[1] == "Apply Newton's second law.\n$$F = ma$$")
        expect(steps1[2] == "Calculate the force.\n$$F = 2 \\times 5 = 10\\text{ N}$$")
        
        let response2 = """
        - First, identify $v_0 = 10\\text{ m/s}$.
        - Second, use $v = v_0 + at$.
        - Third, solve for $v = 15\\text{ m/s}$.
        """
        let steps2 = helper.parseStepsFromLLMResponse(response2)
        expect(steps2.count == 3)
        expect(steps2[0] == "First, identify $v_0 = 10\\text{ m/s}$.")
        expect(steps2[1] == "Second, use $v = v_0 + at$.")
        expect(steps2[2] == "Third, solve for $v = 15\\text{ m/s}$.")
        
        let response3 = """
        1. Write the Schrodinger equation.
        2. Set up boundary conditions.
        """
        let steps3 = helper.parseStepsFromLLMResponse(response3)
        expect(steps3.count == 2)
        expect(steps3[0] == "Write the Schrodinger equation.")
        expect(steps3[1] == "Set up boundary conditions.")
        
        let response4 = """
        First, we calculate the gradient. The potential function is given.
        
        Then, we find the electric field as the negative gradient of potential.
        """
        let steps4 = helper.parseStepsFromLLMResponse(response4)
        expect(steps4.count == 2)
        expect(steps4[0] == "[Conceptual Setup]\n\nFirst, we calculate the gradient. The potential function is given.")
        expect(steps4[1] == "[Governing Formulation]\n\nThen, we find the electric field as the negative gradient of potential.")
        
        let response5 = """
        [STEP]
        Tier: Conceptual Setup
        Subpart: (i)
        Content: State Euler reciprocity relation:
        $$
        \\frac{\\partial M}{\\partial y} = \\frac{\\partial N}{\\partial x}
        $$
        [/STEP]
        [STEP]
        Tier: Governing Formulation
        Subpart: (i)
        Content: Apply to differential $dG = \\alpha dx + \\beta \\frac{x}{y} dy$.
        [/STEP]
        [STEP]
        Tier: Algebraic Derivation
        Subpart: (i)
        Content: Conclude exactness test.
        [/STEP]
        """
        let steps5 = helper.parseStepsFromLLMResponse(response5)
        expect(steps5.count == 3)
        expect(steps5[0].contains("[Conceptual Setup]"))
        expect(steps5[0].contains("(i)"))
        expect(steps5[1].contains("[Governing Formulation]"))
        expect(steps5[2].contains("[Algebraic Derivation]"))
        reportSuite(3, "testParseStepsFromLLMResponse")
        
        // 4. splitSolutionIntoSubparts
        let solution = """
        (i) Noting that N = n_up + n_down, we find E = mu H (N - 2n_up).
        (ii) There are N C n_up configurations, giving entropy S(n_up) via Stirling's approximation.
        (iii) Microcanonical vs Canonical ensemble comparison.
        (iv) Temperature reciprocal 1/T and negative temperature limit.
        """
        let subparts = helper.splitSolutionIntoSubparts(solution)
        expect(subparts.count == 4)
        expect(subparts[0].subpart == "(i)")
        expect(subparts[0].content.contains("E = mu H"))
        expect(subparts[1].subpart == "(ii)")
        expect(subparts[1].content.contains("Stirling's approximation"))
        expect(subparts[2].subpart == "(iii)")
        expect(subparts[3].subpart == "(iv)")
        reportSuite(4, "testSplitSolutionIntoSubparts")
        
        // 5. Glitch and repetition detection & Hybrid offline policy
        expect(!helper.hasRepetitiveGlitch("Short unique math text."))
        expect(!helper.hasRepetitiveGlitch("Value = 1000000 eV"))
        expect(helper.hasRepetitiveGlitch("Energy = aaaaaa"))
        expect(helper.hasRepetitiveGlitch(String(repeating: "Identical repeating line of text.\n", count: 20)))
        let savedOfflinePolicy = UserDefaults.standard.object(forKey: "hybrid_offline_policy")
        UserDefaults.standard.removeObject(forKey: "hybrid_offline_policy")
        expect(!helper.shouldFallbackToLocalWhenRemoteOffline)
        UserDefaults.standard.set("wait", forKey: "hybrid_offline_policy")
        expect(!helper.shouldFallbackToLocalWhenRemoteOffline)
        UserDefaults.standard.set("fallback", forKey: "hybrid_offline_policy")
        expect(helper.shouldFallbackToLocalWhenRemoteOffline)
        if let savedOfflinePolicy {
            UserDefaults.standard.set(savedOfflinePolicy, forKey: "hybrid_offline_policy")
        } else {
            UserDefaults.standard.removeObject(forKey: "hybrid_offline_policy")
        }
        reportSuite(5, "testRepetitiveGlitchDetection")
        
        // 6. Tabular to Array Conversion tests
        let tabularInput = """
        \\begin{tabular}{|c|c|}
        \\hline
        Name & Mass \\\\
        \\hline
        anti-neutron & 939 MeV \\\\
        \\hline
        \\end{tabular}
        """
        let convertedTable = convertTabularToArray(tabularInput)
        expect(convertedTable.contains("\\begin{array}{|c|c|}"))
        expect(convertedTable.contains("\\end{array}"))
        expect(convertedTable.contains("$$"))
        expect(convertedTable.contains("\\text{Name}"))
        expect(convertedTable.contains("\\text{Mass}"))
        reportSuite(6, "testTabularConversion")
        
        // 7. sanitizeLaTeX markdown asterisks and url tests
        let rawWithStars = "**Heaviest boson:** **Higgs** online \\url{http://pdg.lbl.gov}"
        let sanitized = sanitizeLaTeX(rawWithStars)
        expect(!sanitized.contains("**"))
        expect(!sanitized.contains("\\url"))
        expect(sanitized.contains("Heaviest boson: Higgs"))
        expect(sanitized.contains("http://pdg.lbl.gov"))
        reportSuite(7, "testMarkdownBoldStripping")
        
        // 8. FlashcardScheduler prioritization & SM-2 Hard interval progression tests
        let untouchedCard = Flashcard(id: 1, moduleId: 1, front: "U1", back: "B1", nextReviewDate: "2026-10-01", interval: 0, easeFactor: 2.5, repetitions: 0, createdDate: "2026-10-01", isFlagged: false)
        let overdueCard = Flashcard(id: 2, moduleId: 2, front: "O1", back: "B2", nextReviewDate: "2026-10-17", interval: 1, easeFactor: 1.5, repetitions: 0, createdDate: "2026-10-01", isFlagged: false)
        let dueTodayCards = (3...20).map { idx in
            Flashcard(id: idx, moduleId: (idx % 2) + 1, front: "D\(idx)", back: "B\(idx)", nextReviewDate: "2026-11-01", interval: 1, easeFactor: 1.8, repetitions: 0, createdDate: "2026-10-15", isFlagged: false)
        }
        let sessionDeck = FlashcardScheduler.buildSessionDeck(
            candidates: [untouchedCard, overdueCard] + dueTodayCards,
            targetCount: 5,
            today: "2026-11-01",
            studyAhead: false
        )
        expect(sessionDeck.count == 5, "Session deck should match targetCount")
        expect(sessionDeck.contains(where: { $0.id == 1 }), "Untouched card must be prioritized into session deck")
        expect(sessionDeck.contains(where: { $0.id == 2 }), "Oldest overdue card must be prioritized into session deck")
        expect(FlashcardScheduler.calculateNextInterval(card: untouchedCard, quality: 3) == 3.8, "First Good rating on untouched card (ease 2.5) must schedule 3.8d out")
        expect(FlashcardScheduler.calculateNextInterval(card: overdueCard, quality: 3) == 3.6, "Good rating on interval=1, ease=1.5 card must advance to 3.6d")
        expect(FlashcardScheduler.calculateNextInterval(card: overdueCard, quality: 2) == 3.0, "Hard rating on interval=1 card must advance to 3.0d")
        expect(FlashcardScheduler.calculateNextRepetitions(card: overdueCard, quality: 2) == 1, "Hard rating must advance repetitions to at least 1")
        expect(FlashcardScheduler.calculateNextEaseFactor(currentEase: 2.5, quality: 3) == 2.5, "Good rating must not penalize ease factor")
        reportSuite(8, "testFlashcardScheduler")
        
        // 9. Question Subpart Extraction & "i.e." avoidance
        let unifiedProblemWithIE = """
        For $\\hat{H}(t) = \\hat{H}$, i.e., a time-independent Hamiltonian, we found that the solution to this equation was
        $$U(t, t_0) = \\exp \\left( -\\frac{i}{\\hbar} \\hat{H}(t - t_0) \\right) \\,.$$
        Show that this means we can write the spectral decomposition.
        """
        expect(!helper.questionHasSubparts(unifiedProblemWithIE), "Question with 'i.e.' must not be identified as having subparts")
        
        let problemWithImplicitPreambleA = """
        The 0-th energy eigenstate of the simple harmonic oscillator can be written as
        $$|0\\rangle = \\alpha_0 \\int dx \\psi_0(x) |x\\rangle$$
        Work out what \\alpha_0 is.
        (b) The second energy eigenstate can similarly be written as...
        (c) Show that \\langle 0|2\\rangle = 0.
        (d) What does this imply about the states?
        """
        let extractedSubs = helper.extractQuestionSubparts(problemWithImplicitPreambleA)
        expect(extractedSubs.count == 4, "Implicit preamble before (b) must be inferred as (a), producing 4 subparts")
        expect(extractedSubs[0].subpart == "(a)")
        expect(extractedSubs[1].subpart == "(b)")
        expect(extractedSubs[2].subpart == "(c)")
        expect(extractedSubs[3].subpart == "(d)")
        expect(helper.questionHasSubparts(problemWithImplicitPreambleA))
        reportSuite(9, "testQuestionSubpartExtraction")
        
        // 10. OCR Answer Deduplication
        let repeatedAnswer = AIHelper.ExtractedAnswer(label: "Problem Continuation", content: "$$\\int dx \\, e^{-c^2 x^2} = \\sqrt{\\pi / c^2}$$")
        let distinctAnswer = AIHelper.ExtractedAnswer(label: "Part (b)", content: "$$\\langle 0 | \\hat{p} | 0 \\rangle = 0$$")
        let rawAnswers = [repeatedAnswer, repeatedAnswer, repeatedAnswer, repeatedAnswer, distinctAnswer]
        let deduplicated = helper.deduplicateExtractedAnswers(rawAnswers)
        expect(deduplicated.count == 2, "4 identical repeated OCR blocks must be deduplicated into 1")
        expect(deduplicated[0].label == "Problem Continuation")
        expect(deduplicated[1].label == "Part (b)")
        reportSuite(10, "testDeduplicateAnswers")
        
        // 11. Unclosed [STEP] parsing and untagged paragraph consolidation
        let unclosedStepResponse = """
        [STEP]
        Tier: Conceptual Setup
        Subpart: (a)
        Content: State the ground state wavefunction:
        $$
        \\psi_0(x) = \\exp(-c^2 x^2)
        $$
        [STEP]
        Tier: Governing Formulation
        Subpart: (a)
        Content: Integrate over the full real line.
        """
        let parsedUnclosed = helper.parseStepsFromLLMResponse(unclosedStepResponse, hasSubparts: true)
        expect(parsedUnclosed.count == 2, "Unclosed [STEP] response must produce 2 valid steps")
        expect(parsedUnclosed[0].contains("[Conceptual Setup]"), "Step 1 must contain [Conceptual Setup]")
        expect(!parsedUnclosed[0].contains("[STEP]"), "Raw [STEP] tags must never leak into step content")
        expect(parsedUnclosed[1].contains("[Governing Formulation]"), "Step 2 must contain [Governing Formulation]")
        
        let untaggedFragmentedResponse = """
        The inverse operator relation can be shown by direct substitution.
        
        $$
        \\frac{1}{\\hat{A}} - \\frac{1}{\\hat{B}} = \\frac{1}{\\hat{A}} (\\hat{B} - \\hat{A}) \\frac{1}{\\hat{B}}
        $$
        
        We multiply through by A and B to verify the identity.
        
        $$
        = \\frac{1}{\\hat{A}} \\hat{B} \\frac{1}{\\hat{B}} - \\frac{1}{\\hat{A}} \\hat{A} \\frac{1}{\\hat{B}}
        $$
        """
        let consolidatedSteps = helper.parseStepsFromLLMResponse(untaggedFragmentedResponse, hasSubparts: false)
        expect(consolidatedSteps.count <= 3, "Untagged isolated equations must be consolidated into structured steps")
        expect(consolidatedSteps[0].contains("[Conceptual Setup]"), "Untagged step 1 must be auto-assigned a diagnostic tier")
        reportSuite(11, "testUnclosedStepParsingAndParagraphConsolidation")
        
        // 12. Thinking Block Stripping & Non-Thinking Verification (preserve user UserDefaults)
        let prevTextThinking = UserDefaults.standard.object(forKey: "ai_text_thinking_enabled")
        let prevVisionThinking = UserDefaults.standard.object(forKey: "ai_vision_thinking_enabled")
        defer {
            if let prevTextThinking {
                UserDefaults.standard.set(prevTextThinking, forKey: "ai_text_thinking_enabled")
            } else {
                UserDefaults.standard.removeObject(forKey: "ai_text_thinking_enabled")
            }
            if let prevVisionThinking {
                UserDefaults.standard.set(prevVisionThinking, forKey: "ai_vision_thinking_enabled")
            } else {
                UserDefaults.standard.removeObject(forKey: "ai_vision_thinking_enabled")
            }
        }
        
        let thinkingResponse = """
        <think>
        The user wants to derive the energy eigenvalues.
        First, apply the Hamiltonian to the eigenstate.
        </think>
        [STEP]
        Tier: Conceptual Setup
        Subpart: (a)
        Content: Apply the Hamiltonian operator $\\hat{H} |n\\rangle = E_n |n\\rangle$.
        [STEP]
        Tier: Verification & Result
        Subpart: (a)
        Content: The resulting energy is $E_n = \\hbar \\omega (n + 1/2)$.
        """
        let parsedThinking = helper.parseStepsFromLLMResponse(thinkingResponse, hasSubparts: true)
        expect(parsedThinking.count == 2, "Thinking trace must be stripped, leaving 2 valid steps")
        expect(!parsedThinking[0].contains("<think>") && !parsedThinking[0].contains("</think>"), "Step must not contain think tags")
        expect(!parsedThinking[0].contains("The user wants to derive"), "Thinking monologue must be omitted")
        expect(parsedThinking[0].contains("[Conceptual Setup]"), "Step 1 must have Conceptual Setup")
        
        let genReq = GenerateRequest(model: "qwen3:8b", prompt: "test", stream: false, think: false)
        let encData = try? JSONEncoder().encode(genReq)
        let encStr = encData.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        expect(encStr.contains("\"think\":false"), "GenerateRequest must encode think:false in JSON payload")
        UserDefaults.standard.set(true, forKey: "ai_text_thinking_enabled")
        UserDefaults.standard.set(false, forKey: "ai_vision_thinking_enabled")
        expect(UserDefaults.standard.bool(forKey: "ai_text_thinking_enabled") == true, "Text thinking should be enabled")
        expect(UserDefaults.standard.bool(forKey: "ai_vision_thinking_enabled") == false, "Vision thinking should be disabled")
        reportSuite(12, "testThinkingBlockStripping")
        
        // 13. LaTeX Cleaning & Reasoning Suppression
        let rawLatexWithFences = """
        ```latex
        \\hat{J}_\\pm |j, m_j\\rangle = \\hbar \\sqrt{j(j+1) - m_j(m_j \\pm 1)} |j, m_j \\pm 1\\rangle
        ```
        """
        expect(helper.cleanLaTeXOutput(rawLatexWithFences) == "\\hat{J}_\\pm |j, m_j\\rangle = \\hbar \\sqrt{j(j+1) - m_j(m_j \\pm 1)} |j, m_j \\pm 1\\rangle")
        
        let rawWithPreamble = """
        The equation is:
        $$\\int_{a}^{b} x^2 \\, dx$$
        """
        expect(helper.cleanLaTeXOutput(rawWithPreamble) == "\\int_{a}^{b} x^2 \\, dx")
        
        let pureThinkingOutput = "<think>\nLet's see what the image shows...\n</think>"
        expect(helper.cleanLaTeXOutput(pureThinkingOutput) == nil, "Pure thinking output must resolve to nil")
        
        let cutOffThinkingOutput = "<think>\nLet's analyze the differential operator without closing tag"
        expect(helper.cleanLaTeXOutput(cutOffThinkingOutput) == nil, "Cut-off thinking block must resolve to nil")
        reportSuite(13, "testLaTeXCleaningAndReasoningSuppression")
        
        // 14. LaTeX align conversion, double-backslash fix, and placeholder template escaping
        let alignRaw = #"\begin{align*} x &= 1 \end{align*}"#
        let alignSanitized = sanitizeLaTeX(alignRaw)
        expect(alignSanitized.contains(#"\begin{aligned}"#), "align* must convert to \\begin{aligned}")
        expect(alignSanitized.contains(#"\end{aligned}"#), "end{align*} must convert to \\end{aligned}")
        
        let dblCmdSanitized = sanitizeLaTeX(#"\\frac{1}{2} \\ \alpha"#)
        expect(dblCmdSanitized.contains(#"\frac{1}{2}"#), "Double backslash command must collapse to single backslash \\frac")
        expect(!dblCmdSanitized.contains("$1"), "Double backslash fix must not leak $1 template literal")
        expect(dblCmdSanitized.contains(#"\\ \alpha"#), "LaTeX line break \\\\ must be preserved")
        
        var draftWithPlaceholder = "Derive: [AI: Generating LaTeX...] then simplify."
        let trickLatex = #"$\frac{1}{2} + $0$"#
        AILatexPlaceholder.replaceOrAppend(in: &draftWithPlaceholder, with: trickLatex)
        expect(draftWithPlaceholder == #"Derive: $\frac{1}{2} + $0$ then simplify."#, "Placeholder replacement must preserve backslashes and $0 verbatim")
        reportSuite(14, "testLaTeXAlignBackslashAndPlaceholderEscaping")
        
        // 15. Pre-Lecture Primer UTF-16 Unicode parsing (no final section truncation & inline brackets preserved)
        let unicodePrimer = """
        [What Happened in the Last Lecture]
        We integrated ∫ ψ*(x) ℏ ∂_x ψ(x) dx over ℝ and summed ∑_{n=0}^∞ c_n → 1, with résumé note élan.

        [How it Links into This Lecture]
        Next we compute ⟨ψ|Ĥ|ψ⟩ using ∑_n E_n |c_n|^2 in ℝ³.

        [What You Will Learn Today]
        Spectral decomposition for Hermitian operators ∑ ∫ ℏ ψ ℝ.

        [Three Open Questions for the Lecture]
        - 1. Why is ℏ ≠ 0 critical for ⟨[x̂, p̂]⟩?
        - 2. Does ∑_n |c_n|^2 = 1 hold for scattering states in ℝ?
        """
        let primerSections = PreLectureView.parsePrimerSections(unicodePrimer)
        expect(primerSections.count == 4, "All 4 Unicode primer sections must be parsed (got \(primerSections.count))")
        expect(primerSections.last?.content.contains("scattering states in ℝ?") == true, "Final primer section must not be truncated by UTF-16 vs Character count mismatch")
        reportSuite(15, "testPreLectureUnicodeSectionParsing")
        
        // 16. Exam date parsing & weekly time distribution bucketing
        expect(ModuleManagerView.parseExamDate("2026-05-18 09:30") != nil, "Full datetime exam date must parse")
        expect(ModuleManagerView.parseExamDate("2026-05-18") != nil, "Date-only exam date must parse cleanly")
        expect(ModuleManagerView.parseExamDate("") == nil, "Empty exam date must return nil")
        
        let buckets = DatabaseManager.bucketTimeDurations([2, 7, 12, 18, 25, 40, 55, 75])
        expect(buckets.count == 8, "Should produce 8 time distribution bins")
        expect(buckets.allSatisfy { $0.count == 1 }, "Each sample duration must land in its exact bin (got \(buckets))")
        let emptyBuckets = DatabaseManager.bucketTimeDurations([])
        expect(emptyBuckets.allSatisfy { $0.count == 0 }, "Empty durations must produce all-zero bins")
        reportSuite(16, "testExamDateAndTimeDistributionBucketing")
        
        // 17. Shared LaTeX delimiter wrapping & POSIX cached DateFormatters
        expect(LaTeXDelimiterHelper.wrap("E = mc^2") == "$E = mc^2$", "Single-line math must wrap in inline $...$")
        expect(LaTeXDelimiterHelper.wrap("E = mc^2", preferBlock: true) == "$$\nE = mc^2\n$$", "preferBlock must wrap in $$...$$ block")
        expect(LaTeXDelimiterHelper.wrap("$$x+y$$") == "$$x+y$$", "Already-delimited LaTeX must be preserved verbatim")
        
        let sampleDateStr = "2026-05-18"
        let parsedDateOnly = DatabaseManager.dateFormatter.date(from: sampleDateStr)
        expect(parsedDateOnly != nil && DatabaseManager.dateFormatter.string(from: parsedDateOnly!) == sampleDateStr, "POSIX dateFormatter must round-trip yyyy-MM-dd")
        let sampleDateTimeStr = "2026-05-18 09:30"
        let parsedDateTime = DatabaseManager.dateTimeFormatter.date(from: sampleDateTimeStr)
        expect(parsedDateTime != nil && DatabaseManager.dateTimeFormatter.string(from: parsedDateTime!) == sampleDateTimeStr, "POSIX dateTimeFormatter must round-trip yyyy-MM-dd HH:mm")
        reportSuite(17, "testLaTeXDelimiterWrappingAndDateFormatters")
        
        // 18. FlashcardDeckOrganizer sorting, filtering & plainPreviewText tests
        let modA = Module(id: 1, code: "6CCP3212", name: "Statistical Mechanics", semester: 1, year: 3, testDate: "")
        let modB = Module(id: 2, code: "5CCP2240", name: "Electromagnetism", semester: 2, year: 2, testDate: "")
        let orgModules = [1: modA, 2: modB]
        let orgCards = [
            Flashcard(id: 10, moduleId: 1, front: "$$\\text{Beta question}$$", back: "Answer B", nextReviewDate: "2026-12-05", interval: 4.0, easeFactor: 2.6, repetitions: 2, createdDate: "2026-11-01", isFlagged: false),
            Flashcard(id: 11, moduleId: 2, front: "Alpha question", back: "Answer A", nextReviewDate: "2026-11-20", interval: 0.0, easeFactor: 1.5, repetitions: 0, createdDate: "2026-11-10", isFlagged: true),
            Flashcard(id: 12, moduleId: 1, front: "Gamma\n\n  question", back: "Answer G\n$$E = mc^2$$", nextReviewDate: "2026-11-26", interval: 1.5, easeFactor: 2.1, repetitions: 1, createdDate: "2026-11-05", isFlagged: false)
        ]
        let todayOrg = "2026-11-26"
        
        expect(FlashcardDeckOrganizer.plainPreviewText("Gamma\n\n  question\n$$E = mc^2$$") == "Gamma question E = mc^2", "plainPreviewText must collapse newlines and $$ delimiters cleanly")
        
        let newest = FlashcardDeckOrganizer.filterAndSort(orgCards, query: "", statusFilter: .all, sort: .newestFirst, today: todayOrg, modulesDict: orgModules)
        expect(newest.map(\.id) == [11, 12, 10], "newestFirst must sort by createdDate descending")
        
        let oldest = FlashcardDeckOrganizer.filterAndSort(orgCards, query: "", statusFilter: .all, sort: .oldestFirst, today: todayOrg, modulesDict: orgModules)
        expect(oldest.map(\.id) == [10, 12, 11], "oldestFirst must sort by createdDate ascending")
        
        let dueSoonest = FlashcardDeckOrganizer.filterAndSort(orgCards, query: "", statusFilter: .all, sort: .dueDateSoonest, today: todayOrg, modulesDict: orgModules)
        expect(dueSoonest.map(\.id) == [11, 12, 10], "dueDateSoonest must sort earliest nextReviewDate first")
        
        let dueLatest = FlashcardDeckOrganizer.filterAndSort(orgCards, query: "", statusFilter: .all, sort: .dueDateLatest, today: todayOrg, modulesDict: orgModules)
        expect(dueLatest.map(\.id) == [10, 12, 11], "dueDateLatest must sort latest nextReviewDate first")
        
        let hardest = FlashcardDeckOrganizer.filterAndSort(orgCards, query: "", statusFilter: .all, sort: .hardestFirst, today: todayOrg, modulesDict: orgModules)
        expect(hardest.map(\.id) == [11, 12, 10], "hardestFirst must sort lowest easeFactor first")
        
        let easiest = FlashcardDeckOrganizer.filterAndSort(orgCards, query: "", statusFilter: .all, sort: .easiestFirst, today: todayOrg, modulesDict: orgModules)
        expect(easiest.map(\.id) == [10, 12, 11], "easiestFirst must sort highest easeFactor first")
        
        let shortestInt = FlashcardDeckOrganizer.filterAndSort(orgCards, query: "", statusFilter: .all, sort: .intervalShortest, today: todayOrg, modulesDict: orgModules)
        expect(shortestInt.map(\.id) == [11, 12, 10], "intervalShortest must sort shortest interval first")
        
        let longestInt = FlashcardDeckOrganizer.filterAndSort(orgCards, query: "", statusFilter: .all, sort: .intervalLongest, today: todayOrg, modulesDict: orgModules)
        expect(longestInt.map(\.id) == [10, 12, 11], "intervalLongest must sort longest interval first")
        
        let alphaAZ = FlashcardDeckOrganizer.filterAndSort(orgCards, query: "", statusFilter: .all, sort: .alphabeticalAZ, today: todayOrg, modulesDict: orgModules)
        expect(alphaAZ.map(\.id) == [11, 12, 10], "alphabeticalAZ must order Alpha, Gamma, text{Beta...} or plain key cleanly")
        
        let alphaSimple = FlashcardDeckOrganizer.filterAndSort([
            Flashcard(id: 1, moduleId: 1, front: "$\\alpha$ Zeta", back: "1", nextReviewDate: "", interval: 0, easeFactor: 2.5, repetitions: 0, createdDate: "2026-11-01"),
            Flashcard(id: 2, moduleId: 1, front: "Beta", back: "2", nextReviewDate: "", interval: 0, easeFactor: 2.5, repetitions: 0, createdDate: "2026-11-01")
        ], query: "", statusFilter: .all, sort: .alphabeticalAZ, today: todayOrg, modulesDict: orgModules)
        expect(alphaSimple.map(\.id) == [1, 2], "alphabeticalAZ must strip leading $ and \\ so alpha sorts before Beta")
        
        let alphaZA = FlashcardDeckOrganizer.filterAndSort(alphaSimple, query: "", statusFilter: .all, sort: .alphabeticalZA, today: todayOrg, modulesDict: orgModules)
        expect(alphaZA.map(\.id) == [2, 1], "alphabeticalZA must reverse alphabetical order")
        
        let flaggedFirst = FlashcardDeckOrganizer.filterAndSort(orgCards, query: "", statusFilter: .all, sort: .flaggedFirst, today: todayOrg, modulesDict: orgModules)
        expect(flaggedFirst.first?.id == 11, "flaggedFirst must put flagged cards first")
        
        let byModule = FlashcardDeckOrganizer.filterAndSort(orgCards, query: "", statusFilter: .all, sort: .moduleCode, today: todayOrg, modulesDict: orgModules)
        expect(byModule.first?.id == 11, "moduleCode must sort 5CCP2240 before 6CCP3212")
        
        let onlyFlagged = FlashcardDeckOrganizer.filterAndSort(orgCards, query: "", statusFilter: .flagged, sort: .newestFirst, today: todayOrg, modulesDict: orgModules)
        expect(onlyFlagged.map(\.id) == [11], "Flagged status filter must return only flagged cards")
        
        let onlyDue = FlashcardDeckOrganizer.filterAndSort(orgCards, query: "", statusFilter: .due, sort: .newestFirst, today: todayOrg, modulesDict: orgModules)
        expect(onlyDue.map(\.id) == [11, 12], "Due status filter must include overdue and due-today cards")
        
        let onlyNew = FlashcardDeckOrganizer.filterAndSort(orgCards, query: "", statusFilter: .untouched, sort: .newestFirst, today: todayOrg, modulesDict: orgModules)
        expect(onlyNew.map(\.id) == [11], "New status filter must return only repetitions==0 && interval==0 cards")
        
        let queryMatch = FlashcardDeckOrganizer.filterAndSort(orgCards, query: "Electromagnetism", statusFilter: .all, sort: .newestFirst, today: todayOrg, modulesDict: orgModules)
        expect(queryMatch.map(\.id) == [11], "Search query must match module name as well as front/back")
        
        let year3Modules = FlashcardDeckOrganizer.modulesForYear(orgModules, year: 3)
        expect(year3Modules.map(\.id) == [1], "modulesForYear must return only modules matching the selected year")
        expect(FlashcardDeckOrganizer.formatCardDate("2026-07-16", fallbackDate: "2026-11-27") == "16 Jul 2026", "formatCardDate must format existing yyyy-MM-dd dates cleanly")
        expect(FlashcardDeckOrganizer.formatCardDate("", fallbackDate: "2026-11-27") == "27 Nov 2026", "formatCardDate must fall back to today when createdDate is empty")
        reportSuite(18, "testFlashcardSortingAndFiltering")
        
        // 19. Answer Sheet Deduplication, Boundary Splitting & Matching
        expect(helper.parseExtractedAnswers("NO_ANSWERS_ON_PAGE").isEmpty, "NO_ANSWERS_ON_PAGE must parse to empty answer list")
        expect(helper.parseExtractedAnswers("<think>Checking page</think>\nNO_ANSWERS_ON_PAGE").isEmpty, "Thinking + NO_ANSWERS_ON_PAGE must parse to empty answer list")
        
        let combinedPages = [
            "PROBLEM SHEET 1\nSection 1 and 2\n1. The wavefunction of a transverse wave on a string is:\n2. Does the following function represent a wave?",
            "2\n6. Show that the wavefunction is a solution of the wave equation.\n8. A plane harmonic, linearly polarized EM wave",
            "3\nSOLUTIONS\n1. A cosine wave can be written as:\n2. It is a wave if it satisfies the wave equation:",
            "4\nFor x = 0\n4. We need to rewrite the wavefunction"
        ]
        expect(helper.findSolutionsSectionStartPage(pageTexts: combinedPages) == 2, "Must detect SOLUTIONS section starting on page index 2")
        expect(helper.findSolutionsSectionStartPage(pageTexts: ["SOLUTIONS\n1. A cosine wave", "2. Solution"]) == 0, "Pure solution PDF starting on page 0 must return 0")
        expect(helper.findSolutionsSectionStartPage(pageTexts: ["1. Question one\nSolution: x=1", "2. Question two\nSolution: x=2"]) == 0, "Inline-solution PDF without later SOLUTIONS header must return 0")
        
        expect(helper.extractProblemNumberFromLabel("Problem 4") == 4)
        expect(helper.extractProblemNumberFromLabel("8.") == 8)
        expect(helper.extractProblemNumberFromLabel("8 (a)") == 8)
        expect(helper.extractProblemNumberFromLabel("Solution 6") == 6)
        expect(helper.extractProblemNumberFromLabel("Part (c)") == nil, "Subpart labels must not parse as problem numbers")
        expect(helper.extractProblemNumberFromLabel("Amplitude $A_2$") == nil, "Inline math subscripts must not parse as problem numbers")
        
        let opticsQuestions: [ExtractedProblem] = [
            ExtractedProblem(content: "The wavefunction of a transverse wave on a string is:\n$$\\psi(x,t) = (30\\text{ cm})\\cos[(6.28\\text{ rad/m})x - (20\\text{ rad/s})t].$$\nCalculate the frequency $f$, wavelength $\\lambda$, period $T$, amplitude $A$, phase velocity $v$ and direction of propagation of this wave.", solutionHint: ""),
            ExtractedProblem(content: "Does the following function, in which $A$ is a constant, represent a wave?\n$$\\psi(x,t) = A(x - vt)$$", solutionHint: ""),
            ExtractedProblem(content: "Consider the pulse described in terms of its displacement at $t = 0$ by:\n$$\\psi(x,t)\\bigg|_{t=0} = \\frac{C}{2 + x^2}$$\nwhere $C$ is a constant. Draw the disturbance's profile. Write an expression for the wave, having a speed $v$ in the negative $x$ direction as a function of time $t$. What is the profile of the wave at some time $t > 0$?", solutionHint: ""),
            ExtractedProblem(content: "A Gaussian wave has the form $\\psi(x,t) = A e^{-a(bx + ct)^2}$. Use the fact that $\\psi(x,t) = f(x \\pm vt)$ to determine its speed.", solutionHint: ""),
            ExtractedProblem(content: "For each of the following function determine the which correspond to a travelling wave and for each of those the associated wave speed:\n$$\\psi(x,t) = (ax - bt)^2$$\n$$\\psi(x,t) = (ax + bt + c)^2$$\n$$\\psi(x,t) = \\frac{1}{(ax^2 + b)}$$", solutionHint: ""),
            ExtractedProblem(content: "Show that the wavefunction\n$$\\psi(x,t) = A \\sin[k(x - vt)]$$\nis a solution of the wave equation.", solutionHint: ""),
            ExtractedProblem(content: "De Broglie's hypothesis states that every particle has an associated wavelength proportional to Planck's constant ($h = 6.6 \\times 10^{-34}$ J·s). Compare the wavelength of a 6 kg stone with a speed of 1 m/s with that of light in the red part of the spectrum.", solutionHint: ""),
            ExtractedProblem(content: "A plane harmonic, linearly polarized EM wave has an electric field intensity given by:\n$$\\vec{E} = E_0 \\hat{k} \\cos\\left[ \\pi 10^{15} \\left( t - \\frac{x}{0.65c} \\right) \\right]$$\nwhile traveling in a piece of glass. Find:\n(a) The frequency of the light.\n(b) Its wavelength.\n(c) The refractive index of the glass.", solutionHint: "")
        ]
        
        let opticsAnswers: [AIHelper.ExtractedAnswer] = [
            // 10 improvised answers from Pages 1-2
            AIHelper.ExtractedAnswer(label: "Problem 1", content: "Direction of propagation: positive x-direction, f = 3.18 Hz, T = 0.314 s."),
            AIHelper.ExtractedAnswer(label: "Problem 2", content: "Here f(x) = A(x), so it is a traveling wave."),
            AIHelper.ExtractedAnswer(label: "Problem 3", content: "At t = 0, symmetric curve peaked at x = 0."),
            AIHelper.ExtractedAnswer(label: "Problem 4", content: "To match f(x \\pm vt), v = c/b."),
            AIHelper.ExtractedAnswer(label: "Problem 5", content: "Let f(z) = (z+c)^2. Then v = b/a."),
            AIHelper.ExtractedAnswer(label: "Problem 6", content: "d^2 psi / dt^2 = v^2 d^2 psi / dx^2."),
            AIHelper.ExtractedAnswer(label: "Problem 7", content: "For red light: wavelength \\lambda_{\\text{red}} \\approx 700 \\text{ nm}. Ratio 1.6 \\times 10^{-28}."),
            AIHelper.ExtractedAnswer(label: "Problem 8 (a)", content: "f = 5 \\times 10^{14} \\text{ Hz}."),
            AIHelper.ExtractedAnswer(label: "Problem 8 (b)", content: "\\lambda = 1.3 \\mu\\text{m}."),
            AIHelper.ExtractedAnswer(label: "Problem 8 (c)", content: "n = 1.54."),
            // 10 official answers from Pages 3-6
            AIHelper.ExtractedAnswer(label: "Problem 1", content: "A cosine wave can be written as: $$\\psi(x,t) = A\\cos(kx - \\omega t)$$ k = 6.28 rad/m, \\lambda = 1 m, v = 3.18 m/s, f = 3.18 s^{-1}, T = 0.31 s."),
            AIHelper.ExtractedAnswer(label: "Problem 2", content: "It is a wave if it satisfies the wave equation: $$\\frac{\\partial^2 \\psi}{\\partial x^2} = \\frac{1}{v^2} \\frac{\\partial^2 \\psi}{\\partial t^2}$$ So for $\\psi(x,t) = A(x - vt)$, both second derivatives are 0."),
            AIHelper.ExtractedAnswer(label: "Problem 3", content: "The function $$\\psi(x,t)\\bigg|_{t=0} = \\frac{C}{2 + x^2}$$ is an even function of $x$. Derivative: $$\\frac{d\\psi(x,0)}{dx} = \\frac{-2Cx}{(2 + x^2)^2}$$"),
            AIHelper.ExtractedAnswer(label: "Problem Continuation", content: "For $x = 0$ $\\psi(0,0) = \\frac{C}{2}$. Shifted along the $x$-direction of $\\Delta x = -vt$.\n4. We need to rewrite the wavefunction as $\\psi = f(x \\pm vt)$ so:\n$$\\psi(x,t) = A e^{-ab^2 (x + \\frac{c}{b} t)^2}$$\nAlternative method: using the wavefunction to solve the wave equation."),
            AIHelper.ExtractedAnswer(label: "Problem Continuation (Wave Graph)", content: "The image includes a graph with $\\psi(x,t>0)$ as a solid curve, $\\psi(x,0)$ as a dashed curve, and a label \"C/2\" near a point on the dashed curve."),
            AIHelper.ExtractedAnswer(label: "Problem 5", content: "1. $\\psi(x,t) = (ax - bt)^2 = a^2(x - \\frac{bt}{a})^2 \\Rightarrow v = \\frac{b}{a}$\n2. $\\psi(x,t) = (ax + bt + c)^2 \\Rightarrow v = -\\frac{b}{a}$\n3. $\\psi(x,t) = \\frac{1}{(ax^2 + b)}$ is not a wave."),
            AIHelper.ExtractedAnswer(label: "Problem 6", content: "The wave equation is: $$\\frac{\\partial^2 \\psi}{\\partial x^2} = \\frac{1}{v^2} \\frac{\\partial^2 \\psi}{\\partial t^2}$$ Let's apply it to $\\psi(x,t) = A \\sin[k(x - vt)]$:"),
            AIHelper.ExtractedAnswer(label: "Problem 7", content: "The linear momentum of the stone is given by:\n$|\\vec{p}| = m|\\vec{v}| = 6 \\text{ kg} \\frac{\\text{m}}{\\text{s}} = 6 \\text{ N s}$"),
            AIHelper.ExtractedAnswer(label: "De Broglie wavelength calculation", content: "Using De Broglie's hypothesis: $\\lambda = \\frac{h}{m|\\vec{v}|} = 1.1 \\times 10^{-34}\\text{m}$\nUnits check: $[\\lambda] = \\frac{\\text{J s}}{\\text{N s}} = \\text{m}$"),
            AIHelper.ExtractedAnswer(label: "Electromagnetic wave expression analysis", content: "$\\vec{E} = E_0 \\hat{k} \\cos\\left[\\pi 10^{15} \\left(t - \\frac{x}{0.65c}\\right)\\right]$\nThus:\n(a) The frequency is $f = 5 \\times 10^{14}\\text{Hz}$\n(b) We can calculate the wavelength from $k$: $\\lambda = 3.90 \\times 10^{-7}\\text{m} = 390\\text{nm}$\n(c) We can calculate the refractive index from: $n = \\frac{1}{0.65} = 1.54$")
        ]
        
        let matchedOptics = helper.matchExtractedAnswersToQuestions(questions: opticsQuestions, rawAnswers: opticsAnswers)
        let q1Joined = (matchedOptics[1] ?? []).map(\.content).joined(separator: "\n")
        let q2Joined = (matchedOptics[2] ?? []).map(\.content).joined(separator: "\n")
        let q3Joined = (matchedOptics[3] ?? []).map(\.content).joined(separator: "\n")
        let q4Joined = (matchedOptics[4] ?? []).map(\.content).joined(separator: "\n")
        let q5Joined = (matchedOptics[5] ?? []).map(\.content).joined(separator: "\n")
        let q6Joined = (matchedOptics[6] ?? []).map(\.content).joined(separator: "\n")
        let q7Joined = (matchedOptics[7] ?? []).map(\.content).joined(separator: "\n")
        let q8Joined = (matchedOptics[8] ?? []).map(\.content).joined(separator: "\n")
        
        expect(q1Joined.contains("3.18 s^{-1}") && !q1Joined.contains("0.314 s"), "Q1 must match official Page 3 solution")
        expect(q2Joined.contains(#"\frac{\partial^2 \psi}{\partial x^2}"#) && !q2Joined.contains("f(x) = A(x)"), "Q2 must match official Page 3 PDE solution")
        expect(q3Joined.contains(#"\frac{-2Cx}{(2 + x^2)^2}"#) && q3Joined.contains(#"\Delta x = -vt"#) && q3Joined.contains("solid curve") && !q3Joined.contains("We need to rewrite"), "Q3 must get its continuation + wave graph without bleeding into Q4")
        expect(q4Joined.contains("e^{-ab^2") && q4Joined.contains("Alternative method"), "Q4 must get split off from Page 4 continuation")
        expect(q5Joined.contains(#"-\frac{b}{a}"#) && q5Joined.contains("is not a wave"), "Q5 must retain all 3 internal numbered items without false splitting")
        expect(q6Joined.contains(#"\sin[k(x - vt)]"#), "Q6 must match official Page 5 wave equation solution")
        expect(q7Joined.contains(#"6 \text{ N s}"#) && q7Joined.contains("Units check:") && !q7Joined.contains("700 \\text{ nm}"), "Q7 must combine momentum + Units check and discard improvised red light ratio")
        expect(q8Joined.contains("390\\text{nm}") && q8Joined.contains("1.54") && !q8Joined.contains("1.3 \\mu") && !q8Joined.contains("cosine wave"), "Q8 must match only Page 6 EM solution without absorbing Q1-Q7")
        reportSuite(19, "testAnswerSheetDeduplicationSplittingAndMatching")
        
        // 20. Completed exam filtering & DatabaseManager isolation tests
        let refCalendar = Calendar(identifier: .gregorian)
        if let refNow = DatabaseManager.dateTimeFormatter.date(from: "2026-12-10 15:00") {
            let emptyOpen = Module(id: 1, code: "T1", name: "Empty Open", semester: 1, year: 3, testDate: "", examCompleted: false)
            let emptyManual = Module(id: 2, code: "T2", name: "Empty Manual", semester: 1, year: 3, testDate: "", examCompleted: true)
            let futureOpen = Module(id: 3, code: "T3", name: "Future Open", semester: 1, year: 3, testDate: "2026-12-10 18:00", examCompleted: false)
            let futureManual = Module(id: 4, code: "T4", name: "Future Manual", semester: 1, year: 3, testDate: "2026-12-10 18:00", examCompleted: true)
            let pastSameDay = Module(id: 5, code: "T5", name: "Past Same Day", semester: 1, year: 3, testDate: "2026-12-10 09:30", examCompleted: false)
            let pastPrevDay = Module(id: 6, code: "T6", name: "Past Prev Day", semester: 1, year: 3, testDate: "2026-12-09 09:30", examCompleted: false)
            let dateOnlyToday = Module(id: 7, code: "T7", name: "Date Only Today", semester: 1, year: 3, testDate: "2026-12-10", examCompleted: false)
            let dateOnlyYesterday = Module(id: 8, code: "T8", name: "Date Only Yesterday", semester: 1, year: 3, testDate: "2026-12-09", examCompleted: false)
            
            expect(!emptyOpen.isExamDatePassed(relativeTo: refNow, calendar: refCalendar) && !emptyOpen.isExamDone(relativeTo: refNow, calendar: refCalendar), "Empty testDate + examCompleted false must not be done")
            expect(!emptyManual.isExamDatePassed(relativeTo: refNow, calendar: refCalendar) && emptyManual.isExamDone(relativeTo: refNow, calendar: refCalendar), "Empty testDate + examCompleted true must be done")
            expect(!futureOpen.isExamDatePassed(relativeTo: refNow, calendar: refCalendar) && !futureOpen.isExamDone(relativeTo: refNow, calendar: refCalendar), "Future datetime must not be done")
            expect(!futureManual.isExamDatePassed(relativeTo: refNow, calendar: refCalendar) && futureManual.isExamDone(relativeTo: refNow, calendar: refCalendar), "Future datetime + examCompleted true must be done")
            expect(pastSameDay.isExamDatePassed(relativeTo: refNow, calendar: refCalendar) && pastSameDay.isExamDone(relativeTo: refNow, calendar: refCalendar), "Earlier same-day datetime must be done")
            expect(pastPrevDay.isExamDatePassed(relativeTo: refNow, calendar: refCalendar) && pastPrevDay.isExamDone(relativeTo: refNow, calendar: refCalendar), "Previous-day datetime must be done")
            expect(!dateOnlyToday.isExamDatePassed(relativeTo: refNow, calendar: refCalendar) && !dateOnlyToday.isExamDone(relativeTo: refNow, calendar: refCalendar), "Date-only today must remain active all day")
            expect(dateOnlyYesterday.isExamDatePassed(relativeTo: refNow, calendar: refCalendar) && dateOnlyYesterday.isExamDone(relativeTo: refNow, calendar: refCalendar), "Date-only yesterday must be done")
        } else {
            expect(false, "Failed to parse reference timestamp for Suite 20")
        }
        
        let tempDbPath = NSTemporaryDirectory() + "nobel_exam_filter_test_\(UUID().uuidString).db"
        let tempDb = DatabaseManager(customDatabasePath: tempDbPath)
        defer {
            tempDb.closeDatabase()
            let fm = FileManager.default
            for suffix in ["", "-wal", "-shm"] {
                let p = tempDbPath + suffix
                if fm.fileExists(atPath: p) {
                    try? fm.removeItem(atPath: p)
                }
            }
        }
        
        expect(tempDb.addModule(code: "3ACTIVE", name: "Active Module", semester: 1, year: 3, testDate: "", examCompleted: false), "Must insert active test module")
        expect(tempDb.addModule(code: "3FUTURE", name: "Future Exam", semester: 1, year: 3, testDate: "2099-05-20 09:30", examCompleted: false), "Must insert future exam test module")
        expect(tempDb.addModule(code: "3PAST", name: "Past Exam", semester: 1, year: 3, testDate: "2020-01-10 09:30", examCompleted: false), "Must insert past exam test module")
        expect(tempDb.addModule(code: "3MANUAL", name: "Manual Completed", semester: 1, year: 3, testDate: "", examCompleted: true), "Must insert manual completed test module")
        
        let testModules = tempDb.getModules(forYear: 3)
        let activeMod = testModules.first(where: { $0.code == "3ACTIVE" })
        let futureMod = testModules.first(where: { $0.code == "3FUTURE" })
        let pastMod = testModules.first(where: { $0.code == "3PAST" })
        let manualMod = testModules.first(where: { $0.code == "3MANUAL" })
        
        if let activeMod = activeMod, let futureMod = futureMod, let pastMod = pastMod, let manualMod = manualMod {
            let modList = [activeMod, futureMod, pastMod, manualMod]
            var topicByMod: [Int: Int] = [:]
            for m in modList {
                expect(tempDb.addFlashcard(moduleId: m.id, front: "Q \(m.code)", back: "A \(m.code)"), "Must insert flashcard for \(m.code)")
                if let tid = tempDb.getOrCreateTopic(moduleId: m.id, week: 1, name: "Topic \(m.code)") {
                    topicByMod[m.id] = tid
                    expect(tempDb.addProblem(topicId: tid, content: "Prob \(m.code)", hint: "Hint"), "Must insert problem for \(m.code)")
                } else {
                    expect(false, "Must create topic for \(m.code)")
                }
            }
            
            let todayTestStr = DatabaseManager.dateFormatter.string(from: Date())
            let expectedCardModIds = Set([activeMod.id, futureMod.id])
            let expectedTopicIds = Set([topicByMod[activeMod.id] ?? -1, topicByMod[futureMod.id] ?? -1])
            
            expect(tempDb.getFlashcards(forYear: 3, excludeCompletedExams: false).count == 4, "Unfiltered getFlashcards must include all 4 cards")
            let filteredCards = tempDb.getFlashcards(forYear: 3, excludeCompletedExams: true)
            expect(filteredCards.count == 2 && Set(filteredCards.map(\.moduleId)) == expectedCardModIds, "Filtered getFlashcards must return only active & future module cards")
            
            expect(tempDb.getDueFlashcards(forYear: 3, today: todayTestStr, excludeCompletedExams: false).count == 4, "Unfiltered getDueFlashcards must include all 4 cards")
            let filteredDueCards = tempDb.getDueFlashcards(forYear: 3, today: todayTestStr, excludeCompletedExams: true)
            expect(filteredDueCards.count == 2 && Set(filteredDueCards.map(\.moduleId)) == expectedCardModIds, "Filtered getDueFlashcards must return only active & future module cards")
            
            expect(tempDb.getProblems(forYear: 3, excludeCompletedExams: false).count == 4, "Unfiltered getProblems must include all 4 problems")
            let filteredProblems = tempDb.getProblems(forYear: 3, excludeCompletedExams: true)
            expect(filteredProblems.count == 2 && Set(filteredProblems.map(\.topicId)) == expectedTopicIds, "Filtered getProblems must return only active & future module problems")
            
            expect(tempDb.getDueProblems(forYear: 3, today: todayTestStr, excludeCompletedExams: false).count == 4, "Unfiltered getDueProblems must include all 4 problems")
            let filteredDueProblems = tempDb.getDueProblems(forYear: 3, today: todayTestStr, excludeCompletedExams: true)
            expect(filteredDueProblems.count == 2 && Set(filteredDueProblems.map(\.topicId)) == expectedTopicIds, "Filtered getDueProblems must return only active & future module problems")
            
            let dueProj = tempDb.getDueProjection(forYear: 3, moduleId: nil, excludeCompletedExams: true)
            expect(dueProj.first?.count == 2, "Filtered getDueProjection day 0 must count only 2 active cards")
            let cumCreated = tempDb.getCumulativeCardsCreated(forYear: 3, moduleId: nil, excludeCompletedExams: true)
            expect(cumCreated.last?.count == 2, "Filtered getCumulativeCardsCreated must count only 2 active cards")
            
            expect(tempDb.setModuleExamCompleted(id: manualMod.id, completed: false), "Must re-enable manual completed module")
            expect(tempDb.getFlashcards(forYear: 3, excludeCompletedExams: true).count == 3, "Re-enabling manual module must restore its flashcard to filtered queries")
            expect(tempDb.getProblems(forYear: 3, excludeCompletedExams: true).count == 3, "Re-enabling manual module must restore its problem to filtered queries")
            
            expect(tempDb.setModuleExamCompleted(id: activeMod.id, completed: true), "Must manually mark active module exam completed")
            expect(tempDb.getFlashcards(forYear: 3, excludeCompletedExams: true).count == 2, "Marking active module completed must exclude its flashcard")
            expect(tempDb.getProblems(forYear: 3, excludeCompletedExams: true).count == 2, "Marking active module completed must exclude its problem")
        } else {
            expect(false, "All 4 test modules must exist in isolated DB")
        }
        reportSuite(20, "testCompletedExamFiltering")
        
        // 21. PreExamEngine pure logic tests
        var examCards: [Flashcard] = []
        for idx in 1...65 {
            let isFlaggedCard = (idx == 2 || idx == 35 || idx == 64)
            let isTrivial = (idx == 3)
            let frontText = isTrivial ? "Short" : "Physics formula question number \(idx) across module"
            let backText = isTrivial ? "Ok" : "Detailed derivation answer \(idx) with constraints"
            let ease = (idx % 2 == 0) ? 2.6 : 1.6
            let reps = (idx % 2 == 0) ? 3 : 0
            examCards.append(
                Flashcard(
                    id: idx,
                    moduleId: 1,
                    front: frontText,
                    back: backText,
                    nextReviewDate: "2026-12-10",
                    interval: 1.0,
                    easeFactor: ease,
                    repetitions: reps,
                    createdDate: "2026-10-01",
                    isFlagged: isFlaggedCard
                )
            )
        }
        
        let fallbackDeck = PreExamEngine.buildBalancedFallbackDeck(from: examCards, limit: 25)
        expect(fallbackDeck.count == 25, "Balanced fallback deck must contain 25 cards (got \(fallbackDeck.count))")
        expect(Set(fallbackDeck.map(\.id)).count == 25, "Balanced fallback deck must contain unique cards")
        expect(fallbackDeck.allSatisfy { !$0.isFlagged }, "Balanced fallback deck must exclude flagged cards")
        expect(fallbackDeck.contains { $0.id <= 13 } && fallbackDeck.contains { $0.id >= 53 }, "Balanced fallback deck must span early and late cards")
        expect(fallbackDeck.contains { $0.easeFactor >= 2.2 } && fallbackDeck.contains { $0.easeFactor < 2.2 }, "Balanced fallback deck must include both solid/core and fragile cards")
        
        let aiCandidates = PreExamEngine.buildAICurationCandidates(from: examCards, bucketCount: 5, maxCandidates: 50)
        expect(aiCandidates.count == 50, "AI candidates must cap at 50 when pool > 50 (got \(aiCandidates.count))")
        expect(aiCandidates.allSatisfy { !$0.card.isFlagged && $0.card.id != 3 }, "AI candidates must exclude flagged and trivial short cards")
        expect(Set(aiCandidates.map(\.bucket)) == Set([1, 2, 3, 4, 5]), "AI candidates must cover semester buckets 1 through 5")
        
        let sanitizedIds = PreExamEngine.sanitizeCuratedCardIds([1, 1, 9999, 2, 4, 6], validPool: examCards, limit: 25)
        expect(sanitizedIds.count == 25, "sanitizedCuratedCardIds must top up to 25 IDs (got \(sanitizedIds.count))")
        expect(Set(sanitizedIds).count == 25, "sanitizedCuratedCardIds must deduplicate IDs")
        expect(!sanitizedIds.contains(9999) && !sanitizedIds.contains(2), "sanitizedCuratedCardIds must drop invalid and flagged IDs")
        expect(sanitizedIds.first == 1, "sanitizedCuratedCardIds must preserve valid leading AI order")
        
        var topics16: [Topic] = []
        var problemsAcrossWeeks: [Problem] = []
        for weekIdx in 1...16 {
            topics16.append(Topic(id: weekIdx, moduleId: 1, week: weekIdx, name: "Topic W\(weekIdx)"))
            let baseId = weekIdx * 10
            problemsAcrossWeeks.append(
                Problem(id: baseId + 1, topicId: weekIdx, content: "Hard W\(weekIdx)", solutionHint: "Law", createdDate: "2026-10-01", solvedCount: 1, solution: "", steps: "[]", isFlagged: false, lastReviewedDate: "", nextReviewDate: "", lastFailedStep: 4, severityLevel: 3)
            )
            problemsAcrossWeeks.append(
                Problem(id: baseId + 2, topicId: weekIdx, content: "SetupFail W\(weekIdx)", solutionHint: "Law", createdDate: "2026-10-01", solvedCount: 1, solution: "", steps: "[]", isFlagged: false, lastReviewedDate: "", nextReviewDate: "", lastFailedStep: 1, severityLevel: 1)
            )
        }
        problemsAcrossWeeks.append(
            Problem(id: 999, topicId: 1, content: "Flagged W1", solutionHint: "Law", createdDate: "2026-10-01", solvedCount: 0, solution: "", steps: "[]", isFlagged: true, lastReviewedDate: "", nextReviewDate: "", lastFailedStep: 1, severityLevel: 1)
        )
        
        let warmupDeck = PreExamEngine.buildPhase2WarmupDeck(topics: topics16, problems: problemsAcrossWeeks, minCount: 8, maxCount: 12, shuffle: true)
        expect(warmupDeck.count == 12, "Phase 2 warmup deck must contain 12 problems across 16 topics (got \(warmupDeck.count))")
        expect(warmupDeck.allSatisfy { !$0.isFlagged }, "Phase 2 warmup deck must exclude flagged problems")
        expect(warmupDeck.contains { $0.topicId == 1 } && warmupDeck.contains { $0.topicId == 16 }, "Phase 2 warmup deck must span both Week 1 and Week 16 topics")
        if let w1Prob = warmupDeck.first(where: { $0.topicId == 1 }) {
            expect(w1Prob.id == 12, "Phase 2 warmup deck must prefer unflagged Step 1 setup-failure problem (got \(w1Prob.id))")
        } else {
            expect(false, "Week 1 problem must exist in warmup deck")
        }
        
        let jsonStepsData = try? JSONSerialization.data(withJSONObject: ["Law 1", "Eq 2", "Alg 3", "Result 4"], options: [])
        let jsonStepsStr = jsonStepsData.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let stepProb = Problem(id: 500, topicId: 1, content: "Test", solutionHint: "", createdDate: "2026-10-01", solvedCount: 0, solution: "", steps: jsonStepsStr)
        let (s1Out, s2Out, remOut) = PreExamEngine.extractStep1And2(from: stepProb)
        expect(s1Out == "Law 1" && s2Out == "Eq 2" && remOut?.contains("2 additional algebraic steps") == true, "extractStep1And2 must extract JSON steps and omit remaining steps note")
        
        let longLatexSol = String(repeating: "Apply Gauss law cleanly in spherical symmetry. ", count: 5) + "$$\\oint \\vec{E} \\cdot d\\vec{A} = \\frac{Q_{\\text{enc}}}{\\varepsilon_0} = \\frac{4\\pi r^3 \\rho}{3\\varepsilon_0}$$" + String(repeating: " Continuing derivation step after integral evaluation.", count: 4)
        let fallbackProb = Problem(id: 501, topicId: 1, content: "Test", solutionHint: "Symmetry", createdDate: "2026-10-01", solvedCount: 0, solution: longLatexSol, steps: "")
        let (fbS1, fbS2, _) = PreExamEngine.extractStep1And2(from: fallbackProb)
        let blockCount = fbS2.components(separatedBy: "$$").count - 1
        expect(fbS1 == "Symmetry" && blockCount % 2 == 0, "extractStep1And2 fallback snippet must never leave unclosed $$ delimiters (got '\(fbS2)')")
        
        if let countdownRef = DatabaseManager.dateTimeFormatter.date(from: "2026-12-10 15:00") {
            expect(PreExamEngine.formatExamCountdown(to: "2026-12-10 15:45", relativeTo: countdownRef) == "Exam in 45m", "Sub-hour exam countdown must format in minutes")
            expect(PreExamEngine.formatExamCountdown(to: "2026-12-10 18:30", relativeTo: countdownRef) == "Exam in 3h 30m", "Same-day exam countdown must format in hours and minutes")
            expect(PreExamEngine.formatExamCountdown(to: "2026-12-13 15:00", relativeTo: countdownRef) == "Exam in 3d", "Multi-day exam countdown must format in days")
            expect(PreExamEngine.formatExamCountdown(to: "2026-12-10 14:00", relativeTo: countdownRef) == nil, "Past exam datetime must return nil countdown")
            expect(PreExamEngine.formatExamCountdown(to: "", relativeTo: countdownRef) == nil, "Empty exam datetime must return nil countdown")
        } else {
            expect(false, "Failed to construct countdown reference date")
        }
        reportSuite(21, "testPreExamRoutineEngine")
        
        print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
        if failureCount > 0 {
            print("[FAIL] \(failureCount) assertion(s) failed out of \(assertionCount) checks across \(totalSuites) test suites!")
            print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
            exit(1)
        } else {
            print("[PASS] ALL \(totalSuites) TEST SUITES PASSED (\(assertionCount) assertions verified)!")
            print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
        }
    }
}
#endif
