// Objects that can be pushed through the wormhole (port of SceneObjects.swift)
#pragma once

#include <optional>
#include <string>
#include <vector>

#include "vec.hpp"
#include "wormhole.hpp"

namespace horizore {

enum class ObjectKind { Cube = 0, Sphere = 1, Cylinder = 2 };

const char* kindName(ObjectKind kind);
bool kindFromName(const std::string& name, ObjectKind& out);

struct SceneObject {
    std::string id;
    ObjectKind kind = ObjectKind::Cube;
    std::string name;
    bool inOtherWorld = false;
    /// Position in the coordinates of the world it is in (x right, y up, z toward the viewer at the
    /// start), measured from the wormhole's usual centre, 2 above the ground over the pit.
    Vec3 position;
    /// Half edge of the cube, radius of the sphere, radius and half height of the cylinder
    double size = 1;

    /// Half extents of the bounding box, used for picking and for keeping objects above the floor
    Vec3 halfExtents() const;
    /// How far it reaches sideways from its centre (its width is twice this)
    double sidewaysExtent() const;
    /// Distance along a straight ray (unit `d`) to where it enters this object, if it does
    std::optional<double> hitDistance(Vec3 origin, Vec3 d) const;
};

/// The objects in both worlds plus the current selection
class ObjectStore {
public:
    static constexpr int maxObjects = 8;
    /// Floor height relative to the wormhole's usual centre (must match GROUND in the shader)
    static constexpr double floorLevel = -2.0;

    std::vector<SceneObject> objects;
    std::string selectedID;  // empty = nothing selected
    /// Narrowest open radius of the tunnel; an object whose centre gets closer than this falls in
    double throat = 1.5;
    /// Whether the tunnel reaches the other world. If not, objects pushed in bounce back out.
    bool connected = true;
    TunnelPit pit;

    /// Bumped whenever something worth announcing happens (see `lastEvent`)
    int eventCount = 0;
    std::string lastEvent;
    /// Direction (from the wormhole centre) through which the last object crossed
    Vec3 lastCrossDirection{1, 0, 0};

    const SceneObject* selected() const;
    bool canAdd() const { return static_cast<int>(objects.size()) < maxObjects; }

    /// Creates an object in world A, beside the wormhole mouth at the same height
    void add(ObjectKind kind);
    void remove(const std::string& id);
    void removeSelected();
    void removeAll();
    void select(const std::string& id) { selectedID = id; }
    void duplicateSelected();
    /// Puts the selected object back where new objects start, in world A
    void resetSelected();
    /// Pushes the selected object into the mouth along the line to the centre
    void sendSelectedThroughWormhole();
    void resizeSelected(double amount);
    void setSize(const std::string& id, double size);
    /// Moves an object by `delta`. Returns true when it fell through into the other world.
    bool translate(const std::string& id, Vec3 delta);
    /// Puts an object at an exact position
    bool setPosition(const std::string& id, Vec3 position);
    /// Replaces all objects with ones loaded from a project file
    void load(std::vector<SceneObject> loaded);

private:
    int spawnCount_ = 0;
    int nextId_ = 1;
    std::string newId() { return "obj-" + std::to_string(nextId_++); }
    SceneObject* find(const std::string& id);
    double floorFor(const SceneObject& o, Vec3 p) const;
    bool place(SceneObject& o, Vec3 target);
};

}  // namespace horizore
