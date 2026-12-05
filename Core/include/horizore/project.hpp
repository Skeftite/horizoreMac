// Horizore project files (.whsf): readable JSON with the wormhole settings, Space Colour, layout and
// objects. Same format as the Mac app's HorizoreProject, so a file opens on both systems.
#pragma once

#include <string>

#include "model.hpp"

namespace horizore {

/// The newest file format this version can read
constexpr int kProjectFormat = 1;

/// The model's contents as a pretty-printed .whsf (`appVersion` and `savedAt` ISO 8601 UTC are
/// written into it)
std::string projectToJson(const AppModel& model, const std::string& appVersion, const std::string& savedAt);

/// A string that is equal for two models exactly when their saved contents are equal (ignores the save
/// date and app version, and moving the cameras). Used to know whether quitting should ask to save.
std::string projectSnapshot(const AppModel& model);

/// Loads a .whsf into the model (values kept within what the controls allow). Returns false and sets
/// `error` (a message for the user) if the file can't be read; the model is left alone then.
bool projectFromJson(AppModel& model, const std::string& json, std::string& error);

}  // namespace horizore
