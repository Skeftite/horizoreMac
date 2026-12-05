// The wormhole's shape: throat profile r(l), the pit in the ground, and the presets.
// Same formulas as WormholeProfile / TunnelPit / calculateWormholeRadius in the Swift app and as
// `rad` / `pitDepth` in the POV shader.
#pragma once

#include <string>

#include "vec.hpp"

namespace horizore {

enum class Shape { Hourglass = 0, FlaredFunnel = 1, Exponential = 2, Cylindrical = 3 };

const char* shapeName(Shape shape);
/// Parses "Hourglass", "Flared Funnel", "Exponential" or "Cylindrical"
bool shapeFromName(const std::string& name, Shape& out);

/// Tunnel wall radius at `u` (0 = the throat, 1 = where it meets the sheet). Sharpness is how
/// abruptly the tube turns into the sheet: 0 widens gradually (very smooth), 1 stays a narrow tube
/// and flares only at the sheet, meeting it at a corner (very sharp).
double wallRadius(double u, double minR, double maxR, double sharpness, Shape shape);

/// The throat profile r(l), computed exactly like `rad` in the shader
struct WormholeProfile {
    Shape shape = Shape::Hourglass;
    double sharpness = 0.5;
    double throat = 1.5;
    double flat = 0.5;
    /// How much of a tunnel there is: 1 from length 4 up, 0 at length 0 (worlds glued directly)
    double tunnel = 1.0;

    /// 0...1 tunnel amount for a tunnel length (eased, so it fades out below length 4)
    static double tunnelAmount(double length);
    /// Length of the constant-radius part of the throat for a tunnel length
    static double flatFor(double length, Shape shape);
    /// Areal radius at proper distance `l` from the throat
    double areal(double l) const;
};

/// The pit in each world's ground under the wormhole, and where the wormhole's centre is.
struct TunnelPit {
    /// How far the pit's tip is below the ground (0 = flat ground)
    double depth = 0;
    /// Radius of the pit's base
    double spread = 3.75;
    /// 0 is a round puddle, 1 a funnel with a pointed tip
    double pointedness = 1;
    /// How much darker the pit's floor is (0...1)
    double shade = 0;
    /// How far the wormhole's centre is below its usual place
    double drop = 0;

    Vec3 center() const { return {0, -drop, 0}; }
    /// How far the ground is pushed down at a horizontal position (x, z)
    double depthAt(double x, double z) const;
    bool operator==(const TunnelPit& o) const {
        return depth == o.depth && spread == o.spread && pointedness == o.pointedness && shade == o.shade && drop == o.drop;
    }
    bool operator!=(const TunnelPit& o) const { return !(*this == o); }
};

struct Preset {
    const char* name;
    Shape shape;
    double sharpness, length, radius;
};
/// Standard, Narrow and long, Wide and short, Sharp funnel
const Preset* presets(int& count);

}  // namespace horizore
