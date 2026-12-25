import Testing
import Foundation
import SQLite3

@testable import Tinycast

@MainActor
struct ForkClipboardTests {

    @Test(.timeLimit(.minutes(5))) static func regressionScenarios() async throws {
        pinOrder()
        unpinRejoinsAsNewest()
        pasteLeavesPinsAlone()
        try editRewritesInPlace()
        try await editReachesPastTheMemoryWindow()
        editHonoursTheCaptureLimit()
        await pinsSurvivePruningAndTheWindow()
        await pinsLeadFilteredSearches()
        pinnedSlotResolutionUsesVisiblePins()
        landingSkipsThePins()
        textFormClassification()
        colorParsing()
        colorFormatting()
        colorSpaceConversions()
        colorFormatsRoundTrip()
        typeFilterSplitsTheHistory()
        typeFilterJoinsTheSearchMemo()
        persistence()
        deferredOpen()
        await exportSeesPastTheMemoryWindow()
        importedImagesArriveOnce()
        try await imageCopiesLeaveWithTheirBlob()
        orphanedCopiesAreSweptOnLoad()
        try await retiredImageCapturesStayRetired()
        multiFileCopyMakesOneRowEach()
        fileBatchesRespectTheMemoryWindow()
        referencedFilesOutliveTheirRows()
        filePathsAreNeverATextForm()
        fileEntriesAreFoundByNameAndFolder()
        fileKindClassification()
        await importedFilesArriveOncePerPath()
        await syncedEntriesLandByTime()
        unreadableDatabaseIsRebuilt()
        defaultActionChords()
        plainTextSkipsTheFile()
        offersTextExtraction()
        recopyingSurfacesTheExistingRow()
        recopyingAPinOnlyBumpsIt()
        dedupSurvivesAReopen()
        longTextIsKeptButIndexedByItsHead()
        olderDatabasesMigrateInPlace()
        diskUsageCountsTheDatabaseAndBlobs()
        try await imagesDedupeByContent()
        try await staleImagesLeaveNoTrace()
        try await richTextIsAnOwnedSidecar()
        try await richTextLeavesWithItsRow()
        try await editingDropsTheRichText()
        try await richTextFollowsTheNewestCopy()
        try await staleRichTextLeavesNoTrace()
        try await databasesWithoutTheSidecarColumnMigrate()

    }

    // MARK: - Cases

    static func deferredOpen() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipboardStore(directory: directory, opensDatabase: false)
        expect(
            !FileManager.default.fileExists(atPath: directory.path),
            "creating the Settings role's store leaves the database directory untouched")
        store.open()
        expect(
            FileManager.default.fileExists(atPath: store.dbURL.path), "an explicit open creates the database")
    }

    static func retiredImageCapturesStayRetired() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("clipboard-capture-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipboardStore(directory: directory)
        let data = Data("captured image".utf8)
        let beforeClear = store.captureGeneration
        store.clearAll()
        store.addImage(data, sourceBundleID: nil, capture: beforeClear)
        let beforeClose = store.captureGeneration
        store.close()
        store.open()
        store.addImage(data, sourceBundleID: nil, capture: beforeClose)
        expect(store.items.isEmpty, "a capture retired during conversion never reaches history")
        let images = directory.appendingPathComponent("images")
        let blobs = try FileManager.default.contentsOfDirectory(atPath: images.path)
        expect(
            blobs.isEmpty,
            "a capture retired before its write leaves no blob")

        store.addImage(data, sourceBundleID: nil, capture: store.captureGeneration)
        store.clearAll()
        store.addImage(data, sourceBundleID: nil, capture: store.captureGeneration)
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while store.items.isEmpty, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        expect(store.items.count == 1, "a fresh capture succeeds after retiring an in-flight write")
        let reopened = ClipboardStore(directory: directory)
        reopened.load()
        expect(reopened.items.count == 1, "only the fresh capture is persisted")
    }

    /// Pins stack in pin order, oldest pin first, regardless of how old the entries are.
    static func pinOrder() {
        withStore { store, _ in
            store.addText("oldest", sourceBundleID: nil)
            store.addText("middle", sourceBundleID: nil)
            store.addText("newest", sourceBundleID: nil)

            store.togglePinned(item(store, "oldest"))
            expect(texts(store) == ["oldest", "newest", "middle"], "first pin leads the list")

            store.togglePinned(item(store, "middle"))
            expect(
                texts(store) == ["oldest", "middle", "newest"],
                "second pin joins below the first, and does not sort by recency")

            store.togglePinned(item(store, "newest"))
            expect(
                texts(store) == ["oldest", "middle", "newest"],
                "pins hold pin order, not the recency order they had in the history")
        }
    }

    /// Unpinning drops the row in as today's newest entry rather than back where it came from.
    static func unpinRejoinsAsNewest() {
        withStore { store, _ in
            store.addText("a", sourceBundleID: nil)
            store.addText("b", sourceBundleID: nil)
            store.addText("c", sourceBundleID: nil)
            let before = item(store, "a").createdAt

            store.togglePinned(item(store, "a"))
            store.togglePinned(item(store, "a"))

            expect(texts(store) == ["a", "c", "b"], "unpinned row leads the history")
            expect(!item(store, "a").isPinned, "pin stamp cleared")
            expect(item(store, "a").createdAt > before, "unpin re-recencies the row")
        }
    }

    /// Pasting a pinned entry must not reshuffle the Pinned section.
    static func pasteLeavesPinsAlone() {
        withStore { store, _ in
            store.addText("one", sourceBundleID: nil)
            store.addText("two", sourceBundleID: nil)
            store.togglePinned(item(store, "one"))
            store.togglePinned(item(store, "two"))
            let stamp = item(store, "one").createdAt

            store.promote(item(store, "one"))

            expect(texts(store) == ["one", "two"], "promote leaves a pinned row in place")
            expect(item(store, "one").createdAt == stamp, "promote does not rewrite a pinned row")

            store.addText("three", sourceBundleID: nil)
            store.addText("four", sourceBundleID: nil)
            store.promote(item(store, "three"))
            expect(
                texts(store) == ["one", "two", "three", "four"],
                "an unpinned row still promotes to the head of the history")
        }
    }

    /// An edit keeps the entry's id, pin and place; search and the database see only the new text.
    static func editRewritesInPlace() throws {
        try withStore { store, dir in
            store.addText("first draft", sourceBundleID: nil)
            store.addText("pinned draft", sourceBundleID: nil)
            store.addText("newest", sourceBundleID: nil)
            store.togglePinned(item(store, "pinned draft"))
            let original = item(store, "first draft")

            let edited = try store.updateText("final copy", of: original)
            expect(edited?.id == original.id, "an edit keeps the entry's id")
            expect(
                texts(store) == ["pinned draft", "newest", "final copy"],
                "an edit leaves the entry where it was")
            expect(
                store.search("draft", filter: .all).compactMap(\.text) == ["pinned draft"],
                "the old text is no longer found")
            expect(
                store.search("final", filter: .all).map(\.id) == [original.id],
                "the new text is found")

            _ = try store.updateText("pinned final", of: item(store, "pinned draft"))
            expect(item(store, "pinned final").isPinned, "an edit keeps the pin")

            let reopened = ClipboardStore(directory: dir)
            reopened.load()
            expect(
                texts(reopened) == ["pinned final", "newest", "final copy"],
                "the edit is what reaches disk")

            let deleted = item(store, "newest")
            store.remove(deleted)
            expect(try store.updateText("ghost", of: deleted) == nil, "a deleted entry cannot be edited")
            expect(!texts(store).contains("ghost"), "and does not come back")

            let image = ClipboardItem(imagePath: "/tmp/shot.png", sourceBundleID: nil)
            expect(try store.updateText("caption", of: image) == nil, "only a text entry is editable")
        }
    }

    /// An edit may hold no more text than capture would have recorded.
    static func editHonoursTheCaptureLimit() {
        withStore { store, _ in
            store.addText("short", sourceBundleID: nil)
            let longest = String(repeating: "a", count: ClipboardStore.maxTextLength)
            expect(
                (try? store.updateText(longest, of: item(store, "short"))) != nil,
                "an edit at the limit saves")
            do throws(ClipboardStore.UpdateError) {
                _ = try store.updateText(longest + "a", of: item(store, longest))
                fail("an edit past the limit is refused")
            } catch {
                expect(error == .tooLong, "an edit past the limit reports its length")
            }
            expect(texts(store) == [longest], "a refused edit leaves the entry as it was")
        }
    }

    /// A row found past the resident window has nowhere in memory to change, so the memo must.
    static func editReachesPastTheMemoryWindow() async throws {
        try await withAsyncStore { store, _ in
            let total = 1_200
            await store.importEntries(
                (0..<total).map {
                    ClipboardItem(
                        id: UUID(), kind: .text, text: "entry \($0)", imagePath: nil,
                        createdAt: Date().addingTimeInterval(TimeInterval($0 - total)),
                        sourceBundleID: nil)
                })
            guard let oldest = store.search("entry 0", filter: .all).first else {
                return fail("the oldest entry is found past the window")
            }
            expect(!store.items.contains { $0.id == oldest.id }, "the oldest entry is not resident")

            _ = try store.updateText("renamed oldest", of: oldest)
            expect(store.search("entry 0", filter: .all).isEmpty, "the memo drops the old text")
            expect(
                store.search("renamed", filter: .all).map(\.id) == [oldest.id],
                "and search answers with the edit")
        }
    }

    /// Retention sweeps everything around a pin but never the pin itself.
    static func pinsSurvivePruningAndTheWindow() async {
        await withAsyncStore { store, dir in
            // Older than the case's 1-day retention, inside the default the import prunes against.
            let old = Date().addingTimeInterval(-2 * 86_400)
            _ = await store.importEntries([
                entry("ancient-pinned", at: old),
                entry("ancient-loose", at: old.addingTimeInterval(1)),
                entry("fresh", at: Date())
            ])
            store.togglePinned(item(store, "ancient-pinned"))

            store.maxAge = 86_400
            store.enforceLimits()
            expect(
                Set(texts(store)) == ["ancient-pinned", "fresh"],
                "pruning skips pinned rows and takes the rest")

            // Reopen: the pin must come back even though it is far outside the retention window.
            let reopened = ClipboardStore(directory: dir)
            reopened.maxAge = 86_400
            reopened.load()
            expect(
                Set(texts(reopened)) == ["ancient-pinned", "fresh"],
                "a pin outlives retention across a relaunch")
        }
    }

    /// A pin must lead a filtered search even when the FTS statement's LIMIT cannot reach it.
    static func pinsLeadFilteredSearches() async {
        await withAsyncStore { store, _ in
            var seed: [ClipboardItem] = []
            let base = Date().addingTimeInterval(-10_000)
            // The pinned hit is the oldest of 260 matches; the FTS statement stops at 200.
            seed.append(entry("needle in the haystack", at: base))
            for i in 1...259 {
                seed.append(entry("haystack filler \(i)", at: base.addingTimeInterval(Double(i))))
            }
            _ = await store.importEntries(seed)
            store.togglePinned(item(store, "needle in the haystack"))

            let results = store.search("haystack", filter: .all)
            expect(results.count > 200, "FTS results plus the pinned block")
            expect(
                results.first?.text == "needle in the haystack",
                "the pinned match leads the filtered results")
            expect(
                results.filter(\.isPinned).count == 1, "the pinned row is not duplicated")

            // Below the trigram threshold: the fallback path.
            let short = store.search("ne", filter: .all)
            expect(
                short.first?.text == "needle in the haystack",
                "the pinned match leads the fallback search too")
        }
    }

    /// Slot picks are taken from the visible pinned block after query/filter, not from all pins.
    static func pinnedSlotResolutionUsesVisiblePins() {
        withStore { store, _ in
            store.addText("alpha one", sourceBundleID: nil)
            store.addText("beta two", sourceBundleID: nil)
            store.addText("beta three", sourceBundleID: nil)
            store.addText("plain text", sourceBundleID: nil)

            store.togglePinned(item(store, "alpha one"))
            store.togglePinned(item(store, "beta two"))
            store.togglePinned(item(store, "beta three"))

            expect(
                store.pinnedItem(at: 0, in: "", filter: .all)?.text == "alpha one",
                "slot 1 maps to the first pinned row")
            expect(
                store.pinnedItem(at: 2, in: "", filter: .all)?.text == "beta three",
                "slot 3 maps to the third pinned row")
            expect(
                store.pinnedItem(at: 3, in: "", filter: .all) == nil,
                "missing pinned slot returns nil")

            expect(
                store.pinnedItem(at: 0, in: "beta", filter: .all)?.text == "beta two",
                "query narrows the pinned block before slot mapping")
            expect(
                store.pinnedItem(at: 1, in: "beta", filter: .all)?.text == "beta three",
                "slot mapping follows visible pinned order under query")
            expect(
                store.pinnedItem(at: 2, in: "beta", filter: .all) == nil,
                "query can remove pinned slots from reach")

            expect(
                store.pinnedItem(at: 0, in: "", filter: .link) == nil,
                "filter applies before pinned slot mapping")
        }
    }

    /// A reset passes the pins for the newest clip; a typed query lands on its first match.
    static func landingSkipsThePins() {
        withStore { store, _ in
            store.addText("alpha one", sourceBundleID: nil)
            store.addText("beta two", sourceBundleID: nil)
            store.addText("https://example.com", sourceBundleID: nil)
            store.addText("beta three", sourceBundleID: nil)
            expect(
                store.landingIndex(in: "", filter: .all) == 0, "no pins: the newest clip is row 0")

            store.togglePinned(item(store, "alpha one"))
            store.togglePinned(item(store, "beta two"))
            let landing = store.landingIndex(in: "", filter: .all)
            expect(landing == 2, "nothing typed: the landing passes both pins")
            expect(
                store.search("", filter: .all)[landing].text == "beta three",
                "and lands on the most recent copy")
            expect(store.landingIndex(in: "  ", filter: .all) == 2, "a blank query is no query")
            expect(
                store.landingIndex(in: "beta", filter: .all) == 0,
                "a typed query lands on its first match, even a pinned one")
            expect(
                store.landingIndex(in: "", filter: .text) == 2,
                "a filter still passes the pins it shows")
            expect(
                store.landingIndex(in: "", filter: .link) == 0,
                "and lands on its first row when it shows none")

            store.togglePinned(item(store, "https://example.com"))
            store.togglePinned(item(store, "beta three"))
            expect(
                store.landingIndex(in: "", filter: .all) == 0,
                "an all-pinned list has no clip to pass to, so it stays on row 0")
        }
    }

    /// The link/address classifier, including the filenames that must not read as links.
    static func textFormClassification() {
        let links = [
            "https://apple.com", "http://apple.com/path?q=1", "apple.com", "apple.com/store",
            "www.Apple.com", "vscode://file/tmp/x", "docs.google.com", "bit.ly/abc"
        ]
        for text in links {
            expect(form(text) == .link, "\(text) is a link")
        }

        let addresses = ["hi@apple.com", "mailto:hi@apple.com", "first.last@mail.example.co.uk"]
        for text in addresses {
            expect(form(text) == .email, "\(text) is an address")
        }

        let plain = [
            // Extensions that collide with a real TLD are the whole reason for the TLD set.
            "report.pdf", "index.html", "App.swift", "data.json", "Safari.app", "image.png",
            "hello world", "visit apple.com today", "3.14", "", "   ", "no-dot-at-all",
            "two@at@signs.com", "@apple.com", "hi@localhost", "line one\nline two"
        ]
        for text in plain {
            expect(form(text) == .plain, "\(String(text.prefix(20))) is plain text")
        }

        // A colour is its own form, and beats the prose branch even when written with spaces.
        for text in ["#FF5733", "#0f0", "rgb(255, 87, 51)", "hsl(11, 100%, 60%)"] {
            expect(form(text) == .color, "\(text) is a colour")
        }

        // Past the scan cap, so a multi-MB copy is never walked looking for a scheme.
        expect(
            form("https://apple.com/" + String(repeating: "a", count: 4096)) == .plain,
            "an over-long token is plain by definition")

        expect(
            ClipboardItem(imagePath: "/tmp/x.png", sourceBundleID: nil).textForm == nil,
            "an image has no text form")
    }

    /// Every notation the parser accepts, and the near-misses it must reject.
    static func colorParsing() {
        let cases: [(String, ColorValue)] = [
            ("#FF5733", ColorValue(red: 1, green: 87 / 255, blue: 51 / 255)),
            // Shorthand doubles each digit rather than padding it with a zero.
            ("#0f0", ColorValue(red: 0, green: 1, blue: 0)),
            ("#0f08", ColorValue(red: 0, green: 1, blue: 0, alpha: 136 / 255)),
            ("rgb(255, 87, 51)", ColorValue(red: 1, green: 87 / 255, blue: 51 / 255)),
            ("rgb(0 255 0 / 0.5)", ColorValue(red: 0, green: 1, blue: 0, alpha: 0.5)),
            ("rgba(255,87,51,0.5)", ColorValue(red: 1, green: 87 / 255, blue: 51 / 255, alpha: 0.5)),
            ("hsl(120, 100%, 50%)", ColorValue(red: 0, green: 1, blue: 0)),
            ("hsl(10.6deg 100% 60%)", ColorValue(red: 1, green: 87 / 255, blue: 51 / 255)),
            // The notation a colour picker hands an extension, and its percentage chroma.
            ("oklch(62.7955% 0.257683 29.2338)", ColorValue(red: 1, green: 0, blue: 0)),
            ("oklch(0.627955 64.42% 29.2338deg / 0.5)", ColorValue(red: 1, green: 0, blue: 0, alpha: 0.5))
        ]
        for (text, expected) in cases {
            guard let parsed = ColorValue.parse(text) else {
                expect(false, "\(text) parses")
                continue
            }
            expect(near(parsed, expected), "\(text) resolves to its components")
        }

        // The byte-level reject runs before any trimming, so its shapes are pinned here too.
        for text in ["#FF5733 and more", "rgb(255, 87, 51) plus", "(255, 87, 51)", "#", "rgb"] {
            expect(ColorValue.parse(text) == nil, "\(text) is not a colour")
        }

        // A hex-shaped word and a malformed digit count must never read as a colour.
        let rejected = [
            "#GGGGGG", "#12345", "#", "report.pdf", "rgb(1, 2)", "rgb(1, 2, 3", "hsl(1, 2, 3, 4, 5)",
            "cmyk(0, 1, 1, 0)", "255, 87, 51", "#" + String(repeating: "f", count: 96),
            // Non-finite literals parse as Doubles, and every notation ends in an `Int(_:)`.
            "rgb(nan, 0, 0)", "hsl(inf, 100%, 50%)", "rgb(1e400, 0, 0)", "rgba(0, 0, 0, nan)",
            // CSS writes an HSL channel as a percentage; `100` would otherwise clamp to white.
            "hsl(120, 100, 50)", "hsl(120 100 50)", "hsla(120, 100, 50, 1)",
            // An argument list is counted, so a hole in it is malformed rather than dropped.
            "rgb(255,,87,51)", "rgb(255,87,51,)", "rgb(255, 87)", "rgb()", "rgb(1,2,3,4,5)",
            // The spellings never mix, so a comma body may not also carry a slash.
            "rgb(1/2, 3, 4)", "rgb(255, 87, 51 / 0.5)", "rgb(0 255 0 / 0.5 / 1)", "rgb(/0.5)",
            // Each side of the slash is counted: flattening reads an alpha as a blue channel.
            "rgb(0 255 / 0.5)", "hsl(120 100% / 50%)", "rgb(0 / 255 0)", "rgb(0 255 0 0)",
            // `Double` reads Swift literals CSS never writes, and `isHexDigit` reads fullwidth.
            "rgb(0x10, 0, 0)", "rgb(1e2, 0, 0)", "rgb(+255, 0, 0)", "#\u{ff46}\u{ff46}\u{ff46}"
        ]
        for text in rejected {
            expect(ColorValue.parse(text) == nil, "\(String(text.prefix(20))) is not a colour")
        }

        // `rgba()` is an alias of `rgb()` under CSS Color 4, so alpha is optional in both.
        for text in [
            "rgba(255, 87, 51)", "rgb(255, 87, 51, 0.5)", "hsla(120, 100%, 50%)",
            "hsl(120, 100%, 50%, 0.5)", "hsl(120, 100%, 50%, 50%)", "rgb(0 255 0)",
            // CSS treats every whitespace alike, and a copied declaration spans lines.
            "rgb(255,\n87,\n51)", "rgb(0\n255\n0)"
        ] {
            expect(ColorValue.parse(text) != nil, "\(String(text.prefix(20))) is a colour")
        }

        // Rounding leaves a chroma of ~1e-16 at a lightness of 1, whose saturation divisor is 0.
        guard let almostWhite = ColorValue.parse("rgb(100%, 100%, 99.99999999999999%)") else {
            expect(false, "an almost-white colour parses")
            return
        }
        expect(
            ColorFormat.offered(for: almostWhite).allSatisfy { !$0.string(for: almostWhite).isEmpty },
            "every notation of an almost-white colour states a value rather than trapping")
        expect(
            almostWhite.hsl.saturation.isFinite, "a zero-span lightness reports no saturation")

        // Four-digit shorthand doubles its alpha digit like the three-digit form doubles the rest.
        expect(
            ColorValue.parse("#0f0f").map { ColorFormat.hexWithAlpha.string(for: $0) }
                == "#00FF00FF",
            "#0f0f is opaque green")
        expect(
            ColorValue.parse("#000000FF")?.hasAlpha == false,
            "an alpha that rounds back to opaque is opaque, so no alpha row is offered")

        // The two directions of the HSL conversion must agree, or a copied value drifts.
        let round = ColorValue(red: 0.2, green: 0.6, blue: 0.9)
        let hsl = round.hsl
        expect(
            near(
                ColorValue(hue: hsl.hue, saturation: hsl.saturation, lightness: hsl.lightness),
                round),
            "HSL round-trips back to the same sRGB components")
    }

    static func colorFormatting() {
        guard let color = ColorValue.parse("#FF5733") else {
            expect(false, "the fixture parses")
            return
        }
        expect(ColorFormat.hex.string(for: color) == "#FF5733", "hex is uppercase")
        expect(
            ColorFormat.rgba.string(for: color) == "rgba(255, 87, 51, 1)", "rgba states channels")
        // One decimal, since whole degrees cost up to 5/255 on the way back.
        expect(
            ColorFormat.hsl.string(for: color) == "hsl(10.6deg, 100%, 60%)",
            "hsl keeps the precision that survives a round trip")
        // An exact channel drops its trailing zeros rather than reading `0.210`.
        expect(
            ColorFormat.oklch.string(for: color) == "oklch(68% 0.21 33.7deg)",
            "oklch states three decimals of chroma")
        expect(
            !ColorFormat.offered(for: color).contains(.hslWithAlpha),
            "an opaque colour is offered no alpha-bearing duplicate")

        guard let translucent = ColorValue.parse("rgba(255, 87, 51, 0.5)") else {
            expect(false, "the translucent fixture parses")
            return
        }
        expect(
            ColorFormat.offered(for: translucent) == ColorFormat.allCases,
            "a colour with alpha is offered every notation")
        expect(
            ColorFormat.hexWithAlpha.string(for: translucent) == "#FF573380",
            "alpha is the fourth hex channel")
        expect(
            ColorFormat.primary(for: translucent) == .hexWithAlpha,
            "the notation ↵ copies keeps a translucent colour whole")
        expect(ColorFormat.primary(for: color) == .hex, "an opaque colour copies as plain hex")
    }

    /// The CSS Color 4 spaces, against values a neutral and a known colour must produce.
    static func colorSpaceConversions() {
        guard let grey = ColorValue.parse("#DDDDDD"), let orange = ColorValue.parse("#FF5733")
        else {
            expect(false, "the fixtures parse")
            return
        }
        // A neutral has no hue, and `atan2` over two rounding errors would still name one.
        expect(ColorFormat.oklch.string(for: grey) == "oklch(89.8% 0 0deg)", "nor an Oklch hue")
        // Oklab's axes run to about ±0.4, so a tenth would state most colours as zero.
        expect(
            ColorFormat.oklch.string(for: orange) == "oklch(68% 0.21 33.7deg)", "and Oklch with it")

        // The CSS4 spellings carry alpha behind a slash, and say nothing when there is none.
        guard let translucent = ColorValue.parse("rgba(0, 255, 0, 0.5)") else {
            expect(false, "the translucent fixture parses")
            return
        }
        expect(
            ColorFormat.oklch.string(for: translucent) == "oklch(86.6% 0.295 142.5deg / 0.5)",
            "a slash carries alpha")
        expect(
            ColorFormat.oklch.string(for: orange) == "oklch(68% 0.21 33.7deg)",
            "and an opaque colour states none")
        expect(
            ColorFormat.offered(for: orange).count == ColorFormat.allCases.count - 2,
            "only the two alpha-named spellings are dropped from an opaque colour")
    }

    /// Every offered notation must re-parse to its own colour: one sweep for loss and lost alpha.
    static func colorFormatsRoundTrip() {
        var checked = 0
        for red in stride(from: 0, through: 255, by: 17) {
            for green in stride(from: 0, through: 255, by: 29) {
                for blue in stride(from: 0, through: 255, by: 43) {
                    for alpha in [255, 128] {
                        let color = ColorValue(
                            red: Double(red) / 255, green: Double(green) / 255,
                            blue: Double(blue) / 255, alpha: Double(alpha) / 255)
                        for format in ColorFormat.offered(for: color) {
                            // `oklch()` re-parses, but states too few digits to land on a channel.
                            guard format != .oklch else { continue }
                            let text = format.string(for: color)
                            guard let back = ColorValue.parse(text) else {
                                expect(false, "\(text) re-parses")
                                return
                            }
                            // An alpha-free notation is an opaque spelling by design.
                            guard near(back, color, matchingAlpha: back.hasAlpha == color.hasAlpha)
                            else {
                                expect(false, "\(text) states the colour it came from")
                                return
                            }
                            checked += 1
                        }
                    }
                }
            }
        }
        expect(checked > 500, "the sweep actually covered the notations")
    }

    /// 8-bit channels are what every notation states, so agreement to a channel is agreement.
    static func near(_ lhs: ColorValue, _ rhs: ColorValue, matchingAlpha: Bool = true) -> Bool {
        var channels = [(lhs.red, rhs.red), (lhs.green, rhs.green), (lhs.blue, rhs.blue)]
        if matchingAlpha { channels.append((lhs.alpha, rhs.alpha)) }
        return channels.allSatisfy { abs($0 - $1) < 1.0 / 255 }
    }

    /// Each filter returns only its own kind, and a pin still leads the block.
    static func typeFilterSplitsTheHistory() {
        withStore { store, _ in
            store.addText("just some prose", sourceBundleID: nil)
            store.addText("https://apple.com", sourceBundleID: nil)
            store.addText("hi@apple.com", sourceBundleID: nil)
            store.addText("second.link.dev", sourceBundleID: nil)
            store.addText("#FF5733", sourceBundleID: nil)
            store.addText("rgb(0 255 0 / 0.5)", sourceBundleID: nil)

            expect(texts(store).count == 6, "every entry under All Types")
            expect(texts(store, filter: .text) == ["just some prose"], "text excludes links")
            expect(
                texts(store, filter: .color) == ["rgb(0 255 0 / 0.5)", "#FF5733"],
                "a colour is its own type, in whichever notation it was written")
            expect(
                texts(store, filter: .link) == ["second.link.dev", "https://apple.com"],
                "links stay newest-first")
            expect(texts(store, filter: .email) == ["hi@apple.com"], "addresses on their own")
            expect(texts(store, filter: .image).isEmpty, "no images were captured")

            store.togglePinned(item(store, "https://apple.com"))
            expect(
                texts(store, filter: .link) == ["https://apple.com", "second.link.dev"],
                "a pinned link leads its filtered block")
        }
    }

    /// The memo keys on the filter too: same query, new filter, different rows.
    static func typeFilterJoinsTheSearchMemo() {
        withStore { store, _ in
            store.addText("shared token prose", sourceBundleID: nil)
            store.addText("shared-token.com", sourceBundleID: nil)

            expect(store.search("shared", filter: .all).count == 2, "both match the query")
            expect(
                store.search("shared", filter: .link).map(\.text) == ["shared-token.com"],
                "the same query under a link filter is not served from the wider memo")
            expect(
                store.search("shared", filter: .text).map(\.text) == ["shared token prose"],
                "and switching filters again re-runs rather than reusing")
            expect(store.search("shared", filter: .all).count == 2, "back to both")
        }
    }

    /// Pin stamps and their order survive a reopen.
    static func persistence() {
        withStore { store, dir in
            store.addText("first", sourceBundleID: nil)
            store.addText("second", sourceBundleID: nil)
            store.addText("third", sourceBundleID: nil)
            store.togglePinned(item(store, "third"))
            store.togglePinned(item(store, "first"))

            let reopened = ClipboardStore(directory: dir)
            reopened.load()
            expect(
                texts(reopened) == ["third", "first", "second"],
                "pin order is restored from disk, not recomputed from recency")

            reopened.togglePinned(item(reopened, "third"))
            expect(texts(reopened) == ["first", "third", "second"], "unpin after a reload")

            reopened.clearAll()
            expect(texts(reopened) == ["first"], "Clear History spares the pin")

            let afterClear = ClipboardStore(directory: dir)
            afterClear.load()
            expect(texts(afterClear) == ["first"], "and the unpinned rows are gone from disk")
        }
    }

    /// Another Mac's entries sit among this Mac's by when they were copied, on disk too.
    static func syncedEntriesLandByTime() async {
        let dir = scratchDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ClipboardStore(directory: dir)
        let now = Date()
        await store.importEntries([entry("old", at: now - 300), entry("new", at: now - 100)])
        _ = await store.applySynced(
            [entry("middle", at: now - 200), entry("newest", at: now)], images: [:], removing: [])
        expect(texts(store) == ["newest", "new", "middle", "old"], "arrivals interleave by time")

        let reopened = ClipboardStore(directory: dir)
        reopened.load()
        expect(texts(reopened) == ["newest", "new", "middle", "old"], "and rowid order agrees")
        reopened.addText("copied", sourceBundleID: nil)
        expect(texts(reopened).first == "copied", "a later copy still leads")

        let stamp = Date()
        let middle = item(reopened, "middle")
        _ = await reopened.applySynced(
            [middle.with(pinnedAt: stamp)], images: [:], removing: [item(reopened, "old").id])
        expect(reopened.items.count == 4, "an update reuses its row and a removal takes one")
        expect(item(reopened, "middle").isPinned, "the update pins the row it names")
    }

    /// A file it can't read is replaced, and flagged so iCloud Sync merges rather than deletes.
    static func unreadableDatabaseIsRebuilt() {
        let dir = scratchDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try? Data("not a database".utf8).write(to: dir.appendingPathComponent("clipboard.sqlite3"))
        let store = ClipboardStore(directory: dir)
        expect(store.isOpen && store.wasRebuilt, "an unreadable file is rebuilt and flagged")
        expect(!ClipboardStore(directory: dir).wasRebuilt, "a readable one is not")
    }

    /// A backup reads the whole table, not `items` — which stops at the memory window.
    static func exportSeesPastTheMemoryWindow() async {
        await withAsyncStore { store, _ in
            let total = 1_200
            await store.importEntries(
                (0..<total).map {
                    ClipboardItem(
                        id: UUID(), kind: .text, text: "entry \($0)", imagePath: nil,
                        createdAt: Date().addingTimeInterval(TimeInterval($0 - total)),
                        sourceBundleID: nil)
                })
            expect(store.items.count < total, "the resident window holds back some of the history")

            var streamed = 0
            var seen = Set<String>()
            ClipboardStore.forEachStoredItem(inDatabaseAt: store.dbURL) { item in
                streamed += 1
                if let text = item.text { seen.insert(text) }
            }
            expect(streamed == total, "the export streams every row, not just the window")
            expect(seen.count == total, "every row arrives exactly once")
        }
    }

    static func imageCopiesLeaveWithTheirBlob() async throws {
        for way in ["removing", "clearing history", "a retention cut"] {
            let scratch = try ScratchDirectory("clipboard-derivatives")
            let dir = scratch.url
            let store = ClipboardStore(directory: dir)
            defer { store.close() }
                let blob = dir.appendingPathComponent("blob.png")
            try? Data("png".utf8).write(to: blob)
            let staged = ClipboardItem(
                imagePath: blob.path, createdAt: Date().addingTimeInterval(-2 * 86_400),
                sourceBundleID: nil)
            _ = ClipboardStore.importStoredItems(
                inDatabaseAt: store.dbURL, adoptingImagesInto: store.imagesDir, [staged])
            store.load()
            guard let item = store.items.first, let url = store.imageURL(for: item) else {
                Issue.record("The adopted image is not listed")
                continue
            }
            expect(store.ownsImage(of: item), "an adopted blob is ours to derive from")
            let copies = ImageDerivative.all(of: url).map(\.url)
            try? FileManager.default.createDirectory(
                at: ImageDerivative.folder(beside: url), withIntermediateDirectories: true)
            for copy in copies { try? Data("copy".utf8).write(to: copy) }

            switch way {
            case "removing": store.remove(item)
            case "clearing history": store.clearAll()
            default:
                store.maxAge = 86_400
                store.enforceLimits()
            }
            let deadline = Date().addingTimeInterval(2)
            while copies.contains(where: { FileManager.default.fileExists(atPath: $0.path) }),
                Date() < deadline
            {
                try await Task.sleep(for: .milliseconds(10))
            }
            expect(
                !copies.contains { FileManager.default.fileExists(atPath: $0.path) },
                "\(way) deletes the copies")
        }
    }

    /// A quit before a queued copy delete runs leaves orphaned copies; the next load sweeps them.
    static func orphanedCopiesAreSweptOnLoad() {
        withStore { store, dir in
            let blob = dir.appendingPathComponent("kept.png")
            try? Data("png".utf8).write(to: blob)
            _ = ClipboardStore.importStoredItems(
                inDatabaseAt: store.dbURL, adoptingImagesInto: store.imagesDir,
                [ClipboardItem(imagePath: blob.path, sourceBundleID: nil)])
            let kept = ImageDerivative.all(of: store.imagesDir.appendingPathComponent("kept.png")).map(\.url)
            let gone = store.imagesDir.appendingPathComponent("gone.png")
            let orphans = ImageDerivative.all(of: gone).map(\.url)
            try? FileManager.default.createDirectory(
                at: ImageDerivative.folder(beside: kept[0]), withIntermediateDirectories: true)
            for copy in kept + orphans { try? Data("copy".utf8).write(to: copy) }

            store.load()
            ImageDerivative.queue.sync {}
            expect(
                !orphans.contains { FileManager.default.fileExists(atPath: $0.path) },
                "a copy whose blob is gone is swept on load")
            expect(
                kept.allSatisfy { FileManager.default.fileExists(atPath: $0.path) },
                "a live blob's copies survive the sweep")
        }
    }

    /// Importing one backup twice must not leave a second copy of every image.
    static func importedImagesArriveOnce() {
        withStore { store, dir in
            let staging = dir.appendingPathComponent("staged", isDirectory: true)
            try? FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            let blob = staging.appendingPathComponent("blob.png")
            let staged = ClipboardItem(imagePath: blob.path, sourceBundleID: nil)

            for pass in 1...2 {
                try? Data("png".utf8).write(to: blob)
                let inserted = ClipboardStore.importStoredItems(
                    inDatabaseAt: store.dbURL, adoptingImagesInto: store.imagesDir, [staged])
                expect(inserted == (pass == 1 ? 1 : 0), "pass \(pass) inserts \(2 - pass) row(s)")
            }
            store.load()
            expect(store.items.count == 1, "the second import adds no row")
            let images =
                (try? FileManager.default.contentsOfDirectory(atPath: store.imagesDir.path)) ?? []
            expect(images == ["blob.png"], "and no second copy of the blob")
        }
    }

    /// One row per file, and the first file copied leads the history.
    static func multiFileCopyMakesOneRowEach() {
        withStore { store, _ in
            store.addFiles(["/tmp/a.png", "/tmp/b.mov", "/tmp/c.pdf"], sourceBundleID: nil)
            expect(store.items.count == 3, "three files make three rows")
            expect(
                store.items.map(\.filePath) == ["/tmp/c.pdf", "/tmp/b.mov", "/tmp/a.png"],
                "and the reader inserts them newest-last")
            store.addFiles(["/tmp/c.pdf"], sourceBundleID: nil)
            expect(store.items.count == 3, "re-copying the leading file adds no row")
        }
    }

    static func fileBatchesRespectTheMemoryWindow() {
        withStore { store, _ in
            for index in 0..<1000 { store.addText("entry \(index)", sourceBundleID: nil) }
            let pinned = item(store, "entry 0")
            store.togglePinned(pinned)

            for batch in 0..<3 {
                let paths = (0..<32).map { "/Users/me/batch-\(batch)-\($0).txt" }
                store.addFiles(paths, sourceBundleID: nil)
                expect(store.items.count == 1000, "each file batch keeps the window bounded")
                expect(
                    store.items.prefix(paths.count).compactMap(\.filePath) == paths.reversed(),
                    "the entire new batch stays in recency order")
                expect(
                    store.items.contains { $0.id == pinned.id && $0.isPinned },
                    "trimming preserves the oldest pin")
            }

            expect(
                store.items.last(where: { !$0.isPinned })?.text == "entry 97",
                "trimming removes the oldest unpinned rows")
            expect(
                store.search("entry 1", filter: .text).contains { $0.text == "entry 1" },
                "trimmed rows remain searchable on disk")
        }
    }

    /// The one that matters: a file we only referenced is never ours to delete.
    static func referencedFilesOutliveTheirRows() {
        withStore { store, dir in
            let outside = dir.appendingPathComponent("original.txt")
            try? Data("keep me".utf8).write(to: outside)
            store.addFiles([outside.path], sourceBundleID: nil)

            store.remove(store.items[0])
            expect(
                FileManager.default.fileExists(atPath: outside.path),
                "removing a row leaves the referenced file on disk")

            store.addFiles([outside.path], sourceBundleID: nil)
            store.maxAge = -1
            store.enforceLimits()
            expect(store.items.isEmpty, "a retention cut takes the row")
            expect(
                FileManager.default.fileExists(atPath: outside.path),
                "but never the referenced file")

            store.maxAge = 86_400
            store.addFiles([outside.path], sourceBundleID: nil)
            store.clearAll()
            expect(
                FileManager.default.fileExists(atPath: outside.path),
                "and Clear History leaves it too")
        }
    }

    /// A path is not prose: it must never be filed as a link, a colour or an address.
    static func filePathsAreNeverATextForm() {
        let item = ClipboardItem(filePath: "/Users/me/apple.com/#FF5733.txt", sourceBundleID: nil)
        expect(item.textForm == nil, "a file entry has no text form")
        expect(item.colorValue == nil, "and parses as no colour")
        expect(!ClipboardFilter.link.matches(item), "so Links Only never shows it")
        expect(!ClipboardFilter.text.matches(item), "nor does Text Only")
        expect(ClipboardFilter.file.matches(item), "only Files Only does")
    }

    /// The path lives in `text`, so the trigram index finds a file by name or by folder.
    static func fileEntriesAreFoundByNameAndFolder() {
        withStore { store, _ in
            store.addFiles(["/Users/me/Downloads/Quarterly Report.pdf"], sourceBundleID: nil)
            expect(store.search("report", filter: .all).count == 1, "FTS finds it by name")
            expect(store.search("downloads", filter: .all).count == 1, "and by folder")
            expect(store.search("re", filter: .all).count == 1, "the sub-trigram fallback too")
        }
    }

    static func fileKindClassification() {
        expect(ClipboardFileKind.of(path: "/a/b.mov") == .movie, "a .mov is a movie")
        expect(ClipboardFileKind.of(path: "/a/b.png") == .image, "a .png is an image")
        expect(ClipboardFileKind.of(path: "/a/b.pdf") == .pdf, "a .pdf is a PDF")
        expect(ClipboardFileKind.of(path: "/a/b.m4a") == .audio, "an .m4a is audio")
        expect(ClipboardFileKind.of(path: "/a/README") == .other, "a bare name is not a folder")
        expect(ClipboardFileKind.of(path: "/a/b", isDirectory: true) == .folder, "a folder is one")
    }

    /// `importKey` must key a file row off its path, or every file collides into one row.
    static func importedFilesArriveOncePerPath() async {
        await withAsyncStore { store, _ in
            let a = ClipboardItem(filePath: "/tmp/one.pdf", sourceBundleID: nil)
            let b = ClipboardItem(filePath: "/tmp/two.pdf", sourceBundleID: nil)
            expect(await store.importEntries([a, b]) == 2, "two distinct paths import as two rows")
            expect(await store.importEntries([a]) == 0, "and re-importing one adds nothing")
            expect(
                store.items.allSatisfy { $0.imagePath == nil },
                "an imported file row is never adopted into imagesDir")
        }
    }

    /// The default takes ↵ and Paste its chord; the Paste and Copy defaults keep their old pair.
    static func defaultActionChords() {
        let text = ClipboardItem(text: "hello", sourceBundleID: nil)
        let file = ClipboardItem(filePath: "/Users/me/report.pdf", sourceBundleID: nil)
        let image = ClipboardItem(imagePath: "/tmp/shot.png", sourceBundleID: nil)
        let expected: [ClipboardDefaultAction: [ClipboardDefaultAction]] = [
            .paste: [.paste, .copy, .pastePlainText],
            .copy: [.copy, .paste, .pastePlainText],
            .pastePlainText: [.pastePlainText, .copy, .paste]
        ]
        for (defaultAction, actions) in expected {
            for item in [text, file] {
                expect(
                    ClipboardChord.allCases.map { defaultAction.action(for: $0, on: item) } == actions,
                    "\(defaultAction) orders ↵, ⌘↵, ⌃⌘↵ as \(actions) on a \(item.kind) entry")
            }
            let imageActions = ClipboardChord.allCases.map { defaultAction.action(for: $0, on: image) }
            let paste: ClipboardDefaultAction = defaultAction == .copy ? .copy : .paste
            expect(imageActions.first == paste, "\(defaultAction) on an image never pastes plain")
            expect(imageActions.last == .some(nil), "and ⌃⌘↵ has nothing to run on it")
        }
    }

    static func plainTextSkipsTheFile() {
        expect(ClipboardItem(text: "hi", sourceBundleID: nil).plainText == "hi", "text is itself")
        expect(
            ClipboardItem(filePath: "/a/b.pdf", sourceBundleID: nil).plainText == "/a/b.pdf",
            "a file is its path")
        expect(
            ClipboardItem(imagePath: "/a/b.png", sourceBundleID: nil).plainText == nil,
            "an image has no plain text")
    }

    /// Copy Text is an image answer: a captured blob, or an image file — never text or a PDF.
    static func offersTextExtraction() {
        expect(
            ClipboardItem(imagePath: "/tmp/shot.png", sourceBundleID: nil).offersTextExtraction,
            "a captured image offers Copy Text")
        expect(
            !ClipboardItem(
                id: UUID(), kind: .image, text: nil, imagePath: nil, createdAt: Date(),
                sourceBundleID: nil
            ).offersTextExtraction,
            "an image entry without its blob does not")
        expect(
            !ClipboardItem(text: "hello", sourceBundleID: nil).offersTextExtraction,
            "a text entry does not")
        expect(
            ClipboardItem(filePath: "/Users/me/shot.png", sourceBundleID: nil)
                .offersTextExtraction,
            "an image file copied in Finder offers Copy Text")
        expect(
            !ClipboardItem(filePath: "/Users/me/notes.txt", sourceBundleID: nil)
                .offersTextExtraction,
            "a text file does not")
        expect(
            !ClipboardItem(filePath: "/Users/me/report.pdf", sourceBundleID: nil)
                .offersTextExtraction,
            "a PDF stays a background-indexing capability")
    }

    /// Copying what is already anywhere in the history moves that row up instead of repeating it.
    static func recopyingSurfacesTheExistingRow() {
        withStore { store, _ in
            store.addText("a", sourceBundleID: nil)
            store.addText("b", sourceBundleID: nil)
            store.addText("c", sourceBundleID: nil)
            let id = item(store, "a").id
            store.addText("a", sourceBundleID: nil)
            expect(texts(store) == ["a", "c", "b"], "the old row leads, nothing is added")
            expect(item(store, "a").id == id, "under its own id, so its derived text stays")
            store.addFiles(["/tmp/x.png"], sourceBundleID: nil)
            store.addText("b", sourceBundleID: nil)
            store.addFiles(["/tmp/x.png"], sourceBundleID: nil)
            expect(store.items.count == 4, "files dedupe by path too")
            expect(store.items.first?.filePath == "/tmp/x.png", "and lead once copied again")
            store.addText("/tmp/x.png", sourceBundleID: nil)
            expect(store.items.count == 5, "the same characters as text are a different entry")
        }
    }

    static func recopyingAPinOnlyBumpsIt() {
        withStore { store, _ in
            store.addText("keep", sourceBundleID: nil)
            store.addText("other", sourceBundleID: nil)
            store.togglePinned(item(store, "keep"))
            let before = item(store, "keep")
            store.addText("keep", sourceBundleID: nil)
            let after = item(store, "keep")
            expect(store.items.count == 2, "no duplicate of a pin")
            expect(after.pinnedAt == before.pinnedAt, "the pin and its place are kept")
            expect(after.createdAt > before.createdAt, "only its timestamp moves")
        }
    }

    static func dedupSurvivesAReopen() {
        withStore { store, dir in
            store.addText("persisted", sourceBundleID: nil)
            store.addText("later", sourceBundleID: nil)
            let reopened = ClipboardStore(directory: dir)
            reopened.load()
            reopened.addText("persisted", sourceBundleID: nil)
            expect(texts(reopened) == ["persisted", "later"], "the hash is stored with the row")
        }
    }

    /// Stored whole, but only the head is in the trigram index.
    static func longTextIsKeptButIndexedByItsHead() {
        withStore { store, _ in
            let head = ClipboardStore.indexedTextLength
            let text = "zqxhead" + String(repeating: "a", count: head) + "zqxtail"
            store.addText(text, sourceBundleID: nil)
            store.addText("filler", sourceBundleID: nil)
            store.load()
            expect(store.items.contains { $0.text == text }, "a long copy is stored whole")
            expect(store.search("zqxhead", filter: .all).count == 1, "found by its head")
            expect(store.search("zqxtail", filter: .all).isEmpty, "the tail stays out of the index")
            store.remove(store.items.first { $0.text == text }!)
            expect(integrityHolds(store.dbURL), "deleting it leaves the index consistent")
        }
    }

    /// A file from before the hash column and the prefix index opens in place, history intact.
    static func olderDatabasesMigrateInPlace() {
        let dir = scratchDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let long = String(repeating: "b", count: ClipboardStore.indexedTextLength + 10) + "tailword"
        let now = Date().timeIntervalSince1970
        var db: OpaquePointer?
        sqlite3_open(dir.appendingPathComponent("clipboard.sqlite3").path, &db)
        sqlite3_exec(
            db,
            """
            CREATE TABLE items(id TEXT NOT NULL UNIQUE, kind TEXT NOT NULL, text TEXT,
              image_path TEXT, created_at REAL NOT NULL, source_app TEXT, pinned_at REAL);
            CREATE VIRTUAL TABLE items_fts USING fts5(
              text, content='items', content_rowid='rowid', tokenize='trigram');
            CREATE TRIGGER items_ai AFTER INSERT ON items BEGIN
              INSERT INTO items_fts(rowid, text) VALUES(new.rowid, new.text);
            END;
            INSERT INTO items VALUES('\(UUID())', 'text', 'legacy row', NULL, \(now), NULL, NULL);
            INSERT INTO items VALUES('\(UUID())', 'text', '\(long)', NULL, \(now), NULL, NULL);
            """, nil, nil, nil)
        sqlite3_close(db)

        let store = ClipboardStore(directory: dir)
        store.load()
        expect(store.items.count == 2, "the old rows survive the migration")
        expect(store.search("legacy", filter: .all).count == 1, "and are still searchable")
        expect(store.search("tailword", filter: .all).isEmpty, "a long row is re-indexed by its head")
        store.addText("fresh", sourceBundleID: nil)
        store.addText("fresh again", sourceBundleID: nil)
        store.addText("fresh", sourceBundleID: nil)
        expect(store.items.count == 4, "new rows dedupe once the column exists")
        store.clearAll()
        expect(integrityHolds(store.dbURL), "clearing migrated rows leaves the index consistent")
    }

    static func diskUsageCountsTheDatabaseAndBlobs() {
        withStore { store, _ in
            let empty = ClipboardStore.diskUsage(databaseAt: store.dbURL, imagesIn: store.imagesDir)
            try? Data(count: 200_000).write(to: store.imagesDir.appendingPathComponent("blob.png"))
            let full = ClipboardStore.diskUsage(databaseAt: store.dbURL, imagesIn: store.imagesDir)
            expect(empty > 0, "the database counts")
            expect(full >= empty + 200_000, "and so does every blob")
        }
    }

    static func imagesDedupeByContent() async throws {
        let dir = scratchDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ClipboardStore(directory: dir)
        store.addImage(Data("same png".utf8), sourceBundleID: nil)
        try await settle { store.items.count == 1 }
        store.addText("between", sourceBundleID: nil)
        store.addImage(Data("same png".utf8), sourceBundleID: nil)
        try await settle { store.items.first?.kind == .image }
        let blobs = (try? FileManager.default.contentsOfDirectory(atPath: store.imagesDir.path)) ?? []
        expect(store.items.count == 2, "the same PNG makes one row")
        expect(store.items.first?.kind == .image, "which moves to the top")
        expect(blobs.count == 1, "and keeps one blob")
    }

    /// A clear or a refusal during the write must not resurrect the image or strand its file.
    static func staleImagesLeaveNoTrace() async throws {
        let dir = scratchDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ClipboardStore(directory: dir)
        store.addImage(Data("cleared".utf8), sourceBundleID: nil)
        store.clearAll()
        store.addImage(Data("refused".utf8), sourceBundleID: nil) { false }
        try await Task.sleep(for: .milliseconds(300))
        let blobs = (try? FileManager.default.contentsOfDirectory(atPath: store.imagesDir.path)) ?? []
        expect(store.items.isEmpty, "neither stale image is inserted")
        expect(blobs.isEmpty, "and neither leaves a blob behind")
    }

    static let rtf = Data(#"{\rtf1\ansi{\fonttbl\f0 Helvetica;}\f0\b hello\b0 world}"#.utf8)
    static let otherRTF = Data(#"{\rtf1\ansi{\fonttbl\f0 Times;}\f0\i hello\i0 world}"#.utf8)

    /// RTF rides beside the text as a file under `imagesDir`, and search still reads the text.
    static func richTextIsAnOwnedSidecar() async throws {
        let dir = scratchDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ClipboardStore(directory: dir)
        store.addText("hello world", richText: rtf, sourceBundleID: nil)
        expect(store.items.count == 1 && store.items[0].kind == .text, "the row is text at once")
        try await settle { store.items.first?.hasRichText == true }
        let path = store.items.first?.richTextPath ?? ""
        expect(path.hasPrefix(store.imagesDir.path + "/"), "the sidecar lives under imagesDir")
        expect(FileManager.default.contents(atPath: path) == rtf, "and holds the copied RTF")
        expect(store.search("hello world", filter: .all).count == 1, "FTS still finds the text")
        expect(store.richTextURL(for: store.items[0])?.path == path, "the store resolves the sidecar")

        let reopened = ClipboardStore(directory: dir)
        reopened.load()
        expect(reopened.items.first?.richTextPath == path, "the sidecar survives a relaunch")
        reopened.remove(reopened.items[0])
        expect(!FileManager.default.fileExists(atPath: path), "deleting the entry deletes it")
        expect(rtfFiles(reopened).isEmpty, "and leaves no orphan")
    }

    /// Clear History and a retention cut take the sidecar with the row; a pin keeps its own.
    static func richTextLeavesWithItsRow() async throws {
        let dir = scratchDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ClipboardStore(directory: dir)
        store.addText("pinned", richText: rtf, sourceBundleID: nil)
        store.addText("cleared", richText: otherRTF, sourceBundleID: nil)
        try await settle { store.items.allSatisfy(\.hasRichText) }
        store.togglePinned(item(store, "pinned"))
        let pinnedPath = item(store, "pinned").richTextPath ?? ""
        store.clearAll()
        try await settle { rtfFiles(store).count == 1 }
        expect(rtfFiles(store).count == 1, "clearing deletes the unpinned sidecar")
        expect(FileManager.default.fileExists(atPath: pinnedPath), "and keeps the pin's")

        store.addText("expired", richText: otherRTF, sourceBundleID: nil)
        try await settle { item(store, "expired").hasRichText }
        // A negative age puts the cutoff in the future, so every unpinned row is past it.
        store.maxAge = -60
        store.enforceLimits()
        try await settle { rtfFiles(store).count == 1 }
        expect(texts(store) == ["pinned"], "retention takes the unpinned row")
        expect(rtfFiles(store).count == 1, "and its sidecar with it")
    }

    /// The sidecar still holds the old wording, so an edit must not paste it back.
    static func editingDropsTheRichText() async throws {
        let dir = scratchDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ClipboardStore(directory: dir)
        store.addText("draft", richText: rtf, sourceBundleID: nil)
        try await settle { item(store, "draft").hasRichText }
        let sidecar = item(store, "draft").richTextPath ?? ""
        let edited = try store.updateText("final", of: item(store, "draft"))
        expect(edited?.hasRichText == false, "the edited entry is plain text")
        expect(!item(store, "final").hasRichText, "and so is the row in memory")
        expect(!FileManager.default.fileExists(atPath: sidecar), "the stale sidecar is deleted")
        store.addText("draft", sourceBundleID: nil)
        expect(texts(store) == ["draft", "final"], "the old text no longer dedupes onto the edit")
    }

    /// A repeat keeps its row, and its sidecar always follows the newest copy.
    static func richTextFollowsTheNewestCopy() async throws {
        let dir = scratchDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ClipboardStore(directory: dir)
        store.addText("doc", sourceBundleID: nil)
        store.addText("other", sourceBundleID: nil)
        store.addText("doc", richText: rtf, sourceBundleID: nil)
        try await settle { item(store, "doc").hasRichText }
        expect(texts(store) == ["doc", "other"], "a rich repeat surfaces the plain row")
        expect(item(store, "doc").hasRichText, "and gives it the RTF")

        store.addText("doc", richText: rtf, sourceBundleID: nil)
        try await Task.sleep(for: .milliseconds(100))
        expect(rtfFiles(store).count == 1, "identical RTF writes no second file")

        store.addText("doc", richText: otherRTF, sourceBundleID: nil)
        try await settle {
            item(store, "doc").richTextPath.flatMap(FileManager.default.contents(atPath:)) == otherRTF
        }
        expect(rtfFiles(store).count == 1, "different RTF replaces the old file")

        store.addText("other", sourceBundleID: nil)
        store.addText("doc", sourceBundleID: nil)
        expect(texts(store) == ["doc", "other"], "a plain repeat surfaces the rich row")
        expect(!item(store, "doc").hasRichText, "and drops the RTF it no longer has")
        expect(rtfFiles(store).isEmpty, "deleting the sidecar file")
    }

    /// A refused, cleared or deleted capture keeps no RTF; the text itself still lands.
    static func staleRichTextLeavesNoTrace() async throws {
        let dir = scratchDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ClipboardStore(directory: dir)
        store.addText("refused", richText: rtf, sourceBundleID: nil) { false }
        expect(texts(store) == ["refused"], "a refused RTF still records its text")
        store.addText("cleared", richText: rtf, sourceBundleID: nil)
        store.clearAll()
        store.addText("deleted", richText: otherRTF, sourceBundleID: nil)
        store.remove(item(store, "deleted"))
        store.addText("superseded", richText: rtf, sourceBundleID: nil)
        store.addText("superseded", sourceBundleID: nil)
        try await Task.sleep(for: .milliseconds(300))
        expect(texts(store) == ["superseded"], "only the live row remains")
        expect(!item(store, "superseded").hasRichText, "a later plain copy outranks a pending RTF")
        expect(rtfFiles(store).isEmpty, "and no stale write strands a file")
    }

    /// The previous batch's file has `content_hash` but no sidecar column; it opens in place.
    static func databasesWithoutTheSidecarColumnMigrate() async throws {
        let dir = scratchDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = Date().timeIntervalSince1970
        var db: OpaquePointer?
        sqlite3_open(dir.appendingPathComponent("clipboard.sqlite3").path, &db)
        sqlite3_exec(
            db,
            """
            CREATE TABLE items(id TEXT NOT NULL UNIQUE, kind TEXT NOT NULL, text TEXT,
              image_path TEXT, created_at REAL NOT NULL, source_app TEXT, pinned_at REAL,
              content_hash TEXT);
            INSERT INTO items VALUES('\(UUID())', 'text', 'kept row', NULL, \(now), NULL, NULL, NULL);
            """, nil, nil, nil)
        sqlite3_close(db)

        let store = ClipboardStore(directory: dir)
        store.load()
        expect(texts(store) == ["kept row"], "the old row survives")
        expect(!item(store, "kept row").hasRichText, "with no sidecar")
        store.addText("new rich", richText: rtf, sourceBundleID: nil)
        try await settle { item(store, "new rich").hasRichText }
        expect(item(store, "new rich").hasRichText, "and the new column takes a sidecar")
    }

    static func rtfFiles(_ store: ClipboardStore) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: store.imagesDir.path)) ?? [])
            .filter { $0.hasSuffix(".rtf") }
    }

    // MARK: - Harness

    static func settle(_ done: () -> Bool) async throws {
        for _ in 0..<200 where !done() { try await Task.sleep(for: .milliseconds(10)) }
    }

    static func integrityHolds(_ url: URL) -> Bool {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open(url.path, &db) == SQLITE_OK else { return false }
        let check = "INSERT INTO items_fts(items_fts, rank) VALUES('integrity-check', 1)"
        return sqlite3_exec(db, check, nil, nil, nil) == SQLITE_OK
    }

    /// Runs `body` against a store rooted in a fresh temp directory, torn down afterwards.
    static func withStore(_ body: (ClipboardStore, URL) throws -> Void) rethrows {
        let dir = scratchDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try body(ClipboardStore(directory: dir), dir)
    }

    static func withAsyncStore(_ body: (ClipboardStore, URL) async throws -> Void) async rethrows {
        let dir = scratchDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await body(ClipboardStore(directory: dir), dir)
    }

    static func scratchDirectory() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "tinycast-clipboard-test-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func form(_ text: String) -> ClipboardItem.TextForm? {
        ClipboardItem(text: text, sourceBundleID: nil).textForm
    }

    static func entry(_ text: String, at date: Date) -> ClipboardItem {
        ClipboardItem(
            id: UUID(), kind: .text, text: text, imagePath: nil, createdAt: date,
            sourceBundleID: nil)
    }

    static func texts(_ store: ClipboardStore, filter: ClipboardFilter = .all) -> [String] {
        store.search("", filter: filter).compactMap(\.text)
    }

    static func item(_ store: ClipboardStore, _ text: String) -> ClipboardItem {
        guard let match = store.items.first(where: { $0.text == text }) else {
            fail("no entry named \(text)")
            return entry(text, at: .distantPast)
        }
        return match
    }

    static func expect(_ condition: Bool, _ label: String, sourceLocation: SourceLocation = #_sourceLocation) {
        if !condition { Issue.record(Comment(rawValue: label), sourceLocation: sourceLocation) }
    }

    static func fail(_ label: String, sourceLocation: SourceLocation = #_sourceLocation) {
        Issue.record(Comment(rawValue: label), sourceLocation: sourceLocation)
    }
}
