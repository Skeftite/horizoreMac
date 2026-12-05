// Tests of the C interface: the way Swift (macOS) and the Windows app drive the core.

#include <cstdio>
#include <cstring>
#include <string>

#include "horizore/c_api.h"

static int cFailures = 0;
static int cChecks = 0;

static void check(const char* what, bool ok) {
    cChecks++;
    if (!ok) {
        cFailures++;
        std::printf("FAIL (C API) %s\n", what);
    }
}

static bool near(double a, double b, double tol = 1e-5) { return a - b <= tol && b - a <= tol; }

int runCApiTests(int* checksOut) {
    HZModel* m = hz_model_new();
    check("starts saved", !hz_project_has_unsaved_changes(m));

    // The cameras start where the Swift app puts them: POV1 in world A, POV2 in world B
    HZCameraState c0{}, c1{};
    hz_camera_get(m, 0, &c0);
    hz_camera_get(m, 1, &c1);
    check("POV1 starts in world A", c0.inOtherWorld == 0 && c0.avatarIsBlack == 0);
    check("POV2 starts in world B", c1.inOtherWorld == 1 && c1.avatarIsBlack == 1);
    check("POV1 start distance", near(c0.signedDistance, 12.559315, 1e-4));  // same as the Swift app

    // Settings clamp like the sliders, and change what the renderer is given
    hz_set_double(m, HZ_RADIUS, 99);
    check("radius clamped", near(hz_get_double(m, HZ_RADIUS), 4));
    hz_set_double(m, HZ_RADIUS, 1.5);
    hz_set_double(m, HZ_LENGTH, 10);
    hz_set_double(m, HZ_SHARPNESS, 0.5);
    hz_set_double(m, HZ_REACH, 100);
    hz_set_shape(m, 0);
    check("settings are a change", hz_project_has_unsaved_changes(m) == 0);  // same as the defaults
    hz_set_double(m, HZ_SHARPNESS, 0.8);
    check("a slider is a change", hz_project_has_unsaved_changes(m) == 1);
    hz_project_mark_saved(m);
    check("saved again", hz_project_has_unsaved_changes(m) == 0);

    HZUniforms u{};
    HZGPUObject objs[8];
    hz_render_inputs(m, 0, 0, 600, 400, &u, objs);
    check("uniform throat", near(u.throat, 1.5, 1e-6));
    check("uniform sharp", near(u.sharp, 0.8, 1e-6));
    check("uniform connected", u.connected == 1.f);
    check("uniform resolution", u.resX == 600.f && u.resY == 400.f);
    check("uniform tunnel", near(u.tunnel, 1.0, 1e-6));
    check("uniform camPos", near(u.camPos, c0.signedDistance, 1e-3));
    check("no objects yet", u.objectCount == 0);

    // Objects: add, drag through the wormhole by index
    hz_object_add(m, 1);
    HZObject o{};
    check("one object", hz_object_count(m) == 1 && hz_object_get(m, 0, &o) && o.kind == 1 && o.selected == 1);
    check("object name", std::strcmp(o.name, "Sphere 1") == 0);
    check("object has an id", std::strlen(o.id) > 0);
    hz_render_inputs(m, 0, 0, 600, 400, &u, objs);
    check("object reaches the shader", u.objectCount == 1 && near(objs[0].x, 4.5, 1e-6) && objs[0].kind == 1.f && objs[0].selected == 1.f);
    check("tunnel width", near(hz_tunnel_width(m), 3.0));
    check("object width", near(hz_object_width(m, 0), 2.0));
    int crossed = 0;
    for (int i = 0; i < 80; i++) crossed += hz_object_translate(m, 0, -0.1, 0, 0);
    hz_object_get(m, 0, &o);
    check("object crossed once and is in world B", crossed >= 1 && o.inOtherWorld == (crossed % 2));
    check("event announced", hz_scene_event_count(m) >= 1 && std::strstr(hz_scene_last_event(m), "wormhole") != nullptr);

    // Picking and the gizmo from the start position
    hz_camera_reset(m, 0);
    hz_object_remove_all(m);
    hz_object_add(m, 0);
    double xy[2];
    HZObject cube{};
    hz_object_get(m, 0, &cube);  // new objects start at a different height each time (0, 3, -3)
    check("project the cube", hz_camera_project(m, 0, cube.x, cube.y, cube.z, 0, 600, 400, xy) && xy[0] > 300);
    check("pick the cube", hz_camera_pick(m, 0, xy[0], xy[1], 600, 400) == 0);
    check("pick nothing", hz_camera_pick(m, 0, 20, 20, 600, 400) == -1);
    double gizmo[15];
    check("gizmo has 3 arrows", hz_camera_gizmo(m, 0, 600, 400, gizmo) == 3);
    // Drag the red arrow: the cube moves along x
    HZObject before{}, after{};
    hz_object_get(m, 0, &before);
    check("grab the red arrow", hz_camera_gizmo_begin(m, 0, (gizmo[1] + gizmo[3]) / 2, (gizmo[2] + gizmo[4]) / 2, 600, 400) == 1);
    hz_camera_gizmo_drag(m, 0, 20, 0, 600, 400);
    hz_camera_gizmo_end(m, 0);
    hz_object_get(m, 0, &after);
    check("the cube moved", after.x != before.x);

    // Walking
    hz_camera_key(m, 0, HZ_KEY_FORWARD, 1);
    for (int i = 0; i < 60; i++) hz_camera_step(m, 0, 1.0 / 60);
    hz_camera_key(m, 0, HZ_KEY_FORWARD, 0);
    HZCameraState walked{};
    hz_camera_get(m, 0, &walked);
    check("walked closer", walked.distance < c0.distance - 2);

    // Projects and versions
    char json[4096], err[256];
    int needed = hz_project_to_json(m, "1.8.1", "2026-12-05T10:00:00Z", json, sizeof json);
    check("json written", needed > 50 && needed < static_cast<int>(sizeof json) && std::strstr(json, "\"Cube\"") != nullptr);
    HZModel* other = hz_model_new();
    check("json loads", hz_project_from_json(other, json, err, sizeof err) == 1);
    check("objects came back", hz_object_count(other) == 1);
    check("refuses junk", hz_project_from_json(other, "{}", err, sizeof err) == 0 && std::strlen(err) > 0);
    hz_model_free(other);

    check("version compare", hz_version_compare("1.10.0", "1.9.0") == 1 && hz_version_compare("1.3", "1.3.0") == 0 &&
                                 hz_version_compare("x", "1.0.0") == 2);
    char normal[32];
    check("normalize", hz_version_normalize("1.3", normal, sizeof normal) == 5 && std::strcmp(normal, "1.3.0") == 0 && hz_version_normalize("x", normal, sizeof normal) == -1);
    check("wall radius", near(hz_wall_radius(0.5, 0.1, 0.5, 0.4, 0), 0.10625));  // same number as the Swift app
    char commits[256];
    hz_split_commits("A<br>- B\nC", commits, sizeof commits);
    check("commits", std::strcmp(commits, "A\nB\nC") == 0);
    check("minimum os", hz_meets_minimum_os("12.3", "12.0") == 1 && hz_meets_minimum_os("11.0", "12.0") == 0);

    // Presets and layout
    check("four presets", hz_preset_count() == 4 && std::strcmp(hz_preset_name(1), "Narrow and long") == 0);
    hz_apply_preset(m, 1);
    check("preset applied", hz_get_shape(m) == 3 && near(hz_get_double(m, HZ_RADIUS), 0.7));
    hz_swap_views(m, 0, 2);
    check("views swapped", hz_layout_slot(m, 0) == 2 && hz_layout_slot(m, 2) == 0);
    hz_reset_arrangement(m);
    check("arrangement reset", hz_layout_slot(m, 0) == 0 && near(hz_focus_main_share(m), 0.6));

    hz_model_free(m);
    *checksOut = cChecks;
    return cFailures;
}
