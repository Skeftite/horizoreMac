// The shader inputs the core hands to every renderer, checked against what the Swift app computed
// (tests/golden_uniforms.inc). The Mac app's Metal shader is unchanged, so identical inputs mean an
// identical picture; the Windows renderer is fed the same numbers.

#include <cmath>
#include <cstdio>
#include <string>

#include "horizore/c_api.h"

static int gFailures = 0;
static int gChecks = 0;

static void near(const std::string& what, double got, double want, double tol = 3e-5) {
    gChecks++;
    if (!(std::fabs(got - want) <= tol)) {
        gFailures++;
        std::printf("FAIL (golden) %s: got %.5f, want %.5f\n", what.c_str(), got, want);
    }
}

static void checkUniforms(const std::string& tag, const HZUniforms& u, const double* want /* camPos .. tunnel (19 values) */) {
    near(tag + " camPos", u.camPos, want[0]);
    near(tag + " erX", u.erX, want[1]);
    near(tag + " erY", u.erY, want[2]);
    near(tag + " erZ", u.erZ, want[3]);
    near(tag + " fwdX", u.fwdX, want[4]);
    near(tag + " fwdY", u.fwdY, want[5]);
    near(tag + " fwdZ", u.fwdZ, want[6]);
    near(tag + " throat", u.throat, want[7]);
    near(tag + " flat", u.flat, want[8]);
    near(tag + " sharp", u.sharp, want[9]);
    near(tag + " shape", u.shape, want[10]);
    near(tag + " connected", u.connected, want[11]);
    near(tag + " pitDepth", u.pitDepth, want[12]);
    near(tag + " pitSpread", u.pitSpread, want[13]);
    near(tag + " pitK", u.pitK, want[14]);
    near(tag + " pitShade", u.pitShade, want[15]);
    near(tag + " drop", u.drop, want[16]);
    near(tag + " tunnel", u.tunnel, want[17]);
}

int runGoldenTests(int* checksOut) {
    // Columns: shape, sharpness, length, radius, reach | camPos, er xyz, fwd xyz, throat, flat, sharp,
    // shape, connected, pitDepth, pitSpread, pitK, pitShade, drop, tunnel
    static const double rows[][23] = {
#include "golden_uniforms.inc"
    };
    for (const auto& r : rows) {
        HZModel* m = hz_model_new();
        hz_set_shape(m, static_cast<int>(r[0]));
        hz_set_double(m, HZ_SHARPNESS, r[1]);
        hz_set_double(m, HZ_LENGTH, r[2]);
        hz_set_double(m, HZ_RADIUS, r[3]);
        hz_set_double(m, HZ_REACH, r[4]);  // last, like the Swift app (the camera follows the pit)
        HZUniforms u{};
        HZGPUObject objects[8];
        hz_render_inputs(m, 0, 0, 600, 400, &u, objects);
        const std::string tag = std::string(hz_shape_name(static_cast<int>(r[0]))) + " s" + std::to_string(r[1]) + " len" +
                                std::to_string(r[2]) + " r" + std::to_string(r[3]) + " reach" + std::to_string(static_cast<int>(r[4]));
        checkUniforms(tag, u, r + 5);
        hz_model_free(m);
    }

    // Walking, looking and three objects, default wormhole
    {
        HZModel* m = hz_model_new();
        hz_object_add(m, 0);
        hz_object_add(m, 1);
        hz_object_add(m, 2);
        hz_object_translate(m, 1, 0, 0, 2);
        hz_camera_key(m, 0, HZ_KEY_FORWARD, 1);
        for (int i = 0; i < 90; i++) hz_camera_step(m, 0, 1.0 / 60);
        hz_camera_key(m, 0, HZ_KEY_FORWARD, 0);
        hz_camera_look(m, 0, 30, -10);
        HZUniforms u{};
        HZGPUObject o[8];
        hz_render_inputs(m, 0, 0, 600, 400, &u, o);
        const double want[18] = {5.5188, 0, 0, 1, -0.17871, -0.05996, -0.98207, 1.5, 0.5, 0.5, 0, 1, 0, 3.75, 1, 0, 0, 1};
        checkUniforms("walked+looked", u, want);
        gChecks++;
        if (u.objectCount != 3) {
            gFailures++;
            std::printf("FAIL (golden) object count %d\n", u.objectCount);
        }
        // x, y, z, size, kind, world, selected (the last object added stays selected)
        const double objs[3][7] = {{4.5, 0, 0, 1, 0, 0, 0}, {4.5, 3, 2, 1, 1, 0, 0}, {4.5, -3, 0, 1, 2, 0, 1}};
        for (int i = 0; i < 3; i++) {
            const float got[7] = {o[i].x, o[i].y, o[i].z, o[i].size, o[i].kind, o[i].world, o[i].selected};
            for (int k = 0; k < 7; k++) near("object " + std::to_string(i) + " field " + std::to_string(k), got[k], objs[i][k]);
        }
        hz_model_free(m);
    }

    *checksOut = gChecks;
    return gFailures;
}
