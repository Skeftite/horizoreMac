#include "horizore/objects.hpp"

#include <algorithm>
#include <cstdio>
#include <limits>

namespace horizore {

const char* kindName(ObjectKind kind) {
    switch (kind) {
        case ObjectKind::Cube: return "Cube";
        case ObjectKind::Sphere: return "Sphere";
        case ObjectKind::Cylinder: return "Cylinder";
    }
    return "Cube";
}

bool kindFromName(const std::string& name, ObjectKind& out) {
    for (ObjectKind k : {ObjectKind::Cube, ObjectKind::Sphere, ObjectKind::Cylinder}) {
        if (name == kindName(k)) {
            out = k;
            return true;
        }
    }
    return false;
}

Vec3 SceneObject::halfExtents() const {
    if (kind == ObjectKind::Cylinder) return {size * 0.7, size, size * 0.7};
    return {size, size, size};
}

double SceneObject::sidewaysExtent() const {
    const Vec3 h = halfExtents();
    return std::max(h.x, h.z);
}

std::optional<double> SceneObject::hitDistance(Vec3 origin, Vec3 d) const {
    std::optional<double> t;
    if (kind == ObjectKind::Sphere) {
        const Vec3 oc = origin - position;
        const double b = dot(oc, d);
        const double disc = b * b - (dot(oc, oc) - size * size);
        if (disc >= 0) t = -b - std::sqrt(disc);
    } else {
        // Axis-aligned box (also used for the cylinder)
        const Vec3 h = halfExtents();
        double tMin = -std::numeric_limits<double>::infinity();
        double tMax = std::numeric_limits<double>::infinity();
        for (int axis = 0; axis < 3; axis++) {
            if (std::fabs(d[axis]) < 1e-9) {
                if (std::fabs(origin[axis] - position[axis]) > h[axis]) tMin = std::numeric_limits<double>::infinity();
            } else {
                const double t0 = (position[axis] - h[axis] - origin[axis]) / d[axis];
                const double t1 = (position[axis] + h[axis] - origin[axis]) / d[axis];
                tMin = std::max(tMin, std::min(t0, t1));
                tMax = std::min(tMax, std::max(t0, t1));
            }
        }
        if (tMin <= tMax) t = tMin;
    }
    if (!t || *t <= 0) return std::nullopt;
    return t;
}

SceneObject* ObjectStore::find(const std::string& id) {
    for (auto& o : objects)
        if (o.id == id) return &o;
    return nullptr;
}

const SceneObject* ObjectStore::selected() const {
    for (const auto& o : objects)
        if (o.id == selectedID) return &o;
    return nullptr;
}

double ObjectStore::floorFor(const SceneObject& o, Vec3 p) const {
    return floorLevel - pit.depthAt(p.x, p.z) + o.halfExtents().y;
}

void ObjectStore::add(ObjectKind kind) {
    if (!canAdd()) return;
    spawnCount_ += 1;
    static const double offsets[] = {0, 3, -3};
    SceneObject o;
    o.id = newId();
    o.kind = kind;
    o.name = std::string(kindName(kind)) + " " + std::to_string(spawnCount_);
    o.position = {4.5, offsets[(spawnCount_ - 1) % 3], 0};
    objects.push_back(o);
    selectedID = o.id;
}

void ObjectStore::remove(const std::string& id) {
    for (size_t i = 0; i < objects.size(); i++) {
        if (objects[i].id == id) {
            objects.erase(objects.begin() + static_cast<long>(i));
            break;
        }
    }
    if (selectedID == id) selectedID.clear();
}

void ObjectStore::removeSelected() {
    if (!selectedID.empty()) remove(selectedID);
}

void ObjectStore::removeAll() {
    objects.clear();
    selectedID.clear();
}

void ObjectStore::duplicateSelected() {
    const SceneObject* original = selected();
    if (!canAdd() || !original) return;
    spawnCount_ += 1;
    SceneObject copy = *original;
    copy.id = newId();
    copy.name = std::string(kindName(copy.kind)) + " " + std::to_string(spawnCount_);
    copy.position = original->position + Vec3{0, 0, original->size * 2.6};
    objects.push_back(copy);
    selectedID = copy.id;
    // Same rules as any other move (keeps it above the floor and out of the throat)
    setPosition(copy.id, copy.position);
}

void ObjectStore::resetSelected() {
    for (auto& o : objects) {
        if (o.id == selectedID) {
            o.inOtherWorld = false;
            o.position = {4.5, 0, 0};
        }
    }
}

void ObjectStore::sendSelectedThroughWormhole() {
    const SceneObject* o = selected();
    if (!o) return;
    const Vec3 c = pit.center();
    const Vec3 offset = o->position - c;
    const double len = length(offset);
    const Vec3 direction = len > 1e-6 ? offset * (1 / len) : Vec3{1, 0, 0};
    setPosition(o->id, c + direction * (throat * 0.5));
}

void ObjectStore::resizeSelected(double amount) {
    if (const SceneObject* o = selected()) setSize(o->id, clamp(o->size + amount, 0.3, 2.5));
}

void ObjectStore::setSize(const std::string& id, double size) {
    SceneObject* o = find(id);
    if (!o) return;
    o->size = size;
    // Keep the object above the floor after growing
    o->position.y = std::max(o->position.y, floorFor(*o, o->position));
}

bool ObjectStore::translate(const std::string& id, Vec3 delta) {
    SceneObject* o = find(id);
    return o ? place(*o, o->position + delta) : false;
}

bool ObjectStore::setPosition(const std::string& id, Vec3 position) {
    SceneObject* o = find(id);
    return o ? place(*o, position) : false;
}

void ObjectStore::load(std::vector<SceneObject> loaded) {
    objects = std::move(loaded);
    selectedID.clear();
    // New objects continue the numbering after the loaded ones
    spawnCount_ = static_cast<int>(objects.size());
    for (auto& o : objects)
        if (o.id.empty()) o.id = newId();
}

bool ObjectStore::place(SceneObject& o, Vec3 target) {
    Vec3 p = target;
    // Distances and directions are measured from the wormhole's current centre
    const Vec3 center = pit.center();
    const double r = length(p - center);
    const Vec3 old = o.position - center;
    const Vec3 direction = r > 1e-6 ? (p - center) * (1 / r) : (length(old) > 1e-6 ? normalize(old) : Vec3{1, 0, 0});
    bool crossed = false;
    char text[256];
    // It fits through only if its width is at most the tunnel's width at its narrowest point
    const double extent = o.sidewaysExtent();
    if (extent > throat && r < throat + extent) {
        // Too big for the opening: it stops against the mouth. Announce it once, not on every step.
        p = center + direction * (throat + extent);
        if (length(old) > throat + extent + 1e-3) {
            eventCount += 1;
            std::snprintf(text, sizeof text,
                          "%s is %.1f wide, but the tunnel is only %.1f wide at its narrowest. Make it smaller or widen the Radius.",
                          o.name.c_str(), 2 * extent, 2 * throat);
            lastEvent = text;
        }
    } else if (r < throat && !connected) {
        // The tunnel does not reach the other world: back out of the mouth, same world
        p = center + direction * (2 * throat - r);
        eventCount += 1;
        lastEvent = o.name + " bounced back: the tunnel does not reach world " + (o.inOtherWorld ? "A" : "B") + " yet";
    } else if (r < throat) {
        // Inside the mouth: it goes through and comes out of the other world's mouth at the mirror image
        // of where it was (r -> 2 throat - r), so it does not jump: the part of the body that is still
        // inside the mouth is shown on the other side (see ghostAt in the POV shader). It is now outside
        // the mouth (2 throat - r > throat), and a drag that continues goes on outward, because the drag
        // direction is mirrored when an object crosses (see continueGizmoDrag)
        p = center + direction * (2 * throat - r);
        lastCrossDirection = direction;
        o.inOtherWorld = !o.inOtherWorld;
        crossed = true;
        eventCount += 1;
        lastEvent = o.name + " went through the wormhole into world " + (o.inOtherWorld ? "B" : "A");
    }
    p.y = std::max(p.y, floorFor(o, p));
    o.position = p;
    return crossed;
}

}  // namespace horizore
