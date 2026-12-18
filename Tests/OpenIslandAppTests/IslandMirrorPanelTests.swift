import AppKit
import SwiftUI
import Testing
@testable import OpenIslandApp
import OpenIslandCore

@MainActor
struct IslandMirrorPanelTests {
    private static let notched = IslandMirrorScreen(
        screenID: "notched",
        frame: CGRect(x: 120, y: 80, width: 1512, height: 982),
        hasNotch: true,
        notchSize: CGSize(width: 184, height: 32),
        closedHeight: 32
    )
    private static let external = IslandMirrorScreen(
        screenID: "external",
        frame: CGRect(x: 1632, y: -200, width: 1920, height: 1080),
        hasNotch: false,
        notchSize: CGSize(width: 190, height: 38),
        closedHeight: 24
    )
    private static let narrow = IslandMirrorScreen(
        screenID: "narrow",
        frame: CGRect(x: 40, y: 60, width: 600, height: 400),
        hasNotch: false,
        notchSize: CGSize(width: 190, height: 38),
        closedHeight: 24
    )

    // MARK: Window frame

    @Test
    func notchedWindowIsCenteredAndTopAnchored() {
        let screen = Self.notched
        let frame = IslandMirrorPanelController.windowFrame(for: screen)
        #expect(frame.width == 760)
        #expect(frame.height == 56)
        #expect(frame.midX == screen.frame.midX)
        #expect(frame.maxY == screen.frame.maxY)
        #expect(screen.frame.contains(frame))
    }

    @Test
    func externalWindowIsCenteredAndTopAnchored() {
        let screen = Self.external
        let frame = IslandMirrorPanelController.windowFrame(for: screen)
        #expect(frame.width == 760)
        #expect(frame.height == 48)
        #expect(frame.midX == screen.frame.midX)
        #expect(frame.maxY == screen.frame.maxY)
        #expect(screen.frame.contains(frame))
    }

    @Test
    func aNarrowScreenGetsAWindowAsWideAsItself() {
        let screen = Self.narrow
        let frame = IslandMirrorPanelController.windowFrame(for: screen)
        #expect(frame.width == screen.frame.width)
        #expect(frame.minX == screen.frame.minX)
        #expect(screen.frame.contains(frame))
    }

    // MARK: Hit rect

    @Test
    func screenIDFindsThePillAndNothingBesideIt() {
        let controller = makeController()
        let model = AppModel(defaults: MemoryDefaults())
        controller.sync(model: model, screens: [Self.notched, Self.external])

        for screen in [Self.notched, Self.external] {
            let rect = IslandMirrorPanelController.pillRect(for: screen)
            #expect(controller.screenID(at: NSPoint(x: rect.midX, y: rect.midY)) == screen.screenID)
            #expect(controller.screenID(at: NSPoint(x: rect.maxX + 2, y: rect.midY)) == nil)
            #expect(controller.screenID(at: NSPoint(x: rect.minX - 2, y: rect.midY)) == nil)
        }
        // A point inside the notched pill's x range but on the other screen.
        #expect(controller.screenID(at: NSPoint(x: Self.notched.frame.midX, y: Self.external.frame.maxY - 5)) == nil)
    }

    /// The island's own closed rect on each kind of display, worked out by
    /// hand: centered on the screen, at its top, as tall as the notch size
    /// the screen reports, and 272 wide beside a notch or 360 without one.
    @Test
    func theHitRectIsTheIslandsOwnClosedRect() {
        #expect(IslandMirrorPanelController.pillRect(for: Self.notched) == NSRect(x: 740, y: 1030, width: 272, height: 32))
        #expect(IslandMirrorPanelController.pillRect(for: Self.external) == NSRect(x: 2412, y: 842, width: 360, height: 38))
    }

    // MARK: Sync

    @Test
    func syncAddsDropsAndKeepsPanels() {
        let controller = makeController()
        let model = AppModel(defaults: MemoryDefaults())

        controller.sync(model: model, screens: [Self.notched, Self.external])
        #expect(controller.screenIDs == ["notched", "external"])

        controller.sync(model: model, screens: [Self.external])
        #expect(controller.screenIDs == ["external"])

        controller.sync(model: model, screens: [Self.external, Self.narrow])
        #expect(controller.screenIDs == ["external", "narrow"])

        controller.removeAll()
        #expect(controller.screenIDs.isEmpty)
        #expect(controller.screenID(at: NSPoint(x: Self.external.frame.midX, y: Self.external.frame.maxY - 5)) == nil)
    }

    // MARK: Renders

    @Test
    func rendersTheMirrorWithMusicOnBothKinds() throws {
        let playingFixture = DemoFixture.showingMusic(playing: true)
        let silentFixture = DemoFixture.showingMusic(playing: false)
        defer {
            playingFixture.remove()
            silentFixture.remove()
        }
        let playing = playingFixture.model
        let silent = silentFixture.model
        let title = try #require(playing.nook.nowPlaying?.title)

        for profile in [IslandAppearanceDisplayProfile.notch, .topBar] {
            let mirror = playing.mirrorPillInputs(for: profile)
            #expect(mirror.activity?.showsArtwork == true)
            #expect(playing.closedPillInputs(for: profile).activity?.showsArtwork == true)
            #expect(silent.mirrorPillInputs(for: profile).activity == nil)
            if profile == .topBar { #expect(mirror.label == title) }
        }

        let macbook = try Self.png(model: playing, screen: Self.notched, name: "mirror-music-macbook")
        let external = try Self.png(model: playing, screen: Self.external, name: "mirror-music-external")
        let macbookSilent = try Self.png(model: silent, screen: Self.notched, name: "mirror-silent-macbook")
        let externalSilent = try Self.png(model: silent, screen: Self.external, name: "mirror-silent-external")
        #expect(!macbook.isEmpty)
        #expect(!external.isEmpty)
        #expect(macbook != macbookSilent)
        #expect(external != externalSilent)
    }

    // MARK: The dot and the tiles, read from pixels

    @Test
    func theDotIsDrawnOnBothKindsOfDisplay() throws {
        for screen in [Self.notched, Self.external] {
            let waiting = AppModel(defaults: MemoryDefaults())
            waiting.state = SessionState(sessions: [Self.session(phase: .waitingForApproval)])
            #expect(waiting.islandClosedMode == .waiting)
            let quiet = AppModel(defaults: MemoryDefaults())

            let withDot = Self.approvalPixels(in: try Self.image(model: waiting, screen: screen))
            let without = Self.approvalPixels(in: try Self.image(model: quiet, screen: screen))
            // A 6 point dot at scale 2 covers about a hundred pixels.
            #expect(withDot > 20, "no dot found on \(screen.screenID)")
            #expect(without == 0, "approval pixels on \(screen.screenID) with nobody waiting")
        }
    }

    @Test
    func aWaitingAgentsTileOnTheOtherPillIsNotPink() throws {
        for screen in [Self.notched, Self.external] {
            let baseline = AppModel(defaults: MemoryDefaults())
            baseline.state = SessionState(sessions: [Self.session(phase: .waitingForApproval)])
            let dotOnly = Self.approvalPixels(in: try Self.image(model: baseline, screen: screen))
            #expect(dotOnly > 20)

            let model = AppModel(defaults: MemoryDefaults())
            model.updateAppearancePreferences(for: screen.profile) { $0.rightSlot = .agents }
            model.state = SessionState(sessions: [Self.session(phase: .waitingForApproval)])
            guard case .agents(let cells)? = model.mirrorPillInputs(for: screen.profile).rightSlot else {
                Issue.record("Expected an agents grid on \(screen.screenID)")
                continue
            }
            #expect(!cells.isEmpty)

            let withGrid = Self.approvalPixels(in: try Self.image(model: model, screen: screen))
            // The dot, and nothing a pink tile would add. A little room for
            // edge pixels that land differently when the dot moves.
            #expect(withGrid > 20, "the dot went missing on \(screen.screenID)")
            #expect(withGrid <= dotOnly + dotOnly / 4, "\(withGrid) approval pixels against \(dotOnly) for the dot alone on \(screen.screenID)")
            #expect(withGrid >= dotOnly - dotOnly / 4)
        }
    }

    private static func session(phase: SessionPhase) -> AgentSession {
        AgentSession(
            id: "waiting",
            title: "Claude · project",
            tool: .claudeCode,
            attachmentState: .attached,
            phase: phase,
            summary: "Approve command",
            updatedAt: Date(timeIntervalSince1970: 100_000),
            permissionRequest: PermissionRequest(title: "Approve", summary: "Allow edit?", affectedPath: "/tmp/file.swift")
        )
    }

    /// How many pixels of the image are the approval color.
    private static func approvalPixels(in image: CGImage) -> Int {
        RenderedPixels.count(in: image, near: IslandDesignPalette.Status.waitingForApproval)
    }

    @MainActor
    private static func image(model: AppModel, screen: IslandMirrorScreen) throws -> CGImage {
        let view = IslandMirrorPillView(model: model, screen: screen)
            .frame(width: 520, height: screen.closedHeight + 24)
            .background(Color(white: 0.35))
            .environment(\.nookDrawsStill, true)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        return try #require(renderer.cgImage)
    }

    @MainActor
    private static func png(model: AppModel, screen: IslandMirrorScreen, name: String) throws -> Data {
        let image = try image(model: model, screen: screen)
        let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        if ProcessInfo.processInfo.environment["OPEN_ISLAND_RENDER_SNAPSHOTS"] == "1" {
            let directory = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("output/render/monitors", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try png.write(to: directory.appendingPathComponent("\(name).png"))
        }
        return png
    }

    private func makeController() -> IslandMirrorPanelController {
        let controller = IslandMirrorPanelController()
        controller.putsPanelsOnScreen = false
        return controller
    }
}
