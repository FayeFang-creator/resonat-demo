import AVFoundation
import RealityKit
import SwiftUI

@main
struct AmbientHomeApp: App {
    @State private var model = AppModel()

    init() {
        AmbientObjectComponent.registerComponent()
        PulseComponent.registerComponent()
        CoverFollowComponent.registerComponent()
        CoverFollowSystem.registerSystem()
        DriftComponent.registerComponent()
        FallComponent.registerComponent()
        PulseSystem.registerSystem()
        DriftSystem.registerSystem()
        FallSystem.registerSystem()
        DripComponent.registerComponent()
        DripSystem.registerSystem()
        GummyComponent.registerComponent()
        GummySystem.registerSystem()
        ThumbMotionComponent.registerComponent()
        ThumbMotionSystem.registerSystem()
        try? AVAudioSession.sharedInstance().setCategory(.playback)
    }

    var body: some SwiftUI.Scene {
        // Two modes: home (this window, with every object on a stamp) and ambient space (the
        // objects around you in the room, the window put away). Never both at once.
        WindowGroup(id: AppModel.homeWindowID) {
            ControlPanel()
                .environment(model)
        }
        .defaultSize(width: 1240, height: 780)
        // Place the window close and low, in front of the room's objects: when the coffee-table
        // things stood between you and the window they covered its bottom edge, so looking there
        // hit them instead of the window bar (no drag handle, no close button).
        .defaultWindowPlacement { _, _ in WindowPlacement(.utilityPanel) }

        ImmersiveSpace(id: AppModel.immersiveSpaceID) {
            HomeImmersiveView()
                .environment(model)
        }
        .immersionStyle(selection: .constant(.mixed), in: .mixed)
    }
}
