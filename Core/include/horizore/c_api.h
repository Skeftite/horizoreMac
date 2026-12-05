/* C interface of the Horizore core, for Swift (macOS), C# / Win32 (Windows) or anything that can call
 * C. All state lives in one opaque HZModel. Indexes: camera 0 = POV1, 1 = POV2; objects are numbered
 * in the order they were added. Strings returned by `hz_*` are valid until the next call on the same
 * model. */
#ifndef HORIZORE_C_API_H
#define HORIZORE_C_API_H

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32) && defined(HORIZORE_SHARED)
#define HZ_API __declspec(dllexport)
#else
#define HZ_API
#endif

typedef struct HZModel HZModel;

HZ_API HZModel* hz_model_new(void);
HZ_API void hz_model_free(HZModel* m);

/* ---- Settings ---------------------------------------------------------------------------- */

enum { HZ_SHARPNESS = 0, HZ_LENGTH = 1, HZ_RADIUS = 2, HZ_REACH = 3 };
HZ_API void hz_set_double(HZModel* m, int key, double value); /* clamps to the slider's range */
HZ_API double hz_get_double(const HZModel* m, int key);
HZ_API void hz_set_shape(HZModel* m, int shape); /* 0 Hourglass, 1 Flared Funnel, 2 Exponential, 3 Cylindrical */
HZ_API int hz_get_shape(const HZModel* m);
HZ_API const char* hz_shape_name(int shape);
HZ_API void hz_set_layout(HZModel* m, int layout); /* 0 Main + side, 1 Side by side, 2 Stacked */
HZ_API int hz_get_layout(const HZModel* m);
HZ_API void hz_set_space_color(HZModel* m, const char* hex); /* "#RRGGBB" */
HZ_API const char* hz_get_space_color(HZModel* m);
HZ_API int hz_preset_count(void);
HZ_API const char* hz_preset_name(int index);
HZ_API void hz_apply_preset(HZModel* m, int index);

/* Derived from the settings */
HZ_API int hz_tunnel_connected(const HZModel* m);
HZ_API double hz_open_radius(const HZModel* m);
HZ_API double hz_peak_reach(const HZModel* m);
HZ_API double hz_tunnel_opening(const HZModel* m);
/* out = depth, spread, pointedness, shade, drop */
HZ_API void hz_pit(const HZModel* m, double out[5]);
/* Tunnel wall radius for drawing the Preview (0 = throat, 1 = sheet); the same function the core uses */
HZ_API double hz_wall_radius(double u, double minR, double maxR, double sharpness, int shape);

/* ---- Layout of the three views (0 POV1, 1 Preview, 2 POV2) -------------------------------- */

HZ_API int hz_layout_slot(const HZModel* m, int slot); /* which view is in slot 0..2 */
HZ_API double hz_layout_weight(const HZModel* m, int slot);
HZ_API double hz_focus_main_share(const HZModel* m);
HZ_API double hz_focus_side_split(const HZModel* m);
HZ_API void hz_set_layout_weights(HZModel* m, double a, double b, double c, double mainShare, double sideSplit);
HZ_API void hz_swap_views(HZModel* m, int viewA, int viewB);
HZ_API void hz_reset_arrangement(HZModel* m);
HZ_API void hz_enlarge_view(HZModel* m, int view);
HZ_API const char* hz_view_title(int view);
HZ_API const char* hz_view_subtitle(int view);

/* ---- Objects ----------------------------------------------------------------------------- */

typedef struct HZObject {
    int kind; /* 0 cube, 1 sphere, 2 cylinder */
    int inOtherWorld;
    int selected;
    double x, y, z, size;
    char name[64];
    char id[32]; /* stable while the object exists */
} HZObject;

HZ_API int hz_object_count(const HZModel* m);
HZ_API int hz_object_get(const HZModel* m, int index, HZObject* out);
HZ_API int hz_object_can_add(const HZModel* m);
HZ_API void hz_object_add(HZModel* m, int kind);
HZ_API void hz_object_select(HZModel* m, int index); /* -1 = nothing */
HZ_API int hz_object_selected_index(const HZModel* m);
HZ_API void hz_object_remove(HZModel* m, int index);
HZ_API void hz_object_remove_all(HZModel* m);
HZ_API void hz_object_duplicate_selected(HZModel* m);
HZ_API void hz_object_reset_selected(HZModel* m);
HZ_API void hz_object_send_selected_through(HZModel* m);
HZ_API void hz_object_resize_selected(HZModel* m, double amount);
HZ_API void hz_object_set_size(HZModel* m, int index, double size);
HZ_API int hz_object_set_position(HZModel* m, int index, double x, double y, double z); /* 1 if it crossed */
HZ_API int hz_object_translate(HZModel* m, int index, double dx, double dy, double dz); /* 1 if it crossed */
/* Bumped when something worth announcing happens; `hz_scene_last_event` is the message */
HZ_API int hz_scene_event_count(const HZModel* m);
HZ_API const char* hz_scene_last_event(HZModel* m);
/* The tunnel's width at its narrowest, and an object's width, for the "fits through" line */
HZ_API double hz_tunnel_width(const HZModel* m);
HZ_API double hz_object_width(const HZModel* m, int index);

/* ---- Cameras ----------------------------------------------------------------------------- */

typedef struct HZCameraState {
    double yaw, pitch, distance;
    int inOtherWorld;
    int crossings;
    int avatarIsBlack;
    double dirX, dirY, dirZ;
    double signedDistance;
    double azimuth;
} HZCameraState;

enum { HZ_KEY_FORWARD = 0, HZ_KEY_BACK, HZ_KEY_LEFT, HZ_KEY_RIGHT, HZ_KEY_UP, HZ_KEY_DOWN };

HZ_API void hz_camera_get(const HZModel* m, int cam, HZCameraState* out);
HZ_API void hz_camera_key(HZModel* m, int cam, int key, int down);
HZ_API void hz_camera_release_keys(HZModel* m, int cam);
HZ_API int hz_camera_step(HZModel* m, int cam, double dt); /* 1 if it moved */
HZ_API void hz_camera_reset(HZModel* m, int cam);
HZ_API void hz_camera_jump(HZModel* m, int cam, int toOtherWorld);
HZ_API void hz_camera_turn_around(HZModel* m, int cam);
HZ_API void hz_camera_look(HZModel* m, int cam, double dx, double dy); /* right-drag */
HZ_API void hz_camera_orbit(HZModel* m, int cam, double dx, double dy); /* left-drag */
/* Screen position of a world point (out = x, y); 0 if it can't be seen */
HZ_API int hz_camera_project(const HZModel* m, int cam, double x, double y, double z, int otherWorld, double width,
                             double height, double out[2]);
/* Index of the object under a pixel, or -1 */
HZ_API int hz_camera_pick(const HZModel* m, int cam, double px, double py, double width, double height);
/* Move gizmo of the selected object: up to 3 segments of (axis, fromX, fromY, toX, toY); returns the count */
HZ_API int hz_camera_gizmo(const HZModel* m, int cam, double width, double height, double out[15]);
/* Starts dragging a gizmo arrow if the pixel is on one (returns 1); then feed mouse movement to
 * `hz_camera_gizmo_drag` and finish with `hz_camera_gizmo_end` */
HZ_API int hz_camera_gizmo_begin(HZModel* m, int cam, double px, double py, double width, double height);
HZ_API void hz_camera_gizmo_drag(HZModel* m, int cam, double dx, double dy, double width, double height);
HZ_API void hz_camera_gizmo_end(HZModel* m, int cam);

/* ---- Rendering --------------------------------------------------------------------------- */

/* Inputs of the ray-tracing shader, in the same order and layout as the Metal `Uniforms` struct.
 * Every renderer (Metal on macOS, Direct3D on Windows...) feeds the shader with exactly these. */
typedef struct HZUniforms {
    float resX, resY;
    float erX, erY, erZ;
    float fwdX, fwdY, fwdZ;
    float throat, flat, sharp;
    int shape;
    float camPos, time, fov;
    int objectCount;
    float avatarDark, connected;
    float pitDepth, pitSpread, pitK, pitShade, drop, tunnel;
} HZUniforms;

typedef struct HZGPUObject {
    float x, y, z, size, kind, world, selected, padding;
} HZGPUObject;

/* Also updates the camera's walk, so call once per frame per view */
HZ_API void hz_render_inputs(HZModel* m, int cam, double dt, int width, int height, HZUniforms* uniforms,
                             HZGPUObject objects[8]);

/* ---- Projects (.whsf) -------------------------------------------------------------------- */

/* Writes the project as JSON into buf (always NUL-terminated); returns the length needed */
HZ_API int hz_project_to_json(const HZModel* m, const char* appVersion, const char* savedAt, char* buf, int bufSize);
/* Loads a project; returns 1, or 0 with a message for the user in err */
HZ_API int hz_project_from_json(HZModel* m, const char* json, char* err, int errSize);
/* Unsaved changes: compare with the contents when `hz_project_mark_saved` was last called (the model
 * starts out "saved") */
HZ_API void hz_project_mark_saved(HZModel* m);
HZ_API int hz_project_has_unsaved_changes(const HZModel* m);

/* ---- Versions and release notes ---------------------------------------------------------- */

/* "1.3" -> "1.3.0"; returns the length needed, or -1 if it isn't a version */
HZ_API int hz_version_normalize(const char* text, char* buf, int bufSize);
/* -1, 0 or 1 like strcmp; 2 if either is not a version */
HZ_API int hz_version_compare(const char* a, const char* b);
/* Splits release notes into commits, written to buf separated by '\n'; returns the length needed */
HZ_API int hz_split_commits(const char* notes, char* buf, int bufSize);
HZ_API int hz_meets_minimum_os(const char* os, const char* minimum);

#ifdef __cplusplus
}
#endif

#endif
