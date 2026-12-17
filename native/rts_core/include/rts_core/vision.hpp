#pragma once
// rts_core grid vision (C-15, M5-02): the C++ port of the C# GridVisionBackend (M5-01). It applies the
// same rules (docs/vision.md) to the same inputs and reports the same changes: per-viewer Bresenham
// line of sight over a blocker bitmap, a squared-radius test in cell units, and an optional facing
// cone, computed with the same float/double types so tie cells fall the same way. No Godot types.

#include <cstdint>
#include <span>
#include <vector>

#include "rts_core/spatial_hash.hpp"

namespace rts_core {

/// Keyed by packed EntityId (C-01, signed 64-bit Godot form). Position and radius are in world units.
/// A cone_angle of 0 (or >= 2 pi), or a zero facing vector, means no cone.
struct VisionViewer {
    int64_t id = 0;
    uint16_t team = 0;
    float x = 0.0f;
    float y = 0.0f;
    float radius = 0.0f;
    float facing_x = 0.0f;
    float facing_y = 0.0f;
    float cone_angle = 0.0f;
};

struct VisionTarget {
    int64_t id = 0;
    float x = 0.0f;
    float y = 0.0f;
};

/// What one compute() changed, flat and grouped by team (ascending team) in compressed rows: group g of
/// a kind owns values[offsets[g] .. offsets[g + 1]). Cell indices are y * width + x, ascending; entity
/// IDs ascend as unsigned 64-bit values. Empty when nothing changed.
struct VisionBatch {
    std::vector<int32_t> cell_teams;
    std::vector<int32_t> revealed_cells;
    std::vector<int32_t> revealed_offsets;
    std::vector<int32_t> hidden_cells;
    std::vector<int32_t> hidden_offsets;
    std::vector<int32_t> newly_explored;
    std::vector<int32_t> reveal_teams;
    std::vector<int64_t> revealed_entities;
    std::vector<int32_t> reveal_offsets;
    std::vector<int32_t> hide_teams;
    std::vector<int64_t> hidden_entities;
    std::vector<int32_t> hide_offsets;

    bool empty() const noexcept { return cell_teams.empty() && reveal_teams.empty() && hide_teams.empty(); }
    void clear();
};

class VisionGrid {
public:
    /// False, and no change, when a dimension is below 1, the cell size is not finite and > 0, the origin
    /// is not finite, or teams is outside 1..65535. Clears every viewer, target and visibility state.
    bool configure(int32_t width, int32_t height, float cell_size, float origin_x, float origin_y, int32_t teams);
    /// Replaces the blocker bitmap (row-major, non-zero = blocks sight). False when the size differs from
    /// width * height or the grid is not configured. Visibility is recomputed on the next compute().
    bool set_blockers(std::span<const uint8_t> blockers);

    /// Add or update; returns how many were accepted (valid ID, team in range, finite values, radius >= 0).
    int32_t update_viewers(std::span<const VisionViewer> viewers);
    bool remove_viewer(int64_t id);
    /// Add or update tracked entities; returns how many were accepted (valid ID, finite position).
    int32_t update_targets(std::span<const VisionTarget> targets);
    bool remove_target(int64_t id);

    /// Recomputes visibility for every team and returns what changed since the last call; the reference
    /// stays valid until the next call. Does no work when nothing was pushed.
    const VisionBatch &compute();

    int32_t width() const noexcept { return width_; }
    int32_t height() const noexcept { return height_; }
    int32_t teams() const noexcept { return teams_; }
    int32_t viewer_count() const noexcept { return static_cast<int32_t>(viewers_.size()); }
    int32_t target_count() const noexcept { return static_cast<int32_t>(targets_.size()); }
    bool visible(int32_t team, int32_t x, int32_t y) const noexcept { return has(team, x, y, kVisible); }
    bool explored(int32_t team, int32_t x, int32_t y) const noexcept { return has(team, x, y, kExplored); }
    bool entity_visible(int32_t team, int64_t id) const noexcept;
    /// Capacities of the bitmaps and tables, for the memory budget.
    int64_t estimated_bytes() const noexcept;

    /// The packed-ID validity rule of C-01: index 0xFFFFFFFF and generation 0 are invalid.
    static bool valid_id(int64_t id) noexcept;

private:
    static constexpr uint8_t kVisible = 1;
    static constexpr uint8_t kExplored = 2;

    bool has(int32_t team, int32_t x, int32_t y, uint8_t flag) const noexcept;
    bool in_bounds(int32_t x, int32_t y) const noexcept { return x >= 0 && y >= 0 && x < width_ && y < height_; }
    bool cell_of(float x, float y, int32_t &cx, int32_t &cy) const noexcept;
    void mark(const VisionViewer &viewer, uint8_t *grid) const;
    bool line_of_sight(int32_t x0, int32_t y0, int32_t x1, int32_t y1) const noexcept;
    bool blocked(int32_t x, int32_t y) const noexcept;
    void diff_team(int32_t team);
    void diff_targets(int32_t team);

    int32_t width_ = 0;
    int32_t height_ = 0;
    float cell_size_ = 1.0f;
    float origin_x_ = 0.0f;
    float origin_y_ = 0.0f;
    int32_t teams_ = 0;
    std::vector<uint8_t> blockers_;
    std::vector<std::vector<uint8_t>> state_;
    std::vector<std::vector<uint8_t>> next_;
    FlatIndexMap viewer_index_;
    std::vector<VisionViewer> viewers_;
    FlatIndexMap target_index_;
    std::vector<VisionTarget> targets_;
    std::vector<FlatIndexMap> seen_;  // per team: targets currently visible (value unused)
    bool dirty_ = true;
    VisionBatch batch_;
    std::vector<int64_t> gained_;
    std::vector<int64_t> lost_;
};

}  // namespace rts_core
