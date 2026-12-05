// Versions (major.minor.fix) and release notes, for the update window (port of AppVersion and
// Release.commits in UpdateChecker.swift)
#pragma once

#include <optional>
#include <string>
#include <vector>

namespace horizore {

struct AppVersion {
    int parts[3] = {0, 0, 0};

    /// Parses "1", "1.2" or "1.2.3" (missing numbers are 0); empty if it isn't a version
    static std::optional<AppVersion> parse(const std::string& text);
    /// Compared number by number, so 1.10.0 is newer than 1.9.0
    int compare(const AppVersion& other) const;
    bool operator<(const AppVersion& o) const { return compare(o) < 0; }
    bool operator>(const AppVersion& o) const { return compare(o) > 0; }
    bool operator>=(const AppVersion& o) const { return compare(o) >= 0; }
    bool operator==(const AppVersion& o) const { return compare(o) == 0; }
    std::string toString() const;
};

/// One entry per non-empty line of the release notes, without a leading "-", "*" or a bullet. An HTML
/// line break ("<br>", "<br/>", "<br />") typed in the dashboard counts as a new line too.
std::vector<std::string> splitCommits(const std::string& notes);

/// Whether a Mac/PC whose OS version is `os` ("12.3", "10.0.22631") is new enough for a release that
/// needs `minimum` (empty = no limit)
bool meetsMinimumOS(const std::string& os, const std::string& minimum);

}  // namespace horizore
