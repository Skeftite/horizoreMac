// First-person camera of a POV view (port of POVCamera in POVMinimapView.swift).
//
// The camera lives at proper distance `distance` from the throat, on the side given by
// `inOtherWorld`, in direction `positionDir` as seen from the wormhole centre. The look direction is
// expressed in the coordinates of the world the camera is currently in.
#pragma once

#include <functional>
#include <optional>
#include <set>
#include <string>
#include <vector>

#include "objects.hpp"
#include "vec.hpp"
#include "wormhole.hpp"

namespace horizore {

/// Where an observer is between the two worlds (written by its POV view, read by the Preview)
struct ExplorerState {
    /// Proper distance from the throat: positive in world A, negative in world B
    double signedDistance = 12;
    /// Angle around the tunnel axis
    double azimuth = 0;
};

enum class POVKey { Forward, Back, Left, Right, Up, Down };

enum class GizmoAxis { X = 0, Y = 1, Z = 2 };
/// Named like Blender: Z is up, X is the red floor line and Y the green one (scene z)
Vec3 gizmoVector(GizmoAxis axis);

struct Size {
    double width = 0, height = 0;
};
struct Point {
    double x = 0, y = 0;
};

/// A gizmo drag in progress: which way the object moves in the world per unit of mouse travel
struct GizmoDrag {
    Vec3 vector;
    Point screenDirection;
    double pixelsPerUnit = 1;
    /// True while the object is on the other side of the wormhole from where the drag started
    bool crossed = false;
};

struct GizmoSegment {
    GizmoAxis axis;
    Point from, to;
};

class POVCamera {
public:
    static constexpr double startDistance = 12.0;
    static constexpr double groundLevel = -2.0;
    static constexpr double fov = 60.0 * 3.14159265358979323846 / 180.0;

    double yaw = 0;
    double pitch = 0;
    double distance = startDistance;
    bool inOtherWorld = false;
    /// How many times the camera has gone through the wormhole
    int crossings = 0;
    Vec3 positionDir{0, 0, 1};

    std::set<POVKey> pressed;
    WormholeProfile profile;
    /// Whether the tunnel reaches the other world
    bool connected = true;
    TunnelPit pit;
    /// World this camera starts in and returns to on reset (the second view starts in world B)
    bool homeInOtherWorld = false;
    /// Colour of this observer's own dot: white for the first view, black for the second
    bool avatarIsBlack = false;
    /// Receives the camera's progress between the worlds for the Preview
    ExplorerState* explorer = nullptr;

    Vec3 forward() const;
    Vec3 right() const;
    /// The other world is drawn mirrored, so sideways controls follow the screen
    double handedness() const { return inOtherWorld ? -1 : 1; }
    /// Signed distance for display and the shader: negative in the other world
    double signedDistance() const { return (inOtherWorld ? -1 : 1) * std::max(distance, 0.001); }
    /// Position relative to the wormhole's current centre, in its own world's coordinates
    Vec3 worldPosition() const { return positionDir * profile.areal(distance); }

    void publish();
    void reset();
    void jump(bool toOtherWorld);
    void turnAround() { yaw += 3.14159265358979323846; }
    /// Updates the pit and moves the camera's coordinates with the centre, so it stays put in the world
    void setPit(const TunnelPit& newPit);

    /// Right and up vectors exactly as the shader builds them (the other world is drawn mirrored)
    void screenBasis(Vec3& rightOut, Vec3& upOut) const;
    /// Screen position (points, origin top-left) where a point of world A or B is seen, following the
    /// light through the wormhole exactly like the shader does
    std::optional<Point> project(Vec3 worldPoint, bool otherWorld, Size size) const;
    /// Direction of the (straight) ray through a pixel
    Vec3 ray(Point point, Size size) const;
    /// The object under a pixel, if any, in either world (empty if none)
    std::string pick(Point point, Size size, const ObjectStore& objects) const;

    static double gizmoLength(const SceneObject& object);
    std::vector<GizmoSegment> gizmoSegments(const SceneObject& object, Size size) const;
    std::optional<GizmoAxis> hitGizmo(Point point, Size size, const SceneObject& object) const;
    std::optional<GizmoDrag> beginGizmoDrag(const SceneObject& object, GizmoAxis axis, Size size) const;
    /// Moves the dragged object by a mouse movement (points, y down); keeps following after it falls
    /// through, mirroring the direction so it keeps moving outward in the other world
    void continueGizmoDrag(GizmoDrag& drag, const std::string& id, Point mouseDelta, Size size, ObjectStore& store) const;

    /// Right-drag: turn the head in place
    void look(double dx, double dy);
    /// Left-drag: swing the camera around the wormhole while looking at it
    void orbit(double dx, double dy);
    /// Walks with the held keys for `dt` seconds; returns true if the camera moved
    bool step(double dt);

private:
    struct LightPoint {
        Vec2 point;
        double psi;
        bool far;
    };
    Vec3 velocity_;

    Vec3 centerShift() const { return {0, pit.drop, 0}; }
    void place(Vec3 relativeToCentre);
    void placeAtStart() { place(Vec3{0, 0, startDistance} + centerShift()); }
    bool isAboveGround(Vec3 p) const;
    std::optional<Point> screenPoint(Vec3 d, Size size) const;
    std::optional<Point> measureDirection(Vec3 position, Vec3 vector, bool otherWorld, Size size, double& pixelsPerUnit) const;
    /// Follows the light ray that leaves the camera at angle `alpha` from the inward radial direction,
    /// step by step exactly like `traceRay` in the shader, and hands each straight piece to `visit`
    /// (return true to stop)
    void walkLight(double alpha, const std::function<bool(const LightPoint&, const LightPoint&)>& visit) const;
};

}  // namespace horizore
