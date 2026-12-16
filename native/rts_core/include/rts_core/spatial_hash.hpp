#pragma once
// rts_core uniform spatial hash (C-10, M3-04): the C++ port of the C# SpatialHash (M3-03). The
// internal layout differs; the observable results do not. Both apply the normative rules of
// docs/spatial-index.md exactly (distances and cell indices in double, the cell range widened by
// one ULP each way, cell indices clamped to the int32 range, the |dx|, |dy| <= r prefilter), so a
// query gives the same IDs, in the same order, with the same total. No Godot types.

#include <cstdint>
#include <span>
#include <vector>

namespace rts_core {

/// Open-addressing map from int64 keys to non-negative int32 values (linear probing, backward-shift
/// erase, power-of-two capacity). No allocation per entry; iteration order is never observable.
class FlatIndexMap {
public:
    struct Entry {
        int64_t key;
        int32_t value;  // < 0: empty
    };

    size_t size() const noexcept { return size_; }
    bool empty() const noexcept { return size_ == 0; }
    size_t capacity() const noexcept { return entries_.size(); }
    /// The value, or -1.
    int32_t find(int64_t key) const noexcept;
    bool contains(int64_t key) const noexcept { return find(key) >= 0; }
    /// Inserts or replaces.
    void put(int64_t key, int32_t value);
    /// The removed value, or -1.
    int32_t erase(int64_t key) noexcept;
    void clear() noexcept;
    /// Every entry, occupied or not; skip those with value < 0.
    const std::vector<Entry> &entries() const noexcept { return entries_; }

private:
    size_t slot_of(int64_t key) const noexcept;
    void grow();

    std::vector<Entry> entries_;
    size_t size_ = 0;
};

/// Batch output in compressed rows: query i owns ids[offsets[i] .. offsets[i + 1]); totals[i] is its
/// match count before the cap. offsets has query count + 1 entries.
struct SpatialBatch {
    std::vector<int64_t> ids;
    std::vector<int32_t> offsets;
    std::vector<int32_t> totals;
};

/// Keyed by packed EntityId (C-01, the signed 64-bit Godot form; valid when the low 32 bits are not
/// 0xFFFFFFFF and the high 32 bits are not 0). Results are sorted by squared distance (double), then
/// by ID as an unsigned 64-bit value. Index-based storage, reused between calls. Not thread-safe.
class SpatialHash {
public:
    static constexpr float kDefaultCellSize = 4.0f;
    static constexpr int32_t kDefaultMaxResults = 32;

    SpatialHash() = default;

    float cell_size() const noexcept { return cell_size_; }
    /// Finite and > 0, else false and no change. Rehashes every stored point; results do not change.
    bool set_cell_size(float cell_size);

    int32_t max_results() const noexcept { return max_results_; }
    /// >= 1, else false and no change.
    bool set_max_results(int32_t max_results);

    int32_t count() const noexcept { return static_cast<int32_t>(slot_by_id_.size()); }
    int32_t cell_count() const noexcept { return static_cast<int32_t>(cell_by_key_.size()); }

    static bool valid_id(int64_t id) noexcept;

    /// False for an invalid or stored ID, or a non-finite position.
    bool insert(int64_t id, float x, float y);
    /// False for a missing ID or a non-finite position.
    bool update(int64_t id, float x, float y);
    /// Insert or update.
    bool set(int64_t id, float x, float y);
    bool remove(int64_t id);
    bool contains(int64_t id) const { return slot_by_id_.contains(id); }
    bool position(int64_t id, float &x, float &y) const;
    void clear();

    /// Upserts every ID; returns how many were accepted, or -1 (no change) when the lengths differ.
    int32_t set_positions(std::span<const int64_t> ids, std::span<const float> xs, std::span<const float> ys);
    /// Returns how many of the IDs were stored.
    int32_t remove_many(std::span<const int64_t> ids);

    /// One radius query: writes up to max_results IDs into out (replacing its contents) and returns the
    /// total match count. exclude_id (0 for none) is never returned.
    int32_t query_radius(float x, float y, float radius, int64_t exclude_id, std::vector<int64_t> &out);

    /// Many radius queries; query i gives what query_radius gives for the same arguments. radii holds
    /// one value or one per query; exclude_ids is empty or one per query. False (out untouched) when
    /// a length is wrong; false with out emptied when the kept IDs exceed the int32 offset range.
    /// exclude_ids may view out.ids (it is copied first); out's capacity is otherwise reused.
    bool query_batch(std::span<const float> xs, std::span<const float> ys, std::span<const float> radii,
            std::span<const int64_t> exclude_ids, SpatialBatch &out);

    /// Neighbours of stored IDs: query i is centred on ids[i]'s stored position and excludes ids[i]. A
    /// missing ID gives an empty row. ids may view out.ids (it is copied first). False, with out
    /// emptied, when the kept IDs exceed the int32 offset range.
    bool query_neighbors(std::span<const int64_t> ids, float radius, SpatialBatch &out);

    /// Approximate bytes held (capacities of every buffer and map), for budgets and benchmarks.
    int64_t estimated_bytes() const;

private:
    struct Match {
        double d2;
        uint64_t id;
    };

    /// A cell keeps its points' positions inline, so a scan reads one contiguous array.
    struct CellPoint {
        float x;
        float y;
        int32_t slot;
    };

    struct CellList {
        int64_t key = 0;
        std::vector<CellPoint> points;
    };

    int32_t collect(float x, float y, float radius, int64_t exclude_id);
    void scan(const std::vector<CellPoint> &points, double x, double y, double r, double r2, int64_t exclude_id);
    void sort_matches();
    static void begin_batch(size_t count, SpatialBatch &out);
    bool append_row(int32_t total, SpatialBatch &out) const;
    std::span<const int64_t> unaliased(std::span<const int64_t> input, const SpatialBatch &out);
    int32_t new_slot();
    void add_to_cell(int32_t slot, int64_t key);
    void remove_from_cell(int32_t slot);
    int64_t cell_index(double v) const noexcept;
    int64_t cell_key(float x, float y) const noexcept;
    static int64_t key(int64_t cx, int64_t cy) noexcept;

    float cell_size_ = kDefaultCellSize;
    int32_t max_results_ = kDefaultMaxResults;

    // Slot arrays, indexed by slot; a free slot has id 0.
    std::vector<int64_t> ids_;
    std::vector<float> xs_;
    std::vector<float> ys_;
    std::vector<int32_t> cell_of_;        // index into cells_
    std::vector<int32_t> index_in_cell_;  // position in cells_[cell_of_].points
    std::vector<int32_t> free_slots_;
    FlatIndexMap slot_by_id_;

    // Occupied cells: key -> index into cells_; emptied lists are kept for reuse.
    FlatIndexMap cell_by_key_;
    std::vector<CellList> cells_;
    std::vector<int32_t> free_cells_;

    std::vector<Match> scratch_;
    std::vector<int64_t> input_copy_;  // a batch input that viewed the output, copied
};

}  // namespace rts_core
