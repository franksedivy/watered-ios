// Native translation of Google's LiquidFun testWaveMachine.js at revision
// 7f20402173fd143a3988c921bc384459c6a858f2. Upstream notices are retained
// in Vendor/LiquidFun/Reference. This wrapper and validation are local additions.
#include "WaveBridge.h"
#include <Box2D/Box2D.h>
#include <cmath>
#include <cstdio>
#include <algorithm>
#include <initializer_list>
#include <vector>

struct WaveWorld {
    b2World world;
    b2Body *tank;
    b2RevoluteJoint *joint;
    b2ParticleSystem *particles;
    bool glass;
    float screenWidth = 0;
    ScreenObstacle obstacles[2] = {};

    // Project penetrations out of each rounded rectangle, preserving tangential
    // motion. A circle is the same shape with its inner rectangle reduced to a point.
    void resolveObstacles() {
        for (const auto &shape : obstacles) {
            if (shape.width <= 0 || shape.height <= 0) continue;
            const float hw = shape.width / 2, hh = shape.height / 2;
            const float r = std::min(shape.radius, std::min(hw, hh));
            auto *positions = particles->GetPositionBuffer();
            auto *velocities = particles->GetVelocityBuffer();
            for (int i = 0; i < particles->GetParticleCount(); ++i) {
                auto &p = positions[i];
                const float x = p.x - shape.x, y = p.y - shape.y;
                if (std::abs(x) >= hw || std::abs(y) >= hh) continue;
                const float dx = std::abs(x) - hw + r, dy = std::abs(y) - hh + r;
                b2Vec2 normal(std::copysign(std::max(dx, 0.0f), x),
                              std::copysign(std::max(dy, 0.0f), y));
                const float distance = normal.Normalize();
                if (distance >= r) continue;
                float push = r - distance;
                if (distance == 0) {
                    normal = dx > dy ? b2Vec2(std::copysign(1.0f, x), 0) : b2Vec2(0, std::copysign(1.0f, y));
                    push = r - std::max(dx, dy);
                }
                // A scrolling card can cross the top of the simulation.
                if (p.y + push * normal.y >= 2.90f || p.y + push * normal.y <= 0) {
                    normal.Set(0, shape.y > 1.45f ? -1 : 1);
                    push = hh - normal.y * y;
                }
                p += push * normal;
                velocities[i] -= std::min(0.0f, b2Dot(velocities[i], normal)) * normal;
            }
        }
    }

    int particleIterations = 1;
    float target = 0;
    float time;
    // A stationary box with its inner faces at the viewport edges.
    WaveWorld(float aspect, float radiusFraction, float pressure = 0.05f, float particleRadius = 0.025f, float fill = -1) : world(b2Vec2(0,-10)), joint(nullptr), glass(false), time(0) {
        particleIterations = 2;
        const float height = 2.90f;
        screenWidth = height * aspect;
        const float half = screenWidth / 2;
        b2BodyDef bd;
        tank = world.CreateBody(&bd);
        const float requested = std::min(height * radiusFraction, std::min(half, height / 2) * 0.95f);
        const float radius = requested >= 0.05f ? requested : 0;
        std::vector<b2Vec2> boundary;
        const int segments = radius > 0 ? std::min(12, int(radius / 0.01f)) : 0;
        for (int corner = 0; corner < 4; ++corner) {
            const float cx = (corner == 0 || corner == 3) ? half - radius : radius - half;
            const float cy = corner < 2 ? height - radius : radius;
            for (int i = 0; i <= segments; ++i) {
                const float angle = (corner + float(i) / std::max(1, segments)) * b2_pi / 2;
                boundary.emplace_back(cx + radius * std::cos(angle), cy + radius * std::sin(angle));
            }
        }
        b2ChainShape walls;
        walls.CreateLoop(boundary.data(), int(boundary.size()));
        tank->CreateFixture(&walls, 0);
        b2ParticleSystemDef water;
        water.radius = std::max(0.020f, std::min(0.040f, particleRadius));
        water.pressureStrength = std::max(0.03f, std::min(0.07f, pressure));
        water.dampingStrength = 0.2f;
        // Filter redundant contacts where one particle overlaps several short arc edges.
        water.strictContactCheck = radius > 0;
        particles = world.CreateParticleSystem(&water);
        // Seed only inside the rounded walls, including clearance for each particle.
        std::vector<b2Vec2> grid;
        auto seed = [&](float x, float y) {
            const float dx = std::max(0.0f, std::abs(x) - (half - radius));
            const float dy = std::max(0.0f, radius - std::min(y, height - y));
            if (radius == 0 || std::hypot(dx, dy) <= radius - water.radius) grid.emplace_back(x, y);
        };
        if (fill >= 0) {
            if (fill == 0) return;
            // Smaller particles need shorter substeps to resist compression under gravity.
            particleIterations = 6;
            // Upright packing measured for the viscous Today preset. Pressure increases with depth.
            const float stride = b2_particleStride * 2 * water.radius;
            const float depth = height * fill;
            const float packing = std::sqrt(0.95f + 0.79f * fill);
            const int rows = std::max(1, int(std::round(depth * packing / stride)));
            for (int row = 0; row < rows; ++row) {
                const float t = (row + 0.5f) / rows;
                const float level = t - 0.20f * fill * t * (1 - t);
                const float y = std::max(water.radius, std::min(height - water.radius, depth * level));
                const float widthFactor = packing * (1 + 0.20f * fill * (1 - 2 * t));
                const int columns = std::max(1, int(std::round(screenWidth * widthFactor / stride)));
                for (int col = 0; col < columns; ++col) {
                    const float x = -half + water.radius + col * (screenWidth - 2 * water.radius) / std::max(1, columns - 1);
                    seed(x, y);
                }
            }
        } else {
            const float stride = b2_particleStride * 2 * water.radius;
            for (float y = water.radius; y <= height - water.radius; y += stride) {
                for (float x = -half + water.radius; x <= half - water.radius; x += stride) {
                    seed(x, y);
                }
            }
        }
        if (grid.empty()) return;
        b2ParticleGroupDef group;
        group.positionData = grid.data();
        group.particleCount = int(grid.size());
        particles->CreateParticleGroup(group);
        if (fill < 0) for (int i = 0; i < 180; ++i) step();
    }

    WaveWorld(bool isGlass=false) : world(b2Vec2(0,-10)), glass(isGlass), time(0) {
        b2BodyDef bd;
        b2Body *ground=world.CreateBody(&bd);
        bd.type=b2_dynamicBody;
        bd.allowSleep=false;
        bd.position.Set(0,glass ? 1.5f : 1);
        tank=world.CreateBody(&bd);
        b2PolygonShape shape;
        const float halfWidth = glass ? 1.0f : 2.0f;
        const float halfHeight = glass ? 1.5f : 1.0f;
        shape.SetAsBox(0.05f,halfHeight,b2Vec2(halfWidth,0),0); tank->CreateFixture(&shape,5);
        shape.SetAsBox(0.05f,halfHeight,b2Vec2(-halfWidth,0),0); tank->CreateFixture(&shape,5);
        if (!glass) { shape.SetAsBox(halfWidth,0.05f,b2Vec2(0,halfHeight),0); tank->CreateFixture(&shape,5); }
        shape.SetAsBox(halfWidth,0.05f,b2Vec2(0,-halfHeight),0); tank->CreateFixture(&shape,5);
        b2RevoluteJointDef jd;
        jd.motorSpeed=glass ? 0 : 0.05f*b2_pi;
        jd.maxMotorTorque=1e7;
        jd.enableMotor=true;
        jd.Initialize(ground,tank,bd.position);
        joint=static_cast<b2RevoluteJoint*>(world.CreateJoint(&jd));
        b2ParticleSystemDef psd;
        psd.radius=0.025f;
        psd.dampingStrength=0.2f;
        particles=world.CreateParticleSystem(&psd);
        b2PolygonShape box;
        if (glass) box.SetAsBox(0.925f,1.44f,b2Vec2(0,1.515f),0);
        else box.SetAsBox(0.9f,0.9f,b2Vec2(0,1),0);
        b2ParticleGroupDef pgd;
        pgd.shape=&box;
        particles->CreateParticleGroup(pgd);
        // Settle the half-filled glass without altering the water parameters.
        if (glass) for (int i=0;i<180;++i) step();
    }
    void step() {
        if (glass) joint->SetMotorSpeed(std::max(-1.0f,std::min(1.0f,6.0f*(target-tank->GetAngle()))));
        world.Step(1.0f/60.0f,8,3,particleIterations);
        if (screenWidth > 0) resolveObstacles();
        time+=1.0f/60.0f;
        if (!glass && joint) joint->SetMotorSpeed(0.05f*cosf(time)*b2_pi);
    }
};
WaveWorld *WaveCreate(void) { return new WaveWorld(); }
WaveWorld *ScreenCreate(float aspect, float radiusFraction, float pressure, float particleRadius) {
    return new WaveWorld(aspect, radiusFraction, pressure, particleRadius);
}
WaveWorld *ScreenCreateFilled(float aspect, float radiusFraction, float fill) {
    const float fraction = std::isfinite(fill) ? std::max(0.0f, std::min(1.0f, fill)) : 0;
    return new WaveWorld(aspect, radiusFraction, 0.05f, 0.020f, fraction);
}
void ScreenSetObstacles(WaveWorld *w, ScreenObstacle card, ScreenObstacle button) {
    w->obstacles[0] = card;
    w->obstacles[1] = button;
    w->resolveObstacles();
}

void ScreenSetGravityScale(WaveWorld *w, float scale) {
    if (w->screenWidth > 0 && std::isfinite(scale))
        w->particles->SetGravityScale(std::max(0.0f, std::min(2.0f, scale)));
}
WaveWorld *GlassCreate(void) { return new WaveWorld(true); }
void ScreenSetGravity(WaveWorld *w, float x, float y) {
    if (w->screenWidth <= 0) return;
    if (!std::isfinite(x) || !std::isfinite(y) || x*x + y*y > 1.01f) {
        w->world.SetGravity({0, -10});
        return;
    }
    w->world.SetGravity({10 * x, 10 * y});
}
void ScreenSetMaterial(WaveWorld *w, float damping, bool tensile, bool viscous) {
    if (w->screenWidth <= 0 || !std::isfinite(damping)) return;
    auto *water = w->particles;
    water->SetDamping(std::max(0.0f, std::min(1.0f, damping)));
    const uint32 mask = b2_tensileParticle | b2_viscousParticle;
    const uint32 enabled = (tensile ? b2_tensileParticle : 0) | (viscous ? b2_viscousParticle : 0);
    for (int i = 0; i < water->GetParticleCount(); ++i) {
        const auto flags = water->GetParticleFlags(i);
        if ((flags & mask) != enabled) water->SetParticleFlags(i, (flags & ~mask) | enabled);
    }
}
void ScreenSetDensity(WaveWorld *w, float density) {
    if (w->screenWidth > 0 && std::isfinite(density))
        w->particles->SetDensity(std::max(0.25f, std::min(4.0f, density)));
}
void GlassSetParticleIterations(WaveWorld *w, int count) {
    if (w->glass) w->particleIterations = std::max(1, std::min(5, count));
}
void GlassSetTilt(WaveWorld *w, float degrees) {
    if (std::isfinite(degrees)) w->target=std::max(-30.0f,std::min(30.0f,degrees))*b2_pi/180;
}
void WaveDestroy(WaveWorld *world) { delete world; }
void WaveStep(WaveWorld *world) { world->step(); }
// Accumulate compact, smooth particle footprints on a low-resolution grid.
// Only the renderer reads this field. No positions or velocities are changed.
float ScreenDensityField(WaveWorld *w, float *field, unsigned char *pixels, int width, int height) {
    std::fill_n(field, width * height, 0.0f);
    const float sx = width / w->screenWidth;
    const float sy = height / 2.90f;
    const float radius = w->particles->GetRadius();
    auto stamp = [&](b2Vec2 p, float reach) {
        const float cx = (p.x + w->screenWidth / 2) * sx - 0.5f;
        const float cy = p.y * sy - 0.5f;
        const float rx = sx * reach, ry = sy * reach;
        const int right = std::min(width - 1, int(cx + rx));
        const int top = std::min(height - 1, int(cy + ry));
        for (int y = std::max(0, int(cy - ry)); y <= top; ++y) {
            const float dy = (y - cy) / ry;
            for (int x = std::max(0, int(cx - rx)); x <= right; ++x) {
                const float dx = (x - cx) / rx;
                const float t = std::max(0.0f, 1 - dx * dx - dy * dy);
                auto &value = field[y * width + x];
                value += t * t * t;
            }
        }
    };
    const auto *positions = w->particles->GetPositionBuffer();
    for (int i = 0; i < w->particles->GetParticleCount(); ++i)
        stamp(positions[i], 3.25f * radius);
    // Stop the soft particle footprints bleeding through translucent controls.
    for (const auto &shape : w->obstacles) {
        if (shape.width <= 0 || shape.height <= 0) continue;
        const float hw = shape.width / 2, hh = shape.height / 2;
        const float r = std::min(shape.radius, std::min(hw, hh));
        for (int y = 0; y < height; ++y) {
            const float dy = std::abs((y + 0.5f) / sy - shape.y);
            if (dy > hh) continue;
            const float arc = std::max(0.f, dy - hh + r);
            const float half = hw - r + std::sqrt(std::max(0.f, r * r - arc * arc));
            const float cx = shape.x + w->screenWidth / 2;
            const int start = std::max(0, int(std::round((cx - half) * sx)));
            const int end = std::min(width, int(std::round((cx + half) * sx)));
            if (start < end) std::fill(field + y * width + start, field + y * width + end, 0.f);
        }
    }
    // Use a filterable, single-channel texture on all iPhones.
    for (int i = 0; i < width * height; ++i)
        pixels[i] = static_cast<unsigned char>(std::min(255.0f, field[i] * 51.0f));
    return 2 * radius / 2.90f;
}

int WaveCopyLines(WaveWorld *w, WavePoint *out, int capacity) {
    int count=0;
    auto line=[&](b2Vec2 a,b2Vec2 b) {
        if (w->screenWidth > 0) {
            a = {2 * a.x / w->screenWidth, 2 * a.y / 2.90f - 1};
            b = {2 * b.x / w->screenWidth, 2 * b.y / 2.90f - 1};
        }
        if(w->glass) { a.y-=0.5f; b.y-=0.5f; a=0.8f*(a-b2Vec2(0,1))+b2Vec2(0,1); b=0.8f*(b-b2Vec2(0,1))+b2Vec2(0,1); }
        if(count+2<=capacity) { out[count++]={a.x,a.y}; out[count++]={b.x,b.y}; }
    };
    for(b2Fixture *f=w->screenWidth > 0 ? nullptr : w->tank->GetFixtureList();f;f=f->GetNext()) {
        auto shape=static_cast<const b2PolygonShape*>(f->GetShape());
        for(int i=0;i<shape->m_count;++i)
            line(w->tank->GetWorldPoint(shape->m_vertices[i]),w->tank->GetWorldPoint(shape->m_vertices[(i+1)%shape->m_count]));
    }
    const b2Vec2 *positions=w->particles->GetPositionBuffer();
    const float r=w->particles->GetRadius();
    // Same three-segment particle glyph used in the browser's renderer.js.
    for(int i=0;i<w->particles->GetParticleCount();++i) {
        for(int j=0;j<3;++j) {
            double a=j*2.0*3.141592653589793/3.0, b=(j+1)*2.0*3.141592653589793/3.0;
            line(positions[i]+b2Vec2(float(std::cos(a))*r,float(std::sin(a))*r),
                 positions[i]+b2Vec2(float(std::cos(b))*r,float(std::sin(b))*r));
        }
    }
    return count;
}

// Compile the unmodified upstream C++ fixture against a minimal testbed adapter.
// This independently checks the native translation against the reference trajectory.
namespace reference {
struct Settings { float hz=60; };
struct TestMain { static uint32 GetParticleParameterValue() { return b2_waterParticle; } };
struct Test {
    b2World *m_world;
    b2ParticleSystem *m_particleSystem;
    Test() : m_world(new b2World(b2Vec2(0,-10))) { b2ParticleSystemDef d; m_particleSystem=m_world->CreateParticleSystem(&d); }
    ~Test() { delete m_world; }
    void Step(Settings *s) { m_world->Step(1/s->hz,8,3); }
    void ColorParticleGroup(b2ParticleGroup*,int) {}
};
#include <Reference/WaveMachine.h>
}
int WaveRunChecks(void) {
    WaveWorld native;
    reference::WaveMachine upstream;
    reference::Settings settings;
    const int count=native.particles->GetParticleCount();
    if(count!=upstream.m_particleSystem->GetParticleCount() || count==0) return 1;
    if(native.world.GetBodyCount()!=2 || native.world.GetJointCount()!=1 ||
       native.particles->GetRadius()!=0.025f || native.particles->GetDamping()!=0.2f ||
       native.particles->GetAllParticleFlags()!=0 || native.particles->GetAllGroupFlags()!=0) return 2;
    double maxRMS=0, maxAngle=0;
    int boundaryViolations=0;
    for(int frame=0;frame<600;++frame) {
        native.step(); upstream.Step(&settings);
        double sum=0;
        const b2Vec2 *a=native.particles->GetPositionBuffer();
        const b2Vec2 *b=upstream.m_particleSystem->GetPositionBuffer();
        for(int i=0;i<count;++i) {
            b2Vec2 delta=a[i]-b[i]; sum+=delta.LengthSquared();
            b2Vec2 local=native.tank->GetLocalPoint(a[i]);
            if(!std::isfinite(a[i].x)||!std::isfinite(a[i].y)||std::abs(local.x)>2.06f||std::abs(local.y)>1.06f) ++boundaryViolations;
        }
        maxRMS=std::max(maxRMS,std::sqrt(sum/count));
        if(frame==0||frame==59||frame==119||frame==299) std::printf("frame %d: RMS %.9f; motor %.9f / %.9f; angle %.9f / %.9f\n",frame+1,std::sqrt(sum/count),native.joint->GetMotorSpeed(),upstream.m_joint->GetMotorSpeed(),native.tank->GetAngle(),upstream.m_joint->GetBodyB()->GetAngle());
        maxAngle=std::max(maxAngle,double(std::abs(native.tank->GetAngle())));
        if(native.particles->GetParticleCount()!=count) return 3;
    }
    std::printf("600 frames / 10 s: %d particles; max reference position RMS %.8f solver units; peak rocking %.3f degrees; boundary violations %d\n",count,maxRMS,maxAngle*180/3.141592653589793,boundaryViolations);
    // Match the upstream native fixture arithmetic exactly; browser JS uses double time.
    if(maxRMS!=0 || maxAngle<0.14 || maxAngle>0.18 || boundaryViolations) return 4;
    WaveWorld reset;
    reference::WaveMachine fresh;
    const b2Vec2 *a=reset.particles->GetPositionBuffer(), *b=fresh.m_particleSystem->GetPositionBuffer();
    for(int i=0;i<count;++i) if(a[i]!=b[i]) return 5;
    std::puts("PASS: reference settings, default water flags, initial block, 600-frame upstream comparison, rocking, containment and particle count");
    return 0;
}

// GIVEN the portrait screen container
// WHEN gravity rotates right, up, left and back down
// THEN the water follows the lower edge and stays inside the viewport.
static bool checkScreenGravity() {
    WaveWorld screen(420.0f / 912, 0.07f);
    const int count = screen.particles->GetParticleCount();
    ScreenSetGravity(&screen, 0, 0);
    if (screen.world.GetGravity().LengthSquared() != 0) return false;
    for (auto g : {b2Vec2(1,0), b2Vec2(0,1), b2Vec2(-1,0), b2Vec2(0,-1)}) {
        ScreenSetGravity(&screen, g.x, g.y);
        for (int step = 0; step < 240; ++step) screen.step();
        float sum = 0;
        for (int i = 0; i < count; ++i) {
            const auto p = screen.particles->GetPositionBuffer()[i];
            if (!p.IsValid() || std::abs(p.x) > screen.screenWidth / 2 + 0.025f ||
                p.y < -0.025f || p.y > 2.925f) return false;
            sum += b2Dot(p - b2Vec2(0, 1.45f), g);
        }
        if (sum / count < 0.1f) return false;
    }
    std::puts("PASS: screen gravity projection, inversion and return");
    return true;
}

// GIVEN a screen with the smallest and largest particle sizes
// WHEN gravity changes live
// THEN grid density follows radius and gravity preserves the particle count
static bool checkScreenSettings() {
    WaveWorld fine(0.46f, 0.07f, 0.03f, 0.020f);
    WaveWorld coarse(0.46f, 0.07f, 0.07f, 0.040f);
    const int count = fine.particles->GetParticleCount();
    ScreenSetGravityScale(&fine, 0);
    if (fine.particles->GetGravityScale() != 0) return false;
    ScreenSetGravityScale(&fine, 2);
    fine.step();
    return fine.particles->GetGravityScale() == 2 &&
        fine.particles->GetParticleCount() == count &&
        count > coarse.particles->GetParticleCount() &&
        fine.particles->GetRadius() == 0.020f && coarse.particles->GetRadius() == 0.040f;
}

// GIVEN the existing screen water
// WHEN material flags are combined, removed independently and reset
// THEN every particle keeps its position and uses the selected material on the next step.
static bool checkScreenMaterial() {
    WaveWorld screen(420.0f / 912, 0.07f);
    auto *water = screen.particles;
    const int count = water->GetParticleCount();
    if (water->GetDamping() != 0.2f || water->GetAllParticleFlags() != 0) return false;
    for (int mode : {1, 3, 2, 0}) {
        const auto positions = water->GetPositionBuffer();
        const std::vector<b2Vec2> before(positions, positions + count);
        const float damping = mode ? 0.6f : 0.2f;
        const uint32 flags = (mode & 1 ? b2_tensileParticle : 0) | (mode & 2 ? b2_viscousParticle : 0);
        ScreenSetMaterial(&screen, damping, mode & 1, mode & 2);
        if (water->GetDamping() != damping || water->GetParticleCount() != count) return false;
        for (int i = 0; i < count; ++i)
            if (water->GetParticleFlags(i) != flags || water->GetPositionBuffer()[i] != before[i]) return false;
        for (int frame = 0; frame < 60; ++frame) screen.step();
        if (water->GetAllParticleFlags() != flags) return false;
        for (int i = 0; i < count; ++i)
            if (!water->GetPositionBuffer()[i].IsValid()) return false;
    }
    std::puts("PASS: live damping, surface tension, viscosity and reset");
    return true;
}

// GIVEN the full-screen water at its default density
// WHEN the density changes live and returns to the default
// THEN particle positions and count are preserved.
static bool checkScreenDensity() {
    WaveWorld screen(420.0f / 912, 0.07f);
    const int count = screen.particles->GetParticleCount();
    if (!count || screen.particles->GetDensity() != 1) return false;
    for (float density : {0.25f, 0.5f, 0.75f, 1.5f, 2.0f, 3.0f, 4.0f, 1.0f}) {
        const auto first = screen.particles->GetPositionBuffer()[0];
        ScreenSetDensity(&screen, density);
        if (screen.particles->GetDensity() != density || screen.particles->GetParticleCount() != count ||
            screen.particles->GetPositionBuffer()[0] != first) return false;
        screen.step();
    }
    std::puts("PASS: live screen density presets");
    return true;
}

// GIVEN the upright phone with rounded walls
// WHEN the water settles for another six seconds
// THEN corner particles stay below one radius of RMS travel per frame.
static bool checkCornerMotion() {
    WaveWorld screen(420.0f / 912, 0.07f);
    double squaredSpeed = 0;
    int samples = 0;
    for (int frame = 0; frame < 360; ++frame) {
        screen.step();
        if (frame < 240) continue;
        for (int i = 0; i < screen.particles->GetParticleCount(); ++i) {
            const auto p = screen.particles->GetPositionBuffer()[i];
            if (std::abs(p.x) < screen.screenWidth / 2 - 0.23f || p.y > 0.23f) continue;
            squaredSpeed += screen.particles->GetVelocityBuffer()[i].LengthSquared();
            ++samples;
        }
    }
    if (!samples) return false;
    const double rms = std::sqrt(squaredSpeed / samples);
    std::printf("Upright corner RMS speed %.3f solver units/s\n", rms);
    return rms < 60 * screen.particles->GetRadius();
}

// GIVEN portrait screens with square and rounded corners
// WHEN the water settles and continues running
// THEN every particle stays inside and only particle outlines are drawn.
static bool checkScreenBounds() {
    for (float fraction : {0.0f, 0.07f}) {
        WaveWorld screen(420.0f / 912, fraction);
        const int count = screen.particles->GetParticleCount();
        std::vector<WavePoint> lines(count * 6 + 32);
        if (!count || WaveCopyLines(&screen, lines.data(), int(lines.size())) != count * 6) return false;
        const float r = fraction * 2.9f;
        for (int frame = 0; frame < 300; ++frame) {
            screen.step();
            for (int i = 0; i < count; ++i) {
                const auto p = screen.particles->GetPositionBuffer()[i];
                const float dx = std::max(0.0f, std::abs(p.x) - screen.screenWidth / 2 + r);
                const float dy = std::max(0.0f, r - std::min(p.y, 2.9f - p.y));
                if (!p.IsValid() || std::hypot(dx, dy) > r + 0.025f) return false;
            }
        }
    }
    std::puts("PASS: screen particle outlines and rounded containment");
    return true;
}

// GIVEN a portrait screen and fractional goal progress
// WHEN viscous water settles upright
// THEN empty has no particles and the surface tracks progress up to the lid
static bool checkScreenProgress() {
    int previous = 0;
    for (float fill : {0.0f, 0.1f, 0.25f, 0.445f, 0.5f, 0.75f, 1.0f, 1.2f}) {
        auto *screen = ScreenCreateFilled(0.46f, 0.07f, fill);
        ScreenSetMaterial(screen, 0.2f, false, true);
        const int count = screen->particles->GetParticleCount();
        if (screen->particles->GetRadius() != 0.020f) { WaveDestroy(screen); return false; }
        for (int i = 0; i < 180; ++i) screen->step();
        float top = 0;
        for (int i = 0; i < count; ++i) {
            const auto position = screen->particles->GetPositionBuffer()[i];
            top = std::max(top, (position.y + screen->particles->GetRadius()) / 2.90f);
        }
        WaveDestroy(screen);
        std::printf("Goal %.3f, height %.3f, particles %d\n", fill, top, count);
        if (fill == 0 ? count != 0 : (fill > 1 ? count != previous : count <= previous)) return false;
        if (std::abs(top - std::min(fill, 1.0f)) > 0.04f) return false;
        previous = count;
    }
    return true;
}

// GIVEN settled water and a dry upper half
// WHEN the iPhone renderer samples the particle field
// THEN it covers the submerged centre and leaves the simulation unchanged
static bool checkDensityField() {
    WaveWorld screen(0.46f, 0.07f);
    const int count = screen.particles->GetParticleCount();
    const auto *positions = screen.particles->GetPositionBuffer();
    std::vector<b2Vec2> before(positions, positions + count);
    std::vector<float> field(100 * 216);
    std::vector<unsigned char> pixels(field.size());
    ScreenDensityField(&screen, field.data(), pixels.data(), 100, 216);
    if (pixels[50 * 100 + 50] <= 39 || pixels[195 * 100 + 50] != 0) return false;
    return count == screen.particles->GetParticleCount() &&
        std::equal(before.begin(), before.end(), screen.particles->GetPositionBuffer());
}

int GlassRunChecks(void) {
    if (!checkDensityField()) return 17;
    if (!checkScreenProgress()) return 16;
    if (!checkCornerMotion()) return 13;
    if (!checkScreenGravity()) return 12;
    if (!checkScreenSettings()) return 15;
    if (!checkScreenMaterial()) return 14;
    if (!checkScreenDensity()) return 11;
    if (!checkScreenBounds()) return 10;
    WaveWorld w(true);
    const int count=w.particles->GetParticleCount();
    if(w.particles->GetRadius()!=0.025f || w.particles->GetDamping()!=0.2f || w.particles->GetAllParticleFlags()!=0) return 1;
    float minY=10,maxY=-10;
    for(int i=0;i<count;++i) { float y=w.particles->GetPositionBuffer()[i].y; minY=std::min(minY,y); maxY=std::max(maxY,y); }
    const float fill=(maxY-minY+0.05f)/2.95f;
    std::printf("Initial fill %.4f\n",fill);
    if(fill<0.46f || fill>0.54f) return 2;
    for(float tilt : {30.0f,-30.0f,0.0f}) {
        GlassSetTilt(&w,tilt);
        for(int frame=0;frame<600;++frame) {
            w.step();
            if(w.particles->GetParticleCount()!=count) return 3;
            for(int i=0;i<count;++i) {
                b2Vec2 q=w.tank->GetLocalPoint(w.particles->GetPositionBuffer()[i]);
                if(!std::isfinite(q.x)||!std::isfinite(q.y)||std::abs(q.x)>1.06f||q.y < -1.56f||q.y>1.56f) return 4;
            }
        }
        if(std::abs(w.tank->GetAngle()-tilt*b2_pi/180)>0.01f) return 5;
    }
    WaveWorld reset(true);
    if(reset.particles->GetParticleCount()!=count || std::abs(reset.tank->GetAngle())>0.001f) return 6;
    // GIVEN a glass at the baseline iteration count
    // WHEN the stepper changes between frames
    // THEN the next step uses the selection without replacing the water.
    if (reset.particleIterations != 1) return 7;
    for (int iterations : {2, 3, 4, 5, 1}) {
        const auto position = reset.particles->GetPositionBuffer()[0];
        GlassSetParticleIterations(&reset, iterations);
        if (reset.particleIterations != iterations || reset.particles->GetPositionBuffer()[0] != position) return 8;
        reset.step();
        if (reset.particles->GetParticleCount() != count) return 9;
    }
    std::puts("PASS: live particle iterations 1–5 and return to 1");
    std::printf("PASS: glass %.1f%% fill, %d particles, unchanged water settings, +/-30 degree tilt and return, containment over 1800 frames, upright reset\n",fill*100,count);
    return 0;
}
