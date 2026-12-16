#include "cohors_steering.hpp"

#include <span>
#include <string>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

namespace cohors {

namespace {

template <typename T>
std::span<const T> view(const T *data, int64_t size) {
    return size > 0 ? std::span<const T>(data, static_cast<size_t>(size)) : std::span<const T>();
}

template <typename PackedVector, typename Read>
void load(std::vector<rts_core::Vec2> &into, const PackedVector &from, Read read) {
    into.resize(static_cast<size_t>(from.size()));
    const auto *data = from.ptr();
    for (size_t i = 0; i < into.size(); ++i) {
        into[i] = read(data[i]);
    }
}

rts_core::Vec2 xy(const godot::Vector2 &v) {
    return {static_cast<float>(v.x), static_cast<float>(v.y)};
}

rts_core::Vec2 xz(const godot::Vector3 &v) {
    return {static_cast<float>(v.x), static_cast<float>(v.z)};
}

}  // namespace

bool CohorsSteering::configure(float max_speed, float arrival_radius, float arrival_tolerance, float agent_radius,
        float separation_radius, float separation_weight, float avoidance_lookahead, float avoidance_weight) {
    const rts_core::SteeringConfig config{max_speed, arrival_radius, arrival_tolerance, agent_radius, separation_radius,
            separation_weight, avoidance_lookahead, avoidance_weight};
    configured_ = config.validate().empty();
    if (configured_) {
        config_ = config;
    }
    return configured_;
}

bool CohorsSteering::run(const godot::PackedByteArray &modes, const godot::PackedInt32Array &neighbor_offsets,
        const godot::PackedInt32Array &neighbor_indices, const godot::PackedFloat32Array &obstacles) {
    if (!configured_) {
        return false;
    }
    const rts_core::SteeringBatch batch{positions_, velocities_, targets_, view(modes.ptr(), modes.size()),
            view(neighbor_offsets.ptr(), neighbor_offsets.size()), view(neighbor_indices.ptr(), neighbor_indices.size()),
            view(obstacles.ptr(), obstacles.size())};
    const std::string error = batch.validate();
    if (!error.empty()) {
        godot::UtilityFunctions::push_error(godot::String("CohorsSteering: ") + godot::String(error.c_str()));
        return false;
    }
    out_.resize(positions_.size());
    rts_core::compute_desired_velocities(batch, config_, out_);
    return true;
}

godot::PackedVector2Array CohorsSteering::compute_desired_velocities_2d(const godot::PackedVector2Array &positions,
        const godot::PackedVector2Array &velocities, const godot::PackedVector2Array &targets,
        const godot::PackedByteArray &modes, const godot::PackedInt32Array &neighbor_offsets,
        const godot::PackedInt32Array &neighbor_indices, const godot::PackedFloat32Array &obstacles) {
    load(positions_, positions, xy);
    load(velocities_, velocities, xy);
    load(targets_, targets, xy);
    godot::PackedVector2Array result;
    if (!run(modes, neighbor_offsets, neighbor_indices, obstacles)) {
        return result;
    }
    result.resize(static_cast<int64_t>(out_.size()));
    godot::Vector2 *write = result.ptrw();
    for (size_t i = 0; i < out_.size(); ++i) {
        write[i] = godot::Vector2(out_[i].x, out_[i].y);
    }
    return result;
}

godot::PackedVector3Array CohorsSteering::compute_desired_velocities_3d(const godot::PackedVector3Array &positions,
        const godot::PackedVector3Array &velocities, const godot::PackedVector3Array &targets,
        const godot::PackedByteArray &modes, const godot::PackedInt32Array &neighbor_offsets,
        const godot::PackedInt32Array &neighbor_indices, const godot::PackedFloat32Array &obstacles) {
    load(positions_, positions, xz);
    load(velocities_, velocities, xz);
    load(targets_, targets, xz);
    godot::PackedVector3Array result;
    if (!run(modes, neighbor_offsets, neighbor_indices, obstacles)) {
        return result;
    }
    result.resize(static_cast<int64_t>(out_.size()));
    godot::Vector3 *write = result.ptrw();
    for (size_t i = 0; i < out_.size(); ++i) {
        write[i] = godot::Vector3(out_[i].x, 0.0f, out_[i].y);
    }
    return result;
}

void CohorsSteering::_bind_methods() {
    godot::ClassDB::bind_method(godot::D_METHOD("configure", "max_speed", "arrival_radius", "arrival_tolerance",
                                        "agent_radius", "separation_radius", "separation_weight", "avoidance_lookahead",
                                        "avoidance_weight"),
            &CohorsSteering::configure);
    godot::ClassDB::bind_method(godot::D_METHOD("is_configured"), &CohorsSteering::is_configured);
    godot::ClassDB::bind_method(godot::D_METHOD("compute_desired_velocities_2d", "positions", "velocities", "targets",
                                        "modes", "neighbor_offsets", "neighbor_indices", "obstacles"),
            &CohorsSteering::compute_desired_velocities_2d);
    godot::ClassDB::bind_method(godot::D_METHOD("compute_desired_velocities_3d", "positions", "velocities", "targets",
                                        "modes", "neighbor_offsets", "neighbor_indices", "obstacles"),
            &CohorsSteering::compute_desired_velocities_3d);
}

}  // namespace cohors
