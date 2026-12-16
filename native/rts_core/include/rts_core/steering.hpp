#pragma once
// rts_core steering kernels (C-09, M3-05): the C++ port of the C# SteeringStages and SteeringPipeline
// (M3-01). The formulas, the operation order, the zero-length rules and the tie-breaks are the C#
// ones, in single precision, so a batch gives the same desired velocities as the C# stages (the
// equivalence tests allow 1e-4 units per second). No Godot types; no allocation in the batch call.

#include <cmath>
#include <cstdint>
#include <span>
#include <string>

namespace rts_core {

/// A ground-plane vector: (x, y) in 2D, (x, z) in 3D. World units, as Vec2 in C#.
struct Vec2 {
    /// Lengths at or below this are treated as zero; no stage divides by a shorter vector.
    static constexpr float kEpsilon = 1e-6f;

    float x = 0.0f;
    float y = 0.0f;

    float length() const noexcept { return std::sqrt(x * x + y * y); }
    float length_squared() const noexcept { return x * x + y * y; }
    /// The unit vector, or zero when the length is at or below kEpsilon.
    Vec2 normalized() const noexcept;
    /// Shortened to max when longer; zero for max <= 0.
    Vec2 limit_length(float max) const noexcept;
    /// The counter-clockwise perpendicular (-y, x).
    Vec2 perpendicular() const noexcept { return {-y, x}; }
    bool is_zero() const noexcept { return x == 0.0f && y == 0.0f; }

    friend Vec2 operator+(Vec2 a, Vec2 b) noexcept { return {a.x + b.x, a.y + b.y}; }
    friend Vec2 operator-(Vec2 a, Vec2 b) noexcept { return {a.x - b.x, a.y - b.y}; }
    friend Vec2 operator-(Vec2 a) noexcept { return {-a.x, -a.y}; }
    friend Vec2 operator*(Vec2 a, float s) noexcept { return {a.x * s, a.y * s}; }
    friend bool operator==(Vec2 a, Vec2 b) noexcept { return a.x == b.x && a.y == b.y; }
};

inline float dot(Vec2 a, Vec2 b) noexcept { return a.x * b.x + a.y * b.y; }
/// The z of the 3D cross product: positive when b is counter-clockwise of a.
inline float cross(Vec2 a, Vec2 b) noexcept { return a.x * b.y - a.y * b.x; }

/// How the target stage treats an agent's target (the byte values of the C# TargetMode).
enum class TargetMode : uint8_t { None = 0, Seek = 1, Arrive = 2 };

/// The fields of the C# SteeringConfig the stages read (integration values stay in C#).
struct SteeringConfig {
    float max_speed = 5.0f;
    float arrival_radius = 2.0f;
    float arrival_tolerance = 0.1f;
    float agent_radius = 0.5f;
    float separation_radius = 1.5f;
    float separation_weight = 1.0f;
    float avoidance_lookahead = 3.0f;
    float avoidance_weight = 1.0f;

    /// Empty when usable; otherwise the first problem (non-finite, max_speed <= 0, a negative value,
    /// arrival_radius below arrival_tolerance), as SteeringConfig.Validate() reports it in C#.
    std::string validate() const;
};

/// One batch of agents in packed form, the layout of the C# MovementBackend:
/// - positions, velocities, targets, modes: one entry per agent, in the same order.
/// - neighbor_offsets (agents + 1 entries) and neighbor_indices: agent i's neighbours are
///   neighbor_indices[offsets[i] .. offsets[i + 1]), indices into the batch, applied in that order.
///   Both empty means no neighbours. An agent listed as its own neighbour is ignored; the agent
///   index is the separation tie-break key.
/// - obstacles: circles shared by the batch, (x, y, radius) triples.
struct SteeringBatch {
    std::span<const Vec2> positions;
    std::span<const Vec2> velocities;
    std::span<const Vec2> targets;
    std::span<const uint8_t> modes;
    std::span<const int32_t> neighbor_offsets;
    std::span<const int32_t> neighbor_indices;
    std::span<const float> obstacles;

    /// Empty when well formed; otherwise the C# MovementBackend error message for the first problem.
    std::string validate() const;
};

// The stages; each returns a contribution before its weight. Same contracts as SteeringStages.cs.

Vec2 seek(Vec2 position, Vec2 target, float max_speed) noexcept;
Vec2 arrive(Vec2 position, Vec2 target, float max_speed, float arrival_radius, float arrival_tolerance) noexcept;
/// Separation of agent self over the batch neighbours neighbor_indices (indices into positions;
/// self is skipped). Two coincident agents push along x: the smaller index toward -x.
Vec2 separation(int32_t self, std::span<const Vec2> positions, std::span<const int32_t> neighbor_indices, float radius,
        float max_speed) noexcept;
/// Obstacle avoidance over (x, y, radius) triples: push-out from the deepest overlap first, else a
/// side-step from the nearest obstacle blocking the corridor along heading.
Vec2 avoidance(Vec2 position, Vec2 heading, std::span<const float> obstacles, float agent_radius, float lookahead,
        float max_speed) noexcept;

/// The C-09 pipeline for agent i of a validated batch: target, separation, avoidance (along the
/// target direction, else the velocity), summed in that order and capped at max_speed.
Vec2 desired_velocity(const SteeringBatch &batch, int32_t i, const SteeringConfig &config) noexcept;

/// Desired velocities for every agent of a validated batch, in agent order, into out (same size as
/// positions). One call per batch; nothing is allocated.
void compute_desired_velocities(const SteeringBatch &batch, const SteeringConfig &config, std::span<Vec2> out) noexcept;

}  // namespace rts_core
