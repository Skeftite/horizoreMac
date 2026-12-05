#include "horizore/project.hpp"

#include <cctype>

#include "json.hpp"

namespace horizore {

using json = nlohmann::json;

namespace {

bool isHexColor(const std::string& s) {
    if (s.size() != 7 || s[0] != '#') return false;
    for (size_t i = 1; i < 7; i++)
        if (!std::isxdigit(static_cast<unsigned char>(s[i]))) return false;
    return true;
}

json build(const AppModel& m, const std::string& appVersion, const std::string& savedAt) {
    json objects = json::array();
    for (const auto& o : m.scene.objects) {
        objects.push_back({
            {"kind", kindName(o.kind)},
            {"name", o.name},
            {"inOtherWorld", o.inOtherWorld},
            {"position", {o.position.x, o.position.y, o.position.z}},
            {"size", o.size},
        });
    }
    return {
        {"format", kProjectFormat},
        {"appVersion", appVersion},
        {"savedAt", savedAt},
        {"shape", shapeName(m.wormholeShape)},
        {"sharpness", m.tunnelSharpness},
        {"length", m.tunnelLength},
        {"radius", m.tunnelRadius},
        {"reach", m.tunnelReach},
        {"spaceColor", m.spaceColor},
        {"minimapLayout", layoutName(m.minimapLayout)},
        {"objects", objects},
    };
}

}  // namespace

std::string projectToJson(const AppModel& model, const std::string& appVersion, const std::string& savedAt) {
    return build(model, appVersion, savedAt).dump(2) + "\n";
}

std::string projectSnapshot(const AppModel& model) { return build(model, "", "").dump(); }

bool projectFromJson(AppModel& model, const std::string& text, std::string& error) {
    json j = json::parse(text, nullptr, /*allow_exceptions*/ false);
    if (j.is_discarded() || !j.is_object()) {
        error = "This file isn't a Horizore project (it can't be read as JSON).";
        return false;
    }
    // Read the format number first: a file from a newer Horizore may not fit this version's
    // structure, and deserves a clear message instead of a decoding error
    if (j.contains("format") && j["format"].is_number_integer() && j["format"].get<int>() > kProjectFormat) {
        std::string from = j.value("appVersion", std::string());
        error = "This project was saved by a newer Horizore (" + (from.empty() ? std::string("a newer version") : from) +
                "). Update Horizore to open it.";
        return false;
    }
    for (const char* key : {"shape", "sharpness", "length", "radius", "reach", "spaceColor", "minimapLayout", "objects"}) {
        if (!j.contains(key)) {
            error = std::string("This file isn't a valid Horizore project (missing \"") + key + "\").";
            return false;
        }
    }

    Shape shape = model.wormholeShape;
    MinimapLayout layout = model.minimapLayout;
    std::vector<SceneObject> loaded;
    try {
        if (!shapeFromName(j["shape"].get<std::string>(), shape)) shape = model.wormholeShape;
        if (!layoutFromName(j["minimapLayout"].get<std::string>(), layout)) layout = model.minimapLayout;
        int n = 0;
        for (const auto& o : j["objects"]) {
            if (n >= ObjectStore::maxObjects) break;
            SceneObject object;
            if (!kindFromName(o.at("kind").get<std::string>(), object.kind)) continue;
            const auto& pos = o.at("position");
            if (!pos.is_array() || pos.size() != 3) continue;
            object.name = o.at("name").get<std::string>();
            object.inOtherWorld = o.at("inOtherWorld").get<bool>();
            object.position = {pos[0].get<double>(), pos[1].get<double>(), pos[2].get<double>()};
            object.size = clamp(o.at("size").get<double>(), 0.3, 2.5);
            loaded.push_back(object);
            n++;
        }
        model.tunnelSharpness = clamp(j["sharpness"].get<double>(), 0, 1);
        model.tunnelLength = clamp(j["length"].get<double>(), 0, 30);
        model.tunnelRadius = clamp(j["radius"].get<double>(), 0.5, 4);
        model.tunnelReach = clamp(j["reach"].get<double>(), 0, 100);
        const std::string color = j["spaceColor"].get<std::string>();
        if (isHexColor(color)) model.spaceColor = color;
    } catch (const json::exception&) {
        error = "This file isn't a valid Horizore project (a value has the wrong type).";
        return false;
    }
    model.wormholeShape = shape;
    model.minimapLayout = layout;
    model.scene.load(std::move(loaded));
    model.syncTunnel();
    return true;
}

}  // namespace horizore
