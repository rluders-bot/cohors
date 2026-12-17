#pragma once

#include <vector>

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>

#include "rts_core/vision.hpp"

namespace cohors {

/// The native grid vision backend (C-15, M5-02): holds an rts_core::VisionGrid. Every call is one
/// crossing for a whole batch.
///
/// Viewers arrive as parallel arrays: ids (packed EntityIds), teams, and `params`, a
/// PackedFloat32Array of 7 values per viewer: x, y, radius, facing_x, facing_y, cone_angle, and a spare
/// 0. Targets: ids and `positions` (x, y pairs).
///
/// compute() returns the batch as compressed rows grouped by team:
/// { "cell_teams", "revealed_cells", "revealed_offsets", "hidden_cells", "hidden_offsets",
///   "newly_explored", "reveal_teams", "revealed_entities", "reveal_offsets", "hide_teams",
///   "hidden_entities", "hide_offsets" }; group g owns values[offsets[g] .. offsets[g + 1]).
class CohorsVision : public godot::RefCounted {
    GDCLASS(CohorsVision, godot::RefCounted)

public:
    static constexpr int32_t kViewerStride = 7;

    /// False, with an error, when the geometry or team count is invalid. Clears all state.
    bool configure(int32_t width, int32_t height, float cell_size, float origin_x, float origin_y, int32_t teams);
    /// Row-major, one byte per cell, non-zero blocks sight. False when the size does not match.
    bool set_blockers(const godot::PackedByteArray &blockers);
    /// Returns how many viewers were accepted, -1 when the array lengths disagree.
    int32_t update_viewers(const godot::PackedInt64Array &ids, const godot::PackedInt32Array &teams,
            const godot::PackedFloat32Array &params);
    bool remove_viewer(int64_t id) { return grid_.remove_viewer(id); }
    int32_t update_targets(const godot::PackedInt64Array &ids, const godot::PackedFloat32Array &positions);
    bool remove_target(int64_t id) { return grid_.remove_target(id); }
    godot::Dictionary compute();

    bool is_visible(int32_t team, int32_t x, int32_t y) const { return grid_.visible(team, x, y); }
    bool is_explored(int32_t team, int32_t x, int32_t y) const { return grid_.explored(team, x, y); }
    bool is_entity_visible(int32_t team, int64_t id) const { return grid_.entity_visible(team, id); }
    int32_t get_viewer_count() const { return grid_.viewer_count(); }
    int64_t get_memory_bytes() const { return grid_.estimated_bytes(); }

protected:
    static void _bind_methods();

private:
    rts_core::VisionGrid grid_;
    std::vector<rts_core::VisionViewer> viewers_;
    std::vector<rts_core::VisionTarget> targets_;
};

}  // namespace cohors
