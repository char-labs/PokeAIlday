import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class OneRoomResources: NSObject {}

/// The Lounge as one room (docs/specs/2026-12-01-lounge-one-room.md): counters, guests and the first note.
@MainActor
struct LoungeOneRoomTests {
    private let bundle = Bundle(for: OneRoomResources.self)

    private func layout() throws -> LoungeLayout { try #require(LoungeLayout.load(bundle: bundle)) }

    private func auditDirectory() throws -> URL {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Steps from the mat to each counter's stand, as the converter records them (scripts/convert-hgss-lounge-scenes.py).
    @Test func everyCounterIsReachableFromTheEntranceInItsStepCount() throws {
        let layout = try layout()
        let steps: [(LoungeService, Int)] = [(.heal, 5), (.pc, 7), (.trade, 13), (.battle, 9), (.tv, 19),
                                             (.exchange(.items), 17), (.exchange(.technicalMachines), 15), (.shop, 3), (.drinks, 8)]
        for (service, count) in steps {
            let spot = try #require(LoungeSpot.all.first { $0.service == service })
            let route = LoungeWalker.route(from: LoungePlace.entrance.tile, to: spot.stand, floor: .first, layout: layout)
            #expect(route?.count == count, "\(service)")
        }
    }

    /// Every plaza tile the escort walks, in and out, taken from the walk itself rather than listed.
    private func escortTiles(_ service: LoungeService) throws -> Set<LoungeTile> {
        let spot = try #require(LoungeSpot.all.first { $0.service == service })
        var walker = LoungeWalker(place: .init(floor: .first, tile: spot.stand, facing: spot.facing), guides: [])
        var tiles: Set<LoungeTile> = [spot.stand]
        walker.startEscort(spot)
        for _ in 0..<1_000 where walker.escort?.stage != .inside {
            _ = walker.advance(layout: LoungeLayout(floors: [:]))
            tiles.insert(walker.place.tile)
        }
        walker.comeOut()
        for _ in 0..<1_000 where walker.escort != nil {
            _ = walker.advance(layout: LoungeLayout(floors: [:]))
            tiles.insert(walker.place.tile)
        }
        return tiles
    }

    @Test func guestRangesAvoidCountersStandsAndTheEscortPath() throws {
        let layout = try layout()
        let path = try escortTiles(.trade).union(try escortTiles(.battle))
        #expect(path.isSuperset(of: [.init(x: 7, z: 6), .init(x: 8, z: 6), .init(x: 8, z: 2), .init(x: 11, z: 6), .init(x: 12, z: 2)]))
        let kept = Set(LoungeSpot.all.map(\.stand)).union([LoungePlace.entrance.tile]).union(path)
            .union(LoungeWanderer.residents.map(\.home))
        var ranges: [Set<LoungeTile>] = []
        for slot in LoungeWanderer.slots {
            let range = Set((-1...1).flatMap { dx in (-1...1).map { dz in LoungeTile(x: slot.x + dx, z: slot.z + dz) } })
            #expect(layout.isFloor(.first, slot), "\(slot)")
            #expect(range.isDisjoint(with: kept), "\(slot)")
            #expect(ranges.allSatisfy { $0.isDisjoint(with: range) }, "\(slot)")
            ranges.append(range)
        }
        // The seated guest's chair is open floor clear of the walkers, the stands and the escort path (spec D13).
        let seat = LoungeWanderer.seat
        #expect(layout.isFloor(.first, seat) && !kept.contains(seat) && ranges.allSatisfy { !$0.contains(seat) })
        // The gentleman's range borders the PC and vending stands, which he never steps on (spec D14), but no guest's.
        let gentleman = Set((-1...1).flatMap { dx in (-1...1).map { dz in LoungeTile(x: 17 + dx, z: 7 + dz) } })
        #expect(ranges.allSatisfy { $0.isDisjoint(with: gentleman) } && gentleman.isDisjoint(with: path.union([LoungePlace.entrance.tile])))
    }

    @Test func eachVisitBringsTheNextFiveGuests() {
        let all = LoungeGuide.guests
        #expect(all.count == 11)
        #expect(LoungeWanderer.visitors(round: 0).map(\.guide) == Array(all[0...4]))
        #expect(LoungeWanderer.visitors(round: 2).map(\.guide) == [all[10], all[0], all[1], all[2], all[3]])
        #expect(LoungeWanderer.visitors(round: 1).map(\.home) == LoungeWanderer.slots + [LoungeWanderer.seat])
        // The corner's two residents come every visit, after the guests (spec D9), then the pet menu girl.
        #expect(LoungeWalker.entry(round: 1, johto: false).guides.map(\.guide) == Array(all[5...9]) + [.tvWatcher, .pcHelper, .petMenuHelper])
        // Johto stage 6: the egg keeper stands by the entrance path last.
        #expect(LoungeWalker.entry(round: 1, johto: true).guides.map(\.guide).last == .eggKeeper)
    }

    /// Spec 2026-12-17-pet-menu-discoverability: the pet menu girl sits on a front-row seat no walker reaches, a random
    /// one each visit, facing up and staying there, and turns to whoever talks to her.
    @Test func thePetMenuGirlSitsOnAFreeSeatEachVisit() throws {
        let layout = try layout()
        var ranges = Set<LoungeTile>()
        for slot in LoungeWanderer.slots {
            for dx in -1...1 { for dz in -1...1 { ranges.insert(LoungeTile(x: slot.x + dx, z: slot.z + dz)) } }
        }
        for seat in LoungeWanderer.helperSeats {
            #expect(layout.isFloor(.first, seat) && seat.z == 11 && !ranges.contains(seat) && seat != LoungeWanderer.seat, "\(seat)")
        }
        var seats = Set<LoungeTile>()
        for _ in 0..<60 {
            let girl = try #require(LoungeWalker.entry(round: 0).guides.first { $0.guide == .petMenuHelper })
            #expect(LoungeWanderer.helperSeats.contains(girl.home) && girl.facing == .up && girl.sheet == "lounge-actor-gsbabygirl1")
            seats.insert(girl.home)
        }
        #expect(seats.count > 1) // 60 visits all on one of three seats: about 1 in 10^28.
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 10, z: 10), facing: .down),
                                  guides: [LoungeWanderer.petMenuHelper(seat: .init(x: 10, z: 11))])
        for _ in 0..<2_000 { _ = walker.advance(layout: layout) }
        #expect(walker.guides[0].tile == .init(x: 10, z: 11) && walker.guides[0].facing == .up)
        // Talked to from beside, she turns to the player.
        walker.place = .init(floor: .first, tile: .init(x: 11, z: 11), facing: .left)
        let spot = try #require(walker.facingSpot)
        #expect(spot.service == .guide(.petMenuHelper))
        walker.turnGuide(toward: spot)
        #expect(walker.guides[0].facing == .right)
        #expect(LoungeGuide.petMenuHelper.pages.first == L10n.t("바탕화면에 있는 펫을\n우클릭해 본 적 있어?"))
    }

    /// Spec D13: the fifth guest sits on the front row facing up, never walks or turns about, and faces whoever talks.
    @Test func theSeatedGuestFacesUpAndTurnsToThePlayer() throws {
        let layout = try layout()
        var walker = LoungeWalker.entry(round: 0)
        let seated = try #require(walker.guides.first { $0.home == LoungeWanderer.seat })
        #expect(seated.guide == LoungeGuide.guests[4] && seated.facing == .up)
        for _ in 0..<2_000 { _ = walker.advance(layout: layout) }
        #expect(walker.guides.first { $0.guide == seated.guide } == seated)
        // Talked to from the tile above, the guest turns up to the player; from beside, sideways.
        for (tile, facing, turned) in [(LoungeTile(x: 9, z: 10), LoungeFacing.down, LoungeFacing.up),
                                       (.init(x: 10, z: 11), .left, .right), (.init(x: 8, z: 11), .right, .left)] {
            walker.place = .init(floor: .first, tile: tile, facing: facing)
            let spot = try #require(walker.facingSpot)
            #expect(spot.service == .guide(seated.guide))
            walker.turnGuide(toward: spot)
            #expect(walker.guides.first { $0.guide == seated.guide }?.facing == turned)
        }
    }

    /// The two who come every visit: the boy watches the TV from before its left tile and never walks or turns about
    /// (spec D9); the gentleman walks about before the PC on the heal counter's end and the vending machines, never on
    /// their stands (spec D14). Each turns to the player who talks to them.
    @Test func theCornerResidentsStayPutAndTurnToThePlayer() throws {
        let layout = try layout()
        var walker = LoungeWalker.entry(round: 0)
        let residents = walker.guides.filter { [.tvWatcher, .pcHelper].contains($0.guide) }
        #expect(residents.map(\.tile) == [.init(x: 2, z: 4), .init(x: 17, z: 7)])
        #expect(residents.map(\.facing) == [.up, .down])
        #expect(residents.map(\.sheet) == ["lounge-actor-gsbabyboy1", "lounge-actor-gsgentleman"])
        for resident in residents { #expect(layout.isFloor(.first, resident.tile) && resident.guide.pages.count == 2) }
        let stands = Set(LoungeSpot.all.map(\.stand))
        var visited = Set<LoungeTile>()
        for _ in 0..<6_000 {
            _ = walker.advance(layout: layout)
            let gentleman = try #require(walker.guides.first { $0.guide == .pcHelper })
            #expect(!stands.contains(gentleman.tile), "\(gentleman.tile)")
            visited.insert(gentleman.tile)
        }
        #expect(visited.count > 1 && visited.allSatisfy { abs($0.x - 17) <= 1 && abs($0.z - 7) <= 1 })
        #expect(walker.guides.first { $0.guide == .tvWatcher } == residents[0])
        // Talked to from his right, the TV's stand (below him the Frontier counter turns to the wall), the boy turns
        // from the TV (spec D15).
        walker.place = .init(floor: .first, tile: .init(x: 3, z: 4), facing: .left)
        let spot = try #require(walker.facingSpot)
        #expect(spot.service == .guide(.tvWatcher))
        walker.turnGuide(toward: spot)
        #expect(walker.guides.first { $0.guide == .tvWatcher }?.facing == .right)
    }

    /// Only this visit's guests are drawn: the other guides' cards stayed at the floor's origin, a white card
    /// outside the room's north-west corner (seen from the Frontier counter).
    @Test func onlyTheVisitingGuestsAreDrawn() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 3, z: 6), facing: .left), guides: [])
        let image = try #require(renderer.render(walker, sheet: "lounge-actor-hero"))
        let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let pixels = PixelMeasure(cg)
        let scale = pixels.width / 256
        // The black outside, north-west of the room's walls.
        let lit = pixels.rows(inColumns: 0..<60 * scale) { $0.brightnessComponent > 0.2 }.filter { $0 < 30 * scale }
        #expect(lit.isEmpty)
    }

    /// The seated guest (spec D13) turned up to a player talking from the tile above.
    private func talkedToTheSeatedGuest() -> LoungeWalker {
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 9, z: 10), facing: .down))
        if let spot = walker.facingSpot { walker.turnGuide(toward: spot) }
        return walker
    }

    /// A walker at `tile` mid-escort at the battle counter, with its gate and door at these frames.
    private func escorted(_ tile: LoungeTile, facing: LoungeFacing = .up, gate: Int = 0, door: Int = 0, hidden: Bool = false) -> LoungeWalker {
        var walker = LoungeWalker(place: .init(floor: .first, tile: tile, facing: facing), guides: [])
        walker.escort = LoungeEscort(service: .battle, column: 12, script: LoungeEscort.goingIn, gateFrame: gate, doorFrame: door,
                                     isHidden: hidden)
        return walker
    }

    /// Where two renders differ, in DS pixels (256 × 192, the camera centred on the player): how many pixels, and the
    /// share of them inside `area`, so a test can check the change is the door's and not something elsewhere in the
    /// frame (a stray edge pixel or two differs between any two renders).
    private func changed(_ a: LoungeWalker, _ b: LoungeWalker, _ renderer: HGSSLoungeRenderer, in area: CGRect) throws -> (count: Int, inside: Double) {
        let one = PixelMeasure(try #require(renderer.render(a, sheet: "lounge-actor-hero")?.cgImage(forProposedRect: nil, context: nil, hints: nil)))
        let two = PixelMeasure(try #require(renderer.render(b, sheet: "lounge-actor-hero")?.cgImage(forProposedRect: nil, context: nil, hints: nil)))
        let scale = CGFloat(one.width) / 256
        let points = (0..<one.height).flatMap { y in
            (0..<one.width).filter { x in one.color(x: x, y: y) != two.color(x: x, y: y) }.map { CGPoint(x: CGFloat($0) / scale, y: CGFloat(y) / scale) }
        }
        guard !points.isEmpty else { return (0, 0) }
        return (Int(CGFloat(points.count) / (scale * scale)), Double(points.filter(area.contains).count) / Double(points.count))
    }

    /// The back door slides open (p_door_op): the open door shows the dark doorway where the closed one was, in the
    /// door's own column (the player's, at the screen's centre, x 128) above the player.
    @Test func theOpenBattleDoorShowsTheDoorway() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let tile = LoungeTile(x: 12, z: 3)
        let (count, inside) = try changed(escorted(tile, door: 0), escorted(tile, door: 9), renderer,
                                          in: CGRect(x: 112, y: 50, width: 32, height: 40))
        #expect(count > 150 && inside > 0.9, "\(count) \(inside)")
    }

    /// The counter gate turns 90° (c_pc04_op), leaving the gap in the counter. Seen from the plaza (10, 8), two tiles
    /// left of the gate's column and three below its row: from the stand below it the player's card covers the gate.
    @Test func theOpenGateLeavesTheCounterGap() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let tile = LoungeTile(x: 10, z: 8)
        let (count, inside) = try changed(escorted(tile, gate: 0), escorted(tile, gate: 9), renderer,
                                          in: CGRect(x: 140, y: 30, width: 36, height: 40))
        #expect(count > 100 && inside > 0.9, "\(count) \(inside)")
    }

    /// Behind the door the player is hidden: only the player's card, at the screen's centre, differs.
    @Test func aHiddenPlayerIsNotDrawn() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let tile = LoungeTile(x: 10, z: 8)
        let (count, inside) = try changed(escorted(tile, hidden: false), escorted(tile, hidden: true), renderer,
                                          in: CGRect(x: 112, y: 60, width: 32, height: 50))
        #expect(count > 100 && inside > 0.9, "\(count) \(inside)")
    }

    /// The room and the escort, for review against the spec's mock-up v5 (docs/generated/hgss-audit/lounge-one-room-*).
    @Test func oneRoomRendersForReview() throws {
        let renderer = try #require(HGSSLoungeRenderer(bundle: bundle))
        let stills: [(String, LoungeWalker)] = [
            ("entrance", LoungeWalker(place: .entrance, guides: [])),
            ("plaza", LoungeWalker(place: .init(floor: .first, tile: .init(x: 10, z: 8), facing: .up))),
            ("frontier", LoungeWalker(place: .init(floor: .first, tile: .init(x: 3, z: 7), facing: .left), guides: [])),
            ("mart", LoungeWalker(place: .init(floor: .first, tile: .init(x: 16, z: 9), facing: .right), guides: [])),
            ("corner", LoungeWalker(place: .init(floor: .first, tile: .init(x: 3, z: 5), facing: .up), guides: LoungeWanderer.residents)),
            ("corner-from-plaza", LoungeWalker(place: .init(floor: .first, tile: .init(x: 7, z: 8), facing: .left),
                                               guides: LoungeWanderer.residents)),
            ("seated", LoungeWalker(place: .init(floor: .first, tile: .init(x: 9, z: 9), facing: .down))),
            ("seated-talked", talkedToTheSeatedGuest()),
            ("escort-1-gate-open", escorted(.init(x: 12, z: 6), gate: 9)),
            ("escort-2-through-gate", escorted(.init(x: 12, z: 5), gate: 9)),
            ("escort-3-gate-closed", escorted(.init(x: 12, z: 4))),
            ("escort-4-door-open", escorted(.init(x: 12, z: 3), door: 9)),
            ("escort-5-in-doorway", escorted(.init(x: 12, z: 2), door: 9)),
            ("escort-6-hidden", escorted(.init(x: 12, z: 2), door: 9, hidden: true)),
            ("escort-7-door-closed", escorted(.init(x: 12, z: 2), hidden: true)),
        ]
        for (name, walker) in stills {
            let image = try #require(renderer.render(walker, sheet: "lounge-actor-hero"))
            let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            try #require(rep.representation(using: .png, properties: [:]))
                .write(to: try auditDirectory().appendingPathComponent("lounge-one-room-\(name).png"))
        }
    }

    /// Spec 2026-12-06-lounge-intro-and-counter-mats item 4: the doormat, turned lengthwise (16 wide, 28 deep), lies
    /// under each side-wall clerk's stand tile, and the entrance mat stays crosswise.
    @Test func theSideWallClerksHaveATurnedMatBeforeThem() throws {
        let scene = try #require(HGSSLoungeFloorMesh.load("1F", bundle: bundle))
        let mat = try #require(scene.materials.firstIndex { $0.texture?.contains("d_mat01") == true })
        let footprints = scene.meshes.filter { $0.material == mat }.map { mesh in
            let xs = stride(from: 0, to: mesh.positions.count, by: 3).map { mesh.positions[$0] }
            let zs = stride(from: 2, to: mesh.positions.count, by: 3).map { mesh.positions[$0] }
            return (x: Int(xs.max()! + xs.min()!) / 32, z: Int(zs.max()! + zs.min()!) / 32,
                    width: xs.max()! - xs.min()!, depth: zs.max()! - zs.min()!)
        }
        let turned = footprints.filter { $0.width == 16 && $0.depth == 28 }.map { [$0.x, $0.z] }
        #expect(Set(turned) == [[3, 6], [3, 8], [16, 9]])
        #expect(footprints.filter { $0.width == 28 && $0.depth == 16 }.count == 1)
    }

    @Test func theLayoutHasOneFloorAndNoStairs() throws {
        let layout = try layout()
        #expect(Array(layout.floors.keys) == ["1F"])
        #expect(layout.floors["1F"]?.rows.allSatisfy { !$0.contains("S") } == true)
    }

    /// The first note's window is the shared HGSSDialogueWindow: a one-line page starts where a two-line page does
    /// (top left of the text area) and leaves the second line empty (docs/design/design-system.md#대화창을-추가할-때).
    @Test func aOneLineNoteStartsOnTheTwoLineNotesFirstLine() throws {
        let first = String(LoungeIntro.pages[0].split(separator: "\n")[0])
        let ink = { (text: String) throws -> [Int] in
            let pixels = PixelMeasure(try #require(ImageRenderer(content: HGSSDialogueWindow(text: text)).cgImage))
            // Inside the frame's side edges: the text area starts 32 pt in (tile x 2) on the 512 pt canvas.
            let scale = pixels.width / 512
            return pixels.rows(inColumns: 32 * scale..<480 * scale) { $0.redComponent < 0.5 && $0.greenComponent < 0.5 && $0.blueComponent < 0.5 }
        }
        let one = try ink(first), two = try ink(LoungeIntro.pages[0])
        // The frame's dark edge is in both; the letters are the dark rows inside it.
        let edge = Set(try ink(""))
        let oneText = one.filter { !edge.contains($0) }, twoText = two.filter { !edge.contains($0) }
        #expect(!oneText.isEmpty && oneText.first == twoText.first)
        #expect(try #require(twoText.last) > (try #require(oneText.last)) + 16)
    }

    /// The walker lives in @State, as in PetView, so its changes re-render the view and drive the frame task.
    /// Spec 2026-12-17-pet-menu-discoverability: the pet menu girl on her seat beside the seated guest, the player above.
    @Test func thePetMenuGirlRendersOnHerSeat() async throws {
        var walker = LoungeWalker(place: .init(floor: .first, tile: .init(x: 10, z: 10), facing: .down),
            guides: LoungeWanderer.visitors(round: 0) + [LoungeWanderer.petMenuHelper(seat: .init(x: 10, z: 11))])
        walker = still(walker)
        let window = host(Host(walker: walker))
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(300))
        _ = try snapshot(window, "lounge-pet-menu-girl.png")
    }

    private struct Host: View {
        @State var walker: LoungeWalker
        /// Recorded here as PetView's `@AppStorage` does, so the note owes nothing once shown.
        @State var introPending = false
        var onIntroShown: () -> Void = {}
        var onFacility: (LoungeService) -> Void = { _ in }
        var body: some View {
            HGSSLoungeView(walker: $walker, playerSheet: "lounge-actor-hero", playerName: "골드", healProgress: { 1 },
                onHeal: { .notReady }, money: { 0 }, onVend: { _ in .notSaved }, onUse: { _ in }, onLeave: {},
                introPending: introPending, onIntroShown: { introPending = false; onIntroShown() }, onFacility: onFacility)
        }
    }

    private func host(_ view: Host) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: HGSS.Metrics.canvas), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.environment(\.hgssAssetBundle, bundle))
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    private func still(_ walker: LoungeWalker) -> LoungeWalker {
        var walker = walker
        for index in walker.guides.indices { walker.guides[index].wait = .max }
        return walker
    }

    private func snapshot(_ window: NSWindow, _ file: String) throws -> NSBitmapImageRep {
        let content = try #require(window.contentView)
        content.layoutSubtreeIfNeeded()
        let rep = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: rep)
        try #require(rep.representation(using: .png, properties: [:])).write(to: try auditDirectory().appendingPathComponent(file))
        return rep
    }

    /// Spec 2026-12-06-lounge-intro-and-counter-mats items 1–3: the note says where the Mart, the BP exchange and the PC
    /// are and that the guests have tips, and a Mac that saw the older note sees it once more.
    @Test func theFirstVisitNoteNamesThePlacesAndTheGuests() {
        L10n.with(.korean) {
            #expect(LoungeIntro.pages.count == 5)
            #expect(LoungeIntro.pages[1] == "오른쪽은 상점, 왼쪽은 BP 교환소예요.\nPC는 회복 카운터 옆에 있어요.")
            #expect(LoungeIntro.pages[2] == "라운지 사람들에게 말을 걸면\n꿀팁이나 조언을 들을 수 있어요.")
        }
        L10n.with(.english) {
            #expect(LoungeIntro.pages.allSatisfy { !$0.contains(where: { $0.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) } }) })
            #expect(LoungeIntro.pages.allSatisfy { $0.split(separator: "\n").count <= 2 })
        }
        #expect(LoungeIntro.seenKey == "lounge-intro-seen-v3")
    }

    @Test func theFirstVisitNoteShowsOnceTheEntryHasFadedIn() async throws {
        final class Box { var shown = 0 }
        let box = Box()
        let window = host(Host(walker: still(.entry(round: 0)), introPending: true, onIntroShown: { box.shown += 1 }))
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(30))
        #expect(box.shown == 0) // Still fading in.
        try await Task.sleep(for: .milliseconds(500))
        #expect(box.shown == 1)
        for page in 1...LoungeIntro.pages.count {
            _ = try snapshot(window, "lounge-intro-\(page).png")
            let enter = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 36))
            #expect(GameKeyboardRouter.shared.route(enter, in: window))
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(box.shown == 1)
    }

    /// Spec 2026-12-11-lounge-usage-analytics: Enter at the heal counter reports it once, before its conversation;
    /// Enter through that conversation reports nothing more.
    @Test func talkingToAFacilityReportsItOnce() async throws {
        final class Box { var used: [String] = [] }
        let box = Box()
        let spot = try #require(LoungeSpot.all.first { $0.service == .heal })
        var walker = LoungeWalker(place: .init(floor: spot.floor, tile: spot.stand, facing: spot.facing))
        walker.guides = []
        let window = host(Host(walker: walker, onFacility: { box.used.append($0.analyticsName) }))
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(100))
        for _ in 0..<2 {
            let enter = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 36))
            #expect(GameKeyboardRouter.shared.route(enter, in: window))
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(box.used == ["heal"])
    }
}
