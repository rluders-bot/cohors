#include <catch2/catch_test_macros.hpp>

#include <algorithm>
#include <cmath>
#include <limits>
#include <random>
#include <unordered_map>
#include <vector>

#include "rts_core/spatial_hash.hpp"

using namespace rts_core;

namespace {

// EntityId.pack(index, generation) in the signed 64-bit Godot form.
int64_t id(uint32_t index, uint32_t generation = 1) {
    return static_cast<int64_t>((static_cast<uint64_t>(generation) << 32) | index);
}

struct Point {
    int64_t id;
    float x;
    float y;
};

// The contract without cells: every point that passes the rule 1 and rule 4 tests, sorted by (d2,
// unsigned ID). What every backend must return for any cell size.
std::vector<int64_t> brute_force(const std::vector<Point> &points, float x, float y, float radius, int64_t exclude,
        int32_t cap, int32_t &total) {
    std::vector<std::pair<double, uint64_t>> matches;
    total = 0;
    if (std::isfinite(x) && std::isfinite(y) && radius >= 0.0f) {
        const double r = radius;
        for (const auto &p : points) {
            const double dx = static_cast<double>(p.x) - x;
            const double dy = static_cast<double>(p.y) - y;
            if (std::abs(dx) > r || std::abs(dy) > r || dx * dx + dy * dy > r * r || p.id == exclude) {
                continue;
            }
            matches.emplace_back(dx * dx + dy * dy, static_cast<uint64_t>(p.id));
        }
    }
    std::sort(matches.begin(), matches.end());
    total = static_cast<int32_t>(matches.size());
    std::vector<int64_t> out;
    for (size_t i = 0; i < matches.size() && i < static_cast<size_t>(cap); ++i) {
        out.push_back(static_cast<int64_t>(matches[i].second));
    }
    return out;
}

std::vector<int64_t> query(SpatialHash &hash, float x, float y, float radius, int64_t exclude = 0) {
    std::vector<int64_t> out;
    hash.query_radius(x, y, radius, exclude, out);
    return out;
}

}  // namespace

TEST_CASE("radius query is inclusive and sorted by distance then id", "[spatial]") {
    SpatialHash hash;
    REQUIRE(hash.set_cell_size(2.0f));
    for (uint32_t yy = 0; yy < 9; ++yy) {
        for (uint32_t xx = 0; xx < 9; ++xx) {
            REQUIRE(hash.insert(id(yy * 9 + xx), static_cast<float>(xx), static_cast<float>(yy)));
        }
    }
    std::vector<int64_t> out;
    CHECK(hash.query_radius(4.0f, 4.0f, 1.0f, 0, out) == 5);
    CHECK(out == std::vector<int64_t>{id(40), id(31), id(39), id(41), id(49)});
    CHECK(query(hash, 4.0f, 4.0f, 1.0f, id(40)).size() == 4);
    CHECK(query(hash, 100.0f, 100.0f, 5.0f).empty());
}

TEST_CASE("boundary points are stored once and found from every side", "[spatial]") {
    SpatialHash hash;
    REQUIRE(hash.set_cell_size(4.0f));
    // On cell corners, edges, and the origin, including negative coordinates.
    const std::vector<Point> points = {{id(1), 0, 0}, {id(2), 4, 0}, {id(3), -4, -4}, {id(4), 4, 4}, {id(5), 0, -4},
            {id(6), -0.0f, 8}};
    for (const auto &p : points) {
        REQUIRE(hash.insert(p.id, p.x, p.y));
    }
    CHECK(hash.count() == 6);
    // A query reaching exactly to a boundary point keeps it (inclusive).
    CHECK(query(hash, 2.0f, 0.0f, 2.0f) == std::vector<int64_t>{id(1), id(2)});
    CHECK(query(hash, -2.0f, -4.0f, 2.0f) == std::vector<int64_t>{id(3), id(5)});
    // Every point exactly once with a huge radius.
    auto all = query(hash, 0.0f, 0.0f, 1000.0f);
    std::sort(all.begin(), all.end());
    CHECK(std::adjacent_find(all.begin(), all.end()) == all.end());
    CHECK(all.size() == 6);
}

TEST_CASE("insert, update, remove, and reinsert leave no stale entries", "[spatial]") {
    SpatialHash hash;
    CHECK(hash.insert(id(1), 1.0f, 1.0f));
    CHECK_FALSE(hash.insert(id(1), 2.0f, 2.0f));
    CHECK_FALSE(hash.update(id(2), 2.0f, 2.0f));
    CHECK(hash.set(id(2), 2.0f, 2.0f));
    CHECK(hash.update(id(1), 50.0f, 50.0f));
    CHECK(query(hash, 1.0f, 1.0f, 0.5f).empty());
    CHECK(query(hash, 50.0f, 50.0f, 0.0f) == std::vector<int64_t>{id(1)});
    CHECK(hash.remove(id(1)));
    CHECK_FALSE(hash.remove(id(1)));
    CHECK_FALSE(hash.contains(id(1)));
    CHECK(query(hash, 50.0f, 50.0f, 10.0f).empty());
    CHECK(hash.insert(id(1), 2.5f, 2.0f));
    CHECK(query(hash, 2.0f, 2.0f, 1.0f) == std::vector<int64_t>{id(2), id(1)});
    CHECK(hash.cell_count() == 1);
    hash.clear();
    CHECK(hash.count() == 0);
    CHECK(hash.cell_count() == 0);
    CHECK(query(hash, 2.0f, 2.0f, 100.0f).empty());
    CHECK(hash.insert(id(1), 0.0f, 0.0f));
    CHECK(query(hash, 0.0f, 0.0f, 1.0f) == std::vector<int64_t>{id(1)});
}

TEST_CASE("invalid ids, positions, and parameters are rejected", "[spatial]") {
    SpatialHash hash;
    const float nan = std::numeric_limits<float>::quiet_NaN();
    const float inf = std::numeric_limits<float>::infinity();
    CHECK_FALSE(hash.insert(0, 0.0f, 0.0f));                                  // generation 0
    CHECK_FALSE(hash.insert(id(0xFFFFFFFFu), 0.0f, 0.0f));                     // invalid index
    CHECK(hash.insert(id(0xFFFFFFFEu, 0xFFFFFFFFu), 0.0f, 0.0f));              // negative when signed
    CHECK_FALSE(hash.insert(id(1), nan, 0.0f));
    CHECK_FALSE(hash.insert(id(1), 0.0f, inf));
    CHECK(hash.insert(id(1), 0.0f, 0.0f));
    CHECK_FALSE(hash.update(id(1), inf, 0.0f));
    CHECK_FALSE(hash.set_cell_size(0.0f));
    CHECK_FALSE(hash.set_cell_size(-1.0f));
    CHECK_FALSE(hash.set_cell_size(nan));
    CHECK_FALSE(hash.set_max_results(0));
    CHECK(hash.cell_size() == SpatialHash::kDefaultCellSize);
    CHECK(query(hash, 0.0f, 0.0f, -1.0f).empty());
    CHECK(query(hash, 0.0f, 0.0f, nan).empty());
    CHECK(query(hash, nan, 0.0f, 1.0f).empty());
    CHECK(query(hash, 0.0f, 0.0f, -0.0f).size() == 2);
    // An infinite radius finds everything.
    CHECK(query(hash, 0.0f, 0.0f, inf).size() == 2);
    // The unsigned order puts the generation 0xFFFFFFFF id last.
    CHECK(query(hash, 0.0f, 0.0f, 0.0f) == std::vector<int64_t>{id(1), id(0xFFFFFFFEu, 0xFFFFFFFFu)});
}

TEST_CASE("the cap keeps the nearest ids and reports the total", "[spatial]") {
    SpatialHash hash;
    REQUIRE(hash.set_max_results(3));
    for (uint32_t i = 1; i <= 10; ++i) {
        REQUIRE(hash.insert(id(i), static_cast<float>(i), 0.0f));
    }
    std::vector<int64_t> out;
    CHECK(hash.query_radius(0.0f, 0.0f, 100.0f, 0, out) == 10);
    CHECK(out == std::vector<int64_t>{id(1), id(2), id(3)});
}

TEST_CASE("far coordinates share the clamped edge cells", "[spatial]") {
    SpatialHash hash;
    REQUIRE(hash.set_cell_size(1.0f));
    REQUIRE(hash.insert(id(1), 1e10f, 0.0f));
    REQUIRE(hash.insert(id(2), 2e10f, 0.0f));
    REQUIRE(hash.insert(id(3), -3e10f, -3e10f));
    CHECK(hash.cell_count() == 2);
    CHECK(query(hash, 2e10f, 0.0f, 1.0f) == std::vector<int64_t>{id(2)});
    auto both = query(hash, 1.5e10f, 0.0f, 6e9f);
    std::sort(both.begin(), both.end());
    CHECK(both == std::vector<int64_t>{id(1), id(2)});
    CHECK(query(hash, -3e10f, -3e10f, 0.0f) == std::vector<int64_t>{id(3)});
}

TEST_CASE("batch and neighbour forms equal single queries", "[spatial]") {
    SpatialHash hash;
    std::mt19937 rng(7);
    std::uniform_real_distribution<float> coord(-20.0f, 20.0f);
    std::vector<int64_t> ids;
    std::vector<float> xs;
    std::vector<float> ys;
    for (uint32_t i = 0; i < 300; ++i) {
        ids.push_back(id(i));
        xs.push_back(coord(rng));
        ys.push_back(coord(rng));
    }
    REQUIRE(hash.set_positions(ids, xs, ys) == 300);
    CHECK(hash.set_positions(ids, xs, std::span<const float>(ys).first(3)) == -1);
    const std::vector<float> radii = {3.0f};
    SpatialBatch batch;
    REQUIRE(hash.query_batch(xs, ys, radii, ids, batch));
    SpatialBatch neighbors;
    REQUIRE(hash.query_neighbors(ids, 3.0f, neighbors));
    CHECK(batch.ids == neighbors.ids);
    CHECK(batch.offsets == neighbors.offsets);
    CHECK(batch.totals == neighbors.totals);
    REQUIRE(batch.offsets.size() == ids.size() + 1);
    std::vector<int64_t> single;
    for (size_t q = 0; q < ids.size(); ++q) {
        const int32_t total = hash.query_radius(xs[q], ys[q], 3.0f, ids[q], single);
        CHECK(total == batch.totals[q]);
        CHECK(std::vector<int64_t>(batch.ids.begin() + batch.offsets[q], batch.ids.begin() + batch.offsets[q + 1]) == single);
    }
    // Malformed batches.
    CHECK_FALSE(hash.query_batch(xs, std::span<const float>(ys).first(2), radii, {}, batch));
    CHECK_FALSE(hash.query_batch(xs, ys, std::vector<float>{1.0f, 2.0f}, {}, batch));
    CHECK_FALSE(hash.query_batch(xs, ys, radii, std::span<const int64_t>(ids).first(1), batch));
    // Empty batch, and a missing id gives an empty row.
    REQUIRE(hash.query_batch({}, {}, radii, {}, batch));
    CHECK(batch.offsets == std::vector<int32_t>{0});
    REQUIRE(hash.query_neighbors(std::vector<int64_t>{id(9999)}, 3.0f, neighbors));
    CHECK(neighbors.offsets == std::vector<int32_t>{0, 0});
    CHECK(neighbors.totals == std::vector<int32_t>{0});
    CHECK(hash.remove_many(std::vector<int64_t>{id(0), id(0), id(9999)}) == 1);
}

TEST_CASE("batch inputs that view the output buffer are read before it is overwritten", "[spatial]") {
    SpatialHash hash;
    hash.set_max_results(1);
    REQUIRE(hash.insert(id(1), 0.0f, 0.0f));
    REQUIRE(hash.insert(id(2), 1.0f, 0.0f));
    REQUIRE(hash.insert(id(3), 10.0f, 0.0f));
    const std::vector<int64_t> ids = {id(1), id(2), id(3)};
    SpatialBatch expected;
    REQUIRE(hash.query_neighbors(ids, 2.0f, expected));
    REQUIRE(expected.totals == std::vector<int32_t>{1, 1, 0});

    // The caller reuses the batch: its own ids are the next query's input.
    SpatialBatch batch;
    batch.ids = ids;
    REQUIRE(hash.query_neighbors(batch.ids, 2.0f, batch));
    CHECK(batch.ids == expected.ids);
    CHECK(batch.offsets == expected.offsets);
    CHECK(batch.totals == expected.totals);

    const std::vector<float> xs = {0.0f, 1.0f, 10.0f};
    const std::vector<float> ys = {0.0f, 0.0f, 0.0f};
    const std::vector<float> radii = {2.0f};
    batch.ids = ids;
    REQUIRE(hash.query_batch(xs, ys, radii, batch.ids, batch));
    CHECK(batch.ids == expected.ids);
    CHECK(batch.totals == expected.totals);
}

TEST_CASE("mirrored points tie exactly, so the lower id comes first", "[spatial]") {
    // About the centre (c, c), (p, q) and (q, p) are at the same distance; with separate roundings
    // (rule 1, as in C#) their squared distances are bit-identical. A small off-grid c makes dx and
    // dy carry more bits than a double product keeps, so a fused multiply-add (floating-point
    // contraction) would round dx*dx + dy*dy and dy*dy + dx*dx differently and order some pairs by
    // position instead of by ID.
    std::mt19937 rng(91);
    std::uniform_real_distribution<float> coord(-50.0f, 50.0f);
    std::uniform_real_distribution<float> centre(0.0f, 0.01f);
    SpatialHash hash;
    for (int i = 0; i < 2000; ++i) {
        const float c = centre(rng);
        const float p = coord(rng);
        const float q = coord(rng);
        for (const bool swap : {false, true}) {
            hash.clear();
            REQUIRE(hash.insert(id(1), swap ? q : p, swap ? p : q));
            REQUIRE(hash.insert(id(2), swap ? p : q, swap ? q : p));
            REQUIRE(query(hash, c, c, 100.0f) == std::vector<int64_t>{id(1), id(2)});
        }
    }
}

TEST_CASE("results match brute force for any cell size and insertion order", "[spatial]") {
    std::mt19937 rng(20261216);
    std::uniform_real_distribution<float> unit(0.0f, 1.0f);
    for (int trial = 0; trial < 150; ++trial) {
        const float extent = 1.0f + unit(rng) * 200.0f;
        const auto count = static_cast<uint32_t>(1 + rng() % 400);
        std::vector<Point> points;
        for (uint32_t i = 0; i < count; ++i) {
            float x = (unit(rng) - 0.5f) * extent;
            float y = (unit(rng) - 0.5f) * extent;
            if (trial % 3 == 0) {  // snap onto a 0.5 lattice: boundary and equal-distance ties
                x = std::round(x * 2.0f) / 2.0f;
                y = std::round(y * 2.0f) / 2.0f;
            }
            points.push_back({id(static_cast<uint32_t>(rng() % 100000), 1 + static_cast<uint32_t>(rng() % 3)), x, y});
        }
        std::sort(points.begin(), points.end(), [](const Point &a, const Point &b) { return a.id < b.id; });
        points.erase(std::unique(points.begin(), points.end(), [](const Point &a, const Point &b) { return a.id == b.id; }),
                points.end());
        SpatialHash a;
        SpatialHash b;
        REQUIRE(a.set_cell_size(0.25f + unit(rng) * 8.0f));
        REQUIRE(b.set_cell_size(0.5f + unit(rng) * 3.0f));
        const auto cap = static_cast<int32_t>(1 + rng() % 40);
        REQUIRE(a.set_max_results(cap));
        REQUIRE(b.set_max_results(cap));
        for (const auto &p : points) {
            REQUIRE(a.insert(p.id, p.x, p.y));
        }
        for (auto it = points.rbegin(); it != points.rend(); ++it) {
            REQUIRE(b.insert(it->id, it->x + 1.0f, it->y));
            REQUIRE(b.update(it->id, it->x, it->y));
        }
        for (int q = 0; q < 20; ++q) {
            const float x = (unit(rng) - 0.5f) * extent;
            const float y = (unit(rng) - 0.5f) * extent;
            const float radius = q == 0 ? 0.0f : unit(rng) * extent * 0.3f;
            const int64_t exclude = q % 2 == 0 ? points[rng() % points.size()].id : 0;
            int32_t expected_total = 0;
            const auto expected = brute_force(points, x, y, radius, exclude, cap, expected_total);
            std::vector<int64_t> got;
            CHECK(a.query_radius(x, y, radius, exclude, got) == expected_total);
            CHECK(got == expected);
            CHECK(b.query_radius(x, y, radius, exclude, got) == expected_total);
            CHECK(got == expected);
        }
        // Changing the cell size rehashes and changes nothing observable.
        REQUIRE(a.set_cell_size(b.cell_size()));
        int32_t total = 0;
        const auto expected = brute_force(points, 0.0f, 0.0f, extent * 0.2f, 0, cap, total);
        CHECK(query(a, 0.0f, 0.0f, extent * 0.2f) == expected);
    }
}

TEST_CASE("memory estimate grows with the stored points", "[spatial]") {
    SpatialHash hash;
    const int64_t empty = hash.estimated_bytes();
    for (uint32_t i = 0; i < 2000; ++i) {
        REQUIRE(hash.insert(id(i), static_cast<float>(i % 45) * 2.0f, static_cast<float>(i / 45) * 2.0f));
    }
    const int64_t full = hash.estimated_bytes();
    CHECK(full > empty);
    // Well under the simulation storage allowance; about 100 bytes per point.
    CHECK(full < 2000 * 200);
}

TEST_CASE("flat index map matches std::unordered_map under random puts and erases", "[spatial]") {
    std::mt19937_64 rng(42);
    FlatIndexMap map;
    std::unordered_map<int64_t, int32_t> reference;
    for (int step = 0; step < 200000; ++step) {
        // A small key range forces long probe runs, collisions, and wrap-around.
        const auto key = static_cast<int64_t>(rng() % 512) - 256 + (step % 2 == 0 ? 0 : (int64_t{1} << 40));
        const auto op = rng() % 3;
        if (op == 0) {
            const auto value = static_cast<int32_t>(rng() % 1000);
            map.put(key, value);
            reference[key] = value;
        } else if (op == 1) {
            const auto found = reference.find(key);
            const int32_t expected = found == reference.end() ? -1 : found->second;
            CHECK(map.erase(key) == expected);
            reference.erase(key);
        } else {
            const auto found = reference.find(key);
            CHECK(map.find(key) == (found == reference.end() ? -1 : found->second));
        }
        REQUIRE(map.size() == reference.size());
    }
    for (const auto &[key, value] : reference) {
        CHECK(map.find(key) == value);
    }
    map.clear();
    CHECK(map.empty());
    CHECK(map.find(0) == -1);
}
