#include "horizore/version.hpp"

#include <cctype>

namespace horizore {

std::optional<AppVersion> AppVersion::parse(const std::string& text) {
    // Trim spaces
    size_t b = text.find_first_not_of(" \t\r\n");
    size_t e = text.find_last_not_of(" \t\r\n");
    if (b == std::string::npos) return std::nullopt;
    const std::string s = text.substr(b, e - b + 1);

    AppVersion v;
    int count = 0;
    size_t i = 0;
    while (i <= s.size()) {
        size_t dot = s.find('.', i);
        const std::string piece = s.substr(i, dot == std::string::npos ? std::string::npos : dot - i);
        if (piece.empty() || count >= 3) return std::nullopt;
        for (char c : piece)
            if (!std::isdigit(static_cast<unsigned char>(c))) return std::nullopt;
        if (piece.size() > 9) return std::nullopt;
        v.parts[count++] = std::stoi(piece);
        if (dot == std::string::npos) break;
        i = dot + 1;
    }
    return count >= 1 ? std::optional<AppVersion>(v) : std::nullopt;
}

int AppVersion::compare(const AppVersion& other) const {
    for (int i = 0; i < 3; i++) {
        if (parts[i] != other.parts[i]) return parts[i] < other.parts[i] ? -1 : 1;
    }
    return 0;
}

std::string AppVersion::toString() const {
    return std::to_string(parts[0]) + "." + std::to_string(parts[1]) + "." + std::to_string(parts[2]);
}

std::vector<std::string> splitCommits(const std::string& notes) {
    // <br>, <br/> and <br /> (any case) become new lines
    std::string text;
    for (size_t i = 0; i < notes.size();) {
        if ((notes[i] == '<') && i + 3 < notes.size() + 0 &&
            std::tolower(static_cast<unsigned char>(notes[i + 1])) == 'b' &&
            std::tolower(static_cast<unsigned char>(notes[i + 2])) == 'r') {
            size_t j = i + 3;
            while (j < notes.size() && std::isspace(static_cast<unsigned char>(notes[j]))) j++;
            if (j < notes.size() && notes[j] == '/') j++;
            if (j < notes.size() && notes[j] == '>') {
                text += '\n';
                i = j + 1;
                continue;
            }
        }
        text += notes[i++];
    }

    std::vector<std::string> commits;
    size_t start = 0;
    while (start <= text.size()) {
        size_t end = text.find_first_of("\r\n", start);
        std::string line = text.substr(start, end == std::string::npos ? std::string::npos : end - start);
        // Trim spaces and drop a leading "-", "*" or bullet
        auto trim = [](std::string s) {
            size_t b = s.find_first_not_of(" \t");
            if (b == std::string::npos) return std::string();
            size_t e = s.find_last_not_of(" \t");
            return s.substr(b, e - b + 1);
        };
        line = trim(line);
        if (!line.empty()) {
            if (line[0] == '-' || line[0] == '*') line = trim(line.substr(1));
            else if (line.compare(0, 3, "\xE2\x80\xA2") == 0) line = trim(line.substr(3));  // "•"
        }
        if (!line.empty()) commits.push_back(line);
        if (end == std::string::npos) break;
        start = end + 1;
    }
    return commits;
}

bool meetsMinimumOS(const std::string& os, const std::string& minimum) {
    auto min = AppVersion::parse(minimum);
    if (!min) return true;
    auto have = AppVersion::parse(os);
    return have ? *have >= *min : true;
}

}  // namespace horizore
