#include "horizore/model.hpp"

namespace horizore {

const char* minimapTitle(MinimapID id) {
    switch (id) {
        case MinimapID::POV1: return "Minimap 1: POV1";
        case MinimapID::Preview: return "Preview: Embedding";
        case MinimapID::POV2: return "Minimap 2: POV2";
    }
    return "";
}

const char* minimapSubtitle(MinimapID id) {
    switch (id) {
        case MinimapID::POV1: return "How we see the wormhole";
        case MinimapID::Preview: return "Above & under vertical tunnel";
        case MinimapID::POV2: return "Starts in the other world";
    }
    return "";
}

const char* layoutName(MinimapLayout layout) {
    switch (layout) {
        case MinimapLayout::MainPlusSide: return "Main + side";
        case MinimapLayout::SideBySide: return "Side by side";
        case MinimapLayout::Stacked: return "Stacked";
    }
    return "Main + side";
}

bool layoutFromName(const std::string& name, MinimapLayout& out) {
    for (MinimapLayout l : {MinimapLayout::MainPlusSide, MinimapLayout::SideBySide, MinimapLayout::Stacked}) {
        if (name == layoutName(l)) {
            out = l;
            return true;
        }
    }
    return false;
}

AppModel::AppModel() {
    // The second view starts in the other world, with a black avatar
    secondCamera.homeInOtherWorld = true;
    secondCamera.avatarIsBlack = true;
    povCamera.explorer = &explorer;
    secondCamera.explorer = &secondExplorer;
    secondCamera.jump(true);
    povCamera.jump(false);
    syncTunnel();
}

double AppModel::peakReach() const { return std::min(std::max(tunnelReach, 0.0) / connectReach * 100, 100.0); }

double AppModel::tunnelOpening() const {
    if (!tunnelConnected()) return 0;
    return std::min((tunnelReach - connectReach) / (100 - connectReach), 1.0);
}

double AppModel::openRadius() const {
    return tunnelConnected() ? tunnelRadius * (0.15 + 0.85 * tunnelOpening()) : tunnelRadius;
}

TunnelPit AppModel::tunnelPit() const {
    const double fullDepth = tunnelRadius * 2.4;
    const double groundBelowCenter = -ObjectStore::floorLevel;
    // Same width as the mouth in the Preview: wide when smooth, narrow when sharp
    TunnelPit pit;
    pit.spread = tunnelRadius * (1.5 + 2 * (1 - tunnelSharpness));
    if (tunnelConnected()) {
        const double o = tunnelOpening();
        const double eased = o * o * (3 - 2 * o);
        pit.depth = fullDepth * (1 - eased);
        pit.pointedness = 1;
        pit.shade = 0.35 * (1 - eased);
        // Lowest the centre may sit: the ball (with the bent light around it, about twice the open
        // radius) must clear the pit's funnel walls, which slope at about depth / spread
        const double slope = pit.depth / pit.spread;
        const double clearance = 2 * openRadius() * std::sqrt(1 + slope * slope);
        const double lowest = std::max(groundBelowCenter + pit.depth - clearance, 0.0);
        // At eye level by 40% of the opening, so most of the range looks like the video
        const double r = std::min(o / 0.4, 1.0);
        pit.drop = lowest * (1 - r * r * (3 - 2 * r));
    } else {
        const double grown = peakReach() / 100;
        pit.depth = fullDepth * (0.03 + 0.97 * grown);
        pit.pointedness = grown;
        pit.shade = 0.35 * (0.4 + 0.6 * grown);
        pit.drop = groundBelowCenter + pit.depth;
    }
    return pit;
}

WormholeProfile AppModel::profile() const {
    WormholeProfile p;
    p.shape = wormholeShape;
    p.sharpness = tunnelSharpness;
    p.throat = tunnelRadius;
    p.flat = WormholeProfile::flatFor(tunnelLength, wormholeShape);
    p.tunnel = WormholeProfile::tunnelAmount(tunnelLength);
    return p;
}

void AppModel::syncTunnel() {
    const TunnelPit pit = tunnelPit();
    scene.throat = openRadius();
    scene.connected = tunnelConnected();
    scene.pit = pit;
    for (POVCamera* camera : {&povCamera, &secondCamera}) {
        camera->profile = profile();
        camera->connected = peakReach() >= 100;
        camera->setPit(pit);
    }
}

void AppModel::applyPreset(int index) {
    int count = 0;
    const Preset* all = presets(count);
    if (index < 0 || index >= count) return;
    wormholeShape = all[index].shape;
    tunnelSharpness = all[index].sharpness;
    tunnelLength = all[index].length;
    tunnelRadius = all[index].radius;
    syncTunnel();
}

void AppModel::swapMinimaps(MinimapID a, MinimapID b) {
    if (a == b) return;
    int i = -1, j = -1;
    for (int k = 0; k < 3; k++) {
        if (order[k] == a) i = k;
        if (order[k] == b) j = k;
    }
    if (i < 0 || j < 0) return;
    std::swap(order[i], order[j]);
    std::swap(weights[i], weights[j]);
}

void AppModel::resetArrangement() {
    order = {MinimapID::POV1, MinimapID::Preview, MinimapID::POV2};
    weights = {0.4, 0.3, 0.3};
    focusMainShare = 0.6;
    focusSideSplit = 0.5;
    minimapLayout = MinimapLayout::MainPlusSide;
}

void AppModel::enlargeMinimap(MinimapID id) {
    for (int k = 0; k < 3; k++) {
        if (order[k] == id && k != 0) {
            std::swap(order[k], order[0]);
            std::swap(weights[k], weights[0]);
            break;
        }
    }
    minimapLayout = MinimapLayout::MainPlusSide;
    focusMainShare = 0.75;
}

}  // namespace horizore
