#include "horizore/wormhole.hpp"

#include <cstring>

namespace horizore {

const char* shapeName(Shape shape) {
    switch (shape) {
        case Shape::Hourglass: return "Hourglass";
        case Shape::FlaredFunnel: return "Flared Funnel";
        case Shape::Exponential: return "Exponential";
        case Shape::Cylindrical: return "Cylindrical";
    }
    return "Hourglass";
}

bool shapeFromName(const std::string& name, Shape& out) {
    for (Shape s : {Shape::Hourglass, Shape::FlaredFunnel, Shape::Exponential, Shape::Cylindrical}) {
        if (name == shapeName(s)) {
            out = s;
            return true;
        }
    }
    return false;
}

double wallRadius(double u, double minR, double maxR, double sharpness, Shape shape) {
    const double t = clamp(u, 0, 1);
    const double s = clamp(sharpness, 0, 1);
    switch (shape) {
        case Shape::Hourglass:
            return minR + (maxR - minR) * std::pow(t, 2 + 10 * s);
        case Shape::FlaredFunnel:
            return minR + (maxR - minR) * std::pow(t, 1.2 + 8 * s);
        case Shape::Exponential: {
            const double k = 1.5 + 8 * s;
            const double val = (std::exp(k * t) - 1) / std::max(0.001, std::exp(k) - 1);
            return minR + (maxR - minR) * val;
        }
        case Shape::Cylindrical: {
            const double flareStart = 0.3 + 0.62 * s;
            if (t < flareStart) return minR;
            const double rel = (t - flareStart) / (1 - flareStart);
            return minR + (maxR - minR) * rel * rel;
        }
    }
    return minR;
}

double WormholeProfile::tunnelAmount(double length) {
    const double x = clamp(length / 4, 0, 1);
    return x * x * (3 - 2 * x);
}

double WormholeProfile::flatFor(double length, Shape shape) {
    return length * (shape == Shape::Cylindrical ? 0.2 : 0.05);
}

double WormholeProfile::areal(double l) const {
    const double b = throat;
    const double d = std::max(std::fabs(l) - flat, 0.0);
    auto flare = [&](double w) {
        const double width = std::max(w * tunnel, 0.02);
        return b + d - width * (1 - std::exp(-d / width));
    };
    switch (shape) {
        case Shape::Hourglass:
            return flare(b * mix(2.0, 0.08, sharpness));
        case Shape::FlaredFunnel: {
            const double p = mix(1.0, mix(2.0, 1.0, sharpness), tunnel);
            return std::pow(std::pow(b, p) + std::pow(d, p), 1 / p);
        }
        case Shape::Exponential:
            return flare(b * mix(2.0, 0.08, sharpness * (2 - sharpness)));
        case Shape::Cylindrical:
            return flare(b * mix(1.5, 0.08, sharpness));
    }
    return b;
}

double TunnelPit::depthAt(double x, double z) const {
    if (depth <= 1e-4) return 0;
    const double k = 2 - pointedness;
    return depth * std::exp(-std::pow(std::hypot(x, z) / spread, k));
}

const Preset* presets(int& count) {
    static const Preset all[] = {
        {"Standard", Shape::Hourglass, 0.5, 10, 1.5},
        {"Narrow and long", Shape::Cylindrical, 0.3, 26, 0.7},
        {"Wide and short", Shape::Hourglass, 0.7, 5, 3.2},
        {"Sharp funnel", Shape::FlaredFunnel, 1.0, 12, 1.8},
    };
    count = 4;
    return all;
}

}  // namespace horizore
