#include <catch2/catch_test_macros.hpp>

#include <cmath>
#include <numbers>
#include <random>
#include <vector>

#include "rts_core/vision.hpp"

using namespace rts_core;

namespace {

int64_t id(uint32_t index, uint32_t generation = 1) {
    return static_cast<int64_t>((static_cast<uint64_t>(generation) << 32) | index);
}

// A viewer standing in the middle of cell (cx, cy) of a grid with cell size 1 and origin 0.
VisionViewer viewer(uint32_t n, uint16_t team, float cx, float cy, float radius, float fx = 0.0f, float fy = 0.0f,
        float cone = 0.0f) {
    return VisionViewer{id(n), team, cx + 0.5f, cy + 0.5f, radius, fx, fy, cone};
}

VisionGrid make(int32_t size = 24, int32_t teams = 2) {
    VisionGrid grid;
    REQUIRE(grid.configure(size, size, 1.0f, 0.0f, 0.0f, teams));
    return grid;
}

}  // namespace

TEST_CASE("vision: a viewer sees every unobstructed cell in radius and nothing else", "[vision]") {
    VisionGrid grid = make();
    const VisionViewer v = viewer(1, 0, 12, 12, 5.0f);
    REQUIRE(grid.update_viewers({&v, 1}) == 1);
    grid.compute();
    for (int y = 0; y < 24; ++y) {
        for (int x = 0; x < 24; ++x) {
            const bool in_range = (x - 12) * (x - 12) + (y - 12) * (y - 12) <= 25;
            REQUIRE(grid.visible(0, x, y) == in_range);
        }
    }
}

TEST_CASE("vision: a wall hides the cells behind it but is itself seen", "[vision]") {
    VisionGrid grid = make();
    std::vector<uint8_t> blockers(24 * 24, 0);
    for (int y = 0; y < 24; ++y) {
        blockers[static_cast<size_t>(y * 24 + 15)] = 1;
    }
    REQUIRE(grid.set_blockers(blockers));
    const VisionViewer v = viewer(1, 0, 12, 12, 8.0f);
    grid.update_viewers({&v, 1});
    grid.compute();
    CHECK(grid.visible(0, 14, 12));
    CHECK(grid.visible(0, 15, 12));
    CHECK_FALSE(grid.visible(0, 16, 12));
    CHECK_FALSE(grid.visible(0, 18, 14));
    CHECK(grid.visible(0, 8, 12));
}

TEST_CASE("vision: corner rule, a diagonal tie steps both axes", "[vision]") {
    // From (0,0) to (2,2) the line passes (1,1) only; one blocker at (1,0) does not occlude it.
    VisionGrid grid = make(8, 1);
    std::vector<uint8_t> blockers(64, 0);
    blockers[1] = 1;  // (1, 0)
    grid.set_blockers(blockers);
    const VisionViewer v = viewer(1, 0, 0, 0, 4.0f);
    grid.update_viewers({&v, 1});
    grid.compute();
    CHECK(grid.visible(0, 2, 2));
    CHECK(grid.visible(0, 1, 1));
    CHECK_FALSE(grid.visible(0, 3, 0));
    // Both orthogonal neighbours blocked: the diagonal step cannot cut the corner.
    blockers[8] = 1;  // (0, 1)
    grid.set_blockers(blockers);
    grid.compute();
    CHECK_FALSE(grid.visible(0, 1, 1));
    CHECK_FALSE(grid.visible(0, 2, 2));
    // A blocker on the diagonal does hide what is behind it.
    blockers[1] = 0;
    blockers[8] = 0;
    blockers[9] = 1;  // (1, 1)
    grid.set_blockers(blockers);
    grid.compute();
    CHECK(grid.visible(0, 1, 1));
    CHECK_FALSE(grid.visible(0, 2, 2));
}

TEST_CASE("vision: radius boundary is inclusive in cell units", "[vision]") {
    VisionGrid grid = make(16, 1);
    const VisionViewer v = viewer(1, 0, 8, 8, 5.0f);  // (3,4) is exactly 5 cells away
    grid.update_viewers({&v, 1});
    grid.compute();
    CHECK(grid.visible(0, 11, 12));
    CHECK_FALSE(grid.visible(0, 11, 13));
}

TEST_CASE("vision: a point on a cell boundary belongs to the cell on its positive side", "[vision][rounding]") {
    VisionGrid grid;
    REQUIRE(grid.configure(8, 8, 2.0f, -4.0f, -4.0f, 1));
    const VisionViewer on_edge{id(1), 0, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f};  // (0-(-4))/2 = 2.0 exactly: cell 2
    grid.update_viewers({&on_edge, 1});
    grid.compute();
    CHECK(grid.visible(0, 2, 2));
    CHECK_FALSE(grid.visible(0, 1, 1));
    const VisionViewer below{id(1), 0, -1e-6f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f};  // just below 0 (4 - 1e-6 is still below 4 in float): x cell 1
    grid.update_viewers({&below, 1});
    grid.compute();
    CHECK(grid.visible(0, 1, 2));
    CHECK_FALSE(grid.visible(0, 2, 2));
    const VisionViewer outside{id(1), 0, -4.5f, 0.0f, 5.0f, 0.0f, 0.0f, 0.0f};  // left of the grid sees nothing
    grid.update_viewers({&outside, 1});
    const VisionBatch &batch = grid.compute();
    CHECK_FALSE(batch.empty());
    for (int y = 0; y < 8; ++y) {
        for (int x = 0; x < 8; ++x) {
            CHECK_FALSE(grid.visible(0, x, y));
        }
    }
}

TEST_CASE("vision: the cone is edge inclusive", "[vision]") {
    VisionGrid grid = make(16, 1);
    const float quarter = std::numbers::pi_v<float> / 2.0f;  // 90 degrees: +-45 around +x
    const VisionViewer v = viewer(1, 0, 8, 8, 6.0f, 1.0f, 0.0f, quarter);
    grid.update_viewers({&v, 1});
    grid.compute();
    CHECK(grid.visible(0, 12, 8));
    CHECK(grid.visible(0, 11, 11));    // exactly 45 degrees
    CHECK_FALSE(grid.visible(0, 8, 12));
    CHECK_FALSE(grid.visible(0, 4, 8));
}

TEST_CASE("vision: teams do not share visible or explored state", "[vision]") {
    VisionGrid grid = make();
    const VisionViewer vs[] = {viewer(1, 0, 3, 3, 3.0f), viewer(2, 1, 20, 20, 3.0f)};
    grid.update_viewers(vs);
    grid.compute();
    CHECK(grid.visible(0, 3, 3));
    CHECK_FALSE(grid.visible(1, 3, 3));
    CHECK(grid.visible(1, 20, 20));
    CHECK_FALSE(grid.explored(0, 20, 20));
}

TEST_CASE("vision: explored persists when a cell stops being visible", "[vision]") {
    VisionGrid grid = make();
    const VisionViewer v = viewer(1, 0, 3, 3, 2.0f);
    grid.update_viewers({&v, 1});
    grid.compute();
    const VisionViewer moved = viewer(1, 0, 18, 18, 2.0f);
    grid.update_viewers({&moved, 1});
    const VisionBatch &batch = grid.compute();
    CHECK_FALSE(grid.visible(0, 3, 3));
    CHECK(grid.explored(0, 3, 3));
    CHECK(grid.visible(0, 18, 18));
    REQUIRE(batch.cell_teams.size() == 1);
    CHECK(batch.newly_explored[0] == static_cast<int32_t>(batch.revealed_cells.size()));
    CHECK_FALSE(batch.hidden_cells.empty());
}

TEST_CASE("vision: compute batches one group per team and is empty when nothing changed", "[vision]") {
    VisionGrid grid = make();
    const VisionViewer vs[] = {viewer(1, 0, 3, 3, 2.0f), viewer(2, 1, 20, 20, 2.0f)};
    grid.update_viewers(vs);
    const VisionBatch &first = grid.compute();
    CHECK(first.cell_teams == std::vector<int32_t>{0, 1});
    CHECK(first.revealed_offsets.size() == 3);
    CHECK(grid.compute().empty());
    CHECK(grid.update_viewers(vs) == 2);  // same values still count as a push, and recompute to no change
    CHECK(grid.compute().cell_teams.empty());
}

TEST_CASE("vision: tracked entities are revealed and hidden in ascending ID order", "[vision]") {
    VisionGrid grid = make();
    const VisionViewer v = viewer(1, 0, 5, 5, 4.0f);
    grid.update_viewers({&v, 1});
    const VisionTarget ts[] = {{id(9), 5.5f, 6.5f}, {id(3), 6.5f, 5.5f}, {id(7), 20.5f, 20.5f}};
    REQUIRE(grid.update_targets(ts) == 3);
    const VisionBatch &b = grid.compute();
    REQUIRE(b.reveal_teams == std::vector<int32_t>{0});
    CHECK(b.revealed_entities == std::vector<int64_t>{id(3), id(9)});
    CHECK(grid.entity_visible(0, id(3)));
    CHECK_FALSE(grid.entity_visible(1, id(3)));
    CHECK_FALSE(grid.entity_visible(0, id(7)));
    REQUIRE(grid.remove_target(id(3)));
    const VisionBatch &b2 = grid.compute();
    REQUIRE(b2.hide_teams == std::vector<int32_t>{0});
    CHECK(b2.hidden_entities == std::vector<int64_t>{id(3)});
}

TEST_CASE("vision: invalid input is rejected", "[vision]") {
    VisionGrid grid = make();
    const VisionViewer bad[] = {
        {id(1), 5, 1.0f, 1.0f, 2.0f, 0, 0, 0},                                       // team out of range
        {id(1), 0, std::nanf(""), 1.0f, 2.0f, 0, 0, 0},                              // not finite
        {id(1), 0, 1.0f, 1.0f, -1.0f, 0, 0, 0},                                      // negative radius
        {static_cast<int64_t>(0xFFFFFFFFull | (1ull << 32)), 0, 1.0f, 1.0f, 2.0f, 0, 0, 0},  // invalid index
        {static_cast<int64_t>(5), 0, 1.0f, 1.0f, 2.0f, 0, 0, 0},                     // generation 0
    };
    CHECK(grid.update_viewers(bad) == 0);
    CHECK(grid.viewer_count() == 0);
    VisionGrid unconfigured;
    CHECK(unconfigured.update_viewers(bad) == 0);
    CHECK(unconfigured.compute().empty());
    CHECK_FALSE(grid.configure(0, 4, 1.0f, 0.0f, 0.0f, 1));
    CHECK_FALSE(grid.set_blockers(std::vector<uint8_t>(3, 0)));
}

TEST_CASE("vision: removing and re-adding viewers keeps the table consistent", "[vision]") {
    VisionGrid grid = make();
    for (uint32_t i = 0; i < 20; ++i) {
        const VisionViewer v = viewer(i + 1, static_cast<uint16_t>(i % 2), static_cast<float>(i), 5.0f, 1.0f);
        grid.update_viewers({&v, 1});
    }
    for (uint32_t i = 0; i < 20; i += 3) {
        REQUIRE(grid.remove_viewer(id(i + 1)));
    }
    CHECK_FALSE(grid.remove_viewer(id(1)));
    grid.compute();
    for (uint32_t i = 0; i < 20; ++i) {
        const bool removed = i % 3 == 0;
        CHECK(grid.visible(static_cast<int32_t>(i % 2), static_cast<int32_t>(i), 5) == !removed);
    }
}

TEST_CASE("vision: random maps give a stable, symmetric-free digest", "[vision]") {
    // Determinism: the same inputs give the same batch twice, whatever the insertion order.
    std::mt19937 rng(7);
    for (int round = 0; round < 20; ++round) {
        std::vector<uint8_t> blockers(40 * 40);
        for (auto &b : blockers) {
            b = rng() % 100 < 12 ? 1 : 0;
        }
        std::vector<VisionViewer> vs;
        for (uint32_t i = 0; i < 30; ++i) {
            vs.push_back(viewer(i + 1, static_cast<uint16_t>(rng() % 3), static_cast<float>(rng() % 40), static_cast<float>(rng() % 40),
                    1.0f + static_cast<float>(rng() % 8)));
        }
        VisionGrid a;
        VisionGrid b;
        a.configure(40, 40, 1.0f, 0.0f, 0.0f, 3);
        b.configure(40, 40, 1.0f, 0.0f, 0.0f, 3);
        a.set_blockers(blockers);
        b.set_blockers(blockers);
        a.update_viewers(vs);
        std::vector<VisionViewer> reversed(vs.rbegin(), vs.rend());
        b.update_viewers(reversed);
        const VisionBatch &ba = a.compute();
        const VisionBatch &bb = b.compute();
        CHECK(ba.revealed_cells == bb.revealed_cells);
        CHECK(ba.cell_teams == bb.cell_teams);
    }
}
