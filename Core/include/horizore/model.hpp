// State shared by the whole window (port of AppModel in ContentView.swift): the wormhole settings,
// how far the tunnel has grown, the pit in the ground, the layout of the three views, the objects
// and both cameras. Platform code (SwiftUI, Win32...) only draws this and forwards input to it.
#pragma once

#include <array>
#include <string>
#include <vector>

#include "camera.hpp"
#include "objects.hpp"
#include "wormhole.hpp"

namespace horizore {

enum class MinimapID { POV1 = 0, Preview = 1, POV2 = 2 };
const char* minimapTitle(MinimapID id);
const char* minimapSubtitle(MinimapID id);

enum class MinimapLayout { MainPlusSide = 0, SideBySide = 1, Stacked = 2 };
const char* layoutName(MinimapLayout layout);
bool layoutFromName(const std::string& name, MinimapLayout& out);

/// Default colour of the space around the two sheets in the Preview
constexpr const char* kDefaultSpaceColor = "#DCDEDC";

class AppModel {
public:
    AppModel();
    // The cameras point at the explorers inside this object, so it must not move or be copied
    AppModel(const AppModel&) = delete;
    AppModel& operator=(const AppModel&) = delete;

    ObjectStore scene;
    ExplorerState explorer;
    ExplorerState secondExplorer;
    POVCamera povCamera;
    POVCamera secondCamera;

    // Wormhole settings (the sliders)
    Shape wormholeShape = Shape::Hourglass;
    double tunnelSharpness = 0.5;
    double tunnelLength = 10;
    double tunnelRadius = 1.5;
    /// How far the tunnel has grown, 0...100. Up to `connectReach` the two closed peaks grow toward
    /// each other (nothing can pass); there they meet as a narrow neck, which then widens until it has
    /// the full Radius at 100, like the reference video.
    double tunnelReach = 100;
    /// Colour of the space around the two sheets in the Preview, "#RRGGBB"
    std::string spaceColor = kDefaultSpaceColor;

    // Layout of the three views
    MinimapLayout minimapLayout = MinimapLayout::MainPlusSide;
    std::array<MinimapID, 3> order{MinimapID::POV1, MinimapID::Preview, MinimapID::POV2};
    std::array<double, 3> weights{0.4, 0.3, 0.3};
    double focusMainShare = 0.6;
    double focusSideSplit = 0.5;

    /// Reach at which the two peaks meet and the worlds connect
    static constexpr double connectReach = 50.0;

    bool tunnelConnected() const { return tunnelReach >= connectReach; }
    /// How far the closed peaks have grown, 0...100 (100 = they meet)
    double peakReach() const;
    /// How far the connected throat has opened: 0 (just met) ... 1 (full Radius)
    double tunnelOpening() const;
    /// Throat radius that is actually open: a narrow neck when the peaks first meet, growing to the
    /// Radius at 100%
    double openRadius() const;
    /// The pit in each world's ground and where the wormhole's centre is. While the peaks grow the pit
    /// deepens from a soft puddle into a pointed funnel, with the centre at its tip. When they meet,
    /// the opening appears in the pit and quickly floats up to eye level as it widens, while the pit
    /// fills in. Like the reference video, the open ball never touches the ground.
    TunnelPit tunnelPit() const;
    /// The profile the renderer and the cameras use for the current settings
    WormholeProfile profile() const;

    /// Call after changing any setting: pushes the tunnel (open radius, connected, pit) to the objects
    /// and both cameras, which keeps them in the same place in the world
    void syncTunnel();
    void applyPreset(int index);

    void swapMinimaps(MinimapID a, MinimapID b);
    void resetArrangement();
    /// Makes one view the large one
    void enlargeMinimap(MinimapID id);

private:
    void wireCameras();
};

}  // namespace horizore
