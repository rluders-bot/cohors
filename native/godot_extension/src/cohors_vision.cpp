#include "cohors_vision.hpp"

#include <algorithm>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

namespace cohors {

namespace {

template <typename Packed, typename T>
Packed to_packed(const std::vector<T> &values) {
    Packed out;
    out.resize(static_cast<int64_t>(values.size()));
    std::copy(values.begin(), values.end(), out.ptrw());
    return out;
}

}  // namespace

bool CohorsVision::configure(int32_t width, int32_t height, float cell_size, float origin_x, float origin_y, int32_t teams) {
    if (!grid_.configure(width, height, cell_size, origin_x, origin_y, teams)) {
        godot::UtilityFunctions::push_error("CohorsVision.configure: invalid grid size, cell size, origin or team count");
        return false;
    }
    return true;
}

bool CohorsVision::set_blockers(const godot::PackedByteArray &blockers) {
    if (!grid_.set_blockers({blockers.ptr(), static_cast<size_t>(blockers.size())})) {
        godot::UtilityFunctions::push_error("CohorsVision.set_blockers: not configured or the size is not width * height");
        return false;
    }
    return true;
}

int32_t CohorsVision::update_viewers(const godot::PackedInt64Array &ids, const godot::PackedInt32Array &teams,
        const godot::PackedFloat32Array &params) {
    const int64_t count = ids.size();
    if (teams.size() != count || params.size() != count * kViewerStride) {
        godot::UtilityFunctions::push_error("CohorsVision.update_viewers: ids, teams and params (7 per viewer) disagree in length");
        return -1;
    }
    viewers_.clear();
    viewers_.reserve(static_cast<size_t>(count));
    const float *p = params.ptr();
    for (int64_t i = 0; i < count; ++i, p += kViewerStride) {
        const int32_t team = teams[i];
        // A team outside uint16 cannot be valid; map it past every team so the core rejects it.
        const auto narrow = static_cast<uint16_t>(team < 0 || team > 65534 ? 65535 : team);
        viewers_.push_back({ids[i], narrow, p[0], p[1], p[2], p[3], p[4], p[5]});
    }
    return grid_.update_viewers(viewers_);
}

int32_t CohorsVision::update_targets(const godot::PackedInt64Array &ids, const godot::PackedFloat32Array &positions) {
    const int64_t count = ids.size();
    if (positions.size() != count * 2) {
        godot::UtilityFunctions::push_error("CohorsVision.update_targets: positions must hold x, y per id");
        return -1;
    }
    targets_.clear();
    targets_.reserve(static_cast<size_t>(count));
    const float *p = positions.ptr();
    for (int64_t i = 0; i < count; ++i, p += 2) {
        targets_.push_back({ids[i], p[0], p[1]});
    }
    return grid_.update_targets(targets_);
}

godot::Dictionary CohorsVision::compute() {
    const rts_core::VisionBatch &b = grid_.compute();
    godot::Dictionary out;
    out["cell_teams"] = to_packed<godot::PackedInt32Array>(b.cell_teams);
    out["revealed_cells"] = to_packed<godot::PackedInt32Array>(b.revealed_cells);
    out["revealed_offsets"] = to_packed<godot::PackedInt32Array>(b.revealed_offsets);
    out["hidden_cells"] = to_packed<godot::PackedInt32Array>(b.hidden_cells);
    out["hidden_offsets"] = to_packed<godot::PackedInt32Array>(b.hidden_offsets);
    out["newly_explored"] = to_packed<godot::PackedInt32Array>(b.newly_explored);
    out["reveal_teams"] = to_packed<godot::PackedInt32Array>(b.reveal_teams);
    out["revealed_entities"] = to_packed<godot::PackedInt64Array>(b.revealed_entities);
    out["reveal_offsets"] = to_packed<godot::PackedInt32Array>(b.reveal_offsets);
    out["hide_teams"] = to_packed<godot::PackedInt32Array>(b.hide_teams);
    out["hidden_entities"] = to_packed<godot::PackedInt64Array>(b.hidden_entities);
    out["hide_offsets"] = to_packed<godot::PackedInt32Array>(b.hide_offsets);
    return out;
}

void CohorsVision::_bind_methods() {
    using godot::ClassDB;
    using godot::D_METHOD;
    ClassDB::bind_method(D_METHOD("configure", "width", "height", "cell_size", "origin_x", "origin_y", "teams"), &CohorsVision::configure);
    ClassDB::bind_method(D_METHOD("set_blockers", "blockers"), &CohorsVision::set_blockers);
    ClassDB::bind_method(D_METHOD("update_viewers", "ids", "teams", "params"), &CohorsVision::update_viewers);
    ClassDB::bind_method(D_METHOD("remove_viewer", "id"), &CohorsVision::remove_viewer);
    ClassDB::bind_method(D_METHOD("update_targets", "ids", "positions"), &CohorsVision::update_targets);
    ClassDB::bind_method(D_METHOD("remove_target", "id"), &CohorsVision::remove_target);
    ClassDB::bind_method(D_METHOD("compute"), &CohorsVision::compute);
    ClassDB::bind_method(D_METHOD("is_visible", "team", "x", "y"), &CohorsVision::is_visible);
    ClassDB::bind_method(D_METHOD("is_explored", "team", "x", "y"), &CohorsVision::is_explored);
    ClassDB::bind_method(D_METHOD("is_entity_visible", "team", "id"), &CohorsVision::is_entity_visible);
    ClassDB::bind_method(D_METHOD("get_viewer_count"), &CohorsVision::get_viewer_count);
    ClassDB::bind_method(D_METHOD("get_memory_bytes"), &CohorsVision::get_memory_bytes);
}

}  // namespace cohors
