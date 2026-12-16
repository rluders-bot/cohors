#include "rts_core/steering.hpp"

#include <algorithm>
#include <cmath>
#include <string>

// Port notes: every expression keeps the C# operand order (SteeringStages.cs, SteeringPipeline.cs),
// including component-wise division in normalized() and the left-to-right sums, so the results
// match the C# stages. Keep it that way when editing either side.

namespace rts_core {

namespace {

float non_negative(float value) noexcept {
    return std::max(0.0f, value);
}

/// The unit push-out from the deepest overlapped obstacle, or zero when none overlaps.
Vec2 push_out(Vec2 position, Vec2 direction, std::span<const float> obstacles, float agent_radius) noexcept {
    bool found = false;
    float best_depth = 0.0f;
    Vec2 best_away;
    for (size_t k = 0; k + 2 < obstacles.size(); k += 3) {
        const Vec2 away = position - Vec2{obstacles[k], obstacles[k + 1]};
        const float distance = away.length();
        const float depth = non_negative(agent_radius) + non_negative(obstacles[k + 2]) - distance;
        if (depth > 0.0f && (!found || depth > best_depth)) {
            found = true;
            best_depth = depth;
            best_away = away;
        }
    }
    if (!found) {
        return {};
    }
    const Vec2 unit = best_away.normalized();
    if (!unit.is_zero()) {
        return unit;
    }
    return !direction.is_zero() ? direction.perpendicular() : Vec2{1.0f, 0.0f};
}

}  // namespace

Vec2 Vec2::normalized() const noexcept {
    const float len = length();
    return len > kEpsilon ? Vec2{x / len, y / len} : Vec2{};
}

Vec2 Vec2::limit_length(float max) const noexcept {
    if (max <= 0.0f) {
        return {};
    }
    const float len = length();
    return len > max ? *this * (max / len) : *this;
}

std::string SteeringConfig::validate() const {
    const struct {
        const char *name;
        float value;
    } fields[] = {
        {"max_speed", max_speed},
        {"arrival_radius", arrival_radius},
        {"arrival_tolerance", arrival_tolerance},
        {"agent_radius", agent_radius},
        {"separation_radius", separation_radius},
        {"separation_weight", separation_weight},
        {"avoidance_lookahead", avoidance_lookahead},
        {"avoidance_weight", avoidance_weight},
    };
    for (const auto &field : fields) {
        if (!std::isfinite(field.value)) {
            return std::string(field.name) + " must be a finite number";
        }
    }
    if (max_speed <= 0.0f) {
        return "max_speed must be greater than 0 (is " + std::to_string(max_speed) + ")";
    }
    if (arrival_tolerance < 0.0f) {
        return "arrival_tolerance must not be negative (is " + std::to_string(arrival_tolerance) + ")";
    }
    if (arrival_radius < arrival_tolerance) {
        return "arrival_radius (" + std::to_string(arrival_radius) + ") must be at least arrival_tolerance (" +
               std::to_string(arrival_tolerance) + ")";
    }
    for (size_t k = 3; k < std::size(fields); ++k) {
        if (fields[k].value < 0.0f) {
            return std::string(fields[k].name) + " must not be negative (is " + std::to_string(fields[k].value) + ")";
        }
    }
    return {};
}

std::string SteeringBatch::validate() const {
    const size_t n = positions.size();
    if (velocities.size() != n || targets.size() != n || modes.size() != n) {
        return "positions, velocities, targets and modes must have the same size (" + std::to_string(n) + ", " +
               std::to_string(velocities.size()) + ", " + std::to_string(targets.size()) + ", " +
               std::to_string(modes.size()) + ")";
    }
    if (obstacles.size() % 3 != 0) {
        return "obstacles must hold x, y, radius triples (size " + std::to_string(obstacles.size()) + ")";
    }
    if (neighbor_offsets.empty()) {
        return neighbor_indices.empty() ? std::string() : std::string("neighbor_indices without neighbor_offsets");
    }
    if (neighbor_offsets.size() != n + 1 || neighbor_offsets[0] != 0 ||
            static_cast<size_t>(neighbor_offsets[n]) != neighbor_indices.size() || neighbor_offsets[n] < 0) {
        return "neighbor_offsets must have " + std::to_string(n + 1) + " entries, start at 0 and end at " +
               std::to_string(neighbor_indices.size());
    }
    for (size_t i = 0; i < n; ++i) {
        if (neighbor_offsets[i + 1] < neighbor_offsets[i]) {
            return "neighbor_offsets must not decrease (at " + std::to_string(i) + ")";
        }
    }
    for (const int32_t j : neighbor_indices) {
        if (j < 0 || static_cast<size_t>(j) >= n) {
            return "neighbor index " + std::to_string(j) + " is outside the batch of " + std::to_string(n);
        }
    }
    return {};
}

Vec2 seek(Vec2 position, Vec2 target, float max_speed) noexcept {
    return (target - position).normalized() * non_negative(max_speed);
}

Vec2 arrive(Vec2 position, Vec2 target, float max_speed, float arrival_radius, float arrival_tolerance) noexcept {
    const Vec2 offset = target - position;
    const float distance = offset.length();
    if (distance <= std::max(arrival_tolerance, Vec2::kEpsilon)) {
        return {};
    }
    float speed = non_negative(max_speed);
    if (arrival_radius > arrival_tolerance && distance < arrival_radius) {
        speed *= distance / arrival_radius;
    }
    return offset * (speed / distance);
}

Vec2 separation(int32_t self, std::span<const Vec2> positions, std::span<const int32_t> neighbor_indices, float radius,
        float max_speed) noexcept {
    if (!(radius > 0.0f)) {
        return {};
    }
    const Vec2 position = positions[static_cast<size_t>(self)];
    Vec2 sum;
    for (const int32_t j : neighbor_indices) {
        if (j == self) {
            continue;
        }
        const Vec2 away = position - positions[static_cast<size_t>(j)];
        const float distance = away.length();
        if (distance >= radius) {
            continue;
        }
        Vec2 direction;
        if (distance <= Vec2::kEpsilon) {
            direction = Vec2{self < j ? -1.0f : 1.0f, 0.0f};
        } else {
            direction = away * (1.0f / distance);
        }
        sum = sum + direction * (1.0f - distance / radius);
    }
    return sum * non_negative(max_speed);
}

Vec2 avoidance(Vec2 position, Vec2 heading, std::span<const float> obstacles, float agent_radius, float lookahead,
        float max_speed) noexcept {
    if (obstacles.size() < 3) {
        return {};
    }
    const Vec2 direction = heading.normalized();
    const Vec2 out = push_out(position, direction, obstacles, agent_radius);
    if (!out.is_zero()) {
        return out * non_negative(max_speed);
    }
    if (direction.is_zero()) {
        return {};
    }
    bool found = false;
    float best_ahead = 0.0f;
    float best_lateral = 0.0f;
    float best_reach = 0.0f;
    for (size_t k = 0; k + 2 < obstacles.size(); k += 3) {
        const Vec2 to_center = Vec2{obstacles[k], obstacles[k + 1]} - position;
        const float ahead = dot(to_center, direction);
        const float combined = non_negative(agent_radius) + non_negative(obstacles[k + 2]);
        const float reach = non_negative(lookahead) + combined;
        if (ahead < 0.0f || ahead > reach) {
            continue;
        }
        const float lateral = cross(direction, to_center);
        if (std::abs(lateral) >= combined) {
            continue;
        }
        if (!found || ahead < best_ahead) {
            found = true;
            best_ahead = ahead;
            best_lateral = lateral;
            best_reach = reach;
        }
    }
    if (!found) {
        return {};
    }
    const Vec2 side = best_lateral > 0.0f ? -direction.perpendicular() : direction.perpendicular();
    const float urgency = best_reach > Vec2::kEpsilon ? std::clamp(1.0f - best_ahead / best_reach, 0.0f, 1.0f) : 1.0f;
    return side * (non_negative(max_speed) * urgency);
}

Vec2 desired_velocity(const SteeringBatch &batch, int32_t i, const SteeringConfig &config) noexcept {
    const size_t at = static_cast<size_t>(i);
    const Vec2 position = batch.positions[at];
    const Vec2 target = batch.targets[at];
    Vec2 toward;
    switch (static_cast<TargetMode>(batch.modes[at])) {
        case TargetMode::Seek:
            toward = seek(position, target, config.max_speed);
            break;
        case TargetMode::Arrive:
            toward = arrive(position, target, config.max_speed, config.arrival_radius, config.arrival_tolerance);
            break;
        default:
            break;
    }
    Vec2 separation_part;
    if (config.separation_weight > 0.0f && !batch.neighbor_offsets.empty()) {
        const auto begin = static_cast<size_t>(batch.neighbor_offsets[at]);
        const auto end = static_cast<size_t>(batch.neighbor_offsets[at + 1]);
        separation_part = separation(i, batch.positions, batch.neighbor_indices.subspan(begin, end - begin),
                                  config.separation_radius, config.max_speed) *
                          config.separation_weight;
    }
    const Vec2 heading = !toward.is_zero() ? toward : batch.velocities[at];
    Vec2 avoidance_part;
    if (config.avoidance_weight > 0.0f) {
        avoidance_part = avoidance(position, heading, batch.obstacles, config.agent_radius, config.avoidance_lookahead,
                                 config.max_speed) *
                         config.avoidance_weight;
    }
    return (toward + separation_part + avoidance_part).limit_length(config.max_speed);
}

void compute_desired_velocities(const SteeringBatch &batch, const SteeringConfig &config, std::span<Vec2> out) noexcept {
    const size_t n = std::min(batch.positions.size(), out.size());
    for (size_t i = 0; i < n; ++i) {
        out[i] = desired_velocity(batch, static_cast<int32_t>(i), config);
    }
}

}  // namespace rts_core
