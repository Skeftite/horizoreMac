// Tests of the shared core. The numbers marked "Swift" were printed by the Mac app's own Swift code
// (WormholeProfile, calculateWormholeRadius, AppModel.tunnelPit, ObjectStore, POVCamera, AppVersion),
// so passing them means the C++ core computes the same as the app the look comes from.

#include <cstdio>
#include <string>

#include "horizore/camera.hpp"
#include "horizore/model.hpp"
#include "horizore/objects.hpp"
#include "horizore/project.hpp"
#include "horizore/version.hpp"
#include "horizore/wormhole.hpp"

using namespace horizore;

int runCApiTests(int* checksOut);
int runGoldenTests(int* checksOut);

static int failures = 0;
static int checks = 0;

static void expectNear(const char* what, double got, double want, double tol = 1e-5) {
    checks++;
    if (!(std::fabs(got - want) <= tol)) {
        failures++;
        std::printf("FAIL %s: got %.6f, want %.6f\n", what, got, want);
    }
}

static void expect(const char* what, bool ok) {
    checks++;
    if (!ok) {
        failures++;
        std::printf("FAIL %s\n", what);
    }
}

static void expectText(const char* what, const std::string& got, const std::string& want) {
    checks++;
    if (got != want) {
        failures++;
        std::printf("FAIL %s: got \"%s\", want \"%s\"\n", what, got.c_str(), want.c_str());
    }
}

static void testProfile() {
    struct Row {
        Shape shape;
        double sharpness, length;
        double want[6];
    };
    // Swift: WormholeProfile(throat: 0.7).areal at l = 0, 0.3, 1, 4.5, 12, 30
    const Row rows[] = {
        {Shape::Hourglass, 0.5, 10, {0.7, 0.7, 0.838313, 3.974992, 11.472, 29.472}},
        {Shape::Hourglass, 0.0, 16.7, {0.7, 0.7, 0.709352, 3.067143, 10.465482, 28.465}},
        {Shape::Hourglass, 1.0, 4, {0.7, 0.75339, 1.444, 4.944, 12.444, 30.444}},
        {Shape::Hourglass, 0.3, 0, {0.7, 0.98, 1.68, 5.18, 12.68, 30.68}},
        {Shape::FlaredFunnel, 0.5, 10, {0.7, 0.7, 0.959055, 4.192913, 11.614849, 29.571842}},
        {Shape::FlaredFunnel, 0.0, 16.7, {0.7, 0.7, 0.719184, 3.73125, 11.186922, 29.173399}},
        {Shape::FlaredFunnel, 1.0, 4, {0.7, 0.8, 1.5, 5.0, 12.5, 30.5}},
        {Shape::FlaredFunnel, 0.3, 0, {0.7, 1.0, 1.7, 5.2, 12.7, 30.7}},
        {Shape::Exponential, 0.5, 10, {0.7, 0.7, 0.917481, 4.308015, 11.808, 29.808}},
        {Shape::Exponential, 0.0, 16.7, {0.7, 0.7, 0.709352, 3.067143, 10.465482, 28.465}},
        {Shape::Exponential, 1.0, 4, {0.7, 0.75339, 1.444, 4.944, 12.444, 30.444}},
        {Shape::Exponential, 0.3, 0, {0.7, 0.98, 1.68, 5.18, 12.68, 30.68}},
        {Shape::Cylindrical, 0.5, 10, {0.7, 0.7, 0.7, 2.653017, 10.147, 28.147}},
        {Shape::Cylindrical, 0.0, 16.7, {0.7, 0.7, 0.7, 1.157854, 8.310275, 26.31}},
        {Shape::Cylindrical, 1.0, 4, {0.7, 0.7, 0.845574, 4.344, 11.844, 29.844}},
        {Shape::Cylindrical, 0.3, 0, {0.7, 0.98, 1.68, 5.18, 12.68, 30.68}},
    };
    const double ls[6] = {0, 0.3, 1, 4.5, 12, 30};
    for (const Row& row : rows) {
        WormholeProfile p;
        p.shape = row.shape;
        p.sharpness = row.sharpness;
        p.throat = 0.7;
        p.flat = WormholeProfile::flatFor(row.length, row.shape);
        p.tunnel = WormholeProfile::tunnelAmount(row.length);
        for (int i = 0; i < 6; i++) {
            std::string name = std::string("areal ") + shapeName(row.shape) + " s" + std::to_string(row.sharpness) + " l" + std::to_string(ls[i]);
            expectNear(name.c_str(), p.areal(ls[i]), row.want[i]);
        }
    }

    // Swift: calculateWormholeRadius(minR 0.1, maxR 0.5, sharpness 0.4) at u = 0, 0.2, 0.5, 0.8, 1
    const double want[4][5] = {
        {0.1, 0.100026, 0.10625, 0.204858, 0.5},
        {0.1, 0.100336, 0.118946, 0.24985, 0.5},
        {0.1, 0.105727, 0.134826, 0.254014, 0.5},
        {0.1, 0.1, 0.1, 0.224332, 0.5},
    };
    const double us[5] = {0, 0.2, 0.5, 0.8, 1};
    for (int s = 0; s < 4; s++)
        for (int i = 0; i < 5; i++) expectNear("wallRadius", wallRadius(us[i], 0.1, 0.5, 0.4, static_cast<Shape>(s)), want[s][i]);
}

static void testPit() {
    AppModel m;
    m.tunnelRadius = 0.7048857;  // the Radius and Sharpness the Swift numbers were taken with
    m.tunnelSharpness = 0;
    // Swift: depth, spread, pointedness, shade, drop, open radius, peak reach, opening
    const double rows[][9] = {
        {0, 0.050752, 2.4671, 0, 0.14, 2.050752, 0.704886, 0, 0},
        {25, 0.871239, 2.4671, 0.5, 0.245, 2.871239, 0.704886, 50, 0},
        {49, 1.658906, 2.4671, 0.98, 0.3458, 3.658906, 0.704886, 98, 0},
        {50, 1.691726, 2.4671, 1, 0.35, 3.435319, 0.105733, 100, 0},
        {55, 1.644357, 2.4671, 1, 0.3402, 2.738995, 0.165648, 100, 0.1},
        {60, 1.515786, 2.4671, 1, 0.3136, 1.493157, 0.225563, 100, 0.2},
        {70, 1.096238, 2.4671, 1, 0.2268, 0, 0.345394, 100, 0.4},
        {85, 0.365413, 2.4671, 1, 0.0756, 0, 0.52514, 100, 0.7},
        {100, 0, 2.4671, 1, 0, 0, 0.704886, 100, 1},
    };
    for (const auto& r : rows) {
        m.tunnelReach = r[0];
        const TunnelPit p = m.tunnelPit();
        expectNear("pit depth", p.depth, r[1]);
        expectNear("pit spread", p.spread, r[2]);
        expectNear("pit pointedness", p.pointedness, r[3]);
        expectNear("pit shade", p.shade, r[4]);
        expectNear("pit drop", p.drop, r[5]);
        expectNear("open radius", m.openRadius(), r[6]);
        expectNear("peak reach", m.peakReach(), r[7]);
        expectNear("opening", m.tunnelOpening(), r[8]);
    }
}

static void testObjects() {
    struct Row {
        double size;
        ObjectKind kind;
        int crossed;
        bool world;
        double x;
        int events;
    };
    // Radius 0.5 (tunnel 1.0 wide), pushed 40 steps of 0.1 toward the centre from x = 3. The rows that do
    // not cross are the 1.8.1 Swift numbers. The small cube crosses at x = 0.4 and comes out at the mirror
    // image (x = 0.6, no jump), then keeps going outward: 0.6 + 14 * 0.1 = 2.0 (the 1.8.1 code pushed it
    // clear of the mouth instead, which made it jump)
    const Row rows[] = {
        {1.0, ObjectKind::Cube, 0, false, 1.5, 1},
        {0.3, ObjectKind::Cube, 1, true, 2.0, 1},
        {0.6, ObjectKind::Sphere, 0, false, 1.1, 1},
        {0.9, ObjectKind::Cylinder, 0, false, 1.13, 1},
    };
    for (const Row& row : rows) {
        ObjectStore store;
        store.throat = 0.5;
        store.connected = true;
        store.add(row.kind);
        const std::string id = store.objects[0].id;
        store.setSize(id, row.size);
        store.setPosition(id, {3, 0, 0});
        int crossed = 0;
        // Like a gizmo drag: the step is mirrored each time the object crosses, so it keeps going away from
        // the mouth it came out of (see POVCamera::continueGizmoDrag)
        Vec3 step{-0.1, 0, 0};
        for (int i = 0; i < 40; i++) {
            if (store.translate(id, step)) {
                crossed++;
                step = step - store.lastCrossDirection * (2 * dot(step, store.lastCrossDirection));
            }
        }
        const SceneObject& o = store.objects[0];
        expect("crossed count", crossed == row.crossed);
        expect("world", o.inOtherWorld == row.world);
        expectNear("object x", o.position.x, row.x);
        expectNear("object y", o.position.y, 0);
        expect("events", store.eventCount == row.events);
    }

    // The message of a too-wide object names both widths
    ObjectStore store;
    store.throat = 0.5;
    store.add(ObjectKind::Cube);
    const std::string id = store.objects[0].id;
    store.setPosition(id, {3, 0, 0});
    for (int i = 0; i < 40; i++) store.translate(id, {-0.1, 0, 0});
    expectText("too big message", store.lastEvent,
               "Cube 1 is 2.0 wide, but the tunnel is only 1.0 wide at its narrowest. Make it smaller or widen the Radius.");

    // A tunnel that does not reach the other world bounces objects back
    ObjectStore closed;
    closed.throat = 1.5;
    closed.connected = false;
    closed.add(ObjectKind::Sphere);
    closed.setSize(closed.objects[0].id, 0.5);
    closed.setPosition(closed.objects[0].id, {1.0, 0, 0});
    expect("bounced stays in its world", !closed.objects[0].inOtherWorld);
    expect("bounced outward", closed.objects[0].position.x > 1.5);
}

static void testCamera() {
    POVCamera cam;
    cam.profile = {Shape::Hourglass, 0.5, 1.5, 0.5, 1};
    cam.reset();
    const Size size{600, 400};
    struct P {
        Vec3 pt;
        bool other;
        bool visible;
        double x, y;
    };
    // Swift: POVCamera.project from the start position
    const P points[] = {
        {{4.5, 0, 0}, false, true, 432.785816, 200},
        {{0, 0, 0}, true, false, 0, 0},
        {{2, 1, -3}, true, true, 324.028895, 187.985552},
        {{-3, 0.5, 2}, false, true, 197.90607, 182.984345},
    };
    for (const P& p : points) {
        auto s = cam.project(p.pt, p.other, size);
        expect("project visible", s.has_value() == p.visible);
        if (s && p.visible) {
            expectNear("project x", s->x, p.x, 1e-4);
            expectNear("project y", s->y, p.y, 1e-4);
        }
    }
    expectNear("start distance", cam.distance, 12.559315);
    expectNear("start dir z", cam.positionDir.z, 1.0);

    cam.pressed = {POVKey::Forward};
    for (int i = 0; i < 120; i++) cam.step(1.0 / 60);
    expectNear("walked distance", cam.distance, 3.018805, 1e-4);
    expect("walked still in world A", !cam.inOtherWorld);

    cam.pressed = {POVKey::Forward, POVKey::Right};
    for (int i = 0; i < 60; i++) cam.step(1.0 / 60);
    expectNear("walked more distance", cam.distance, 3.189738, 1e-4);
    expectNear("walked more dir x", cam.positionDir.x, 0.975161, 1e-4);
    expectNear("walked more dir z", cam.positionDir.z, -0.221498, 1e-4);

    cam.pressed.clear();
    cam.reset();
    cam.orbit(40, -25);
    expectNear("orbit yaw", cam.yaw, 0.24);
    expectNear("orbit pitch", cam.pitch, 0.0);
    expectNear("orbit dir x", cam.positionDir.x, -0.237703);
    expectNear("orbit dir z", cam.positionDir.z, 0.971338);

    // Picking the cube that was drawn at (432.8, 200)
    ObjectStore store;
    cam.reset();
    store.add(ObjectKind::Cube);
    expect("pick hits the cube", cam.pick({432.785816, 200}, size, store) == store.objects[0].id);
    expect("pick misses empty space", cam.pick({50, 50}, size, store).empty());
}

static void testModelAndProject() {
    AppModel a;
    a.tunnelLength = 16.7;
    a.tunnelRadius = 0.7;
    a.tunnelSharpness = 0;
    a.spaceColor = "#000000";
    a.minimapLayout = MinimapLayout::Stacked;
    a.syncTunnel();
    a.scene.add(ObjectKind::Cube);
    a.scene.add(ObjectKind::Sphere);
    a.scene.translate(a.scene.objects[1].id, {0, 0, 2});

    const std::string json = projectToJson(a, "1.8.1", "2026-12-05T10:00:00Z");
    expect("json has format", json.find("\"format\": 1") != std::string::npos);
    expect("json has shape", json.find("\"shape\": \"Hourglass\"") != std::string::npos);

    AppModel b;
    std::string error;
    expect("project loads", projectFromJson(b, json, error));
    expectText("round trip", projectSnapshot(b), projectSnapshot(a));
    expect("objects came back", b.scene.objects.size() == 2 && b.scene.objects[1].position.z == 2.0);
    expect("layout came back", b.minimapLayout == MinimapLayout::Stacked);

    // Only real changes count; the save date and the cameras do not
    AppModel c;
    const std::string before = projectSnapshot(c);
    c.povCamera.turnAround();
    c.povCamera.jump(true);
    expectText("camera move is no change", projectSnapshot(c), before);
    c.tunnelSharpness = 1;
    expect("slider change is a change", projectSnapshot(c) != before);
    c.tunnelSharpness = 0.5;
    expectText("put back", projectSnapshot(c), before);

    // A file from a newer Horizore, and files that are not projects
    AppModel d;
    expect("newer format refused", !projectFromJson(d, R"({"format": 2, "appVersion": "9.0.0", "x": 1})", error));
    expectText("newer format message", error, "This project was saved by a newer Horizore (9.0.0). Update Horizore to open it.");
    expect("not json refused", !projectFromJson(d, "not json", error));
    expect("missing keys refused", !projectFromJson(d, R"({"format": 1})", error));
    expectText("nothing changed after refusals", projectSnapshot(d), before);

    // Out-of-range values are brought back into range
    AppModel e;
    const char* wild = R"({"format":1,"appVersion":"1","savedAt":"x","shape":"Nope","sharpness":9,"length":-4,"radius":100,"reach":500,
        "spaceColor":"red","minimapLayout":"Nope","objects":[{"kind":"Cube","name":"A","inOtherWorld":false,"position":[1,2,3],"size":99}]})";
    expect("wild values load", projectFromJson(e, wild, error));
    expectNear("sharpness clamped", e.tunnelSharpness, 1);
    expectNear("length clamped", e.tunnelLength, 0);
    expectNear("radius clamped", e.tunnelRadius, 4);
    expectNear("reach clamped", e.tunnelReach, 100);
    expectText("bad colour ignored", e.spaceColor, kDefaultSpaceColor);
    expectNear("size clamped", e.scene.objects[0].size, 2.5);
}

static void testVersion() {
    auto gt = [](const char* a, const char* b) { return *AppVersion::parse(a) > *AppVersion::parse(b); };
    expect("1.10.0 > 1.9.0", gt("1.10.0", "1.9.0"));  // Swift: true
    expect("1.3 == 1.3.0", !gt("1.3", "1.3.0") && !gt("1.3.0", "1.3"));  // Swift: not newer
    expect("2.0.0 > 1.99.99", gt("2.0.0", "1.99.99"));  // Swift: true
    expect("bad versions", !AppVersion::parse("1.2.x") && !AppVersion::parse("") && !AppVersion::parse("1.2.3.4"));

    const auto commits = splitCommits("- Fix cube flicker\n\n* Add object panel\n\xE2\x80\xA2 **Faster** Preview\nPlain line\n   ");
    expect("commit count", commits.size() == 4);
    expectText("commit 1", commits[0], "Fix cube flicker");
    expectText("commit 3", commits[2], "**Faster** Preview");
    const auto br = splitCommits("A<br>B<BR />C<br/>D");
    expect("br split", br.size() == 4 && br[3] == "D");
    expect("os check", meetsMinimumOS("12.3", "12.0") && !meetsMinimumOS("11.6", "12.0") && meetsMinimumOS("1", ""));
}

int main() {
    testProfile();
    testPit();
    testObjects();
    testCamera();
    testModelAndProject();
    testVersion();
    int cChecks = 0;
    failures += runCApiTests(&cChecks);
    checks += cChecks;
    int gChecks = 0;
    failures += runGoldenTests(&gChecks);
    checks += gChecks;
    std::printf("%d checks, %d failed\n", checks, failures);
    return failures == 0 ? 0 : 1;
}
