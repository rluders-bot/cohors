#pragma once

#include <vector>

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/vector2.hpp>

#include "rts_core/spatial_hash.hpp"

namespace cohors {

/// The native spatial index (C-10, M3-04): holds an rts_core::SpatialHash. Positions are
/// simulation-plane Vector2s, IDs packed EntityIds. Bulk calls take and return packed arrays and cross
/// the boundary once per batch; batch results are compressed rows, as the C# SpatialHashIndex:
/// { "ids": PackedInt64Array, "offsets": PackedInt32Array (query count + 1),
///   "totals": PackedInt32Array (matches before the cap) }, or { "error": message } for a malformed batch
///   or one whose kept IDs exceed the int32 offset range.
class CohorsSpatialHash : public godot::RefCounted {
    GDCLASS(CohorsSpatialHash, godot::RefCounted)

public:
    /// False, with an error, unless finite and > 0. Rehashes every stored point.
    bool set_cell_size(float cell_size);
    float get_cell_size() const { return hash_.cell_size(); }
    /// False, with an error, unless >= 1.
    bool set_max_results(int32_t max_results);
    int32_t get_max_results() const { return hash_.max_results(); }

    bool insert(int64_t id, const godot::Vector2 &position) { return hash_.insert(id, position.x, position.y); }
    bool update(int64_t id, const godot::Vector2 &position) { return hash_.update(id, position.x, position.y); }
    /// Insert or update one ID.
    bool upsert(int64_t id, const godot::Vector2 &position) { return hash_.set(id, position.x, position.y); }
    bool remove(int64_t id) { return hash_.remove(id); }
    bool has(int64_t id) const { return hash_.contains(id); }
    void clear() { hash_.clear(); }
    int32_t get_count() const { return hash_.count(); }
    int32_t get_cell_count() const { return hash_.cell_count(); }
    int64_t get_memory_bytes() const { return hash_.estimated_bytes(); }

    /// Upserts every ID; returns how many were accepted, -1 when the lengths differ.
    int32_t set_positions(const godot::PackedInt64Array &ids, const godot::PackedVector2Array &positions);
    /// Removes every listed ID; returns how many were stored.
    int32_t remove_many(const godot::PackedInt64Array &ids);

    /// IDs within radius (inclusive), nearest first; exclude_id 0 excludes nothing.
    godot::PackedInt64Array query_radius(const godot::Vector2 &center, float radius, int64_t exclude_id);
    /// Matches found by the last query_radius before the cap.
    int32_t get_last_total() const { return last_total_; }

    /// radii holds one value or one per centre; exclude_ids is empty or one per centre.
    godot::Dictionary query_radius_batch(const godot::PackedVector2Array &centers, const godot::PackedFloat32Array &radii,
            const godot::PackedInt64Array &exclude_ids);
    /// Neighbours of stored IDs, each row excluding its own ID (the separation query).
    godot::Dictionary query_neighbors(const godot::PackedInt64Array &ids, float radius);

protected:
    static void _bind_methods();

private:
    godot::Dictionary pack(const rts_core::SpatialBatch &batch) const;

    rts_core::SpatialHash hash_;
    rts_core::SpatialBatch batch_;
    std::vector<int64_t> row_;
    std::vector<float> xs_;
    std::vector<float> ys_;
    int32_t last_total_ = 0;
};

}  // namespace cohors
