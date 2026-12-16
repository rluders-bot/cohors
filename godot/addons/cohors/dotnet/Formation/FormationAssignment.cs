using System;
using System.Collections.Generic;

namespace RTSFramework.Formation;

/// <summary>A world point on the movement plane: (x, y) in 2D, (x, z) in 3D.</summary>
public readonly record struct PlanePoint(float X, float Y);

/// <summary>One unit placed in one slot: its ID, the slot index in layout order, and the world target.</summary>
public readonly record struct SlotAssignment(long EntityId, int Slot, PlanePoint Position);

/// <summary>
/// Formation slot assignment (C-11, M3-07): a pure planning step from unit IDs and positions, local
/// slots, an anchor, and a facing to one world target per unit. No engine types, no movement: the
/// caller turns each assignment into one move order for one recipient.
///
/// Determinism: units are ordered by ID (unsigned) after duplicates are dropped, so the result
/// depends on the set of units and their positions, never on the order they were selected in. Ties
/// in distance go to the lower slot index, then to the lower ID.
///
/// Cost: up to <see cref="GreedyLimit"/> units the assignment is greedy by distance over every
/// unit/slot pair, O(n² log n). Above it a sweep keeps the formation's front-to-back and
/// left-to-right order in O(n log n); see <see cref="Assign"/>.
/// </summary>
public static class FormationAssignment
{
	/// <summary>
	/// The largest group assigned greedily by distance. Measured on the 6-vCPU build VM (Debug, M3-07):
	/// 64 units take about 0.3 ms, inside the 5 % "commands, selection, and queues" share of a 60 Hz
	/// tick; 256 take about 6 ms and 1,024 (the hard slot limit) about 110 ms. The sweep takes under
	/// 1 ms for 1,024. See docs/formation.md.
	/// </summary>
	public const int GreedyLimit = 64;

	/// <summary>The facing used when the requested one is zero or not finite: local forward, -y.</summary>
	public static readonly PlanePoint DefaultFacing = new(0f, -1f);

	/// <summary>
	/// The world positions of local <paramref name="slots"/> around <paramref name="anchor"/>, turned so
	/// local forward (-y) points along <paramref name="facing"/>. Right is the facing turned 90°
	/// clockwise seen from above: facing (0, -1) keeps the layout as authored.
	/// </summary>
	public static PlanePoint[] PlaceSlots(IReadOnlyList<SlotOffset> slots, PlanePoint anchor, PlanePoint facing)
	{
		var forward = Normalized(facing);
		var right = new PlanePoint(-forward.Y, forward.X);
		var world = new PlanePoint[slots.Count];
		for (var i = 0; i < slots.Count; i++)
		{
			var (x, back) = (slots[i].X, slots[i].Y);
			world[i] = new PlanePoint(
				anchor.X + x * right.X - back * forward.X,
				anchor.Y + x * right.Y - back * forward.Y);
		}
		return world;
	}

	/// <summary>
	/// Assigns units to <paramref name="slots"/> (world positions, in layout order), one unit per slot.
	/// <paramref name="ids"/> and <paramref name="positions"/> are parallel; a repeated ID keeps its first
	/// position. When there are more units than slots, the units left over get no slot. The result is
	/// in slot order.
	///
	/// Up to <see cref="GreedyLimit"/> units: repeatedly take the closest free unit/slot pair. Above it:
	/// sort units and slots front to back along <paramref name="facing"/>, cut both lists into bands of
	/// about √n, sort each band left to right, and pair them in that order.
	/// </summary>
	public static SlotAssignment[] Assign(IReadOnlyList<long> ids, IReadOnlyList<PlanePoint> positions,
		IReadOnlyList<PlanePoint> slots, PlanePoint facing)
	{
		if (ids.Count != positions.Count)
		{
			throw new ArgumentException($"{ids.Count} ids but {positions.Count} positions");
		}
		var units = UniqueById(ids, positions);
		if (units.Count == 0 || slots.Count == 0)
		{
			return Array.Empty<SlotAssignment>();
		}
		var result = units.Count <= GreedyLimit && slots.Count <= (int)SlotMask
			? Greedy(units, slots)
			: Sweep(units, slots, Normalized(facing));
		Array.Sort(result, (a, b) => a.Slot.CompareTo(b.Slot));
		return result;
	}

	// Greedy pair keys: 32 bits of distance, SlotBits of slot, UnitBits of unit.
	private const int UnitBits = 12;
	private const int SlotBits = 20;
	private const ulong UnitMask = (1UL << UnitBits) - 1;
	private const ulong SlotMask = (1UL << SlotBits) - 1;

	private readonly record struct Unit(long Id, PlanePoint Position);

	private static List<Unit> UniqueById(IReadOnlyList<long> ids, IReadOnlyList<PlanePoint> positions)
	{
		var seen = new HashSet<long>();
		var units = new List<Unit>(ids.Count);
		for (var i = 0; i < ids.Count; i++)
		{
			if (seen.Add(ids[i]))
			{
				units.Add(new Unit(ids[i], positions[i]));
			}
		}
		units.Sort((a, b) => ((ulong)a.Id).CompareTo((ulong)b.Id));
		return units;
	}

	private static SlotAssignment[] Greedy(List<Unit> units, IReadOnlyList<PlanePoint> slots)
	{
		// One sortable key per pair: the squared distance's bits (monotonic for non-negative floats),
		// then the slot, then the unit. Units are already in ID order, so the last tie goes to the lower
		// ID. A plain ulong sort is several times faster than sorting tuples with a comparer.
		var pairs = new ulong[units.Count * slots.Count];
		var p = 0;
		for (var u = 0; u < units.Count; u++)
		{
			for (var s = 0; s < slots.Count; s++)
			{
				var distance = (ulong)BitConverter.SingleToUInt32Bits(DistanceSquared(units[u].Position, slots[s]));
				pairs[p++] = distance << 32 | (ulong)s << UnitBits | (ulong)u;
			}
		}
		Array.Sort(pairs);
		var count = Math.Min(units.Count, slots.Count);
		var result = new SlotAssignment[count];
		var unitTaken = new bool[units.Count];
		var slotTaken = new bool[slots.Count];
		var assigned = 0;
		foreach (var key in pairs)
		{
			var slot = (int)((key >> UnitBits) & SlotMask);
			var unit = (int)(key & UnitMask);
			if (unitTaken[unit] || slotTaken[slot])
			{
				continue;
			}
			unitTaken[unit] = slotTaken[slot] = true;
			result[assigned++] = new SlotAssignment(units[unit].Id, slot, slots[slot]);
			if (assigned == count)
			{
				break;
			}
		}
		return result;
	}

	private static SlotAssignment[] Sweep(List<Unit> units, IReadOnlyList<PlanePoint> slots, PlanePoint forward)
	{
		var right = new PlanePoint(-forward.Y, forward.X);
		var count = Math.Min(units.Count, slots.Count);
		var unitOrder = BandOrder(units.Count, i => units[i].Position, forward, right);
		var slotOrder = BandOrder(slots.Count, i => slots[i], forward, right);
		// Extra units drop out of the back band; extra slots stay empty at the back.
		var bandUnits = Banded(unitOrder, count, i => units[i].Position, forward, right);
		var bandSlots = Banded(slotOrder, count, i => slots[i], forward, right);
		var result = new SlotAssignment[count];
		for (var i = 0; i < count; i++)
		{
			var slot = bandSlots[i];
			result[i] = new SlotAssignment(units[bandUnits[i]].Id, slot, slots[slot]);
		}
		return result;
	}

	/// <summary>Indices ordered front to back (most forward first), then left to right, then index.</summary>
	private static int[] BandOrder(int count, Func<int, PlanePoint> at, PlanePoint forward, PlanePoint right)
	{
		var order = new int[count];
		var depth = new float[count];
		var side = new float[count];
		for (var i = 0; i < count; i++)
		{
			order[i] = i;
			depth[i] = Dot(at(i), forward);
			side[i] = Dot(at(i), right);
		}
		Array.Sort(order, (a, b) => depth[a] != depth[b] ? depth[b].CompareTo(depth[a])
			: side[a] != side[b] ? side[a].CompareTo(side[b]) : a.CompareTo(b));
		return order;
	}

	/// <summary>The first <paramref name="take"/> indices, in bands of about √take, each band left to right.</summary>
	private static int[] Banded(int[] frontToBack, int take, Func<int, PlanePoint> at, PlanePoint forward, PlanePoint right)
	{
		var band = Math.Max(1, (int)MathF.Ceiling(MathF.Sqrt(take)));
		var result = new int[take];
		Array.Copy(frontToBack, result, take);
		for (var start = 0; start < take; start += band)
		{
			var length = Math.Min(band, take - start);
			Array.Sort(result, start, length, Comparer<int>.Create((a, b) =>
			{
				var sa = Dot(at(a), right);
				var sb = Dot(at(b), right);
				return sa != sb ? sa.CompareTo(sb) : a.CompareTo(b);
			}));
		}
		return result;
	}

	private static PlanePoint Normalized(PlanePoint v)
	{
		var length = MathF.Sqrt(v.X * v.X + v.Y * v.Y);
		return float.IsFinite(length) && length > 1e-6f ? new PlanePoint(v.X / length, v.Y / length) : DefaultFacing;
	}

	private static float Dot(PlanePoint a, PlanePoint b) => a.X * b.X + a.Y * b.Y;

	private static float DistanceSquared(PlanePoint a, PlanePoint b)
	{
		var dx = a.X - b.X;
		var dy = a.Y - b.Y;
		return dx * dx + dy * dy;
	}
}
