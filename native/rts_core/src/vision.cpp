#include "rts_core/vision.hpp"

#include <algorithm>
#include <cmath>
#include <numbers>

namespace rts_core {

namespace {

// Makes the cone edge inclusive despite rounding (the C# ConeEpsilon).
constexpr double kConeEpsilon = 1e-9;

template <typename T>
void erase_swap(FlatIndexMap &index, std::vector<T> &dense, int64_t key) {
    const int32_t slot = index.erase(key);
    if (slot < 0) {
        return;
    }
    const auto last = static_cast<int32_t>(dense.size()) - 1;
    if (slot != last) {
        dense[static_cast<size_t>(slot)] = dense[static_cast<size_t>(last)];
        index.put(dense[static_cast<size_t>(slot)].id, slot);
    }
    dense.pop_back();
}

template <typename T>
void upsert(FlatIndexMap &index, std::vector<T> &dense, const T &value) {
    const int32_t slot = index.find(value.id);
    if (slot >= 0) {
        dense[static_cast<size_t>(slot)] = value;
        return;
    }
    index.put(value.id, static_cast<int32_t>(dense.size()));
    dense.push_back(value);
}

void close_group(std::vector<int32_t> &offsets, size_t size) {
    offsets.push_back(static_cast<int32_t>(size));
}

}  // namespace

void VisionBatch::clear() {
    cell_teams.clear();
    revealed_cells.clear();
    revealed_offsets.assign(1, 0);
    hidden_cells.clear();
    hidden_offsets.assign(1, 0);
    newly_explored.clear();
    reveal_teams.clear();
    revealed_entities.clear();
    reveal_offsets.assign(1, 0);
    hide_teams.clear();
    hidden_entities.clear();
    hide_offsets.assign(1, 0);
}

bool VisionGrid::valid_id(int64_t id) noexcept {
    const auto packed = static_cast<uint64_t>(id);
    return static_cast<uint32_t>(packed & 0xFFFFFFFFu) != 0xFFFFFFFFu && (packed >> 32) != 0;
}

bool VisionGrid::configure(int32_t width, int32_t height, float cell_size, float origin_x, float origin_y, int32_t teams) {
    if (width < 1 || height < 1 || !std::isfinite(cell_size) || cell_size <= 0.0f || !std::isfinite(origin_x)
            || !std::isfinite(origin_y) || teams < 1 || teams > 65535) {
        return false;
    }
    width_ = width;
    height_ = height;
    cell_size_ = cell_size;
    origin_x_ = origin_x;
    origin_y_ = origin_y;
    teams_ = teams;
    const auto cells = static_cast<size_t>(width) * static_cast<size_t>(height);
    blockers_.assign(cells, 0);
    state_.assign(static_cast<size_t>(teams), std::vector<uint8_t>(cells, 0));
    next_.assign(static_cast<size_t>(teams), std::vector<uint8_t>(cells, 0));
    seen_.assign(static_cast<size_t>(teams), FlatIndexMap());
    viewer_index_.clear();
    viewers_.clear();
    target_index_.clear();
    targets_.clear();
    batch_.clear();
    dirty_ = true;
    return true;
}

bool VisionGrid::set_blockers(std::span<const uint8_t> blockers) {
    if (teams_ == 0 || blockers.size() != blockers_.size()) {
        return false;
    }
    for (size_t i = 0; i < blockers.size(); ++i) {
        const uint8_t blocked = blockers[i] != 0 ? 1 : 0;
        if (blockers_[i] != blocked) {
            blockers_[i] = blocked;
            dirty_ = true;
        }
    }
    return true;
}

int32_t VisionGrid::update_viewers(std::span<const VisionViewer> viewers) {
    int32_t accepted = 0;
    for (const VisionViewer &v : viewers) {
        if (teams_ == 0 || !valid_id(v.id) || v.team >= teams_ || !std::isfinite(v.x) || !std::isfinite(v.y)
                || !std::isfinite(v.radius) || v.radius < 0.0f || !std::isfinite(v.facing_x) || !std::isfinite(v.facing_y)
                || !std::isfinite(v.cone_angle)) {
            continue;
        }
        upsert(viewer_index_, viewers_, v);
        ++accepted;
    }
    dirty_ |= accepted > 0;
    return accepted;
}

bool VisionGrid::remove_viewer(int64_t id) {
    const bool had = viewer_index_.contains(id);
    erase_swap(viewer_index_, viewers_, id);
    dirty_ |= had;
    return had;
}

int32_t VisionGrid::update_targets(std::span<const VisionTarget> targets) {
    int32_t accepted = 0;
    for (const VisionTarget &t : targets) {
        if (teams_ == 0 || !valid_id(t.id) || !std::isfinite(t.x) || !std::isfinite(t.y)) {
            continue;
        }
        upsert(target_index_, targets_, t);
        ++accepted;
    }
    dirty_ |= accepted > 0;
    return accepted;
}

bool VisionGrid::remove_target(int64_t id) {
    const bool had = target_index_.contains(id);
    erase_swap(target_index_, targets_, id);
    dirty_ |= had;
    return had;
}

bool VisionGrid::has(int32_t team, int32_t x, int32_t y, uint8_t flag) const noexcept {
    return team >= 0 && team < teams_ && in_bounds(x, y)
            && (state_[static_cast<size_t>(team)][static_cast<size_t>(y) * static_cast<size_t>(width_) + static_cast<size_t>(x)] & flag) != 0;
}

bool VisionGrid::entity_visible(int32_t team, int64_t id) const noexcept {
    return team >= 0 && team < teams_ && seen_[static_cast<size_t>(team)].contains(id);
}

int64_t VisionGrid::estimated_bytes() const noexcept {
    int64_t bytes = static_cast<int64_t>(blockers_.capacity());
    for (const auto &s : state_) {
        bytes += static_cast<int64_t>(s.capacity());
    }
    for (const auto &s : next_) {
        bytes += static_cast<int64_t>(s.capacity());
    }
    for (const auto &s : seen_) {
        bytes += static_cast<int64_t>(s.capacity() * sizeof(FlatIndexMap::Entry));
    }
    bytes += static_cast<int64_t>(viewers_.capacity() * sizeof(VisionViewer) + targets_.capacity() * sizeof(VisionTarget));
    bytes += static_cast<int64_t>((viewer_index_.capacity() + target_index_.capacity()) * sizeof(FlatIndexMap::Entry));
    return bytes;
}

// Rounding rule at cell boundaries: the cell index is floor((p - origin) / cell_size) in float, so a
// point exactly on a boundary belongs to the cell on its positive side. Like C#'s (int) cast, anything
// outside the grid (including values beyond the int range) is out of bounds.
bool VisionGrid::cell_of(float x, float y, int32_t &cx, int32_t &cy) const noexcept {
    const float fx = std::floor((x - origin_x_) / cell_size_);
    const float fy = std::floor((y - origin_y_) / cell_size_);
    if (!(fx >= 0.0f && fx < static_cast<float>(width_)) || !(fy >= 0.0f && fy < static_cast<float>(height_))) {
        return false;
    }
    cx = static_cast<int32_t>(fx);
    cy = static_cast<int32_t>(fy);
    return true;
}

void VisionGrid::mark(const VisionViewer &viewer, uint8_t *grid) const {
    int32_t vx = 0;
    int32_t vy = 0;
    if (!cell_of(viewer.x, viewer.y, vx, vy)) {
        return;
    }
    const double radius_cells = static_cast<double>(viewer.radius) / static_cast<double>(cell_size_);
    const double limit = radius_cells * radius_cells;
    const auto reach = static_cast<int32_t>(std::min(std::floor(radius_cells), static_cast<double>(std::max(width_, height_))));
    const bool use_cone = viewer.cone_angle > 0.0f && viewer.cone_angle < 2.0f * std::numbers::pi_v<float>
            && (viewer.facing_x != 0.0f || viewer.facing_y != 0.0f);
    double fx = 0.0;
    double fy = 0.0;
    double cos_half = 0.0;
    if (use_cone) {
        const double length = std::sqrt(static_cast<double>(viewer.facing_x) * viewer.facing_x
                + static_cast<double>(viewer.facing_y) * viewer.facing_y);
        fx = viewer.facing_x / length;
        fy = viewer.facing_y / length;
        cos_half = std::cos(viewer.cone_angle / 2.0);
    }
    grid[static_cast<size_t>(vy) * static_cast<size_t>(width_) + static_cast<size_t>(vx)] = kVisible;
    const int32_t x0 = std::max(0, vx - reach);
    const int32_t x1 = std::min(width_ - 1, vx + reach);
    const int32_t y0 = std::max(0, vy - reach);
    const int32_t y1 = std::min(height_ - 1, vy + reach);
    for (int32_t y = y0; y <= y1; ++y) {
        for (int32_t x = x0; x <= x1; ++x) {
            const int32_t dx = x - vx;
            const int32_t dy = y - vy;
            if ((dx == 0 && dy == 0) || static_cast<double>(dx * dx + dy * dy) > limit) {
                continue;
            }
            if (use_cone && dx * fx + dy * fy < std::sqrt(static_cast<double>(dx * dx + dy * dy)) * cos_half - kConeEpsilon) {
                continue;
            }
            if (line_of_sight(vx, vy, x, y)) {
                grid[static_cast<size_t>(y) * static_cast<size_t>(width_) + static_cast<size_t>(x)] = kVisible;
            }
        }
    }
}

// The cells strictly between the endpoints on the integer Bresenham line must not be blockers. Diagonal
// ties (e2 >= dy and e2 <= dx) step both axes; this is the tie rule of the contract. A diagonal step
// between two blockers is opaque (no corner cutting).
bool VisionGrid::blocked(int32_t x, int32_t y) const noexcept {
    return blockers_[static_cast<size_t>(y) * static_cast<size_t>(width_) + static_cast<size_t>(x)] != 0;
}

bool VisionGrid::line_of_sight(int32_t x0, int32_t y0, int32_t x1, int32_t y1) const noexcept {
    const int32_t dx = std::abs(x1 - x0);
    const int32_t sx = x0 < x1 ? 1 : -1;
    const int32_t dy = -std::abs(y1 - y0);
    const int32_t sy = y0 < y1 ? 1 : -1;
    int32_t err = dx + dy;
    int32_t x = x0;
    int32_t y = y0;
    while (true) {
        const int32_t e2 = 2 * err;
        const int32_t px = x;
        const int32_t py = y;
        if (e2 >= dy) {
            err += dy;
            x += sx;
        }
        if (e2 <= dx) {
            err += dx;
            y += sy;
        }
        // No corner cutting (matches pathfinding): a diagonal step is blocked when both orthogonal
        // neighbours of the step are blockers. The check runs on the final step too.
        if (x != px && y != py && blocked(x, py) && blocked(px, y)) {
            return false;
        }
        if (x == x1 && y == y1) {
            return true;
        }
        if (blockers_[static_cast<size_t>(y) * static_cast<size_t>(width_) + static_cast<size_t>(x)] != 0) {
            return false;
        }
    }
}

void VisionGrid::diff_team(int32_t team) {
    auto &state = state_[static_cast<size_t>(team)];
    const auto &next = next_[static_cast<size_t>(team)];
    const size_t revealed_start = batch_.revealed_cells.size();
    const size_t hidden_start = batch_.hidden_cells.size();
    int32_t newly = 0;
    for (size_t i = 0; i < state.size(); ++i) {
        const bool was_visible = (state[i] & kVisible) != 0;
        const bool is_visible = next[i] != 0;
        if (was_visible == is_visible) {
            continue;
        }
        if (is_visible) {
            batch_.revealed_cells.push_back(static_cast<int32_t>(i));
            if ((state[i] & kExplored) == 0) {
                ++newly;
            }
            state[i] = kVisible | kExplored;
        } else {
            batch_.hidden_cells.push_back(static_cast<int32_t>(i));
            state[i] = kExplored;
        }
    }
    if (batch_.revealed_cells.size() == revealed_start && batch_.hidden_cells.size() == hidden_start) {
        return;
    }
    batch_.cell_teams.push_back(team);
    batch_.newly_explored.push_back(newly);
    close_group(batch_.revealed_offsets, batch_.revealed_cells.size());
    close_group(batch_.hidden_offsets, batch_.hidden_cells.size());
}

void VisionGrid::diff_targets(int32_t team) {
    auto &seen = seen_[static_cast<size_t>(team)];
    const auto &state = state_[static_cast<size_t>(team)];
    gained_.clear();
    lost_.clear();
    for (const VisionTarget &t : targets_) {
        int32_t cx = 0;
        int32_t cy = 0;
        const bool visible = cell_of(t.x, t.y, cx, cy)
                && (state[static_cast<size_t>(cy) * static_cast<size_t>(width_) + static_cast<size_t>(cx)] & kVisible) != 0;
        const bool was_seen = seen.contains(t.id);
        if (visible && !was_seen) {
            gained_.push_back(t.id);
        } else if (!visible && was_seen) {
            lost_.push_back(t.id);
        }
    }
    for (const FlatIndexMap::Entry &e : seen.entries()) {
        if (e.value >= 0 && !target_index_.contains(e.key)) {
            lost_.push_back(e.key);
        }
    }
    const auto by_unsigned = [](int64_t a, int64_t b) { return static_cast<uint64_t>(a) < static_cast<uint64_t>(b); };
    if (!gained_.empty()) {
        std::sort(gained_.begin(), gained_.end(), by_unsigned);
        for (int64_t id : gained_) {
            seen.put(id, 0);
            batch_.revealed_entities.push_back(id);
        }
        batch_.reveal_teams.push_back(team);
        close_group(batch_.reveal_offsets, batch_.revealed_entities.size());
    }
    if (!lost_.empty()) {
        std::sort(lost_.begin(), lost_.end(), by_unsigned);
        for (int64_t id : lost_) {
            seen.erase(id);
            batch_.hidden_entities.push_back(id);
        }
        batch_.hide_teams.push_back(team);
        close_group(batch_.hide_offsets, batch_.hidden_entities.size());
    }
}

const VisionBatch &VisionGrid::compute() {
    batch_.clear();
    if (teams_ == 0 || !dirty_) {
        return batch_;
    }
    dirty_ = false;
    for (auto &next : next_) {
        std::fill(next.begin(), next.end(), uint8_t{0});
    }
    for (const VisionViewer &viewer : viewers_) {
        mark(viewer, next_[viewer.team].data());
    }
    for (int32_t t = 0; t < teams_; ++t) {
        diff_team(t);
        diff_targets(t);
    }
    return batch_;
}

}  // namespace rts_core
