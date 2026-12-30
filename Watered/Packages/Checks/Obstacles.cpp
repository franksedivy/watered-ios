#include "WaveBridge.cpp"
#include <cassert>

static bool inside(b2Vec2 p, ScreenObstacle shape) {
    float x = std::max(0.f, std::abs(p.x - shape.x) - shape.width / 2 + shape.radius);
    float y = std::max(0.f, std::abs(p.y - shape.y) - shape.height / 2 + shape.radius);
    return std::hypot(x, y) < shape.radius - 0.0001f;
}

// GIVEN a development banner and circular toolbar button
// WHEN gravity inverts and the banner moves
// THEN water passes around both obstacles and refills the old location
int main() {
    auto *world = ScreenCreateFilled(.46f, .07f, .5f);
    auto &screen = *world;
    ScreenSetMaterial(&screen, .2f, false, true);
    ScreenObstacle banner{0, 2.19f, 1.23f, .32f, .083f};
    ScreenObstacle button{.54f, 2.64f, .14f, .14f, .07f};
    ScreenSetObstacles(&screen, banner, button);
    auto *water = screen.particles;
    const int count = water->GetParticleCount();
    int above = 0, refilled = 0;
    for (int i = 0; i < 180; ++i) screen.step();
    ScreenSetGravity(&screen, 0, 1);
    for (int frame = 0; frame < 360; ++frame) {
        if (frame == 240) ScreenSetObstacles(&screen, {0, 1.5f, 1.23f, .32f, .083f}, button);
        screen.step();
        for (int i = 0; i < count; ++i) {
            auto p = water->GetPositionBuffer()[i];
            assert(p.IsValid() && !inside(p, button));
            if (frame < 240) assert(!inside(p, banner));
            if (frame == 179 && p.y > 2.35f) ++above;
            if (frame == 359 && inside(p, banner)) ++refilled;
        }
    }
    std::vector<float> density(100 * 216);
    std::vector<unsigned char> pixels(density.size());
    ScreenDensityField(&screen, density.data(), pixels.data(), 100, 216);
    assert(pixels[196 * 100 + 90] == 0 && pixels[111 * 100 + 50] == 0);
    printf("%d of %d particles above banner after three seconds, %d in vacated area\n", above, count, refilled);
    assert(above > count / 4 && refilled && water->GetParticleCount() == count);
    WaveDestroy(world);
}
