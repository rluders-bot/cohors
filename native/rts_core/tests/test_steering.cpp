#include <catch2/catch_test_macros.hpp>

#include <cmath>
#include <cstdint>
#include <vector>

#include "rts_core/steering.hpp"

// M3-05: the native steering kernels on the fixed inputs of the C# SteeringStagesTest (M3-01), plus
// the batch contract. The managed/native equivalence runs in tests/gdscript/test_native_steering.gd.

using namespace rts_core;

namespace {

constexpr float kTolerance = 1e-4f;

bool near(Vec2 v, float x, float y) {
    return std::abs(v.x - x) <= kTolerance && std::abs(v.y - y) <= kTolerance;
}

/// A batch over owned storage.
struct Agents {
    std::vector<Vec2> positions, velocities, targets;
    std::vector<uint8_t> modes;
    std::vector<int32_t> offsets, indices;
    std::vector<float> obstacles;

    SteeringBatch batch() const {
        return {positions, velocities, targets, modes, offsets, indices, obstacles};
    }
};

/// A side x side grid one unit apart, heading for (30, 10), with 4-neighbour CSR lists.
Agents grid_agents(int32_t side) {
    Agents a;
    const int32_t n = side * side;
    a.offsets.push_back(0);
    for (int32_t i = 0; i < n; ++i) {
        a.positions.push_back({static_cast<float>(i % side), static_cast<float>(i / side)});
        a.velocities.push_back({0.5f, 0.0f});
        a.targets.push_back({30.0f, 10.0f});
        a.modes.push_back(static_cast<uint8_t>(i % 2 == 0 ? TargetMode::Arrive : TargetMode::Seek));
    }
    for (int32_t i = 0; i < n; ++i) {
        for (const int32_t d : {-1, 1, -side, side}) {
            if (i + d >= 0 && i + d < n) a.indices.push_back(i + d);
        }
        a.offsets.push_back(static_cast<int32_t>(a.indices.size()));
    }
    a.obstacles = {25.0f, 10.0f, 1.0f, 25.0f, 4.0f, 1.5f};
    return a;
}

}  // namespace

TEST_CASE("vector helpers are zero-length safe", "[steering]") {
    CHECK(Vec2{}.normalized().is_zero());
    CHECK(Vec2{1e-8f, -1e-8f}.normalized().is_zero());
    CHECK(near(Vec2{3.0f, 4.0f}.normalized(), 0.6f, 0.8f));
    CHECK(Vec2{3.0f, 4.0f}.limit_length(0.0f).is_zero());
    CHECK(near(Vec2{30.0f, 40.0f}.limit_length(5.0f), 3.0f, 4.0f));
}

TEST_CASE("seek and arrive match the C# stages", "[steering]") {
    CHECK(near(seek({1.0f, 1.0f}, {4.0f, 5.0f}, 10.0f), 6.0f, 8.0f));
    CHECK(seek({2.0f, 2.0f}, {2.0f, 2.0f}, 10.0f).is_zero());
    CHECK(near(arrive({}, {10.0f, 0.0f}, 4.0f, 2.0f, 0.1f), 4.0f, 0.0f));
    CHECK(near(arrive({}, {0.0f, 1.0f}, 4.0f, 2.0f, 0.1f), 0.0f, 2.0f));
    CHECK(arrive({}, {0.05f, 0.0f}, 4.0f, 2.0f, 0.1f).is_zero());
    CHECK(near(arrive({}, {0.5f, 0.0f}, 4.0f, 0.0f, 0.0f), 4.0f, 0.0f));
}

TEST_CASE("separation is symmetric and defined for coincident agents", "[steering]") {
    const std::vector<Vec2> pair = {{0.0f, 0.0f}, {1.0f, 0.0f}};
    const std::vector<int32_t> to_b = {1}, to_a = {0};
    const Vec2 on_a = separation(0, pair, to_b, 2.0f, 4.0f);
    const Vec2 on_b = separation(1, pair, to_a, 2.0f, 4.0f);
    CHECK(near(on_a, -2.0f, 0.0f));
    CHECK(near(on_a + on_b, 0.0f, 0.0f));

    const std::vector<Vec2> far = {{0.0f, 0.0f}, {3.0f, 0.0f}};
    CHECK(separation(0, far, to_b, 2.0f, 4.0f).is_zero());
    CHECK(separation(0, pair, to_b, 0.0f, 4.0f).is_zero());
    CHECK(separation(0, pair, {}, 2.0f, 4.0f).is_zero());

    const std::vector<Vec2> same = {{5.0f, 5.0f}, {5.0f, 5.0f}};
    CHECK(near(separation(0, same, to_b, 2.0f, 4.0f), -4.0f, 0.0f));
    CHECK(near(separation(1, same, to_a, 2.0f, 4.0f), 4.0f, 0.0f));
    const std::vector<int32_t> self = {0};
    CHECK(separation(0, same, self, 2.0f, 4.0f).is_zero());
}

TEST_CASE("avoidance side-steps, ignores clear obstacles, and pushes out of overlaps", "[steering]") {
    const Vec2 east{1.0f, 0.0f};
    CHECK(near(avoidance({}, east, std::vector<float>{3.0f, 0.0f, 1.0f}, 0.5f, 4.0f, 10.0f), 0.0f,
            10.0f * (1.0f - 3.0f / 5.5f)));
    const Vec2 from_left = avoidance({}, east, std::vector<float>{3.0f, 0.5f, 1.0f}, 0.5f, 4.0f, 10.0f);
    const Vec2 from_right = avoidance({}, east, std::vector<float>{3.0f, -0.5f, 1.0f}, 0.5f, 4.0f, 10.0f);
    CHECK(from_left.y < 0.0f);
    CHECK(from_right.y > 0.0f);
    CHECK(near(from_left + from_right, 0.0f, 0.0f));
    for (const auto &clear : {std::vector<float>{-3.0f, 0.0f, 1.0f}, std::vector<float>{3.0f, 2.0f, 1.0f},
                 std::vector<float>{10.0f, 0.0f, 1.0f}}) {
        CHECK(avoidance({}, east, clear, 0.5f, 4.0f, 10.0f).is_zero());
    }
    CHECK(avoidance({}, {}, std::vector<float>{3.0f, 0.0f, 1.0f}, 0.5f, 4.0f, 10.0f).is_zero());
    CHECK(avoidance({}, east, std::vector<float>{4.0f, -0.5f, 1.0f, 2.0f, 0.5f, 1.0f}, 0.5f, 4.0f, 10.0f).y < 0.0f);
    CHECK(near(avoidance({}, east, std::vector<float>{-1.0f, 0.0f, 1.0f}, 0.5f, 4.0f, 10.0f), 10.0f, 0.0f));
    CHECK(near(avoidance({0.0f, 0.5f}, {}, std::vector<float>{0.0f, 0.0f, 1.0f}, 0.5f, 4.0f, 10.0f), 0.0f, 10.0f));
    CHECK(near(avoidance({}, east, std::vector<float>{1.2f, 0.0f, 1.0f, 0.0f, 0.5f, 1.0f}, 0.5f, 4.0f, 10.0f), 0.0f,
            -10.0f));
    CHECK(near(avoidance({}, east, std::vector<float>{0.0f, 0.0f, 1.0f}, 0.5f, 4.0f, 10.0f), 0.0f, 10.0f));
    CHECK(near(avoidance({}, {}, std::vector<float>{0.0f, 0.0f, 1.0f}, 0.5f, 4.0f, 10.0f), 10.0f, 0.0f));
}

TEST_CASE("the pipeline sums target, separation and avoidance in order and caps the speed", "[steering]") {
    SteeringConfig config;
    config.max_speed = 4.0f;
    config.separation_radius = 2.0f;
    Agents a;
    a.positions = {{0.0f, 0.0f}, {0.0f, -1.0f}};
    a.velocities = {{}, {}};
    a.targets = {{10.0f, 0.0f}, {}};
    a.modes = {static_cast<uint8_t>(TargetMode::Seek), static_cast<uint8_t>(TargetMode::None)};
    a.offsets = {0, 1, 1};
    a.indices = {1};
    const SteeringBatch batch = a.batch();
    REQUIRE(batch.validate().empty());
    const Vec2 expected = (seek({}, {10.0f, 0.0f}, 4.0f) + separation(0, a.positions, a.indices, 2.0f, 4.0f))
                                  .limit_length(4.0f);
    CHECK(desired_velocity(batch, 0, config) == expected);
    // Agent 1 has no target, no velocity, no neighbours and no obstacles.
    CHECK(desired_velocity(batch, 1, config).is_zero());
}

TEST_CASE("a 1,000-agent batch runs in one call, capped and deterministic", "[steering]") {
    const Agents a = grid_agents(32);  // 1,024 agents
    const SteeringBatch batch = a.batch();
    REQUIRE(batch.validate().empty());
    SteeringConfig config;
    config.max_speed = 4.0f;
    std::vector<Vec2> first(a.positions.size());
    compute_desired_velocities(batch, config, first);
    for (const Vec2 v : first) {
        CHECK(std::isfinite(v.x));
        CHECK(std::isfinite(v.y));
        CHECK(v.length() <= 4.0f + kTolerance);
    }
    for (int run = 0; run < 3; ++run) {
        std::vector<Vec2> again(a.positions.size());
        compute_desired_velocities(batch, config, again);
        CHECK(again == first);
    }
    // The batch equals one agent at a time.
    for (size_t i = 0; i < a.positions.size(); i += 97) {
        CHECK(desired_velocity(batch, static_cast<int32_t>(i), config) == first[i]);
    }
}

TEST_CASE("malformed batches and configurations are reported", "[steering]") {
    Agents a = grid_agents(4);
    CHECK(a.batch().validate().empty());
    Agents short_modes = a;
    short_modes.modes.pop_back();
    CHECK_FALSE(short_modes.batch().validate().empty());
    Agents bad_index = a;
    bad_index.indices[0] = 16;
    CHECK_FALSE(bad_index.batch().validate().empty());
    Agents bad_obstacles = a;
    bad_obstacles.obstacles = {1.0f, 2.0f};
    CHECK_FALSE(bad_obstacles.batch().validate().empty());
    Agents decreasing = a;
    decreasing.offsets[2] = decreasing.offsets[1] - 1;
    CHECK_FALSE(decreasing.batch().validate().empty());
    Agents no_offsets = a;
    no_offsets.offsets.clear();
    CHECK_FALSE(no_offsets.batch().validate().empty());
    no_offsets.indices.clear();
    CHECK(no_offsets.batch().validate().empty());
    CHECK(Agents{}.batch().validate().empty());

    SteeringConfig config;
    CHECK(config.validate().empty());
    config.max_speed = 0.0f;
    CHECK_FALSE(config.validate().empty());
    config = {};
    config.separation_weight = -1.0f;
    CHECK_FALSE(config.validate().empty());
    config = {};
    config.arrival_radius = std::nanf("");
    CHECK_FALSE(config.validate().empty());
    config = {};
    config.arrival_radius = 0.01f;
    CHECK_FALSE(config.validate().empty());
}
