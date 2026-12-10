import Foundation
import SQLite3

internal let SQLITE_TRANSIENT = unsafeBitCast(OpaquePointer(bitPattern: -1), to: sqlite3_destructor_type.self)

extension Notification.Name {
    static let modulesDidChange = Notification.Name("ModulesDidChange")
}

struct Module: Identifiable, Hashable {
    var id: Int
    var code: String
    var name: String
    var semester: Int
    var year: Int
    var testDate: String = ""
    var examCompleted: Bool = false
    
    func isExamDatePassed(relativeTo now: Date = Date(), calendar: Calendar = .current) -> Bool {
        let trimmed = testDate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if let dateTime = DatabaseManager.dateTimeFormatter.date(from: trimmed) {
            return dateTime <= now
        }
        if let dateOnly = DatabaseManager.dateFormatter.date(from: trimmed) {
            return calendar.startOfDay(for: dateOnly) < calendar.startOfDay(for: now)
        }
        return false
    }
    
    func isExamDone(relativeTo now: Date = Date(), calendar: Calendar = .current) -> Bool {
        return examCompleted || isExamDatePassed(relativeTo: now, calendar: calendar)
    }
    
    var isExamDone: Bool {
        isExamDone(relativeTo: Date())
    }
    
    var testDateFormattedDateOnly: String {
        guard !testDate.isEmpty else { return "No Exam Set" }
        var parsedDate = DatabaseManager.dateTimeFormatter.date(from: testDate)
        if parsedDate == nil {
            parsedDate = DatabaseManager.dateFormatter.date(from: testDate)
        }
        if let date = parsedDate {
            return DatabaseManager.fullDisplayFormatter.string(from: date)
        }
        return testDate
    }
    
    var daysRemaining: Int? {
        guard !testDate.isEmpty else { return nil }
        var parsedDate = DatabaseManager.dateTimeFormatter.date(from: testDate)
        if parsedDate == nil {
            parsedDate = DatabaseManager.dateFormatter.date(from: testDate)
        }
        guard let examDate = parsedDate else { return nil }
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        let startOfExam = calendar.startOfDay(for: examDate)
        let components = calendar.dateComponents([.day], from: startOfToday, to: startOfExam)
        return components.day
    }
    
    var daysRemainingFormatted: String {
        guard let days = daysRemaining else { return "" }
        if days > 1 {
            return "\(days) days remaining"
        } else if days == 1 {
            return "1 day remaining"
        } else if days == 0 {
            return "Exam is today"
        } else {
            return "\(abs(days)) days ago"
        }
    }
}

struct Topic: Identifiable, Hashable {
    var id: Int
    var moduleId: Int
    var week: Int
    var name: String
}

struct Note: Identifiable, Hashable {
    var id: Int
    var topicId: Int
    var filePath: String
    var title: String
    var aiSummary: String?
    var preLecturePrimer: String?
}

struct Flashcard: Identifiable, Hashable {
    var id: Int
    var moduleId: Int
    var front: String
    var back: String
    var nextReviewDate: String
    var interval: Double
    var easeFactor: Double
    var repetitions: Int
    var createdDate: String
    var isFlagged: Bool = false
}

struct Problem: Identifiable, Hashable {
    var id: Int
    var topicId: Int
    var content: String
    var solutionHint: String
    var createdDate: String
    var solvedCount: Int
    var solution: String
    var steps: String
    var isFlagged: Bool = false
    var lastReviewedDate: String = ""
    var nextReviewDate: String = ""
    var lastFailedStep: Int = 0
    var severityLevel: Int = 4
    var interval: Int = 0
    var easeFactor: Double = 2.5
    var repetitions: Int = 0
}

struct FeynmanSession: Identifiable, Hashable {
    var id: Int
    var moduleId: Int
    var concept: String
    var explanation: String
    var createdDate: String
}

struct FeynmanChat: Identifiable, Hashable {
    var id: Int
    var noteId: Int
    var role: String
    var content: String
    var timestamp: String
}

@MainActor class DatabaseManager {
    static let shared = DatabaseManager()
    
    nonisolated static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    
    nonisolated static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()
    
    nonisolated static let isoTimestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f
    }()
    
    nonisolated static let shortDisplayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "d MMM"
        return f
    }()
    
    nonisolated static let fullDisplayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "d MMM yyyy"
        return f
    }()
    
    nonisolated static let ukDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "dd/MM/yyyy"
        return f
    }()
    
    nonisolated static let monthShortFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMM"
        return f
    }()
    
    nonisolated static let longDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEEE, d MMMM yyyy"
        return f
    }()
    
    nonisolated static let weekdayShortFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "E"
        return f
    }()
    
    nonisolated static let weekNumberFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "w"
        return f
    }()
    
    nonisolated static let weekLabelFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "'Wk' w"
        return f
    }()
    
    nonisolated static let dueDayLabelFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "E (d/M)"
        return f
    }()
    
    static var isDesktopApp: Bool {
        return Bundle.main.bundlePath.contains("/Desktop") || ProcessInfo.processInfo.arguments.contains("--desktop-db")
    }
    
    private var db: OpaquePointer?
    private(set) var databasePath: String = ""
    
    private init() {
        setupDatabase(customPath: nil)
    }
    
    internal init(customDatabasePath: String) {
        setupDatabase(customPath: customDatabasePath)
    }
    
    deinit {
        if let handle = db {
            sqlite3_close(handle)
        }
    }
    
    internal func closeDatabase() {
        if let handle = db {
            sqlite3_close(handle)
            db = nil
        }
    }
    

    
    private static func cloneDatabaseSafely(from sourceURL: URL, to destinationURL: URL) {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: sourceURL.path) else { return }
        
        // Remove destination DB along with any stale WAL/SHM files that would corrupt the image
        for suffix in ["", "-wal", "-shm"] {
            let path = destinationURL.path + suffix
            if fileManager.fileExists(atPath: path) {
                try? fileManager.removeItem(atPath: path)
            }
        }
        
        var srcDb: OpaquePointer?
        var dstDb: OpaquePointer?
        if sqlite3_open_v2(sourceURL.path, &srcDb, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
           sqlite3_open(destinationURL.path, &dstDb) == SQLITE_OK {
            if let backup = sqlite3_backup_init(dstDb, "main", srcDb, "main") {
                sqlite3_backup_step(backup, -1)
                sqlite3_backup_finish(backup)
            }
        } else {
            try? fileManager.copyItem(at: sourceURL, to: destinationURL)
        }
        if let dstDb = dstDb { sqlite3_close(dstDb) }
        if let srcDb = srcDb { sqlite3_close(srcDb) }
    }
    
    func setupDatabase(customPath: String? = nil) {
        if let customPath = customPath {
            self.databasePath = customPath
            if sqlite3_open(customPath, &db) != SQLITE_OK {
                print("Error opening database")
                return
            }
        } else {
            let fileManager = FileManager.default
            let homeDirectory = fileManager.homeDirectoryForCurrentUser
            let appSupportDir = homeDirectory.appendingPathComponent(".physics_study_app")
            
            try? fileManager.createDirectory(at: appSupportDir, withIntermediateDirectories: true)
            
            let isDesktop = DatabaseManager.isDesktopApp
            let dbFilename = isDesktop ? "physics_study_desktop.db" : "physics_study.db"
            let dbURL = appSupportDir.appendingPathComponent(dbFilename)
            self.databasePath = dbURL.path
            let prodURL = appSupportDir.appendingPathComponent("physics_study.db")
            
            if isDesktop && !fileManager.fileExists(atPath: dbURL.path) {
                Self.cloneDatabaseSafely(from: prodURL, to: dbURL)
            }
            
            if sqlite3_open(dbURL.path, &db) != SQLITE_OK {
                print("Error opening database")
                return
            }
            
            // If Desktop DB was corrupted by a stale WAL/SHM mismatch, automatically recover from production DB
            if isDesktop {
                var checkStmt: OpaquePointer?
                let rc = sqlite3_prepare_v2(db, "SELECT count(*) FROM sqlite_master;", -1, &checkStmt, nil)
                sqlite3_finalize(checkStmt)
                if rc != SQLITE_OK {
                    print("Detected malformed Desktop database (code \(rc)). Re-cloning cleanly from production DB...")
                    sqlite3_close(db)
                    db = nil
                    Self.cloneDatabaseSafely(from: prodURL, to: dbURL)
                    if sqlite3_open(dbURL.path, &db) != SQLITE_OK {
                        print("Error reopening recovered desktop database")
                        return
                    }
                }
            }
        }
        
        sqlite3_busy_timeout(db, 5000)
        execute(sql: "PRAGMA journal_mode = WAL;")
        execute(sql: "PRAGMA foreign_keys = ON;")
        
        execute(sql: """
            CREATE TABLE IF NOT EXISTS modules (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                code TEXT UNIQUE,
                name TEXT,
                semester INTEGER,
                year INTEGER DEFAULT 1
            );
        """)
        alterTableAddColumn(table: "modules", column: "year", type: "INTEGER DEFAULT 1")
        alterTableAddColumn(table: "modules", column: "test_date", type: "TEXT")
        alterTableAddColumn(table: "modules", column: "exam_completed", type: "INTEGER DEFAULT 0")
        
        execute(sql: """
            CREATE TABLE IF NOT EXISTS topics (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                module_id INTEGER,
                week INTEGER,
                name TEXT,
                FOREIGN KEY (module_id) REFERENCES modules(id)
            );
        """)
        
        execute(sql: """
            CREATE TABLE IF NOT EXISTS notes (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                topic_id INTEGER,
                file_path TEXT,
                title TEXT,
                ai_summary TEXT,
                pre_lecture_primer TEXT,
                FOREIGN KEY (topic_id) REFERENCES topics(id)
            );
        """)
        alterTableAddColumn(table: "notes", column: "ai_summary", type: "TEXT")
        alterTableAddColumn(table: "notes", column: "pre_lecture_primer", type: "TEXT")
        
        execute(sql: """
            CREATE TABLE IF NOT EXISTS flashcards (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                module_id INTEGER,
                front TEXT,
                back TEXT,
                next_review_date TEXT,
                interval INTEGER DEFAULT 0,
                ease_factor REAL DEFAULT 2.5,
                repetitions INTEGER DEFAULT 0,
                created_date TEXT,
                is_flagged INTEGER DEFAULT 0,
                FOREIGN KEY (module_id) REFERENCES modules(id)
            );
        """)
        alterTableAddColumn(table: "flashcards", column: "created_date", type: "TEXT")
        alterTableAddColumn(table: "flashcards", column: "is_flagged", type: "INTEGER DEFAULT 0")
        let todayBackfill = Self.dateFormatter.string(from: Date())
        execute(
            sql: "UPDATE flashcards SET created_date = ? WHERE created_date IS NULL OR TRIM(created_date) = ''",
            params: [todayBackfill]
        )
        
        execute(sql: """
            CREATE TABLE IF NOT EXISTS problems (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                topic_id INTEGER,
                content TEXT,
                solution_hint TEXT,
                created_date TEXT,
                solved_count INTEGER DEFAULT 0,
                solution TEXT,
                steps TEXT,
                FOREIGN KEY (topic_id) REFERENCES topics(id)
            );
        """)
        alterTableAddColumn(table: "problems", column: "created_date", type: "TEXT")
        alterTableAddColumn(table: "problems", column: "solved_count", type: "INTEGER DEFAULT 0")
        alterTableAddColumn(table: "problems", column: "solution", type: "TEXT")
        alterTableAddColumn(table: "problems", column: "steps", type: "TEXT")
        alterTableAddColumn(table: "problems", column: "is_flagged", type: "INTEGER DEFAULT 0")
        alterTableAddColumn(table: "problems", column: "last_reviewed_date", type: "TEXT")
        alterTableAddColumn(table: "problems", column: "next_review_date", type: "TEXT")
        alterTableAddColumn(table: "problems", column: "last_failed_step", type: "INTEGER DEFAULT 0")
        alterTableAddColumn(table: "problems", column: "severity_level", type: "INTEGER DEFAULT 4")
        alterTableAddColumn(table: "problems", column: "interval", type: "INTEGER DEFAULT 0")
        alterTableAddColumn(table: "problems", column: "ease_factor", type: "REAL DEFAULT 2.5")
        alterTableAddColumn(table: "problems", column: "repetitions", type: "INTEGER DEFAULT 0")
        
        execute(sql: """
            CREATE TABLE IF NOT EXISTS feynman_sessions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                module_id INTEGER,
                concept TEXT,
                explanation TEXT,
                created_date TEXT,
                FOREIGN KEY (module_id) REFERENCES modules(id)
            );
        """)
        
        execute(sql: """
            CREATE TABLE IF NOT EXISTS activity_log (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                activity_type TEXT,
                timestamp TEXT
            );
        """)
        alterTableAddColumn(table: "activity_log", column: "module_id", type: "INTEGER")
        alterTableAddColumn(table: "activity_log", column: "duration_seconds", type: "INTEGER")
        
        execute(sql: """
            CREATE TABLE IF NOT EXISTS daily_study_time (
                date TEXT PRIMARY KEY,
                flashcards_seconds INTEGER DEFAULT 0,
                problems_seconds INTEGER DEFAULT 0
            );
        """)
        
        execute(sql: """
            CREATE TABLE IF NOT EXISTS module_study_time (
                module_id INTEGER,
                date TEXT,
                flashcards_seconds INTEGER DEFAULT 0,
                problems_seconds INTEGER DEFAULT 0,
                PRIMARY KEY (module_id, date),
                FOREIGN KEY (module_id) REFERENCES modules(id)
            );
        """)
        
        execute(sql: """
            CREATE TABLE IF NOT EXISTS feynman_chats (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                note_id INTEGER,
                role TEXT,
                content TEXT,
                timestamp TEXT,
                FOREIGN KEY (note_id) REFERENCES notes(id)
            );
        """)
        
        execute(sql: """
            CREATE TABLE IF NOT EXISTS app_settings (
                key TEXT PRIMARY KEY,
                value TEXT
            );
        """)
        
        // Indexes for relational lookups and time-series dashboard queries
        let indexStatements = [
            "CREATE INDEX IF NOT EXISTS idx_topics_module_id ON topics(module_id);",
            "CREATE INDEX IF NOT EXISTS idx_notes_topic_id ON notes(topic_id);",
            "CREATE INDEX IF NOT EXISTS idx_flashcards_module_review ON flashcards(module_id, next_review_date);",
            "CREATE INDEX IF NOT EXISTS idx_problems_topic_id ON problems(topic_id);",
            "CREATE INDEX IF NOT EXISTS idx_activity_log_type_time ON activity_log(activity_type, timestamp);",
            "CREATE INDEX IF NOT EXISTS idx_activity_log_module_time ON activity_log(module_id, timestamp);",
            "CREATE INDEX IF NOT EXISTS idx_module_study_time_date ON module_study_time(module_id, date);",
            "CREATE INDEX IF NOT EXISTS idx_feynman_chats_note_id ON feynman_chats(note_id);"
        ]
        for idxSQL in indexStatements {
            execute(sql: idxSQL)
        }
        
        // One-time repair for flashcards affected by the legacy 6-button SM-2 formula on the 5-button UI
        if getSetting(key: "sm2_5button_repair_v1") != "done" {
            // 1. Cards with interval > 0 have already been reviewed at least once; restore repetitions = 1 so "3. Good" advances to 8d instead of 2d
            execute(sql: "UPDATE flashcards SET repetitions = 1 WHERE repetitions = 0 AND interval > 0;")
            // 2. Restore the -0.14 ease penalty that was previously subtracted on every "3. Good" rating
            execute(sql: "UPDATE flashcards SET ease_factor = MIN(2.5, ROUND(ease_factor + (0.14 * repetitions), 2)) WHERE repetitions >= 1 AND ease_factor < 2.5;")
            setSetting(key: "sm2_5button_repair_v1", value: "done")
        }
    }
    
    func getSetting(key: String, defaultValue: String? = nil) -> String? {
        let sql = "SELECT value FROM app_settings WHERE key = ?;"
        var statement: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK {
            sqlite3_bind_text(statement, 1, key, -1, SQLITE_TRANSIENT)
            if sqlite3_step(statement) == SQLITE_ROW {
                if let valPointer = sqlite3_column_text(statement, 0) {
                    let value = String(cString: valPointer)
                    sqlite3_finalize(statement)
                    return value
                }
            }
        }
        sqlite3_finalize(statement)
        return defaultValue
    }
    
    func setSetting(key: String, value: String) {
        let sql = "INSERT OR REPLACE INTO app_settings (key, value) VALUES (?, ?);"
        var statement: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK {
            sqlite3_bind_text(statement, 1, key, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(statement, 2, value, -1, SQLITE_TRANSIENT)
            if sqlite3_step(statement) != SQLITE_DONE {
                print("Error setting setting")
            }
        }
        sqlite3_finalize(statement)
    }
    
    @discardableResult
    func inTransaction<T>(_ body: () -> T?) -> T? {
        guard execute(sql: "BEGIN IMMEDIATE TRANSACTION;") else { return nil }
        if let value = body() {
            if execute(sql: "COMMIT;") {
                return value
            }
        }
        _ = execute(sql: "ROLLBACK;")
        return nil
    }
    
    @discardableResult
    func execute(sql: String, params: [Any] = []) -> Bool {
        var statement: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) != SQLITE_OK {
            let errmsg = sqlite3_errmsg(db).map { String(cString: $0) } ?? "unknown sqlite error"
            print("error preparing statement: \(errmsg)")
            return false
        }
        
        bindParams(statement: statement, params: params)
        
        if sqlite3_step(statement) != SQLITE_DONE {
            let errmsg = sqlite3_errmsg(db).map { String(cString: $0) } ?? "unknown sqlite error"
            print("failure executing: \(errmsg)")
            sqlite3_finalize(statement)
            return false
        }
        
        sqlite3_finalize(statement)
        return true
    }
    
    func query(sql: String, params: [Any] = []) -> [[String: Any]] {
        var statement: OpaquePointer?
        var result: [[String: Any]] = []
        
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) != SQLITE_OK {
            let errmsg = sqlite3_errmsg(db).map { String(cString: $0) } ?? "unknown sqlite error"
            print("error preparing query: \(errmsg)")
            return []
        }
        
        bindParams(statement: statement, params: params)
        
        while sqlite3_step(statement) == SQLITE_ROW {
            var row: [String: Any] = [:]
            let columnCount = sqlite3_column_count(statement)
            for i in 0..<columnCount {
                let name = String(cString: sqlite3_column_name(statement, i))
                let type = sqlite3_column_type(statement, i)
                switch type {
                case SQLITE_INTEGER:
                    row[name] = Int(sqlite3_column_int(statement, i))
                case SQLITE_FLOAT:
                    row[name] = Double(sqlite3_column_double(statement, i))
                case SQLITE_TEXT:
                    if let textBytes = sqlite3_column_text(statement, i) {
                        row[name] = String(cString: textBytes)
                    } else {
                        row[name] = ""
                    }
                case SQLITE_NULL:
                    row[name] = nil
                default:
                    if let textBytes = sqlite3_column_text(statement, i) {
                        row[name] = String(cString: textBytes)
                    } else {
                        row[name] = nil
                    }
                }
            }
            result.append(row)
        }
        
        sqlite3_finalize(statement)
        return result
    }
    
    private func bindParams(statement: OpaquePointer?, params: [Any]) {
        for (index, val) in params.enumerated() {
            let bindIdx = Int32(index + 1)
            
            // Check for nil if the value is optional
            let mirror = Mirror(reflecting: val)
            if mirror.displayStyle == .optional {
                if mirror.children.count == 0 {
                    sqlite3_bind_null(statement, bindIdx)
                    continue
                }
            }
            
            // Unpack optional if it is present
            var unwrappedVal = val
            if mirror.displayStyle == .optional, let firstChild = mirror.children.first {
                unwrappedVal = firstChild.value
            }
            
            if unwrappedVal is NSNull {
                sqlite3_bind_null(statement, bindIdx)
                continue
            }
            
            if let intVal = unwrappedVal as? Int {
                sqlite3_bind_int(statement, bindIdx, Int32(intVal))
            } else if let doubleVal = unwrappedVal as? Double {
                sqlite3_bind_double(statement, bindIdx, doubleVal)
            } else if let stringVal = unwrappedVal as? String {
                sqlite3_bind_text(statement, bindIdx, stringVal, -1, SQLITE_TRANSIENT)
            } else if let boolVal = unwrappedVal as? Bool {
                sqlite3_bind_int(statement, bindIdx, boolVal ? 1 : 0)
            } else {
                sqlite3_bind_text(statement, bindIdx, "\(unwrappedVal)", -1, SQLITE_TRANSIENT)
            }
        }
    }
    
    private func alterTableAddColumn(table: String, column: String, type: String) {
        let checkSQL = "PRAGMA table_info(\(table));"
        let columns = query(sql: checkSQL)
        let exists = columns.contains { row in
            if let name = row["name"] as? String {
                return name == column
            }
            return false
        }
        if !exists {
            execute(sql: "ALTER TABLE \(table) ADD COLUMN \(column) \(type);")
        }
    }
    
    var lastInsertRowId: Int64 {
        return sqlite3_last_insert_rowid(db)
    }
    
    // MARK: - Modules queries
    
    func getModules(forYear year: Int? = nil) -> [Module] {
        let sql: String
        let params: [Any]
        if let year = year {
            sql = "SELECT id, code, name, semester, year, test_date, exam_completed FROM modules WHERE year = ? ORDER BY code ASC"
            params = [year]
        } else {
            sql = "SELECT id, code, name, semester, year, test_date, exam_completed FROM modules ORDER BY year ASC, code ASC"
            params = []
        }
        
        let rows = query(sql: sql, params: params)
        return rows.map { row in
            Module(
                id: row["id"] as? Int ?? 0,
                code: row["code"] as? String ?? "",
                name: row["name"] as? String ?? "",
                semester: row["semester"] as? Int ?? 1,
                year: row["year"] as? Int ?? 1,
                testDate: row["test_date"] as? String ?? "",
                examCompleted: (row["exam_completed"] as? Int ?? 0) == 1
            )
        }
    }
    
    func addModule(code: String, name: String, semester: Int, year: Int, testDate: String = "", examCompleted: Bool = false) -> Bool {
        return execute(
            sql: "INSERT INTO modules (code, name, semester, year, test_date, exam_completed) VALUES (?, ?, ?, ?, ?, ?)",
            params: [code, name, semester, year, testDate, examCompleted ? 1 : 0]
        )
    }
    
    func updateModule(id: Int, code: String, name: String, semester: Int, year: Int, testDate: String = "", examCompleted: Bool = false) -> Bool {
        return execute(
            sql: "UPDATE modules SET code = ?, name = ?, semester = ?, year = ?, test_date = ?, exam_completed = ? WHERE id = ?",
            params: [code, name, semester, year, testDate, examCompleted ? 1 : 0, id]
        )
    }
    
    func setModuleExamCompleted(id: Int, completed: Bool) -> Bool {
        return execute(sql: "UPDATE modules SET exam_completed = ? WHERE id = ?", params: [completed ? 1 : 0, id])
    }
    
    func completedExamModuleIds(forYear year: Int? = nil, relativeTo now: Date = Date()) -> Set<Int> {
        let mods = getModules(forYear: year)
        return Set(mods.filter { $0.isExamDone(relativeTo: now) }.map(\.id))
    }
    
    func deleteModule(id: Int) -> Bool {
        return inTransaction {
            guard execute(sql: "DELETE FROM flashcards WHERE module_id = ?", params: [id]),
                  execute(sql: """
                    DELETE FROM problems 
                    WHERE topic_id IN (
                        SELECT id FROM topics WHERE module_id = ?
                    )
                  """, params: [id]),
                  execute(sql: """
                    DELETE FROM feynman_chats 
                    WHERE note_id IN (
                        SELECT n.id FROM notes n
                        JOIN topics t ON n.topic_id = t.id
                        WHERE t.module_id = ?
                    )
                  """, params: [id]),
                  execute(sql: """
                    DELETE FROM notes 
                    WHERE topic_id IN (
                        SELECT id FROM topics WHERE module_id = ?
                    )
                  """, params: [id]),
                  execute(sql: "DELETE FROM topics WHERE module_id = ?", params: [id]),
                  execute(sql: "DELETE FROM feynman_sessions WHERE module_id = ?", params: [id]),
                  execute(sql: "DELETE FROM module_study_time WHERE module_id = ?", params: [id]),
                  execute(sql: "DELETE FROM activity_log WHERE module_id = ?", params: [id]),
                  execute(sql: "DELETE FROM modules WHERE id = ?", params: [id]) else {
                return nil
            }
            return true
        } ?? false
    }
    
    // MARK: - Topics & Notes queries
    
    func getNotes(forModuleId moduleId: Int? = nil) -> [Note] {
        var sql = """
            SELECT n.id, n.topic_id, n.file_path, n.title, n.ai_summary, n.pre_lecture_primer
            FROM notes n
            JOIN topics t ON n.topic_id = t.id
        """
        var params: [Any] = []
        if let modId = moduleId {
            sql += " WHERE t.module_id = ?"
            params.append(modId)
        }
        sql += " ORDER BY t.week ASC, t.id ASC"
        
        let rows = query(sql: sql, params: params)
        return rows.map { row in
            Note(
                id: row["id"] as? Int ?? 0,
                topicId: row["topic_id"] as? Int ?? 0,
                filePath: row["file_path"] as? String ?? "",
                title: row["title"] as? String ?? "",
                aiSummary: row["ai_summary"] as? String,
                preLecturePrimer: row["pre_lecture_primer"] as? String
            )
        }
    }
    
    func getModuleId(forTopicId topicId: Int) -> Int? {
        let sql = "SELECT module_id FROM topics WHERE id = ?"
        let rows = query(sql: sql, params: [topicId])
        return rows.first?["module_id"] as? Int
    }
    
    func getTopics(forModuleId moduleId: Int) -> [Topic] {
        let sql = """
            SELECT id, module_id, week, name
            FROM topics
            WHERE module_id = ?
            ORDER BY week ASC, id ASC
        """
        let rows = query(sql: sql, params: [moduleId])
        return rows.map { row in
            Topic(
                id: row["id"] as? Int ?? 0,
                moduleId: row["module_id"] as? Int ?? 0,
                week: row["week"] as? Int ?? 0,
                name: row["name"] as? String ?? ""
            )
        }
    }
    
    func noteExists(moduleId: Int, filePath: String) -> Bool {
        let sql = """
            SELECT n.id FROM notes n
            JOIN topics t ON n.topic_id = t.id
            WHERE t.module_id = ? AND n.file_path = ?;
        """
        var statement: OpaquePointer?
        var exists = false
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK {
            sqlite3_bind_int(statement, 1, Int32(moduleId))
            sqlite3_bind_text(statement, 2, filePath, -1, SQLITE_TRANSIENT)
            if sqlite3_step(statement) == SQLITE_ROW {
                exists = true
            }
        }
        sqlite3_finalize(statement)
        return exists
    }
    
    func addTopicAndNote(moduleId: Int, week: Int, title: String, filePath: String) -> Int? {
        return inTransaction {
            guard execute(
                sql: "INSERT INTO topics (module_id, week, name) VALUES (?, ?, ?)",
                params: [moduleId, week, title]
            ) else { return nil }
            let topicId = Int(lastInsertRowId)
            
            guard execute(
                sql: "INSERT INTO notes (topic_id, file_path, title) VALUES (?, ?, ?)",
                params: [topicId, filePath, title]
            ) else { return nil }
            return Int(lastInsertRowId)
        }
    }
    
    func getOrCreateTopic(moduleId: Int, week: Int, name: String) -> Int? {
        let results = query(
            sql: "SELECT id FROM topics WHERE module_id = ? AND week = ? LIMIT 1",
            params: [moduleId, week]
        )
        if let first = results.first, let id = first["id"] as? Int {
            return id
        }
        
        let success = execute(
            sql: "INSERT INTO topics (module_id, week, name) VALUES (?, ?, ?)",
            params: [moduleId, week, name]
        )
        if success {
            return Int(lastInsertRowId)
        }
        return nil
    }
    
    func updateNoteTitle(topicId: Int, noteId: Int, newTitle: String) -> Bool {
        let tSuccess = execute(sql: "UPDATE topics SET name = ? WHERE id = ?", params: [newTitle, topicId])
        let nSuccess = execute(sql: "UPDATE notes SET title = ? WHERE id = ?", params: [newTitle, noteId])
        return tSuccess && nSuccess
    }
    
    func updateNoteOrder(notesInOrder: [Note]) -> Bool {
        return inTransaction {
            for (index, note) in notesInOrder.enumerated() {
                let newWeek = index + 1
                guard execute(sql: "UPDATE topics SET week = ? WHERE id = ?", params: [newWeek, note.topicId]) else {
                    return nil
                }
            }
            return true
        } ?? false
    }
    
    func deleteNote(topicId: Int, noteId: Int) -> Bool {
        return inTransaction {
            guard execute(sql: "DELETE FROM feynman_chats WHERE note_id = ?", params: [noteId]),
                  execute(sql: "DELETE FROM notes WHERE id = ?", params: [noteId]) else {
                return nil
            }
            
            // Only delete topic if no other notes or practice problems are associated with it
            let remainingNotes = query(sql: "SELECT count(*) as c FROM notes WHERE topic_id = ?", params: [topicId])
            let remainingProbs = query(sql: "SELECT count(*) as c FROM problems WHERE topic_id = ?", params: [topicId])
            let nC = remainingNotes.first?["c"] as? Int ?? 0
            let pC = remainingProbs.first?["c"] as? Int ?? 0
            
            if nC == 0 && pC == 0 {
                guard execute(sql: "DELETE FROM topics WHERE id = ?", params: [topicId]) else {
                    return nil
                }
            }
            return true
        } ?? false
    }
    
    func updateNoteAI(noteId: Int, summary: String?, primer: String?) -> Bool {
        return execute(
            sql: "UPDATE notes SET ai_summary = ?, pre_lecture_primer = ? WHERE id = ?",
            params: [summary as Any, primer as Any, noteId]
        )
    }
    
    func updateNoteSummary(noteId: Int, summary: String?) -> Bool {
        return execute(
            sql: "UPDATE notes SET ai_summary = ? WHERE id = ?",
            params: [summary as Any, noteId]
        )
    }
    
    func clearPreLecturePrimer(noteId: Int) -> Bool {
        return execute(sql: "UPDATE notes SET pre_lecture_primer = NULL WHERE id = ?", params: [noteId])
    }
    
    func getNote(id: Int) -> Note? {
        let rows = query(sql: "SELECT id, topic_id, file_path, title, ai_summary, pre_lecture_primer FROM notes WHERE id = ?", params: [id])
        guard let row = rows.first else { return nil }
        return Note(
            id: row["id"] as? Int ?? 0,
            topicId: row["topic_id"] as? Int ?? 0,
            filePath: row["file_path"] as? String ?? "",
            title: row["title"] as? String ?? "",
            aiSummary: row["ai_summary"] as? String,
            preLecturePrimer: row["pre_lecture_primer"] as? String
        )
    }
    
    func getMaxWeek(forModuleId moduleId: Int) -> Int {
        let rows = query(sql: "SELECT MAX(week) as max_week FROM topics WHERE module_id = ?", params: [moduleId])
        return rows.first?["max_week"] as? Int ?? 0
    }
    
    // MARK: - Flashcards queries
    
    func getFlashcards(forYear: Int? = nil, forModuleId moduleId: Int? = nil, excludeCompletedExams: Bool = false) -> [Flashcard] {
        let sql: String
        let params: [Any]
        if let moduleId = moduleId {
            sql = "SELECT id, module_id, front, back, next_review_date, interval, ease_factor, repetitions, created_date, is_flagged FROM flashcards WHERE module_id = ?"
            params = [moduleId]
        } else if let year = forYear {
            sql = """
                SELECT f.id, f.module_id, f.front, f.back, f.next_review_date, f.interval, f.ease_factor, f.repetitions, f.created_date, f.is_flagged
                FROM flashcards f
                JOIN modules m ON f.module_id = m.id
                WHERE m.year = ?
            """
            params = [year]
        } else {
            sql = "SELECT id, module_id, front, back, next_review_date, interval, ease_factor, repetitions, created_date, is_flagged FROM flashcards"
            params = []
        }
        let rows = query(sql: sql, params: params)
        let cards = rows.map { row in
            Flashcard(
                id: row["id"] as? Int ?? 0,
                moduleId: row["module_id"] as? Int ?? 0,
                front: row["front"] as? String ?? "",
                back: row["back"] as? String ?? "",
                nextReviewDate: row["next_review_date"] as? String ?? "",
                interval: (row["interval"] as? Double) ?? Double(row["interval"] as? Int ?? 0),
                easeFactor: (row["ease_factor"] as? Double) ?? Double(row["ease_factor"] as? Int ?? 2),
                repetitions: row["repetitions"] as? Int ?? 0,
                createdDate: row["created_date"] as? String ?? "",
                isFlagged: (row["is_flagged"] as? Int ?? 0) == 1
            )
        }
        guard excludeCompletedExams else { return cards }
        let excludedIds = completedExamModuleIds(forYear: moduleId == nil ? forYear : nil)
        guard !excludedIds.isEmpty else { return cards }
        return cards.filter { !excludedIds.contains($0.moduleId) }
    }
    
    func getDueFlashcards(forYear: Int? = nil, forModuleId moduleId: Int? = nil, today: String, excludeCompletedExams: Bool = false) -> [Flashcard] {
        let sql: String
        let params: [Any]
        if let moduleId = moduleId {
            sql = "SELECT id, module_id, front, back, next_review_date, interval, ease_factor, repetitions, created_date, is_flagged FROM flashcards WHERE module_id = ? AND (next_review_date <= ? OR next_review_date IS NULL OR next_review_date = '')"
            params = [moduleId, today]
        } else if let year = forYear {
            sql = """
                SELECT f.id, f.module_id, f.front, f.back, f.next_review_date, f.interval, f.ease_factor, f.repetitions, f.created_date, f.is_flagged
                FROM flashcards f
                JOIN modules m ON f.module_id = m.id
                WHERE m.year = ? AND (f.next_review_date <= ? OR f.next_review_date IS NULL OR f.next_review_date = '')
            """
            params = [year, today]
        } else {
            sql = "SELECT id, module_id, front, back, next_review_date, interval, ease_factor, repetitions, created_date, is_flagged FROM flashcards WHERE next_review_date <= ? OR next_review_date IS NULL OR next_review_date = ''"
            params = [today]
        }
        let rows = query(sql: sql, params: params)
        let cards = rows.map { row in
            Flashcard(
                id: row["id"] as? Int ?? 0,
                moduleId: row["module_id"] as? Int ?? 0,
                front: row["front"] as? String ?? "",
                back: row["back"] as? String ?? "",
                nextReviewDate: row["next_review_date"] as? String ?? "",
                interval: (row["interval"] as? Double) ?? Double(row["interval"] as? Int ?? 0),
                easeFactor: (row["ease_factor"] as? Double) ?? Double(row["ease_factor"] as? Int ?? 2),
                repetitions: row["repetitions"] as? Int ?? 0,
                createdDate: row["created_date"] as? String ?? "",
                isFlagged: (row["is_flagged"] as? Int ?? 0) == 1
            )
        }
        guard excludeCompletedExams else { return cards }
        let excludedIds = completedExamModuleIds(forYear: moduleId == nil ? forYear : nil)
        guard !excludedIds.isEmpty else { return cards }
        return cards.filter { !excludedIds.contains($0.moduleId) }
    }
    
    func getFlaggedFlashcards(forYear: Int? = nil, forModuleId moduleId: Int? = nil) -> [Flashcard] {
        let sql: String
        let params: [Any]
        if let moduleId = moduleId {
            sql = "SELECT id, module_id, front, back, next_review_date, interval, ease_factor, repetitions, created_date, is_flagged FROM flashcards WHERE module_id = ? AND is_flagged = 1"
            params = [moduleId]
        } else if let year = forYear {
            sql = """
                SELECT f.id, f.module_id, f.front, f.back, f.next_review_date, f.interval, f.ease_factor, f.repetitions, f.created_date, f.is_flagged
                FROM flashcards f
                JOIN modules m ON f.module_id = m.id
                WHERE m.year = ? AND f.is_flagged = 1
            """
            params = [year]
        } else {
            sql = "SELECT id, module_id, front, back, next_review_date, interval, ease_factor, repetitions, created_date, is_flagged FROM flashcards WHERE is_flagged = 1"
            params = []
        }
        let rows = query(sql: sql, params: params)
        return rows.map { row in
            Flashcard(
                id: row["id"] as? Int ?? 0,
                moduleId: row["module_id"] as? Int ?? 0,
                front: row["front"] as? String ?? "",
                back: row["back"] as? String ?? "",
                nextReviewDate: row["next_review_date"] as? String ?? "",
                interval: (row["interval"] as? Double) ?? Double(row["interval"] as? Int ?? 0),
                easeFactor: (row["ease_factor"] as? Double) ?? Double(row["ease_factor"] as? Int ?? 2),
                repetitions: row["repetitions"] as? Int ?? 0,
                createdDate: row["created_date"] as? String ?? "",
                isFlagged: (row["is_flagged"] as? Int ?? 0) == 1
            )
        }
    }
    
    func setFlashcardFlag(id: Int, isFlagged: Bool) -> Bool {
        return execute(sql: "UPDATE flashcards SET is_flagged = ? WHERE id = ?", params: [isFlagged ? 1 : 0, id])
    }
    
    func addFlashcard(moduleId: Int, front: String, back: String) -> Bool {
        let today = Self.dateFormatter.string(from: Date())
        
        return execute(
            sql: "INSERT INTO flashcards (module_id, front, back, next_review_date, created_date) VALUES (?, ?, ?, ?, ?)",
            params: [moduleId, front, back, today, today]
        )
    }
    
    func updateFlashcardReview(id: Int, interval: Double, easeFactor: Double, repetitions: Int, nextReviewDate: String) -> Bool {
        return execute(
            sql: "UPDATE flashcards SET interval = ?, ease_factor = ?, repetitions = ?, next_review_date = ? WHERE id = ?",
            params: [interval, easeFactor, repetitions, nextReviewDate, id]
        )
    }
    
    func updateFlashcard(id: Int, front: String, back: String) -> Bool {
        return execute(
            sql: "UPDATE flashcards SET front = ?, back = ? WHERE id = ?",
            params: [front, back, id]
        )
    }
    
    func updateFlashcard(id: Int, moduleId: Int, front: String, back: String) -> Bool {
        return execute(
            sql: "UPDATE flashcards SET module_id = ?, front = ?, back = ? WHERE id = ?",
            params: [moduleId, front, back, id]
        )
    }
    
    func updateFlashcardModule(id: Int, moduleId: Int) -> Bool {
        return execute(
            sql: "UPDATE flashcards SET module_id = ? WHERE id = ?",
            params: [moduleId, id]
        )
    }
    
    func deleteFlashcard(id: Int) -> Bool {
        return execute(sql: "DELETE FROM flashcards WHERE id = ?", params: [id])
    }
    
    // MARK: - Problems queries
    
    func getProblems(forYear: Int? = nil, forModuleId moduleId: Int? = nil, excludeCompletedExams: Bool = false) -> [Problem] {
        let sql: String
        let params: [Any]
        if let moduleId = moduleId {
            sql = """
                SELECT p.id, p.topic_id, p.content, p.solution_hint, p.created_date, p.solved_count, p.solution, p.steps, p.is_flagged, p.last_reviewed_date, p.next_review_date, p.last_failed_step, p.severity_level, p.interval, p.ease_factor, p.repetitions, t.module_id AS module_id
                FROM problems p
                JOIN topics t ON p.topic_id = t.id
                WHERE t.module_id = ?
            """
            params = [moduleId]
        } else if let year = forYear {
            sql = """
                SELECT p.id, p.topic_id, p.content, p.solution_hint, p.created_date, p.solved_count, p.solution, p.steps, p.is_flagged, p.last_reviewed_date, p.next_review_date, p.last_failed_step, p.severity_level, p.interval, p.ease_factor, p.repetitions, t.module_id AS module_id
                FROM problems p
                JOIN topics t ON p.topic_id = t.id
                JOIN modules m ON t.module_id = m.id
                WHERE m.year = ?
            """
            params = [year]
        } else {
            sql = """
                SELECT p.id, p.topic_id, p.content, p.solution_hint, p.created_date, p.solved_count, p.solution, p.steps, p.is_flagged, p.last_reviewed_date, p.next_review_date, p.last_failed_step, p.severity_level, p.interval, p.ease_factor, p.repetitions, t.module_id AS module_id
                FROM problems p
                JOIN topics t ON p.topic_id = t.id
            """
            params = []
        }
        var rows = query(sql: sql, params: params)
        if excludeCompletedExams {
            let excludedIds = completedExamModuleIds(forYear: moduleId == nil ? forYear : nil)
            if !excludedIds.isEmpty {
                rows = rows.filter { !excludedIds.contains($0["module_id"] as? Int ?? -1) }
            }
        }
        return rows.map { row in
            Problem(
                id: row["id"] as? Int ?? 0,
                topicId: row["topic_id"] as? Int ?? 0,
                content: row["content"] as? String ?? "",
                solutionHint: row["solution_hint"] as? String ?? "",
                createdDate: row["created_date"] as? String ?? "",
                solvedCount: row["solved_count"] as? Int ?? 0,
                solution: row["solution"] as? String ?? "",
                steps: row["steps"] as? String ?? "",
                isFlagged: (row["is_flagged"] as? Int ?? 0) == 1,
                lastReviewedDate: row["last_reviewed_date"] as? String ?? "",
                nextReviewDate: row["next_review_date"] as? String ?? "",
                lastFailedStep: row["last_failed_step"] as? Int ?? 0,
                severityLevel: row["severity_level"] as? Int ?? 4,
                interval: row["interval"] as? Int ?? 0,
                easeFactor: row["ease_factor"] as? Double ?? 2.5,
                repetitions: row["repetitions"] as? Int ?? 0
            )
        }
    }
    
    func getDueProblems(forYear: Int? = nil, forModuleId moduleId: Int? = nil, today: String, excludeCompletedExams: Bool = false) -> [Problem] {
        let sql: String
        let params: [Any]
        if let moduleId = moduleId {
            sql = """
                SELECT p.id, p.topic_id, p.content, p.solution_hint, p.created_date, p.solved_count, p.solution, p.steps, p.is_flagged, p.last_reviewed_date, p.next_review_date, p.last_failed_step, p.severity_level, p.interval, p.ease_factor, p.repetitions, t.module_id AS module_id
                FROM problems p
                JOIN topics t ON p.topic_id = t.id
                WHERE t.module_id = ? AND (p.is_flagged = 0 OR p.is_flagged IS NULL) AND (p.next_review_date <= ? OR p.next_review_date IS NULL OR p.next_review_date = '')
            """
            params = [moduleId, today]
        } else if let year = forYear {
            sql = """
                SELECT p.id, p.topic_id, p.content, p.solution_hint, p.created_date, p.solved_count, p.solution, p.steps, p.is_flagged, p.last_reviewed_date, p.next_review_date, p.last_failed_step, p.severity_level, p.interval, p.ease_factor, p.repetitions, t.module_id AS module_id
                FROM problems p
                JOIN topics t ON p.topic_id = t.id
                JOIN modules m ON t.module_id = m.id
                WHERE m.year = ? AND (p.is_flagged = 0 OR p.is_flagged IS NULL) AND (p.next_review_date <= ? OR p.next_review_date IS NULL OR p.next_review_date = '')
            """
            params = [year, today]
        } else {
            sql = """
                SELECT p.id, p.topic_id, p.content, p.solution_hint, p.created_date, p.solved_count, p.solution, p.steps, p.is_flagged, p.last_reviewed_date, p.next_review_date, p.last_failed_step, p.severity_level, p.interval, p.ease_factor, p.repetitions, t.module_id AS module_id
                FROM problems p
                JOIN topics t ON p.topic_id = t.id
                WHERE (p.is_flagged = 0 OR p.is_flagged IS NULL) AND (p.next_review_date <= ? OR p.next_review_date IS NULL OR p.next_review_date = '')
            """
            params = [today]
        }
        var rows = query(sql: sql, params: params)
        if excludeCompletedExams {
            let excludedIds = completedExamModuleIds(forYear: moduleId == nil ? forYear : nil)
            if !excludedIds.isEmpty {
                rows = rows.filter { !excludedIds.contains($0["module_id"] as? Int ?? -1) }
            }
        }
        return rows.map { row in
            Problem(
                id: row["id"] as? Int ?? 0,
                topicId: row["topic_id"] as? Int ?? 0,
                content: row["content"] as? String ?? "",
                solutionHint: row["solution_hint"] as? String ?? "",
                createdDate: row["created_date"] as? String ?? "",
                solvedCount: row["solved_count"] as? Int ?? 0,
                solution: row["solution"] as? String ?? "",
                steps: row["steps"] as? String ?? "",
                isFlagged: (row["is_flagged"] as? Int ?? 0) == 1,
                lastReviewedDate: row["last_reviewed_date"] as? String ?? "",
                nextReviewDate: row["next_review_date"] as? String ?? "",
                lastFailedStep: row["last_failed_step"] as? Int ?? 0,
                severityLevel: row["severity_level"] as? Int ?? 4,
                interval: row["interval"] as? Int ?? 0,
                easeFactor: row["ease_factor"] as? Double ?? 2.5,
                repetitions: row["repetitions"] as? Int ?? 0
            )
        }
    }
    
    func getProblem(id: Int) -> Problem? {
        let rows = query(
            sql: "SELECT id, topic_id, content, solution_hint, created_date, solved_count, solution, steps, is_flagged, last_reviewed_date, next_review_date, last_failed_step, severity_level, interval, ease_factor, repetitions FROM problems WHERE id = ?",
            params: [id]
        )
        guard let row = rows.first else { return nil }
        return Problem(
            id: row["id"] as? Int ?? 0,
            topicId: row["topic_id"] as? Int ?? 0,
            content: row["content"] as? String ?? "",
            solutionHint: row["solution_hint"] as? String ?? "",
            createdDate: row["created_date"] as? String ?? "",
            solvedCount: row["solved_count"] as? Int ?? 0,
            solution: row["solution"] as? String ?? "",
            steps: row["steps"] as? String ?? "",
            isFlagged: (row["is_flagged"] as? Int ?? 0) == 1,
            lastReviewedDate: row["last_reviewed_date"] as? String ?? "",
            nextReviewDate: row["next_review_date"] as? String ?? "",
            lastFailedStep: row["last_failed_step"] as? Int ?? 0,
            severityLevel: row["severity_level"] as? Int ?? 4,
            interval: row["interval"] as? Int ?? 0,
            easeFactor: row["ease_factor"] as? Double ?? 2.5,
            repetitions: row["repetitions"] as? Int ?? 0
        )
    }
    
    func addProblem(topicId: Int, content: String, hint: String, solution: String = "", steps: String = "") -> Bool {
        let today = Self.dateFormatter.string(from: Date())
        
        return execute(
            sql: "INSERT INTO problems (topic_id, content, solution_hint, created_date, solution, steps) VALUES (?, ?, ?, ?, ?, ?)",
            params: [topicId, content, hint, today, solution, steps]
        )
    }
    
    func incrementProblemSolvedCount(id: Int) -> Bool {
        return execute(sql: "UPDATE problems SET solved_count = solved_count + 1 WHERE id = ?", params: [id])
    }
    func updateProblem(id: Int, topicId: Int, content: String, hint: String, solution: String, steps: String) -> Bool {
        return execute(
            sql: "UPDATE problems SET topic_id = ?, content = ?, solution_hint = ?, solution = ?, steps = ? WHERE id = ?",
            params: [topicId, content, hint, solution, steps, id]
        )
    }
    
    func deleteProblem(id: Int) -> Bool {
        return execute(sql: "DELETE FROM problems WHERE id = ?", params: [id])
    }
    
    func setProblemFlagged(id: Int, isFlagged: Bool) -> Bool {
        return execute(sql: "UPDATE problems SET is_flagged = ? WHERE id = ?", params: [isFlagged ? 1 : 0, id])
    }
    
    func recordProblemPracticeResult(id: Int, failedStep: Int, totalSteps: Int) -> Bool {
        let currentProb = getProblem(id: id)
        
        let formatter = Self.dateFormatter
        let todayDate = Date()
        let todayStr = formatter.string(from: todayDate)
        
        let quality: Int
        let severity: Int
        
        if failedStep == 1 {
            quality = 1 // Again (Critical Setup Error)
            severity = 1
        } else if failedStep == 2 {
            quality = 2 // Hard (Formulation Error)
            severity = 2
        } else if failedStep >= 3 {
            quality = 3 // Good (Calculation / Algebra Slip)
            severity = 3
        } else {
            quality = 4 // Easy / Flawless
            severity = 4
        }
        
        // SM-2 Spaced Repetition Algorithm for Problems
        var reps = currentProb?.repetitions ?? 0
        var ease = currentProb?.easeFactor ?? 2.5
        let currentInterval = currentProb?.interval ?? 0
        let nextInterval: Int
        
        if quality >= 3 {
            reps += 1
            if reps == 1 {
                nextInterval = (quality == 4) ? 3 : 1
            } else if reps == 2 {
                nextInterval = (quality == 4) ? 7 : 4
            } else {
                let multiplier = (quality == 4) ? (ease * 1.3) : ease
                nextInterval = max(reps + 2, Int(Double(max(currentInterval, 1)) * multiplier))
            }
        } else {
            reps = 0
            nextInterval = (quality == 2) ? 2 : 1
        }
        
        // Adjust Ease Factor using SuperMemo-2 formula (minimum 1.3)
        ease = ease + (0.1 - (5.0 - Double(quality)) * (0.08 + (5.0 - Double(quality)) * 0.02))
        if ease < 1.3 {
            ease = 1.3
        }
        
        let nextDate = Calendar.current.date(byAdding: .day, value: nextInterval, to: todayDate) ?? todayDate
        let nextStr = formatter.string(from: nextDate)
        
        return execute(
            sql: """
                UPDATE problems
                SET solved_count = solved_count + 1,
                    last_reviewed_date = ?,
                    next_review_date = ?,
                    last_failed_step = ?,
                    severity_level = ?,
                    interval = ?,
                    ease_factor = ?,
                    repetitions = ?
                WHERE id = ?
            """,
            params: [todayStr, nextStr, failedStep, severity, nextInterval, ease, reps, id]
        )
    }
    
    // MARK: - Feynman Chats & Sessions queries
    
    func getFeynmanChats(forNoteId noteId: Int) -> [FeynmanChat] {
        let rows = query(
            sql: "SELECT id, note_id, role, content, timestamp FROM feynman_chats WHERE note_id = ? ORDER BY id ASC",
            params: [noteId]
        )
        return rows.map { row in
            FeynmanChat(
                id: row["id"] as? Int ?? 0,
                noteId: row["note_id"] as? Int ?? 0,
                role: row["role"] as? String ?? "",
                content: row["content"] as? String ?? "",
                timestamp: row["timestamp"] as? String ?? ""
            )
        }
    }
    
    func addFeynmanChat(noteId: Int, role: String, content: String) -> Bool {
        let timestamp = Self.isoTimestampFormatter.string(from: Date())
        
        return execute(
            sql: "INSERT INTO feynman_chats (note_id, role, content, timestamp) VALUES (?, ?, ?, ?)",
            params: [noteId, role, content, timestamp]
        )
    }
    
    func clearFeynmanChats(forNoteId noteId: Int) -> Bool {
        return execute(sql: "DELETE FROM feynman_chats WHERE note_id = ?", params: [noteId])
    }
    
    func getFeynmanSessions(moduleId: Int?, searchQuery: String = "") -> [FeynmanSession] {
        let sql: String
        let params: [Any]
        let queryStr = "%\(searchQuery)%"
        
        if let moduleId = moduleId {
            sql = """
                SELECT id, module_id, concept, explanation, created_date 
                FROM feynman_sessions 
                WHERE module_id = ? AND (concept LIKE ? OR explanation LIKE ?) 
                ORDER BY id DESC
            """
            params = [moduleId, queryStr, queryStr]
        } else {
            sql = """
                SELECT id, module_id, concept, explanation, created_date 
                FROM feynman_sessions 
                WHERE (concept LIKE ? OR explanation LIKE ?) 
                ORDER BY id DESC
            """
            params = [queryStr, queryStr]
        }
        
        let rows = query(sql: sql, params: params)
        return rows.map { row in
            FeynmanSession(
                id: row["id"] as? Int ?? 0,
                moduleId: row["module_id"] as? Int ?? 0,
                concept: row["concept"] as? String ?? "",
                explanation: row["explanation"] as? String ?? "",
                createdDate: row["created_date"] as? String ?? ""
            )
        }
    }
    
    func addFeynmanSession(moduleId: Int?, concept: String, explanation: String) -> Bool {
        let today = Self.dateFormatter.string(from: Date())
        
        return execute(
            sql: "INSERT INTO feynman_sessions (module_id, concept, explanation, created_date) VALUES (?, ?, ?, ?)",
            params: [moduleId as Any, concept, explanation, today]
        )
    }
    
    func deleteFeynmanSession(id: Int) -> Bool {
        return execute(sql: "DELETE FROM feynman_sessions WHERE id = ?", params: [id])
    }
    
    func updateFeynmanSession(id: Int, moduleId: Int?, concept: String, explanation: String) -> Bool {
        return execute(
            sql: "UPDATE feynman_sessions SET module_id = ?, concept = ?, explanation = ? WHERE id = ?",
            params: [moduleId as Any, concept, explanation, id]
        )
    }
    
    // MARK: - Study Time Tracking queries
    
    func addStudyTime(flashcardsDelta: Int, problemsDelta: Int) {
        let today = Self.dateFormatter.string(from: Date())
        
        let rows = query(sql: "SELECT flashcards_seconds, problems_seconds FROM daily_study_time WHERE date = ?", params: [today])
        if let row = rows.first {
            let fc = max(0, (row["flashcards_seconds"] as? Int ?? 0) + flashcardsDelta)
            let pb = max(0, (row["problems_seconds"] as? Int ?? 0) + problemsDelta)
            execute(sql: "UPDATE daily_study_time SET flashcards_seconds = ?, problems_seconds = ? WHERE date = ?", params: [fc, pb, today])
        } else {
            execute(sql: "INSERT INTO daily_study_time (date, flashcards_seconds, problems_seconds) VALUES (?, ?, ?)", params: [today, max(0, flashcardsDelta), max(0, problemsDelta)])
        }
    }
    
    func addModuleStudyTime(moduleId: Int, flashcardsDelta: Int, problemsDelta: Int) {
        let today = Self.dateFormatter.string(from: Date())
        
        let rows = query(sql: "SELECT flashcards_seconds, problems_seconds FROM module_study_time WHERE module_id = ? AND date = ?", params: [moduleId, today])
        if let row = rows.first {
            let fc = max(0, (row["flashcards_seconds"] as? Int ?? 0) + flashcardsDelta)
            let pb = max(0, (row["problems_seconds"] as? Int ?? 0) + problemsDelta)
            execute(sql: "UPDATE module_study_time SET flashcards_seconds = ?, problems_seconds = ? WHERE module_id = ? AND date = ?", params: [fc, pb, moduleId, today])
        } else {
            execute(sql: "INSERT INTO module_study_time (module_id, date, flashcards_seconds, problems_seconds) VALUES (?, ?, ?, ?)", params: [moduleId, today, max(0, flashcardsDelta), max(0, problemsDelta)])
        }
    }
    
    func getTodayStudyTime() -> (flashcards: Int, problems: Int) {
        let today = Self.dateFormatter.string(from: Date())
        
        let rows = query(sql: "SELECT flashcards_seconds, problems_seconds FROM daily_study_time WHERE date = ?", params: [today])
        if let row = rows.first {
            return (row["flashcards_seconds"] as? Int ?? 0, row["problems_seconds"] as? Int ?? 0)
        }
        return (0, 0)
    }
    
    func getModuleTotalStudyTime(forModuleId moduleId: Int, timeframe: String) -> (flashcards: Int, problems: Int) {
        var sql = "SELECT SUM(flashcards_seconds) as fc, SUM(problems_seconds) as pb FROM module_study_time WHERE module_id = ?"
        var params: [Any] = [moduleId]
        
        let formatter = Self.dateFormatter
        
        if timeframe == "Today" {
            sql += " AND date = ?"
            params.append(formatter.string(from: Date()))
        } else if timeframe == "This Week" {
            let calendar = Calendar.current
            let startOfWeek = calendar.date(byAdding: .day, value: -7, to: Date()) ?? Date()
            sql += " AND date >= ?"
            params.append(formatter.string(from: startOfWeek))
        } else if timeframe == "This Month" {
            let calendar = Calendar.current
            let startOfMonth = calendar.date(byAdding: .day, value: -30, to: Date()) ?? Date()
            sql += " AND date >= ?"
            params.append(formatter.string(from: startOfMonth))
        }
        
        let rows = query(sql: sql, params: params)
        if let row = rows.first {
            return (row["fc"] as? Int ?? 0, row["pb"] as? Int ?? 0)
        }
        return (0, 0)
    }
    
    func getCreatedCounts(timeframe: String, moduleId: Int? = nil) -> (flashcards: Int, problems: Int) {
        var fcSQL = "SELECT COUNT(*) as cnt FROM flashcards"
        var pbSQL = "SELECT COUNT(*) as cnt FROM problems p"
        
        var conditions: [String] = []
        var fcParams: [Any] = []
        var pbParams: [Any] = []
        
        let formatter = Self.dateFormatter
        
        if timeframe == "Today" {
            let today = formatter.string(from: Date())
            conditions.append("created_date = ?")
            fcParams.append(today)
            pbParams.append(today)
        } else if timeframe == "This Week" {
            let calendar = Calendar.current
            let startOfWeek = calendar.date(byAdding: .day, value: -7, to: Date()) ?? Date()
            let startStr = formatter.string(from: startOfWeek)
            conditions.append("created_date >= ?")
            fcParams.append(startStr)
            pbParams.append(startStr)
        } else if timeframe == "This Month" {
            let calendar = Calendar.current
            let startOfMonth = calendar.date(byAdding: .day, value: -30, to: Date()) ?? Date()
            let startStr = formatter.string(from: startOfMonth)
            conditions.append("created_date >= ?")
            fcParams.append(startStr)
            pbParams.append(startStr)
        }
        
        if let modId = moduleId, modId != -1 {
            fcSQL += " WHERE module_id = ?"
            fcParams.append(modId)
            
            pbSQL = "SELECT COUNT(*) as cnt FROM problems p JOIN topics t ON p.topic_id = t.id WHERE t.module_id = ?"
            pbParams.append(modId)
            
            for cond in conditions {
                fcSQL += " AND \(cond)"
                pbSQL += " AND p.\(cond)"
            }
        } else {
            if !conditions.isEmpty {
                let condStr = conditions.joined(separator: " AND ")
                fcSQL += " WHERE \(condStr)"
                pbSQL += " WHERE \(condStr)"
            }
        }
        
        let fcRows = query(sql: fcSQL, params: fcParams)
        let pbRows = query(sql: pbSQL, params: pbParams)
        
        let fcCount = fcRows.first?["cnt"] as? Int ?? 0
        let pbCount = pbRows.first?["cnt"] as? Int ?? 0
        
        return (fcCount, pbCount)
    }
    
    // For heatmap
    struct DailyStudyBreakdown {
        let date: String
        let flashcardsSeconds: Int
        let problemsSeconds: Int
        var totalSeconds: Int { flashcardsSeconds + problemsSeconds }
    }
    
    func getDailyStudyBreakdownLastYear(moduleId: Int? = nil) -> [String: DailyStudyBreakdown] {
        let formatter = Self.dateFormatter
        let calendar = Calendar.current
        let oneYearAgo = calendar.date(byAdding: .year, value: -1, to: Date()) ?? Date()
        let oneYearAgoStr = formatter.string(from: oneYearAgo)
        
        let sql: String
        let params: [Any]
        if let moduleId = moduleId {
            sql = "SELECT date, SUM(flashcards_seconds) as fc, SUM(problems_seconds) as pb FROM module_study_time WHERE module_id = ? AND date >= ? GROUP BY date"
            params = [moduleId, oneYearAgoStr]
        } else {
            sql = "SELECT date, flashcards_seconds as fc, problems_seconds as pb FROM daily_study_time WHERE date >= ?"
            params = [oneYearAgoStr]
        }
        
        let rows = query(sql: sql, params: params)
        var result: [String: DailyStudyBreakdown] = [:]
        for row in rows {
            if let date = row["date"] as? String {
                let fc = row["fc"] as? Int ?? 0
                let pb = row["pb"] as? Int ?? 0
                result[date] = DailyStudyBreakdown(date: date, flashcardsSeconds: fc, problemsSeconds: pb)
            }
        }
        return result
    }
    
    func getDailyStudySecondsLastYear(moduleId: Int? = nil) -> [String: Int] {
        let breakdown = getDailyStudyBreakdownLastYear(moduleId: moduleId)
        var result: [String: Int] = [:]
        for (k, v) in breakdown {
            result[k] = v.totalSeconds
        }
        return result
    }
    
    // For Chart: Returns array of (label, flashcardVal, problemVal)
    func getCreatedBarData(timeframe: String) -> [(label: String, flashcards: Int, problems: Int)] {
        let formatter = Self.dateFormatter
        let calendar = Calendar.current
        
        var list: [(label: String, date: String)] = []
        if timeframe == "Today" {
            // Last 7 days including today
            for i in (0..<7).reversed() {
                let date = calendar.date(byAdding: .day, value: -i, to: Date()) ?? Date()
                list.append((Self.weekdayShortFormatter.string(from: date), formatter.string(from: date)))
            }
        } else if timeframe == "This Week" {
            // Last 5 weeks
            for i in (0..<5).reversed() {
                if let date = calendar.date(byAdding: .weekOfYear, value: -i, to: Date()) {
                    list.append((Self.weekNumberFormatter.string(from: date), formatter.string(from: date)))
                }
            }
        } else if timeframe == "This Month" {
            // Last 6 months
            for i in (0..<6).reversed() {
                if let date = calendar.date(byAdding: .month, value: -i, to: Date()) {
                    list.append((Self.monthShortFormatter.string(from: date), formatter.string(from: date)))
                }
            }
        } else {
            // All Time - show years or last 12 months
            for i in (0..<12).reversed() {
                if let date = calendar.date(byAdding: .month, value: -i, to: Date()) {
                    list.append((Self.monthShortFormatter.string(from: date), formatter.string(from: date)))
                }
            }
        }
        
        var result: [(label: String, flashcards: Int, problems: Int)] = []
        for item in list {
            // Query counts
            var fcSQL = "SELECT COUNT(*) as cnt FROM flashcards WHERE "
            var pbSQL = "SELECT COUNT(*) as cnt FROM problems WHERE "
            var params: [Any] = []
            
            if timeframe == "Today" {
                fcSQL += "created_date = ?"
                pbSQL += "created_date = ?"
                params.append(item.date)
            } else if timeframe == "This Week" {
                // Find start and end of that week
                if let dateVal = formatter.date(from: item.date),
                   let startOfWeek = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: dateVal)),
                   let endOfWeek = calendar.date(byAdding: .day, value: 6, to: startOfWeek) {
                    fcSQL += "created_date >= ? AND created_date <= ?"
                    pbSQL += "created_date >= ? AND created_date <= ?"
                    params.append(formatter.string(from: startOfWeek))
                    params.append(formatter.string(from: endOfWeek))
                }
            } else {
                // Month grouping
                if let dateVal = formatter.date(from: item.date),
                   let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: dateVal)),
                   let nextMonth = calendar.date(byAdding: .month, value: 1, to: startOfMonth),
                   let endOfMonth = calendar.date(byAdding: .day, value: -1, to: nextMonth) {
                    fcSQL += "created_date >= ? AND created_date <= ?"
                    pbSQL += "created_date >= ? AND created_date <= ?"
                    params.append(formatter.string(from: startOfMonth))
                    params.append(formatter.string(from: endOfMonth))
                }
            }
            
            let fcRows = query(sql: fcSQL, params: params)
            let pbRows = query(sql: pbSQL, params: params)
            let fcCount = fcRows.first?["cnt"] as? Int ?? 0
            let pbCount = pbRows.first?["cnt"] as? Int ?? 0
            result.append((item.label, fcCount, pbCount))
        }
        return result
    }
    
    // For Chart: Returns array of (label, flashcardTimeMinutes, problemTimeMinutes)
    func getStudyTimeBarData(timeframe: String, moduleId: Int? = nil) -> [(label: String, flashcards: Int, problems: Int)] {
        let formatter = Self.dateFormatter
        let calendar = Calendar.current
        
        var list: [(label: String, date: String)] = []
        if timeframe == "Today" {
            // Last 7 days including today
            for i in (0..<7).reversed() {
                if let date = calendar.date(byAdding: .day, value: -i, to: Date()) {
                    list.append((Self.weekdayShortFormatter.string(from: date), formatter.string(from: date)))
                }
            }
        } else if timeframe == "This Week" {
            // Last 5 weeks
            for i in (0..<5).reversed() {
                if let date = calendar.date(byAdding: .weekOfYear, value: -i, to: Date()) {
                    list.append((Self.weekLabelFormatter.string(from: date), formatter.string(from: date)))
                }
            }
        } else if timeframe == "This Month" {
            // Last 6 months
            for i in (0..<6).reversed() {
                if let date = calendar.date(byAdding: .month, value: -i, to: Date()) {
                    list.append((Self.monthShortFormatter.string(from: date), formatter.string(from: date)))
                }
            }
        } else {
            // All Time - show last 12 months
            for i in (0..<12).reversed() {
                if let date = calendar.date(byAdding: .month, value: -i, to: Date()) {
                    list.append((Self.monthShortFormatter.string(from: date), formatter.string(from: date)))
                }
            }
        }
        
        var result: [(label: String, flashcards: Int, problems: Int)] = []
        for item in list {
            // Query sums of seconds and convert to minutes for a cleaner chart scale
            var sql: String
            var params: [Any] = []
            
            if let modId = moduleId, modId != -1 {
                sql = "SELECT SUM(flashcards_seconds) as fc, SUM(problems_seconds) as pb FROM module_study_time WHERE module_id = ? AND "
                params.append(modId)
            } else {
                sql = "SELECT SUM(flashcards_seconds) as fc, SUM(problems_seconds) as pb FROM daily_study_time WHERE "
            }
            
            if timeframe == "Today" {
                sql += "date = ?"
                params.append(item.date)
            } else if timeframe == "This Week" {
                if let dateVal = formatter.date(from: item.date),
                   let startOfWeek = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: dateVal)),
                   let endOfWeek = calendar.date(byAdding: .day, value: 6, to: startOfWeek) {
                    sql += "date >= ? AND date <= ?"
                    params.append(formatter.string(from: startOfWeek))
                    params.append(formatter.string(from: endOfWeek))
                }
            } else {
                if let dateVal = formatter.date(from: item.date),
                   let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: dateVal)),
                   let nextMonth = calendar.date(byAdding: .month, value: 1, to: startOfMonth),
                   let endOfMonth = calendar.date(byAdding: .day, value: -1, to: nextMonth) {
                    sql += "date >= ? AND date <= ?"
                    params.append(formatter.string(from: startOfMonth))
                    params.append(formatter.string(from: endOfMonth))
                }
            }
            
            let rows = query(sql: sql, params: params)
            let fcSeconds = rows.first?["fc"] as? Int ?? 0
            let pbSeconds = rows.first?["pb"] as? Int ?? 0
            
            // Convert to minutes for chart representation
            let fcMinutes = fcSeconds / 60
            let pbMinutes = pbSeconds / 60
            result.append((item.label, fcMinutes, pbMinutes))
        }
        return result
    }
    
    // MARK: - Activity log & Averages queries
    
    func logActivity(_ activityType: String, moduleId: Int? = nil, durationSeconds: Int? = nil) {
        let timestamp = Self.isoTimestampFormatter.string(from: Date())
        let clampedDuration = durationSeconds.map { max(1, $0) }
        execute(
            sql: "INSERT INTO activity_log (activity_type, timestamp, module_id, duration_seconds) VALUES (?, ?, ?, ?)",
            params: [activityType, timestamp, moduleId as Any, clampedDuration as Any]
        )
    }
    
    func getAvgSolveTimes(timeframeStartDate: String, moduleId: Int? = nil) -> (flashcardAvg: Double, problemAvg: Double) {
        let secondsRows: [[String: Any]]
        let logRows: [[String: Any]]
        
        if let modId = moduleId, modId != -1 {
            secondsRows = query(sql: """
                SELECT SUM(flashcards_seconds) as fc, SUM(problems_seconds) as pb 
                FROM module_study_time 
                WHERE module_id = ? AND date >= ?
            """, params: [modId, timeframeStartDate])
            
            logRows = query(sql: """
                SELECT activity_type, COUNT(*) as cnt 
                FROM activity_log 
                WHERE module_id = ? AND date(timestamp) >= ? 
                GROUP BY activity_type
            """, params: [modId, timeframeStartDate])
        } else {
            secondsRows = query(sql: """
                SELECT SUM(flashcards_seconds) as fc, SUM(problems_seconds) as pb 
                FROM daily_study_time 
                WHERE date >= ?
            """, params: [timeframeStartDate])
            
            logRows = query(sql: """
                SELECT activity_type, COUNT(*) as cnt 
                FROM activity_log 
                WHERE date(timestamp) >= ? 
                GROUP BY activity_type
            """, params: [timeframeStartDate])
        }
        
        let totalFcSec = secondsRows.first?["fc"] as? Int ?? 0
        let totalPbSec = secondsRows.first?["pb"] as? Int ?? 0
        
        var fcCount = 0
        var pbCount = 0
        for row in logRows {
            if let actType = row["activity_type"] as? String, let count = row["cnt"] as? Int {
                if actType == "flashcard" {
                    fcCount = count
                } else if actType == "interleaving" {
                    pbCount = count
                }
            }
        }
        
        let avgFc = fcCount > 0 ? Double(totalFcSec) / Double(fcCount) : 0.0
        let avgProb = pbCount > 0 ? Double(totalPbSec) / Double(pbCount) : 0.0
        return (avgFc, avgProb)
    }
    
    // MARK: - Flashcard Graph Popups Queries
    
    func getDueProjection(forYear year: Int? = nil, moduleId: Int?, excludeCompletedExams: Bool = false) -> [(dayLabel: String, dateString: String, count: Int)] {
        let calendar = Calendar.current
        let formatter = Self.dateFormatter
        let lblFormatter = Self.dueDayLabelFormatter
        
        let effectiveModId = (moduleId == -1) ? nil : moduleId
        let cards = getFlashcards(
            forYear: effectiveModId == nil ? year : nil,
            forModuleId: effectiveModId,
            excludeCompletedExams: excludeCompletedExams
        )
        
        var result: [(dayLabel: String, dateString: String, count: Int)] = []
        let today = Date()
        let todayStr = formatter.string(from: today)
        
        for i in 0..<7 {
            let targetDate = calendar.date(byAdding: .day, value: i, to: today) ?? today
            let dateStr = formatter.string(from: targetDate)
            let dayLabel = (i == 0) ? "Today" : ((i == 1) ? "Tomorrow" : lblFormatter.string(from: targetDate))
            
            let count: Int
            if i == 0 {
                count = cards.filter { $0.nextReviewDate.isEmpty || $0.nextReviewDate <= todayStr }.count
            } else {
                count = cards.filter { $0.nextReviewDate == dateStr }.count
            }
            result.append((dayLabel, dateStr, count))
        }
        return result
    }
    
    func getCumulativeCardsCreated(forYear year: Int? = nil, moduleId: Int?, excludeCompletedExams: Bool = false) -> [(dateLabel: String, count: Int)] {
        let effectiveModId = (moduleId == -1) ? nil : moduleId
        let cards = getFlashcards(
            forYear: effectiveModId == nil ? year : nil,
            forModuleId: effectiveModId,
            excludeCompletedExams: excludeCompletedExams
        )
        
        var countsByDate: [String: Int] = [:]
        for card in cards where !card.createdDate.isEmpty {
            countsByDate[card.createdDate, default: 0] += 1
        }
        
        var result: [(dateLabel: String, count: Int)] = []
        var runningTotal = 0
        
        let inFormatter = Self.dateFormatter
        let outFormatter = Self.shortDisplayFormatter
        
        for dateStr in countsByDate.keys.sorted() {
            runningTotal += countsByDate[dateStr] ?? 0
            let formattedLabel: String
            if let d = inFormatter.date(from: dateStr) {
                formattedLabel = outFormatter.string(from: d)
            } else {
                formattedLabel = dateStr
            }
            result.append((formattedLabel, runningTotal))
        }
        
        if result.isEmpty {
            let todayLabel = outFormatter.string(from: Date())
            result.append((todayLabel, cards.count))
        }
        
        return result
    }
    
    static func bucketTimeDurations(_ durations: [Int]) -> [(rangeLabel: String, count: Int)] {
        var b1 = 0, b2 = 0, b3 = 0, b4 = 0, b5 = 0, b6 = 0, b7 = 0, b8 = 0
        for sec in durations where sec > 0 {
            switch sec {
            case ..<5: b1 += 1
            case 5..<10: b2 += 1
            case 10..<15: b3 += 1
            case 15..<20: b4 += 1
            case 20..<30: b5 += 1
            case 30..<45: b6 += 1
            case 45..<60: b7 += 1
            default: b8 += 1
            }
        }
        return [
            ("<5s", b1), ("5-10s", b2), ("10-15s", b3), ("15-20s", b4),
            ("20-30s", b5), ("30-45s", b6), ("45-60s", b7), (">60s", b8)
        ]
    }
    
    func getWeeklyTimeDistribution(moduleId: Int?) -> [(rangeLabel: String, count: Int)] {
        let calendar = Calendar.current
        let sevenDaysAgo = calendar.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        let dateStr = Self.dateFormatter.string(from: sevenDaysAgo)
        
        let sql: String
        let params: [Any]
        if let modId = moduleId, modId != -1 {
            sql = """
                SELECT duration_seconds FROM activity_log
                WHERE activity_type = 'flashcard'
                  AND duration_seconds IS NOT NULL
                  AND duration_seconds > 0
                  AND module_id = ?
                  AND date(timestamp) >= ?
            """
            params = [modId, dateStr]
        } else {
            sql = """
                SELECT duration_seconds FROM activity_log
                WHERE activity_type = 'flashcard'
                  AND duration_seconds IS NOT NULL
                  AND duration_seconds > 0
                  AND date(timestamp) >= ?
            """
            params = [dateStr]
        }
        let rows = query(sql: sql, params: params)
        let durations = rows.compactMap { $0["duration_seconds"] as? Int }
        return Self.bucketTimeDurations(durations)
    }
}
