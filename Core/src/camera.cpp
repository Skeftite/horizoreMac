#include "horizore/camera.hpp"

#include <algorithm>
#include <cmath>
#include <limits>

namespace horizore {

namespace {
constexpr double kPi = 3.14159265358979323846;
constexpr double kInf = std::numeric_limits<double>::infinity();
constexpr double kMaxDistance = 60.0;
constexpr double kMoveSpeed = 5.0;       // units per second
constexpr double kEaseTime = 0.1;        // seconds to reach full speed or stop
constexpr double kDragSensitivity = 0.006;  // radians per point dragged
}  // namespace

Vec3 gizmoVector(GizmoAxis axis) {
    switch (axis) {
        case GizmoAxis::X: return {1, 0, 0};
        case GizmoAxis::Y: return {0, 0, 1};
        case GizmoAxis::Z: return {0, 1, 0};
    }
    return {1, 0, 0};
}

Vec3 POVCamera::forward() const {
    return {std::sin(yaw) * std::cos(pitch), std::sin(pitch), -std::cos(yaw) * std::cos(pitch)};
}

Vec3 POVCamera::right() const { return {std::cos(yaw), 0, std::sin(yaw)}; }

void POVCamera::publish() {
    if (!explorer) return;
    explorer->signedDistance = signedDistance();
    explorer->azimuth = std::atan2(positionDir.z, positionDir.x);
}

void POVCamera::reset() {
    yaw = 0;
    pitch = 0;
    inOtherWorld = homeInOtherWorld;
    placeAtStart();
    velocity_ = {};
    publish();
}

void POVCamera::jump(bool toOtherWorld) {
    yaw = 0;
    pitch = 0;
    inOtherWorld = toOtherWorld;
    placeAtStart();
    velocity_ = {};
    publish();
}

void POVCamera::place(Vec3 p) {
    const double r = length(p);
    if (r <= 1e-9) return;
    positionDir = p * (1 / r);
    // Proper distance with this areal radius (areal grows with distance, so bisect)
    if (r <= profile.areal(0)) {
        distance = 0.001;
        return;
    }
    double lo = 0, hi = std::max(r * 2 + profile.flat + profile.throat, 1.0);
    for (int i = 0; i < 50; i++) {
        const double mid = (lo + hi) / 2;
        if (profile.areal(mid) < r) lo = mid;
        else hi = mid;
    }
    distance = (lo + hi) / 2;
}

void POVCamera::setPit(const TunnelPit& newPit) {
    if (newPit == pit) return;
    const double oldDrop = pit.drop;
    const Vec3 world = worldPosition() - centerShift();
    pit = newPit;
    if (newPit.drop != oldDrop) {
        place(world + centerShift());
        publish();
    }
}

bool POVCamera::isAboveGround(Vec3 p) const {
    const Vec3 world = p - centerShift();
    return world.y > groundLevel - pit.depthAt(world.x, world.z) + 1;
}

void POVCamera::screenBasis(Vec3& rightOut, Vec3& upOut) const {
    const Vec3 right0 = normalize(cross(forward(), {0, 1, 0}));
    upOut = cross(right0, forward());
    rightOut = inOtherWorld ? -right0 : right0;
}

std::optional<Point> POVCamera::screenPoint(Vec3 d, Size size) const {
    if (size.width <= 0 || size.height <= 0) return std::nullopt;
    const double depth = dot(d, forward());
    if (depth <= 0.05) return std::nullopt;
    Vec3 r, u;
    screenBasis(r, u);
    const double tanHalf = std::tan(fov / 2);
    const double aspect = size.width / size.height;
    const double x = dot(d, r) / (depth * tanHalf * aspect);
    const double y = dot(d, u) / (depth * tanHalf);
    return Point{(x * 0.5 + 0.5) * size.width, (0.5 - y * 0.5) * size.height};
}

void POVCamera::walkLight(double alpha, const std::function<bool(const LightPoint&, const LightPoint&)>& visit) const {
    const WormholeProfile& prof = profile;
    auto drad = [&](double l) { return (prof.areal(l + 0.01) - prof.areal(l - 0.01)) / 0.02; };
    const double cosA = std::cos(alpha);
    const double sinA = std::sin(alpha);
    double l = std::max(distance, 0.001);
    const double L = prof.areal(l) * sinA;
    double pl = -cosA;
    double psi = 0;
    const double exitR = 28.0;
    // r(l) and r'(l) at the current l, carried over between steps (each costs exp() calls)
    double r = prof.areal(l);
    double slope = drad(l);
    auto current = [&]() { return LightPoint{{std::cos(psi) * r, std::sin(psi) * r}, psi, l < 0}; };
    LightPoint previous = current();
    bool exited = false;
    for (int i = 0; i < 600; i++) {
        if (r > exitR && l * pl > 0) {
            exited = true;
            break;
        }
        if (std::fabs(l) < prof.flat) {
            if (std::fabs(pl) < 1e-5) return;  // circles the tube forever
            const double target = pl > 0 ? prof.flat : -prof.flat;
            psi += L / (r * r) * (target - l) / pl;
            l = target;
            r = prof.areal(l);
            slope = drad(l);
        } else {
            const double h = clamp(0.06 * r, 0.04, 2.0);
            pl += 0.5 * h * L * L * slope / (r * r * r);
            l += h * pl;
            const double r2 = prof.areal(l);
            psi += 0.5 * h * L * (1 / (r * r) + 1 / (r2 * r2));
            slope = drad(l);
            pl += 0.5 * h * L * L * slope / (r2 * r2 * r2);
            r = r2;
        }
        const LightPoint next = current();
        if (visit(previous, next)) return;
        previous = next;
    }
    if (!exited) return;
    // Straight on from here, in the plane of the ray
    const double radialSpeed = l >= 0 ? pl : -pl;
    const Vec2 eR{std::cos(psi), std::sin(psi)};
    const Vec2 eP{-std::sin(psi), std::cos(psi)};
    Vec2 dir = eR * radialSpeed + eP * (L / r);
    dir = dir * (1 / length(dir));
    const Vec2 end = previous.point + dir * 2000;
    // The straight piece turns by less than pi, so its end angle follows from the cross product
    const double turn = std::atan2(previous.point.x * end.y - previous.point.y * end.x,
                                   previous.point.x * end.x + previous.point.y * end.y);
    visit(previous, LightPoint{end, psi + turn, previous.far});
}

std::optional<Point> POVCamera::project(Vec3 worldPoint, bool otherWorld, Size size) const {
    const Vec3 er = positionDir;
    // The light is followed in coordinates centred on the wormhole
    const Vec3 p = worldPoint + centerShift();
    const double r = length(p);
    if (r <= 1e-6) return std::nullopt;
    // A world the tunnel does not reach cannot be seen from here
    if (!connected && otherWorld != inOtherWorld) return std::nullopt;
    const Vec3 pHat = p * (1 / r);
    const double along = dot(pHat, er);
    const Vec3 side = pHat - er * along;
    if (length(side) <= 1e-6) {
        // On the axis through the camera: seen straight ahead along it (or not at all)
        if (otherWorld != inOtherWorld) return screenPoint(-er, size);
        return screenPoint(normalize(p - worldPosition()), size);
    }
    const Vec3 et = normalize(side);
    const double targetPsi = std::acos(clamp(along, -1, 1));
    const double target = otherWorld != inOtherWorld ? -r : r;

    // Signed distance from the centre at which the ray reaches angle targetPsi: negative in the other
    // world, +-infinity if it never gets there
    auto reach = [&](double a) {
        double result = kInf;
        bool lastFar = false;
        walkLight(a, [&](const LightPoint& from, const LightPoint& to) {
            lastFar = to.far;
            if (!(from.psi <= targetPsi && targetPsi <= to.psi)) return false;
            // Where the straight piece from -> to crosses the line at angle targetPsi
            const Vec2 u{std::cos(targetPsi), std::sin(targetPsi)};
            const Vec2 e = to.point - from.point;
            const double denom = e.x * u.y - e.y * u.x;
            double t = 0;
            if (std::fabs(denom) > 1e-12) t = clamp((from.point.y * u.x - from.point.x * u.y) / denom, 0, 1);
            const Vec2 hit = from.point + e * t;
            const bool far = t < 0.5 ? from.far : to.far;
            result = (far ? -1 : 1) * length(hit);
            return true;
        });
        if (std::isinf(result)) return lastFar ? -kInf : kInf;
        return result;
    };

    // Bracket the answer around the straight-line guess (exact far from the throat), then refine with
    // regula falsi (Illinois variant), falling back to bisection where a ray never gets there
    const Vec3 straight = normalize(p - worldPosition());
    const double guess = std::acos(clamp(-dot(straight, er), -1, 1));
    double lo = std::max(guess - 0.15, 0.0), hi = std::min(guess + 0.15, kPi);
    double fLo = reach(lo) - target, fHi = reach(hi) - target;
    if (fLo >= 0) {
        lo = 0;
        fLo = -kInf;
    }
    if (fHi < 0) {
        hi = kPi;
        fHi = kInf;
    }
    double alpha = (lo + hi) / 2;
    int lastMove = 0;
    for (int i = 0; i < 30; i++) {
        if (std::isfinite(fLo) && std::isfinite(fHi) && fHi > fLo) alpha = (lo * fHi - hi * fLo) / (fHi - fLo);
        else alpha = (lo + hi) / 2;
        const double f = reach(alpha) - target;
        if (std::fabs(f) < 1e-4 * std::max(r, 1.0) || hi - lo < 1e-7) break;
        if (f < 0) {
            lo = alpha;
            fLo = f;
            if (lastMove == -1 && std::isfinite(fHi)) fHi /= 2;
            lastMove = -1;
        } else {
            hi = alpha;
            fHi = f;
            if (lastMove == 1 && std::isfinite(fLo)) fLo /= 2;
            lastMove = 1;
        }
    }
    // Only accept it if the ray really reaches the point (not just the edge of where rays can go)
    if (!(std::fabs(reach(alpha) - target) < std::max(0.05, 0.02 * r))) return std::nullopt;
    return screenPoint(er * -std::cos(alpha) + et * std::sin(alpha), size);
}

Vec3 POVCamera::ray(Point point, Size size) const {
    const double tanHalf = std::tan(fov / 2);
    const double aspect = size.width / size.height;
    const double ux = point.x / size.width * 2 - 1;
    const double uy = 1 - point.y / size.height * 2;
    Vec3 r, u;
    screenBasis(r, u);
    return normalize(forward() + r * (ux * tanHalf * aspect) + u * (uy * tanHalf));
}

std::string POVCamera::pick(Point point, Size size, const ObjectStore& objects) const {
    const Vec3 er = positionDir;
    const Vec3 d = ray(point, size);
    const double cosA = -dot(d, er);
    const double sinA = std::sqrt(std::max(0.0, 1 - cosA * cosA));
    const Vec3 et = sinA > 1e-4 ? (d + er * cosA) * (1 / sinA) : normalize(cross(er, {0, 1, 0}));
    std::string found;
    walkLight(std::acos(clamp(cosA, -1, 1)), [&](const LightPoint& a, const LightPoint& b) {
        if (a.far != b.far) return false;  // the step through the throat
        // Objects are in world coordinates, the light path is centred on the wormhole
        const Vec3 from = er * a.point.x + et * a.point.y - centerShift();
        const Vec3 to = er * b.point.x + et * b.point.y - centerShift();
        const double len = length(to - from);
        if (len <= 1e-9) return false;
        const Vec3 direction = (to - from) * (1 / len);
        const bool world = inOtherWorld != a.far;
        double bestT = kInf;
        std::string bestId;
        for (const auto& object : objects.objects) {
            if (object.inOtherWorld != world) continue;
            if (auto t = object.hitDistance(from, direction); t && *t <= len && *t < bestT) {
                bestT = *t;
                bestId = object.id;
            }
        }
        found = bestId;
        return !found.empty();
    });
    return found;
}

double POVCamera::gizmoLength(const SceneObject& object) { return std::max(1.8, object.size * 2.2); }

std::vector<GizmoSegment> POVCamera::gizmoSegments(const SceneObject& object, Size size) const {
    std::vector<GizmoSegment> segments;
    if (auto from = project(object.position, object.inOtherWorld, size)) {
        for (GizmoAxis axis : {GizmoAxis::X, GizmoAxis::Y, GizmoAxis::Z}) {
            const Vec3 tip = object.position + gizmoVector(axis) * gizmoLength(object);
            if (auto to = project(tip, object.inOtherWorld, size)) segments.push_back({axis, *from, *to});
        }
    }
    return segments;
}

std::optional<GizmoAxis> POVCamera::hitGizmo(Point point, Size size, const SceneObject& object) const {
    std::optional<GizmoAxis> bestAxis;
    double bestDistance = kInf;
    for (const auto& s : gizmoSegments(object, size)) {
        const double dx = s.to.x - s.from.x, dy = s.to.y - s.from.y;
        const double lengthSquared = dx * dx + dy * dy;
        if (lengthSquared <= 4) continue;
        const double t = clamp(((point.x - s.from.x) * dx + (point.y - s.from.y) * dy) / lengthSquared, 0, 1);
        const double distanceToLine = std::hypot(point.x - (s.from.x + t * dx), point.y - (s.from.y + t * dy));
        if (distanceToLine < 9 && distanceToLine < bestDistance) {
            bestDistance = distanceToLine;
            bestAxis = s.axis;
        }
    }
    return bestAxis;
}

std::optional<Point> POVCamera::measureDirection(Vec3 position, Vec3 vector, bool otherWorld, Size size, double& pixelsPerUnit) const {
    auto a = project(position, otherWorld, size);
    auto b = project(position + vector, otherWorld, size);
    if (!a || !b) return std::nullopt;
    const double vx = b->x - a->x, vy = b->y - a->y;
    const double len = std::sqrt(vx * vx + vy * vy);
    if (len <= 2) return std::nullopt;  // the arrow points almost at the camera
    pixelsPerUnit = len;
    return Point{vx / len, vy / len};
}

std::optional<GizmoDrag> POVCamera::beginGizmoDrag(const SceneObject& object, GizmoAxis axis, Size size) const {
    double ppu = 1;
    auto direction = measureDirection(object.position, gizmoVector(axis), object.inOtherWorld, size, ppu);
    if (!direction) return std::nullopt;
    return GizmoDrag{gizmoVector(axis), *direction, ppu, false};
}

void POVCamera::continueGizmoDrag(GizmoDrag& drag, const std::string& id, Point mouseDelta, Size size, ObjectStore& store) const {
    const SceneObject* object = nullptr;
    for (const auto& o : store.objects)
        if (o.id == id) object = &o;
    if (!object) return;
    double ppu = 1;
    if (!drag.crossed) {
        if (auto m = measureDirection(object->position, drag.vector, object->inOtherWorld, size, ppu)) {
            // Close to the throat the lens can flip the measured direction; keep the old one then
            if (m->x * drag.screenDirection.x + m->y * drag.screenDirection.y > 0) {
                drag.screenDirection = *m;
                drag.pixelsPerUnit = ppu;
            }
        }
    }
    const double pixels = mouseDelta.x * drag.screenDirection.x + mouseDelta.y * drag.screenDirection.y;
    const double units = pixels / drag.pixelsPerUnit;
    if (store.translate(id, drag.vector * units)) {
        const Vec3 crossing = store.lastCrossDirection;
        drag.vector = drag.vector - crossing * (2 * dot(drag.vector, crossing));
        drag.crossed = !drag.crossed;
    }
}

void POVCamera::look(double dx, double dy) {
    yaw -= handedness() * dx * kDragSensitivity;
    pitch = clamp(pitch + dy * kDragSensitivity, -1.5, 1.5);
}

void POVCamera::orbit(double dx, double dy) {
    const Vec3 er = positionDir;
    const double newYaw = std::atan2(er.x, er.z) - handedness() * dx * kDragSensitivity;
    double newPitch = clamp(std::asin(clamp(er.y, -1, 1)) + dy * kDragSensitivity, -1.4, 1.4);
    auto dirFor = [](double yw, double pt) { return Vec3{std::sin(yw) * std::cos(pt), std::sin(pt), std::cos(yw) * std::cos(pt)}; };
    const double areal = profile.areal(distance);
    // Would dip below the ground: keep the old height and only turn sideways
    if (!isAboveGround(dirFor(newYaw, newPitch) * areal)) newPitch = std::asin(clamp(er.y, -1, 1));
    const Vec3 newDir = dirFor(newYaw, newPitch);
    // Orbiting always keeps the wormhole in the middle of the view
    const Vec3 f = -newDir;
    yaw = std::atan2(f.x, -f.z);
    pitch = std::asin(clamp(f.y, -1, 1));
    positionDir = newDir;
    publish();
}

bool POVCamera::step(double dt) {
    Vec3 target;
    if (pressed.count(POVKey::Forward)) target += forward();
    if (pressed.count(POVKey::Back)) target -= forward();
    if (pressed.count(POVKey::Right)) target += right() * handedness();
    if (pressed.count(POVKey::Left)) target -= right() * handedness();
    if (pressed.count(POVKey::Up)) target += Vec3{0, 1, 0};
    if (pressed.count(POVKey::Down)) target -= Vec3{0, 1, 0};
    if (length(target) > 1e-9) target = normalize(target);

    // Ease toward the wanted velocity (about 0.1 s) instead of jumping to full speed
    velocity_ += (target - velocity_) * (1 - std::exp(-dt / kEaseTime));
    if (length(velocity_) < 1e-3 && length(target) < 1e-9) {
        velocity_ = {};
        return false;
    }

    const double ds = kMoveSpeed * dt;
    const Vec3 er = positionDir;
    // The radial part of the motion changes the distance to the throat, the rest swings the camera
    // around the wormhole (angle = arc length / areal radius)
    const double radial = dot(velocity_, er);
    const Vec3 tangent = velocity_ - er * radial;
    const double tangentLength = length(tangent);
    Vec3 newDir = er;
    if (tangentLength > 1e-9) {
        const double phi = tangentLength * ds / profile.areal(distance);
        newDir = normalize(er * std::cos(phi) + tangent * (std::sin(phi) / tangentLength));
    }
    const double newDistance = distance + radial * ds;

    // Do not let the camera sink below the ground; stop dead instead of sliding along it
    if (!isAboveGround(newDir * profile.areal(std::max(newDistance, 0.0)))) {
        velocity_ = {};
        return false;
    }
    // The tunnel does not reach the other world: its closed end stops the camera
    if (newDistance < 0 && !connected) {
        velocity_ = {};
        return false;
    }

    positionDir = newDir;
    if (newDistance < 0) {
        // Through the throat: arrive in the other world, still moving forward (now outward). Look
        // direction and velocity get the same reflection of their radial part.
        const Vec3 f = forward();
        const Vec3 mirrored = f - newDir * (2 * dot(f, newDir));
        yaw = std::atan2(mirrored.x, -mirrored.z);
        pitch = std::asin(clamp(mirrored.y, -1, 1));
        velocity_ = velocity_ - newDir * (2 * dot(velocity_, newDir));
        inOtherWorld = !inOtherWorld;
        distance = -newDistance;
        crossings += 1;
    } else {
        distance = std::min(newDistance, kMaxDistance);
    }
    publish();
    return true;
}

}  // namespace horizore
