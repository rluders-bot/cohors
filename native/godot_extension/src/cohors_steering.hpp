#pragma once

#include <vector>

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

#include "rts_core/steering.hpp"

namespace cohors {

/// The native steering kernels (C-09, M3-05): one call computes the desired velocities of a whole
/// batch with rts_core::compute_desired_velocities. The packed layout and the empty-on-error rule are
/// those of the C# MovementBackend; 3D uses (x, z) and returns y = 0. The input vectors are copied
/// into scratch buffers that are reused between calls, so a batch allocates nothing per agent; the
/// integer and float arrays are read in place.
class CohorsSteering : public godot::RefCounted {
    GDCLASS(CohorsSteering, godot::RefCounted)

public:
    /// The steering values of a MovementProfile. False, and unconfigured, when they are impossible
    /// (non-finite, max_speed <= 0, a negative value, arrival_radius below arrival_tolerance).
    bool configure(float max_speed, float arrival_radius, float arrival_tolerance, float agent_radius,
            float separation_radius, float separation_weight, float avoidance_lookahead, float avoidance_weight);
    bool is_configured() const { return configured_; }

    godot::PackedVector2Array compute_desired_velocities_2d(const godot::PackedVector2Array &positions,
            const godot::PackedVector2Array &velocities, const godot::PackedVector2Array &targets,
            const godot::PackedByteArray &modes, const godot::PackedInt32Array &neighbor_offsets,
            const godot::PackedInt32Array &neighbor_indices, const godot::PackedFloat32Array &obstacles);
    godot::PackedVector3Array compute_desired_velocities_3d(const godot::PackedVector3Array &positions,
            const godot::PackedVector3Array &velocities, const godot::PackedVector3Array &targets,
            const godot::PackedByteArray &modes, const godot::PackedInt32Array &neighbor_offsets,
            const godot::PackedInt32Array &neighbor_indices, const godot::PackedFloat32Array &obstacles);

protected:
    static void _bind_methods();

private:
    /// Validates and computes into out_; false (after push_error when malformed) on no result.
    bool run(const godot::PackedByteArray &modes, const godot::PackedInt32Array &neighbor_offsets,
            const godot::PackedInt32Array &neighbor_indices, const godot::PackedFloat32Array &obstacles);

    rts_core::SteeringConfig config_;
    bool configured_ = false;
    std::vector<rts_core::Vec2> positions_;
    std::vector<rts_core::Vec2> velocities_;
    std::vector<rts_core::Vec2> targets_;
    std::vector<rts_core::Vec2> out_;
};

}  // namespace cohors
