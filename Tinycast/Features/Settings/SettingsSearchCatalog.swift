import Foundation

struct SettingsSearchEntry: Identifiable, Hashable, Sendable {
    let tab: SettingsTab
    /// Where picking this result lands; nil for the pane itself, which is its own result.
    let target: SettingsTarget?
    let title: String
    let keywords: [String]

    /// Taking the pane from the target is what makes a row filed under the wrong pane unwritable.
    private init(_ target: SettingsTarget, _ title: String, _ keywords: [String]) {
        self.tab = target.tab
        self.target = target
        self.title = title
        self.keywords = keywords
    }

    /// One setting, which its pane marks with a matching `SettingsRowTitle`.
    init(_ anchor: SettingsAnchor, _ title: LocalizedStringResource, keywords: [String] = []) {
        let localized = title.resolved()
        self.init(.row(anchor, localized), localized, keywords + [title.key])
    }

    /// A whole group, for a result no single row answers — a list, or a section's master switch.
    init(group anchor: SettingsAnchor, _ title: LocalizedStringResource, keywords: [String] = []) {
        self.init(.section(anchor), title.resolved(), keywords + [title.key])
    }

    init(pane: SettingsTab, keywords: [String] = []) {
        self.tab = pane
        self.target = nil
        self.title = pane.title
        self.keywords = keywords
    }

    func localizedTitle(in bundle: Bundle) -> String {
        bundle.localizedString(forKey: title, value: nil, table: nil)
    }

    var localizedBreadcrumb: String { localizedBreadcrumb(in: .main) }

    func localizedBreadcrumb(in bundle: Bundle) -> String {
        let tab = bundle.localizedString(forKey: tab.title, value: nil, table: nil)
        guard let anchor, anchor.title != self.tab.title else { return tab }
        let section = bundle.localizedString(forKey: anchor.title, value: nil, table: nil)
        return "\(tab) › \(section)"
    }

    var anchor: SettingsAnchor? { target?.anchor }

    var id: String { "\(tab.title)/\(anchor?.title ?? "")/\(title)" }

    var breadcrumb: String {
        guard let anchor, anchor.title != tab.title else { return tab.title }
        return "\(tab.title) › \(anchor.title)"
    }
}

/// What Settings offers to search. Hand-written: a `Form` can't be asked what rows it holds, so a
/// new row is searchable only once it is listed here.
enum SettingsSearchCatalog {
    struct Query: Sendable {
        let terms: [FuzzyMatch.Query]

        init(_ raw: String) {
            terms = raw.split(whereSeparator: \Character.isWhitespace).map {
                FuzzyMatch.Query(String($0))
            }
        }

        var isEmpty: Bool { terms.isEmpty }
    }

    static func results(for raw: String, limit: Int = 50, bundle: Bundle = .main) -> [SettingsSearchEntry] {
        let query = Query(raw)
        guard !query.isEmpty else { return [] }
        // Catalog order is the tie-break, so results don't reshuffle between equal-scoring rows.
        return
            entries
            .enumerated()
            .compactMap { item -> (entry: SettingsSearchEntry, score: Int, rank: Int)? in
                guard let score = score(query, item.element, bundle: bundle) else { return nil }
                return (item.element, score, item.offset)
            }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.rank < $1.rank }
            .prefix(limit)
            .map(\.entry)
    }

    /// Every term must land somewhere; a term matched in the title outranks one found off it.
    private static func score(_ query: Query, _ entry: SettingsSearchEntry, bundle: Bundle) -> Int? {
        var titleScore = 0
        var titleMatches = 0
        for term in query.terms {
            if let match = FuzzyMatch.match(term, candidate: entry.title)
                ?? FuzzyMatch.match(term, candidate: entry.localizedTitle(in: bundle)) {
                titleMatches += 1
                titleScore += match.score
                continue
            }
            guard
                entry.keywords.contains(where: { FuzzyMatch.match(term, candidate: $0) != nil })
                    || FuzzyMatch.match(term, candidate: entry.breadcrumb) != nil
                    || FuzzyMatch.match(term, candidate: entry.localizedBreadcrumb(in: bundle)) != nil
            else { return nil }
        }

        let band: Int
        if titleMatches == query.terms.count {
            band = 2_000_000
        } else if titleMatches > 0 {
            band = 1_000_000
        } else {
            band = 0
        }
        // A pane outranks its own rows, so a bare "clipboard" lands on the pane rather than a row.
        return band + titleScore + (entry.anchor == nil ? 500_000 : 0)
    }

    // MARK: - The index
    // Pane order, then section order within a pane, so this reads as a table of contents.

    static let entries: [SettingsSearchEntry] =
        general + iCloudSync + applications + systemSettings + systemActions + commands + quicklinks
        + appleShortcuts + fallbacks + widgets + clipboard + permissions + snippets + fileSearch
        + cleanup + windowManagement
        + navigation + notes + calendar + emoji + dictation + capture + translation + ai + quickActions
        + proxy + extensions
        + backup + about

    private static let general: [SettingsSearchEntry] = [
        .init(pane: .general, keywords: ["preferences", "settings"]),
        .init(
            .generalGlobalShortcuts, "Show Launcher",
            keywords: ["hotkey", "shortcut", "summon", "palette"]),
        .init(
            .generalGeneral, "Language",
            keywords: ["localization", "translation", "locale", "region"]),
        .init(
            .generalGeneral, "Launch at login",
            keywords: ["startup", "login item", "start", "boot"]),
        .init(
            .generalGeneral, "Show in menu bar",
            keywords: ["menubar", "status item", "icon", "hide"]),
        .init(
            .generalGeneral, "Automatically check for updates",
            keywords: ["software", "update", "automatic", "disable", "popup"]),
        .init(
            .generalGeneral, "Pop to Root Search",
            keywords: ["reset", "timeout", "back"]),
        .init(
            .generalGeneral, "Escape Key Behavior",
            keywords: ["escape", "esc", "back", "close", "navigate"]),
        .init(
            .generalGeneral, "Auto-switch input source",
            keywords: ["keyboard", "layout", "language", "abc"]),
        .init(
            .generalGeneral, "Welcome guide",
            keywords: ["onboarding", "welcome", "setup", "first run", "intro", "tour"]),
        .init(
            .generalAppearance, "Appearance",
            keywords: ["dark", "light", "mode", "theme"]),
        .init(
            .generalAppearance, "Icon style",
            keywords: ["icons", "colorful", "clear", "tinted", "dark", "widget", "theme"]),
        .init(
            .generalAppearance, "Show animations",
            keywords: ["motion", "transitions", "reduce motion", "effects", "instant"]),
        .init(
            .generalAppearance, "Interface size",
            keywords: ["text size", "font size", "scale", "zoom", "bigger", "larger", "legible"]),
        .init(
            .generalAppearance, "Window mode",
            keywords: ["compact", "expanded", "slim", "search bar", "small"]),
        .init(
            group: .generalCompactShortcuts, "Compact Shortcuts",
            keywords: ["slots", "buttons", "reorder", "clipboard", "emoji", "notes", "schedule", "quick ai"]),
        .init(
            .generalAppearance, "Follow the cursor across displays",
            keywords: ["monitor", "screen", "pointer", "multi display"]),
        .init(
            .generalAppearance, "Drag to move the launcher",
            keywords: ["move", "position", "window"]),
        .init(
            .generalHyperKey, "Hyper Key",
            keywords: ["modifier", "remap", "caps lock", "capslock"]),
        .init(
            .generalHyperKey, "Quick Press",
            keywords: ["tap", "escape", "single press"]),
        .init(
            .generalHyperKey, "Include Shift (⇧)",
            keywords: ["modifier", "chord"]),
        .init(
            .generalHyperKey, "Secure Input Compatibility",
            keywords: ["password", "secure input", "right control"]),
        .init(
            .generalCalculator, "Number format",
            keywords: ["decimal", "comma", "separator", "locale", "region", "thousands"]),
        .init(
            .generalSearch, "Show suggestions",
            keywords: ["frequent", "recent", "recommended", "empty", "root search"]),
        .init(
            .generalSearch, "Search sensitivity",
            keywords: ["fuzzy", "strict", "loose", "matching", "typo", "root search"]),
        .init(
            .generalSearch, "Learned ranking",
            keywords: ["reset", "history", "order", "privacy"]),
        .init(
            group: .generalDeepLinks, "Deeplinks",
            keywords: ["link", "url", "tinycast://", "allow", "karabiner", "shortcuts", "automation"])
    ]

    private static let applications: [SettingsSearchEntry] = [
        .init(pane: .applications, keywords: ["apps", "index", "launcher"]),
        .init(
            .applicationsApplications, "Enable Applications",
            keywords: ["hide apps", "visibility"]),
        .init(
            group: .applicationsSearchScopes, "Search Scopes",
            keywords: ["folders", "indexed", "locations", "add folder"]),
        .init(
            group: .applicationsApplications, "Aliases and shortcuts",
            keywords: ["alias", "hotkey", "per app", "hide"])
    ]

    private static let systemSettings: [SettingsSearchEntry] = [
        .init(
            pane: .systemSettings,
            keywords: ["panes", "preferences", "macos"]),
        .init(
            .systemSettingsSystemSettings, "Enable System Settings",
            keywords: ["hide panes", "visibility"])
    ]

    private static let systemActions: [SettingsSearchEntry] = [
        .init(
            pane: .systemActions,
            keywords: ["sleep", "lock", "restart", "shut down", "empty trash"]),
        .init(
            .systemActionsSystemActions, "Enable System Actions",
            keywords: ["hide", "visibility"])
    ]

    private static let commands: [SettingsSearchEntry] = [
        .init(
            pane: .commands,
            keywords: ["custom", "script", "shell", "terminal"]),
        .init(
            .commandsCommands, "Enable Commands",
            keywords: ["hide", "visibility"]),
        .init(
            .commandsCustomCommands, "Enable custom commands",
            keywords: ["script", "shell"]),
        .init(
            .commandsCustomCommands, "Add Custom Command",
            keywords: ["new", "script", "shell", "shortcut"]),
        .init(
            .commandsCustomCommands, "Import Raycast Scripts",
            keywords: ["raycast", "script", "folder", "directory", "migrate"])
    ]

    private static let quicklinks: [SettingsSearchEntry] = [
        .init(pane: .quicklinks, keywords: ["url", "bookmark", "link"]),
        .init(
            .quicklinksQuicklinks, "Enable quicklinks",
            keywords: ["url", "bookmark"]),
        .init(
            .quicklinksQuicklinks, "Add Quicklink",
            keywords: ["new", "url", "bookmark", "alias"]),
        .init(
            group: .quicklinksCommands, "Quicklink commands",
            keywords: ["shortcut", "launcher", "search", "import", "export"]),
        .init(
            .quicklinksBehaviour, "Open in a new window",
            keywords: ["browser", "tab"]),
        .init(
            .quicklinksBehaviour, "Pass selected text as argument",
            keywords: ["selection", "hotkey", "shortcut", "argument"]),
        .init(
            .quicklinksBehaviour, "Confirm before deleting",
            keywords: ["ask", "delete", "prompt"]),
        .init(
            .quicklinksImportExport, "Import quicklinks",
            keywords: ["json", "restore"]),
        .init(
            .quicklinksImportExport, "Export quicklinks",
            keywords: ["json", "backup"])
    ]

    private static let appleShortcuts: [SettingsSearchEntry] = [
        .init(pane: .appleShortcuts, keywords: ["shortcuts app", "automation", "workflow"]),
        .init(
            .appleShortcutsAppleShortcuts, "Enable Apple Shortcuts",
            keywords: ["shortcuts app", "automation", "workflow"]),
        .init(
            group: .appleShortcutsShortcuts, "Aliases and shortcuts",
            keywords: ["alias", "hotkey", "hide"])
    ]

    private static let widgets: [SettingsSearchEntry] = [
        .init(
            pane: .widgets,
            keywords: [
                "weather", "clocks", "agenda", "memory", "network", "cpu", "now playing",
                "flight number", LauncherWidget.flightTracker.title, "flight tracker",
                String(localized: "Show Widgets in Compact Mode"), "compact mode"
            ])
    ]

    private static let fallbacks: [SettingsSearchEntry] = [
        .init(
            pane: .fallbacks,
            keywords: ["no results", "empty", "search web", "order"])
    ]

    private static let ai: [SettingsSearchEntry] = [
        .init(
            pane: .ai, keywords: ["chat", "quick ai", "llm", "model", "openai", "anthropic"]),
        .init(.aiAI, "Enable AI", keywords: ["chat", "llm"]),
        .init(
            .aiProviders, "Providers",
            keywords: [
                "sign in", "connect", "codex", "claude", "grok", "xai", "opencode", "cursor", "agent",
                "api key", "connection", "base url", "openai", "anthropic", "ollama", "models",
                "hide models"
            ]),
        .init(.aiDefault, "Default model", keywords: ["llm", "gpt", "claude", "grok"]),
        .init(.aiDefault, "Reasoning effort", keywords: ["thinking", "effort", "deepseek"]),
        .init(.aiChat, "Web search", keywords: ["browse", "internet"]),
        .init(.aiChat, "Suggested replies", keywords: ["choices", "chips", "follow-up", "buttons"]),
        .init(.aiChat, "Expand thinking", keywords: ["reasoning", "thoughts", "collapse", "fold", "unfold"]),
        .init(.aiChat, "Tool call rounds", keywords: ["mcp", "tools", "limit", "loop", "agent", "unlimited"]),
        .init(
            .aiUsage, "Show usage in menu bar",
            keywords: ["limits", "rate limit", "quota", "claude", "chatgpt", "codex", "status item"]),
        .init(.aiUsage, "Usage alerts", keywords: ["limits", "notify", "warning", "reset"]),
        .init(
            .aiConversations, "Opens to",
            keywords: ["new chat", "last", "summon", "resume", "window", "quick ai"]),
        .init(
            .aiConversations, "Start a new conversation after",
            keywords: ["idle", "timeout", "fresh"]),
        .init(
            .aiConversations, "Slide out a hidden sidebar",
            keywords: ["sidebar", "hover", "edge", "peek", "collapse", "window"]),
        .init(
            .aiConversations, "Keep conversations",
            keywords: ["retention", "delete", "history", "privacy"]),
        .init(
            .aiSystemPrompt, "Send a system prompt",
            keywords: ["instructions", "persona"]),
        .init(
            group: .aiChatPresets, "Chat Presets",
            keywords: ["persona", "instructions", "system prompt"]),
        .init(
            .aiChatPresets, "Add Chat Preset",
            keywords: ["new", "persona", "instructions", "system prompt"]),
        .init(
            .aiMCPServers, "Enable MCP servers",
            keywords: ["tools", "model context protocol"]),
        .init(
            .aiMCPServers, "Add MCP Server",
            keywords: ["tools", "model context protocol", "stdio"]),
        .init(
            group: .aiCommands, "AI commands",
            keywords: ["shortcut", "launcher", "chat"])
    ]

    private static let extensions: [SettingsSearchEntry] =
        [
            .init(pane: .extensions, keywords: ["plugins", "add-ons", "store"])
        ] + ExtensionsSettingsView.searchRows

    static let extensionRows: [SettingsSearchEntry] = [
        .init(.extensionsExtensions, "Enable Extensions", keywords: ["plugins", "add-ons"]),
        .init(
            group: .extensionsInstalled, "Installed extensions",
            keywords: ["preferences", "permissions", "uninstall", "menu bar", "background", "update"]),
        .init(
            group: .extensionsCommands, "Aliases and shortcuts",
            keywords: ["alias", "hotkey", "hide"])
    ]

    private static let quickActions: [SettingsSearchEntry] = [
        .init(
            pane: .quickActions,
            keywords: ["selected text", "rewrite", "summarize"]),
        .init(
            .quickActionsQuickActions, "Enable Quick Actions",
            keywords: ["selected text", "accessibility"]),
        .init(
            group: .quickActionsActions, "Actions",
            keywords: ["shortcut", "replace", "preview", "customize"]),
        .init(
            .quickActionsActions, "Add Quick Action",
            keywords: ["new", "custom", "prompt", "instructions", "alias"]),
        .init(
            .quickActionsModel, "Model",
            keywords: ["llm", "ai", "default"])
    ]

    private static let capture: [SettingsSearchEntry] = [
        .init(pane: .capture, keywords: ["screenshot", "scroll", "OCR", "截图", "长截图", "取字"]),
        .init(.captureCapture, "Enable Capture", keywords: ["image", "capture"]),
        .init(.captureOutput, "Output format", keywords: ["PNG", "JPEG", "HEIC", "copy", "quick save", "folder", "保存", "目录"]),
        .init(.captureScrolling, "Direction", keywords: ["horizontal", "vertical", "scroll"]),
        .init(.captureHistory, "Keep editable originals", keywords: ["privacy", "redaction", "draft"]),
        .init(group: .captureUploads, "Upload destination", keywords: ["S3", "R2", "MinIO", "imgbb", "Google Drive", "link"]),
        .init(group: .capturePermissions, "Screen Recording", keywords: ["accessibility", "permission"]),
        .init(group: .captureCommands, "Capture commands", keywords: ["shortcut", "alias"])
    ]

    private static let translation: [SettingsSearchEntry] = [
        .init(pane: .translation, keywords: ["translate", "language", "selected text", "手输", "翻译"]),
        .init(.translationTranslation, "Enable Translation", keywords: ["hotkey", "input"]),
        .init(.translationLanguages, "Primary language", keywords: ["automatic", "detect", "Chinese"]),
        .init(.translationLanguages, "Secondary language", keywords: ["English", "direction"]),
        .init(.translationEngine, "Default engine", keywords: ["Apple", "AI", "offline"]),
        .init(.translationEngine, "Translation model", keywords: ["llm", "provider", "quality"]),
        .init(.translationEngine, "Reasoning effort", keywords: ["model", "thinking"]),
        .init(group: .translationCommands, "Translation commands", keywords: ["shortcut", "alias"])
    ]

    private static let dictation: [SettingsSearchEntry] = [
        .init(pane: .dictation, keywords: ["speech", "voice", "transcription", "microphone"]),
        .init(.dictationDictation, "Enable Dictation"),
        .init(.dictationCommands, "Shortcut behavior"),
        .init(.dictationCommands, "Shortcut"),
        .init(.dictationCommands, "Play sounds", keywords: ["sound", "chime", "beep", "audio", "feedback"]),
        .init(.dictationModel, "Model"),
        .init(.dictationModel, "Engine", keywords: ["parakeet", "redux", "ultra", "qwen"]),
        .init(.dictationModel, "Language"),
        .init(.dictationMemory, "Release model from memory"),
        .init(.dictationOutput, "Microphone"),
        .init(.dictationOutput, "When finished"),
        .init(.dictationOutput, "Adapt capitalization", keywords: ["uppercase", "lowercase", "sentence"]),
        .init(.dictationOutput, "Insert while recording", keywords: ["live", "streaming", "chunk", "pause"])
    ]

    private static let fullDiskAccessKeywords = ["privacy", "grant", "fda", "Доступ ко всему диску"]

    private static let fileSearch: [SettingsSearchEntry] = [
        .init(
            pane: .fileSearch,
            keywords: ["files", "folders", "find", "disk"]),
        .init(
            .fileSearchFileSearch, "Enable File Search",
            keywords: ["index", "disk", "show in launcher", "root search"]),
        .init(
            .fileSearchFileSearch, "Include file results in the launcher",
            keywords: ["show", "search", "results", "launcher"]),
        .init(
            group: .fileSearchFullDiskAccess, "Full Disk Access",
            keywords: ["permission"] + fullDiskAccessKeywords),
        .init(
            group: .fileSearchIndex, "File index",
            keywords: ["rebuild", "refresh", "reindex", "indexed files"]),
        .init(
            group: .fileSearchCommands, "File search commands",
            keywords: ["shortcut", "launcher"]),
        .init(
            group: .fileSearchSearchScopes, "Search Scopes",
            keywords: ["folders", "locations", "home", "whole disk", "add folder"]),
        .init(
            .fileSearchSearchScopes, "Include hidden files",
            keywords: ["dotfiles", "dot folders", "invisible"]),
        .init(
            group: .fileSearchIgnorePatterns, "Ignore Patterns",
            keywords: ["exclude", "glob", "node_modules", "skip", "ignore folder"])
    ]

    private static let cleanup: [SettingsSearchEntry] = [
        .init(
            pane: .cleanup,
            keywords: ["cleanup", "clean", "disk", "storage", "caches", "free up space", "清理", "磁盘", "缓存"]),
        .init(
            .cleanupCleanup, "Disk Cleanup",
            keywords: ["caches", "logs", "derived data", "junk", "purge"]),
        .init(
            group: .cleanupFullDiskAccess, "Full Disk Access",
            keywords: ["permission", "privacy", "grant", "fda"]),
        .init(
            .cleanupDeletion, "Cleaned items",
            keywords: ["trash", "delete", "permanently", "废纸篓", "删除"]),
        .init(
            .cleanupProjects, "Consider a project idle after",
            keywords: ["node_modules", "target", "build", "stale", "闲置", "项目"]),
        .init(
            .cleanupFiles, "List files larger than",
            keywords: ["large files", "duplicates", "installers", "dmg", "大文件", "重复文件", "安装包"]),
        .init(
            .cleanupAutomation, "Clean up automatically",
            keywords: ["schedule", "scheduled", "定时清理", "自动清理"]),
        .init(
            .cleanupAutomation, "Warn when free space is low",
            keywords: ["alert", "low disk", "空间不足", "提醒"]),
        .init(
            .cleanupAutomation, "History",
            keywords: ["freed", "cleanup history", "清理历史"]),
        .init(
            group: .cleanupCommands, "Disk cleanup commands",
            keywords: ["shortcut", "launcher"]),
        .init(
            group: .cleanupExclusions, "Excluded Folders",
            keywords: ["exclude", "ignore", "skip", "never scan", "排除"])
    ]

    private static let proxy: [SettingsSearchEntry] = [
        .init(
            pane: .proxy,
            keywords: ["proxy", "vpn", "mihomo", "clash", "代理", "科学上网", "节点", "机场"]),
        .init(.proxyProxy, "Proxy", keywords: ["enable", "turn on", "启用代理"]),
        .init(
            .proxyWindow, "Proxy Window",
            keywords: [
                "nodes", "strategies", "proxy groups", "routing", "routes", "rules", "rule sets", "subscriptions",
                "activity", "connections", "节点", "策略", "策略组", "分流", "规则", "我的规则", "规则集", "订阅",
                "活动", "连接", "测速"
            ]),
        .init(
            .proxyConnection, "Connect when Tinycast starts",
            keywords: ["auto connect", "login", "自动连接", "开机连接"]),
        .init(
            .proxyConnection, "Stay connected after quitting",
            keywords: ["quit", "keep running", "退出", "保持连接", "不断网"]),
        .init(.proxyMenuBar, "Show in the menu bar", keywords: ["menu bar", "status item", "菜单栏", "状态栏"]),
        .init(.proxyMenuBar, "Show speed in the menu bar", keywords: ["speed", "rate", "网速", "速度"]),
        .init(.proxyTUN, "TUN Mode", keywords: ["tun", "all traffic", "udp", "全局接管", "虚拟网卡"]),
        .init(
            .proxyTUN, "TUN Helper",
            keywords: ["helper", "daemon", "administrator", "install", "uninstall", "助手", "管理员", "卸载"]),
        .init(.proxyTUN, "DNS Placeholder", keywords: ["dns", "lan dns", "router dns", "占位", "局域网 dns"]),
        .init(.proxyDNS, "DNS Mode", keywords: ["fake-ip", "fake ip", "real ip", "resolution"]),
        .init(.proxyDNS, "Domestic DNS", keywords: ["dns server", "国内 dns", "直连 dns"]),
        .init(.proxyDNS, "Overseas DNS", keywords: ["dns server", "国外 dns", "dns leak", "dns 泄露"]),
        .init(.proxyCore, "mihomo", keywords: ["core", "kernel", "内核", "version", "log", "日志", "restart"]),
        .init(.proxyCore, "Core Updates", keywords: ["update core", "upgrade", "内核更新", "升级内核"]),
        .init(.proxyCore, "Mixed Port", keywords: ["port", "http proxy", "socks", "端口", "terminal", "终端"]),
        .init(.proxyCore, "Allow LAN Connections", keywords: ["lan", "局域网", "share", "共享"]),
        .init(.proxyUpdates, "Update subscriptions", keywords: ["interval", "自动更新订阅"]),
        .init(.proxyUpdates, "Update through the proxy", keywords: ["通过代理更新"]),
        .init(.proxyAdvanced, "Generated Config", keywords: ["config", "yaml", "json", "配置文件"]),
        .init(.proxyAdvanced, "Restore Default Settings", keywords: ["reset", "恢复默认", "重置"]),
        .init(group: .proxyCommands, "Proxy commands", keywords: ["shortcut", "launcher", "hotkey"])
    ]

    private static let notes: [SettingsSearchEntry] = [
        .init(pane: .notes, keywords: ["markdown", "scratchpad", "floating"]),
        .init(
            .notesNotes, "Enable Notes",
            keywords: ["markdown", "scratchpad"]),
        .init(
            .notesOptions, "Render Markdown",
            keywords: ["markdown", "formatting", "preview", "raw", "source"]),
        .init(
            .notesOptions, "Show Formatting Bar",
            keywords: ["toolbar", "format bar", "buttons", "bold", "heading", "markdown"]),
        .init(
            .notesOptions, "Show in Menu Bar",
            keywords: ["status bar", "menu bar icon", "status item", "toolbar icon"]),
        .init(
            .notesOptions, "Notes Folder",
            keywords: ["location", "path", "dotfiles", "files", "markdown"]),
        .init(
            group: .notesCommands, "Notes commands",
            keywords: ["shortcut", "new note", "search notes"])
    ]

    private static let snippets: [SettingsSearchEntry] = [
        .init(
            pane: .snippets,
            keywords: ["expansion", "keyword", "text replacement", "template"]),
        .init(
            .snippetsSnippets, "Enable snippets",
            keywords: ["expansion", "keystrokes", "accessibility"]),
        .init(
            .snippetsSnippets, "Default action",
            keywords: ["enter", "return", "paste", "copy", "primary"]),
        .init(
            group: .snippetsCommands, "Snippet commands",
            keywords: ["shortcut", "hotkey", "launcher", "browser"]),
        .init(
            .snippetsLibrary, "New Snippet",
            keywords: ["add", "keyword", "expansion"]),
        .init(
            .snippetsLibrary, "Snippets Folder",
            keywords: ["reveal", "finder", "markdown", "files", "location", "path", "dotfiles"])
    ]

    private static let navigation: [SettingsSearchEntry] = [
        .init(
            pane: .navigation,
            keywords: ["window", "switch", "menu bar", "focus", "raise"]),
        .init(
            .navigationNavigation, "Enable navigation",
            keywords: ["window switcher", "menu bar", "accessibility"]),
        .init(
            group: .navigationCommands, "Navigation commands",
            keywords: ["shortcut", "hotkey", "alias", "launcher"]),
        .init(
            .navigationMenuSearch, "Show Apple menu items",
            keywords: ["apple menu", "about this mac", "recent items", "sleep", "logo"]),
        .init(
            .navigationMenuSearch, "Excluded Applications",
            keywords: ["exclude", "password manager", "ignore", "privacy", "menu bar"])
    ]

    private static let windowManagement: [SettingsSearchEntry] = [
        .init(
            pane: .windowManagement,
            keywords: ["tile", "halves", "thirds", "maximize", "snap", "layouts", "arrangement"]),
        .init(
            .windowManagementWindowManagement, "Enable window management",
            keywords: ["tile", "accessibility"]),
        .init(
            .windowManagementOptions, "Cycling",
            keywords: ["repeat", "thirds", "halves", "displays", "monitor", "screens"]),
        .init(
            .windowManagementOptions, "Gap between windows",
            keywords: ["padding", "spacing", "margin", "points"]),
        .init(
            .windowManagementOptions, "Wrap around displays",
            keywords: ["next display", "previous display", "monitor", "screens", "loop"]),
        .init(
            .windowManagementOptions, "Keep aspect ratio",
            keywords: ["next display", "previous display", "monitor", "scale", "resize"]),
        .init(
            .windowManagementOptions, "Shortcut preset",
            keywords: ["rectangle", "magnet", "spectacle", "defaults", "import", "shortcuts"]),
        .init(
            group: .windowManagementOptions, "Window commands",
            keywords: ["shortcut", "alias", "left half", "maximize", "center"]),
        .init(
            group: .windowManagementLayoutCommands, "Layout and room commands",
            keywords: [
                "shortcut", "launcher", "create layout", "capture", "switch room", "create room"
            ]),
        .init(
            group: .windowManagementLayouts, "Window Layouts",
            keywords: [
                "layout", "arrangement", "workspace", "preset", "restore windows",
                "multi display", "monitor", "alias"
            ]),
        .init(
            .windowManagementLayouts, "Show layouts in launcher",
            keywords: ["hide", "visibility", "search"]),
        .init(
            .windowManagementLayouts, "New Layout",
            keywords: ["add", "create", "arrangement", "preset"]),
        .init(
            .windowManagementLayouts, "Create Layout from Current Windows",
            keywords: ["capture", "snapshot", "current", "save arrangement"]),
        .init(
            group: .windowManagementRooms, "Rooms",
            keywords: [
                "room", "project", "workspace", "tile", "focus", "columns", "grid", "stack",
                "hide other apps", "switch project", "alias"
            ]),
        .init(
            .windowManagementRooms, "Show rooms in launcher",
            keywords: ["hide", "visibility", "search"]),
        .init(
            .windowManagementRooms, "New Room",
            keywords: ["add", "create", "project", "windows"]),
        .init(
            group: .windowManagementCustomSizes, "Custom Sizes",
            keywords: ["custom", "size", "resize", "dimensions", "pixels", "points", "percent", "alias"]),
        .init(
            .windowManagementCustomSizes, "New Custom Size",
            keywords: ["add", "create", "resize", "window size"])
    ]

    private static let clipboard: [SettingsSearchEntry] = [
        .init(
            pane: .clipboard,
            keywords: ["paste", "history", "copy", "pasteboard"]),
        .init(
            .clipboardClipboard, "Enable Clipboard History",
            keywords: ["disable", "turn off", "monitor", "record", "privacy"]),
        .init(
            group: .clipboardCommands, "Clipboard commands",
            keywords: ["shortcut", "hotkey", "launcher", "paste", "browser"]),
        .init(
            .clipboardHistory, "Keep history for",
            keywords: ["retention", "delete", "privacy", "expire"]),
        .init(
            .clipboardHistory, "Search text in images and PDFs",
            keywords: ["OCR", "recognize", "scan", "screenshot", "background", "idle"]),
        .init(
            .clipboardHistory, "Default action",
            keywords: ["enter", "return", "paste", "copy", "primary"]),
        .init(
            group: .clipboardDisabledApplications, "Excluded Applications",
            keywords: ["exclude", "password manager", "ignore", "privacy"]),
        .init(
            .clipboardDisabledApplications, "Clear history",
            keywords: ["delete", "erase", "wipe"])
    ]

    private static let emoji: [SettingsSearchEntry] = [
        .init(
            pane: .emoji,
            keywords: ["picker", "character", "unicode", "smiley"]),
        .init(
            .emojiSearch, "Enable Emoji Search",
            keywords: ["disable", "turn off", "picker", "symbols"]),
        .init(
            group: .emojiCommands, "Emoji commands",
            keywords: ["shortcut", "hotkey", "launcher", "picker"]),
        .init(
            .emojiAppearance, "Emoji Skin Tone",
            keywords: ["colour", "color", "fitzpatrick", "default"]),
        .init(
            .emojiAppearance, "Column Count",
            keywords: ["columns", "density", "zoom", "six", "eight", "ten"])
    ]

    private static let calendar: [SettingsSearchEntry] = [
        .init(
            pane: .calendar,
            keywords: ["meetings", "events", "zoom", "join", "schedule"]),
        .init(
            .calendarCalendar, "Join meetings from Tinycast",
            keywords: ["zoom", "meet", "teams", "permission"]),
        .init(
            .calendarCalendar, "Upcoming meetings in launcher",
            keywords: ["count", "limit", "events"]),
        .init(
            .calendarJoining, "Show the meeting card",
            keywords: ["hud", "timing", "early", "reminder"]),
        .init(
            .calendarJoining, "Auto Join Meetings",
            keywords: ["automatic", "start"]),
        .init(
            .calendarJoining, "Only join known meeting services",
            keywords: ["zoom", "meet", "teams", "links", "placeholder", "skip"]),
        .init(
            .calendarJoining, "Confirm before joining",
            keywords: ["ask", "prompt"]),
        .init(
            .calendarJoining, "Camera Preview",
            keywords: ["webcam", "mirror", "video", "check"]),
        .init(
            .calendarJoining, "Open Meeting Links In",
            keywords: ["browser", "chrome", "safari", "firefox", "meet", "web"]),
        .init(
            .calendarMenuBar, "Calendar in Menu Bar",
            keywords: ["status item", "menubar", "date"]),
        .init(
            .calendarMenuBar, "Days to Show",
            keywords: ["tomorrow", "week", "next 7 days", "range", "agenda", "schedule"]),
        .init(
            .calendarMenuBar, "Show Upcoming Events",
            keywords: ["menubar", "next event", "title"]),
        .init(
            .calendarMenuBar, "Only show events with meetings",
            keywords: ["links", "filter", "menubar"]),
        .init(
            .calendarMenuBar, "Hide when there are no upcoming events",
            keywords: ["empty", "idle", "menubar", "space"]),
        .init(
            .calendarMenuBar, "Hide Current Event",
            keywords: ["started", "time left", "menubar"]),
        .init(
            group: .calendarCommands, "Calendar commands",
            keywords: ["shortcut", "launcher", "join", "schedule", "create event"]),
        .init(
            group: .calendarCalendars, "Calendars",
            keywords: ["accounts", "sources", "choose", "icloud", "google"])
    ]

    private static let permissions: [SettingsSearchEntry] = [
        .init(
            pane: .permissions,
            keywords: ["privacy", "tcc", "access", "grant"]),
        .init(
            .permissionsAccessibility, PrivacySettings.current.appControl,
            keywords: PrivacySettings.appControlNames.flatMap { [$0.key, $0.resolved()] }
                + ["paste", "keystrokes", "privacy", "grant"]),
        .init(
            .permissionsFullDiskAccess, "Full Disk Access",
            keywords: ["files", "folders", "uninstall", "leftovers"] + fullDiskAccessKeywords),
        .init(
            .permissionsCalendars, "Calendars",
            keywords: ["events", "privacy", "grant", "eventkit"]),
        .init(
            .permissionsMicrophone, "Microphone",
            keywords: ["dictation", "recording", "privacy", "grant"])
    ]

    private static let iCloudSync: [SettingsSearchEntry] = [
        .init(pane: .iCloudSync, keywords: ["icloud", "sync", "cloud", "cloudkit", "other macs"]),
        .init(.iCloudSyncSwitch, "Sync with iCloud", keywords: ["turn on", "enable", "sync"]),
        .init(
            group: .iCloudSyncContent, "Synced Content",
            keywords: [
                "notes", "snippets", "quicklinks", "chats", "presets", "clipboard", "images"
            ]),
        .init(group: .iCloudSyncGeneral, "Synced Settings", keywords: ["appearance", "login", "menu bar"]),
        .init(group: .iCloudSyncNotSynced, "Not Synced", keywords: ["copied files", "passwords", "excluded"]),
        .init(group: .iCloudSyncMacs, "Synced Macs", keywords: ["devices", "remove", "rename", "computers"]),
        .init(.iCloudSyncData, "Delete iCloud Data", keywords: ["reset", "erase", "remove", "cloud data"])
    ]

    private static let backup: [SettingsSearchEntry] = [
        .init(
            pane: .backup,
            keywords: ["export", "import", "restore", "migrate", "raycast"]),
        .init(
            .backupExport, "Export Backup",
            keywords: ["save", "tinycast file", "archive"]),
        .init(
            group: .backupNotIncluded, "Not Included",
            keywords: ["excluded", "chats", "passwords", "api keys"]),
        .init(
            .backupImport, "Backup File",
            keywords: ["restore", "choose", "tinycast file"]),
        .init(
            .backupImportFromRaycast, "Raycast Export",
            keywords: ["migrate", "rayconfig", "passphrase"]),
        .init(
            .backupSettingsFile, "Sync settings file",
            keywords: ["settings.json", "config", "json", "dotfiles", ".config", "edit"])
    ]

    private static let about: [SettingsSearchEntry] = [
        .init(
            pane: .about,
            keywords: ["version", "licence", "license", "credits"]),
        .init(
            .aboutAbout, "Check for Updates",
            keywords: ["version", "upgrade", "release"]),
        .init(
            group: .aboutLinks, "Links",
            keywords: ["github", "source", "issues", "website"]),
        .init(
            .aboutLinks, "Support",
            keywords: ["donate", "sponsor", "funding"])
    ]
}
