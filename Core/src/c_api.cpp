#include "horizore/c_api.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstring>
#include <optional>
#include <string>

#include "horizore/model.hpp"
#include "horizore/project.hpp"
#include "horizore/version.hpp"

using namespace horizore;

struct HZModel {
    AppModel model;
    std::string baseline;  // project snapshot when last saved
    std::string scratch;   // backs the strings handed out
    std::optional<GizmoDrag> drag[2];
    std::string dragId[2];
    HZModel() { baseline = projectSnapshot(model); }
};

namespace {

POVCamera& camera(HZModel* m, int cam) { return cam == 1 ? m->model.secondCamera : m->model.povCamera; }
const POVCamera& camera(const HZModel* m, int cam) { return cam == 1 ? m->model.secondCamera : m->model.povCamera; }

int indexOf(const AppModel& model, const std::string& id) {
    for (size_t i = 0; i < model.scene.objects.size(); i++)
        if (model.scene.objects[i].id == id) return static_cast<int>(i);
    return -1;
}

const SceneObject* objectAt(const AppModel& model, int index) {
    if (index < 0 || index >= static_cast<int>(model.scene.objects.size())) return nullptr;
    return &model.scene.objects[static_cast<size_t>(index)];
}

/// Copies text into a caller's buffer (always NUL-terminated) and returns the length needed
int copyOut(const std::string& text, char* buf, int bufSize) {
    if (buf && bufSize > 0) {
        const size_t n = std::min(text.size(), static_cast<size_t>(bufSize - 1));
        std::memcpy(buf, text.data(), n);
        buf[n] = 0;
    }
    return static_cast<int>(text.size());
}

}  // namespace

HZModel* hz_model_new(void) { return new HZModel(); }
void hz_model_free(HZModel* m) { delete m; }

/* ---- Settings ---- */

void hz_set_double(HZModel* m, int key, double value) {
    AppModel& a = m->model;
    switch (key) {
        case HZ_SHARPNESS: a.tunnelSharpness = clamp(value, 0, 1); break;
        case HZ_LENGTH: a.tunnelLength = clamp(value, 0, 30); break;
        case HZ_RADIUS: a.tunnelRadius = clamp(value, 0.5, 4); break;
        case HZ_REACH: a.tunnelReach = clamp(value, 0, 100); break;
        default: return;
    }
    a.syncTunnel();
}

double hz_get_double(const HZModel* m, int key) {
    const AppModel& a = m->model;
    switch (key) {
        case HZ_SHARPNESS: return a.tunnelSharpness;
        case HZ_LENGTH: return a.tunnelLength;
        case HZ_RADIUS: return a.tunnelRadius;
        case HZ_REACH: return a.tunnelReach;
        default: return 0;
    }
}

void hz_set_shape(HZModel* m, int shape) {
    if (shape < 0 || shape > 3) return;
    m->model.wormholeShape = static_cast<Shape>(shape);
    m->model.syncTunnel();
}
int hz_get_shape(const HZModel* m) { return static_cast<int>(m->model.wormholeShape); }
const char* hz_shape_name(int shape) { return shapeName(static_cast<Shape>(clamp(shape, 0, 3))); }

void hz_set_layout(HZModel* m, int layout) {
    if (layout >= 0 && layout <= 2) m->model.minimapLayout = static_cast<MinimapLayout>(layout);
}
int hz_get_layout(const HZModel* m) { return static_cast<int>(m->model.minimapLayout); }

void hz_set_space_color(HZModel* m, const char* hex) {
    std::string s = hex ? hex : "";
    if (s.size() == 7 && s[0] == '#') {
        for (char& c : s) c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
        m->model.spaceColor = s;
    }
}
const char* hz_get_space_color(HZModel* m) {
    m->scratch = m->model.spaceColor;
    return m->scratch.c_str();
}

int hz_preset_count(void) {
    int n = 0;
    presets(n);
    return n;
}
const char* hz_preset_name(int index) {
    int n = 0;
    const Preset* all = presets(n);
    return index >= 0 && index < n ? all[index].name : "";
}
void hz_apply_preset(HZModel* m, int index) { m->model.applyPreset(index); }

int hz_tunnel_connected(const HZModel* m) { return m->model.tunnelConnected() ? 1 : 0; }
double hz_open_radius(const HZModel* m) { return m->model.openRadius(); }
double hz_peak_reach(const HZModel* m) { return m->model.peakReach(); }
double hz_tunnel_opening(const HZModel* m) { return m->model.tunnelOpening(); }

void hz_pit(const HZModel* m, double out[5]) {
    const TunnelPit p = m->model.tunnelPit();
    out[0] = p.depth;
    out[1] = p.spread;
    out[2] = p.pointedness;
    out[3] = p.shade;
    out[4] = p.drop;
}

double hz_wall_radius(double u, double minR, double maxR, double sharpness, int shape) {
    return wallRadius(u, minR, maxR, sharpness, static_cast<Shape>(clamp(shape, 0, 3)));
}

/* ---- Layout ---- */

int hz_layout_slot(const HZModel* m, int slot) { return slot >= 0 && slot < 3 ? static_cast<int>(m->model.order[static_cast<size_t>(slot)]) : 0; }
double hz_layout_weight(const HZModel* m, int slot) { return slot >= 0 && slot < 3 ? m->model.weights[static_cast<size_t>(slot)] : 0; }
double hz_focus_main_share(const HZModel* m) { return m->model.focusMainShare; }
double hz_focus_side_split(const HZModel* m) { return m->model.focusSideSplit; }

void hz_set_layout_weights(HZModel* m, double a, double b, double c, double mainShare, double sideSplit) {
    m->model.weights = {a, b, c};
    m->model.focusMainShare = mainShare;
    m->model.focusSideSplit = sideSplit;
}

void hz_swap_views(HZModel* m, int a, int b) { m->model.swapMinimaps(static_cast<MinimapID>(a), static_cast<MinimapID>(b)); }
void hz_reset_arrangement(HZModel* m) { m->model.resetArrangement(); }
void hz_enlarge_view(HZModel* m, int view) { m->model.enlargeMinimap(static_cast<MinimapID>(view)); }
const char* hz_view_title(int view) { return minimapTitle(static_cast<MinimapID>(clamp(view, 0, 2))); }
const char* hz_view_subtitle(int view) { return minimapSubtitle(static_cast<MinimapID>(clamp(view, 0, 2))); }

/* ---- Objects ---- */

int hz_object_count(const HZModel* m) { return static_cast<int>(m->model.scene.objects.size()); }

int hz_object_get(const HZModel* m, int index, HZObject* out) {
    const SceneObject* o = objectAt(m->model, index);
    if (!o || !out) return 0;
    out->kind = static_cast<int>(o->kind);
    out->inOtherWorld = o->inOtherWorld ? 1 : 0;
    out->selected = o->id == m->model.scene.selectedID ? 1 : 0;
    out->x = o->position.x;
    out->y = o->position.y;
    out->z = o->position.z;
    out->size = o->size;
    std::strncpy(out->name, o->name.c_str(), sizeof out->name - 1);
    out->name[sizeof out->name - 1] = 0;
    std::strncpy(out->id, o->id.c_str(), sizeof out->id - 1);
    out->id[sizeof out->id - 1] = 0;
    return 1;
}

int hz_object_can_add(const HZModel* m) { return m->model.scene.canAdd() ? 1 : 0; }
void hz_object_add(HZModel* m, int kind) { m->model.scene.add(static_cast<ObjectKind>(clamp(kind, 0, 2))); }

void hz_object_select(HZModel* m, int index) {
    const SceneObject* o = objectAt(m->model, index);
    m->model.scene.select(o ? o->id : std::string());
}
int hz_object_selected_index(const HZModel* m) { return indexOf(m->model, m->model.scene.selectedID); }

void hz_object_remove(HZModel* m, int index) {
    if (const SceneObject* o = objectAt(m->model, index)) m->model.scene.remove(std::string(o->id));
}
void hz_object_remove_all(HZModel* m) { m->model.scene.removeAll(); }
void hz_object_duplicate_selected(HZModel* m) { m->model.scene.duplicateSelected(); }
void hz_object_reset_selected(HZModel* m) { m->model.scene.resetSelected(); }
void hz_object_send_selected_through(HZModel* m) { m->model.scene.sendSelectedThroughWormhole(); }
void hz_object_resize_selected(HZModel* m, double amount) { m->model.scene.resizeSelected(amount); }

void hz_object_set_size(HZModel* m, int index, double size) {
    if (const SceneObject* o = objectAt(m->model, index)) m->model.scene.setSize(std::string(o->id), clamp(size, 0.3, 2.5));
}
int hz_object_set_position(HZModel* m, int index, double x, double y, double z) {
    const SceneObject* o = objectAt(m->model, index);
    return o && m->model.scene.setPosition(std::string(o->id), {x, y, z}) ? 1 : 0;
}
int hz_object_translate(HZModel* m, int index, double dx, double dy, double dz) {
    const SceneObject* o = objectAt(m->model, index);
    return o && m->model.scene.translate(std::string(o->id), {dx, dy, dz}) ? 1 : 0;
}

int hz_scene_event_count(const HZModel* m) { return m->model.scene.eventCount; }
const char* hz_scene_last_event(HZModel* m) {
    m->scratch = m->model.scene.lastEvent;
    return m->scratch.c_str();
}

double hz_tunnel_width(const HZModel* m) { return 2 * m->model.openRadius(); }
double hz_object_width(const HZModel* m, int index) {
    const SceneObject* o = objectAt(m->model, index);
    return o ? 2 * o->sidewaysExtent() : 0;
}

/* ---- Cameras ---- */

void hz_camera_get(const HZModel* m, int cam, HZCameraState* out) {
    const POVCamera& c = camera(m, cam);
    out->yaw = c.yaw;
    out->pitch = c.pitch;
    out->distance = c.distance;
    out->inOtherWorld = c.inOtherWorld ? 1 : 0;
    out->crossings = c.crossings;
    out->avatarIsBlack = c.avatarIsBlack ? 1 : 0;
    out->dirX = c.positionDir.x;
    out->dirY = c.positionDir.y;
    out->dirZ = c.positionDir.z;
    out->signedDistance = c.signedDistance();
    out->azimuth = std::atan2(c.positionDir.z, c.positionDir.x);
}

void hz_camera_key(HZModel* m, int cam, int key, int down) {
    if (key < 0 || key > 5) return;
    POVCamera& c = camera(m, cam);
    if (down) c.pressed.insert(static_cast<POVKey>(key));
    else c.pressed.erase(static_cast<POVKey>(key));
}
void hz_camera_release_keys(HZModel* m, int cam) { camera(m, cam).pressed.clear(); }
int hz_camera_step(HZModel* m, int cam, double dt) { return camera(m, cam).step(dt) ? 1 : 0; }
void hz_camera_reset(HZModel* m, int cam) { camera(m, cam).reset(); }
void hz_camera_jump(HZModel* m, int cam, int toOtherWorld) { camera(m, cam).jump(toOtherWorld != 0); }
void hz_camera_turn_around(HZModel* m, int cam) { camera(m, cam).turnAround(); }
void hz_camera_look(HZModel* m, int cam, double dx, double dy) { camera(m, cam).look(dx, dy); }
void hz_camera_orbit(HZModel* m, int cam, double dx, double dy) { camera(m, cam).orbit(dx, dy); }

int hz_camera_project(const HZModel* m, int cam, double x, double y, double z, int otherWorld, double width, double height, double out[2]) {
    auto p = camera(m, cam).project({x, y, z}, otherWorld != 0, {width, height});
    if (!p) return 0;
    out[0] = p->x;
    out[1] = p->y;
    return 1;
}

int hz_camera_pick(const HZModel* m, int cam, double px, double py, double width, double height) {
    return indexOf(m->model, camera(m, cam).pick({px, py}, {width, height}, m->model.scene));
}

int hz_camera_gizmo(const HZModel* m, int cam, double width, double height, double out[15]) {
    const SceneObject* selected = m->model.scene.selected();
    if (!selected) return 0;
    int n = 0;
    for (const GizmoSegment& s : camera(m, cam).gizmoSegments(*selected, {width, height})) {
        out[n * 5 + 0] = static_cast<double>(s.axis);
        out[n * 5 + 1] = s.from.x;
        out[n * 5 + 2] = s.from.y;
        out[n * 5 + 3] = s.to.x;
        out[n * 5 + 4] = s.to.y;
        n++;
    }
    return n;
}

int hz_camera_gizmo_begin(HZModel* m, int cam, double px, double py, double width, double height) {
    const int slot = cam == 1 ? 1 : 0;
    m->drag[slot].reset();
    const SceneObject* selected = m->model.scene.selected();
    if (!selected) return 0;
    const POVCamera& c = camera(m, cam);
    auto axis = c.hitGizmo({px, py}, {width, height}, *selected);
    if (!axis) return 0;
    auto drag = c.beginGizmoDrag(*selected, *axis, {width, height});
    if (!drag) return 0;
    m->drag[slot] = *drag;
    m->dragId[slot] = selected->id;
    return 1;
}

void hz_camera_gizmo_drag(HZModel* m, int cam, double dx, double dy, double width, double height) {
    const int slot = cam == 1 ? 1 : 0;
    if (!m->drag[slot]) return;
    camera(m, cam).continueGizmoDrag(*m->drag[slot], m->dragId[slot], {dx, dy}, {width, height}, m->model.scene);
}

void hz_camera_gizmo_end(HZModel* m, int cam) { m->drag[cam == 1 ? 1 : 0].reset(); }

/* ---- Rendering ---- */

void hz_render_inputs(HZModel* m, int cam, double dt, int width, int height, HZUniforms* u, HZGPUObject objects[8]) {
    AppModel& a = m->model;
    a.syncTunnel();
    POVCamera& c = camera(m, cam);
    c.step(dt);

    const Vec3 er = c.positionDir;
    const Vec3 fwd = c.forward();
    const TunnelPit pit = c.pit;
    u->resX = static_cast<float>(width);
    u->resY = static_cast<float>(std::max(height, 1));
    u->erX = static_cast<float>(er.x);
    u->erY = static_cast<float>(er.y);
    u->erZ = static_cast<float>(er.z);
    u->fwdX = static_cast<float>(fwd.x);
    u->fwdY = static_cast<float>(fwd.y);
    u->fwdZ = static_cast<float>(fwd.z);
    u->throat = static_cast<float>(a.tunnelRadius);
    u->flat = static_cast<float>(c.profile.flat);
    u->sharp = static_cast<float>(a.tunnelSharpness);
    u->shape = static_cast<int>(a.wormholeShape);
    u->camPos = static_cast<float>(c.signedDistance());
    u->time = 0;  // the shader doesn't use it, so a still picture can be told from a moving one
    u->fov = static_cast<float>(POVCamera::fov);
    u->objectCount = 0;
    u->avatarDark = c.avatarIsBlack ? 1.f : 0.f;
    u->connected = c.connected ? 1.f : 0.f;
    u->pitDepth = static_cast<float>(pit.depth);
    u->pitSpread = static_cast<float>(pit.spread);
    u->pitK = static_cast<float>(2 - pit.pointedness);
    u->pitShade = static_cast<float>(pit.shade);
    u->drop = static_cast<float>(pit.drop);
    u->tunnel = static_cast<float>(c.profile.tunnel);

    for (int i = 0; i < ObjectStore::maxObjects; i++) objects[i] = HZGPUObject{0, 0, 0, 1, 0, 0, 0, 0};
    int n = 0;
    for (const SceneObject& o : a.scene.objects) {
        if (n >= ObjectStore::maxObjects) break;
        objects[n] = HZGPUObject{static_cast<float>(o.position.x), static_cast<float>(o.position.y), static_cast<float>(o.position.z),
                                 static_cast<float>(o.size), static_cast<float>(static_cast<int>(o.kind)), o.inOtherWorld ? 1.f : 0.f,
                                 o.id == a.scene.selectedID ? 1.f : 0.f, 0};
        n++;
    }
    u->objectCount = n;
}

/* ---- Projects ---- */

int hz_project_to_json(const HZModel* m, const char* appVersion, const char* savedAt, char* buf, int bufSize) {
    return copyOut(projectToJson(m->model, appVersion ? appVersion : "", savedAt ? savedAt : ""), buf, bufSize);
}

int hz_project_from_json(HZModel* m, const char* json, char* err, int errSize) {
    std::string error;
    if (projectFromJson(m->model, json ? json : "", error)) return 1;
    copyOut(error, err, errSize);
    return 0;
}

void hz_project_mark_saved(HZModel* m) { m->baseline = projectSnapshot(m->model); }
int hz_project_has_unsaved_changes(const HZModel* m) { return projectSnapshot(m->model) != m->baseline ? 1 : 0; }

/* ---- Versions ---- */

int hz_version_normalize(const char* text, char* buf, int bufSize) {
    auto v = AppVersion::parse(text ? text : "");
    if (!v) return -1;
    return copyOut(v->toString(), buf, bufSize);
}

int hz_version_compare(const char* a, const char* b) {
    auto va = AppVersion::parse(a ? a : "");
    auto vb = AppVersion::parse(b ? b : "");
    if (!va || !vb) return 2;
    return va->compare(*vb);
}

int hz_split_commits(const char* notes, char* buf, int bufSize) {
    std::string joined;
    for (const std::string& commit : splitCommits(notes ? notes : "")) {
        if (!joined.empty()) joined += '\n';
        joined += commit;
    }
    return copyOut(joined, buf, bufSize);
}

int hz_meets_minimum_os(const char* os, const char* minimum) { return meetsMinimumOS(os ? os : "", minimum ? minimum : "") ? 1 : 0; }
