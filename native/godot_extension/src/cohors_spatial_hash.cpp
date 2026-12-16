#include "cohors_spatial_hash.hpp"

#include <algorithm>
#include <span>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

namespace cohors {

namespace {

constexpr const char *kOffsetOverflow = "the batch keeps more IDs than int32 offsets can index";

godot::Dictionary error(const char *method, const char *message) {
    godot::UtilityFunctions::push_error(godot::String("CohorsSpatialHash.") + method + ": " + message);
    godot::Dictionary out;
    out["error"] = message;
    return out;
}

std::span<const int64_t> view(const godot::PackedInt64Array &array) {
    return {array.ptr(), static_cast<size_t>(array.size())};
}

}  // namespace

bool CohorsSpatialHash::set_cell_size(float cell_size) {
    if (!hash_.set_cell_size(cell_size)) {
        godot::UtilityFunctions::push_error("CohorsSpatialHash: cell size must be finite and > 0, got ", cell_size);
        return false;
    }
    return true;
}

bool CohorsSpatialHash::set_max_results(int32_t max_results) {
    if (!hash_.set_max_results(max_results)) {
        godot::UtilityFunctions::push_error("CohorsSpatialHash: max results must be >= 1, got ", max_results);
        return false;
    }
    return true;
}

int32_t CohorsSpatialHash::set_positions(const godot::PackedInt64Array &ids, const godot::PackedVector2Array &positions) {
    if (ids.size() != positions.size()) {
        godot::UtilityFunctions::push_error("CohorsSpatialHash.set_positions: ids and positions must have the same length");
        return -1;
    }
    const godot::Vector2 *p = positions.ptr();
    const int64_t *id = ids.ptr();
    int32_t accepted = 0;
    for (int64_t i = 0; i < ids.size(); ++i) {
        accepted += hash_.set(id[i], p[i].x, p[i].y) ? 1 : 0;
    }
    return accepted;
}

int32_t CohorsSpatialHash::remove_many(const godot::PackedInt64Array &ids) {
    return hash_.remove_many(view(ids));
}

godot::PackedInt64Array CohorsSpatialHash::query_radius(const godot::Vector2 &center, float radius, int64_t exclude_id) {
    last_total_ = hash_.query_radius(center.x, center.y, radius, exclude_id, row_);
    godot::PackedInt64Array out;
    out.resize(static_cast<int64_t>(row_.size()));
    std::copy(row_.begin(), row_.end(), out.ptrw());
    return out;
}

godot::Dictionary CohorsSpatialHash::query_radius_batch(const godot::PackedVector2Array &centers,
        const godot::PackedFloat32Array &radii, const godot::PackedInt64Array &exclude_ids) {
    if (radii.size() != 1 && radii.size() != centers.size()) {
        return error("query_radius_batch", "radii must hold one value or one per centre");
    }
    if (exclude_ids.size() != 0 && exclude_ids.size() != centers.size()) {
        return error("query_radius_batch", "exclude_ids must be empty or hold one per centre");
    }
    const auto count = static_cast<size_t>(centers.size());
    xs_.resize(count);
    ys_.resize(count);
    const godot::Vector2 *c = centers.ptr();
    for (size_t i = 0; i < count; ++i) {
        xs_[i] = c[i].x;
        ys_[i] = c[i].y;
    }
    if (!hash_.query_batch(xs_, ys_, std::span<const float>(radii.ptr(), static_cast<size_t>(radii.size())),
                view(exclude_ids), batch_)) {
        return error("query_radius_batch", kOffsetOverflow);
    }
    return pack(batch_);
}

godot::Dictionary CohorsSpatialHash::query_neighbors(const godot::PackedInt64Array &ids, float radius) {
    if (!hash_.query_neighbors(view(ids), radius, batch_)) {
        return error("query_neighbors", kOffsetOverflow);
    }
    return pack(batch_);
}

godot::Dictionary CohorsSpatialHash::pack(const rts_core::SpatialBatch &batch) const {
    godot::PackedInt64Array ids;
    godot::PackedInt32Array offsets;
    godot::PackedInt32Array totals;
    ids.resize(static_cast<int64_t>(batch.ids.size()));
    offsets.resize(static_cast<int64_t>(batch.offsets.size()));
    totals.resize(static_cast<int64_t>(batch.totals.size()));
    std::copy(batch.ids.begin(), batch.ids.end(), ids.ptrw());
    std::copy(batch.offsets.begin(), batch.offsets.end(), offsets.ptrw());
    std::copy(batch.totals.begin(), batch.totals.end(), totals.ptrw());
    godot::Dictionary out;
    out["ids"] = ids;
    out["offsets"] = offsets;
    out["totals"] = totals;
    return out;
}

void CohorsSpatialHash::_bind_methods() {
    using godot::ClassDB;
    using godot::D_METHOD;
    ClassDB::bind_method(D_METHOD("set_cell_size", "cell_size"), &CohorsSpatialHash::set_cell_size);
    ClassDB::bind_method(D_METHOD("get_cell_size"), &CohorsSpatialHash::get_cell_size);
    ClassDB::bind_method(D_METHOD("set_max_results", "max_results"), &CohorsSpatialHash::set_max_results);
    ClassDB::bind_method(D_METHOD("get_max_results"), &CohorsSpatialHash::get_max_results);
    ClassDB::bind_method(D_METHOD("insert", "id", "position"), &CohorsSpatialHash::insert);
    ClassDB::bind_method(D_METHOD("update", "id", "position"), &CohorsSpatialHash::update);
    ClassDB::bind_method(D_METHOD("upsert", "id", "position"), &CohorsSpatialHash::upsert);
    ClassDB::bind_method(D_METHOD("remove", "id"), &CohorsSpatialHash::remove);
    ClassDB::bind_method(D_METHOD("has", "id"), &CohorsSpatialHash::has);
    ClassDB::bind_method(D_METHOD("clear"), &CohorsSpatialHash::clear);
    ClassDB::bind_method(D_METHOD("get_count"), &CohorsSpatialHash::get_count);
    ClassDB::bind_method(D_METHOD("get_cell_count"), &CohorsSpatialHash::get_cell_count);
    ClassDB::bind_method(D_METHOD("get_memory_bytes"), &CohorsSpatialHash::get_memory_bytes);
    ClassDB::bind_method(D_METHOD("set_positions", "ids", "positions"), &CohorsSpatialHash::set_positions);
    ClassDB::bind_method(D_METHOD("remove_many", "ids"), &CohorsSpatialHash::remove_many);
    ClassDB::bind_method(D_METHOD("query_radius", "center", "radius", "exclude_id"), &CohorsSpatialHash::query_radius);
    ClassDB::bind_method(D_METHOD("get_last_total"), &CohorsSpatialHash::get_last_total);
    ClassDB::bind_method(D_METHOD("query_radius_batch", "centers", "radii", "exclude_ids"), &CohorsSpatialHash::query_radius_batch);
    ClassDB::bind_method(D_METHOD("query_neighbors", "ids", "radius"), &CohorsSpatialHash::query_neighbors);
}

}  // namespace cohors
