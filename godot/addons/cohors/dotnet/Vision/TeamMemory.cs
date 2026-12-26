using System;
using System.Collections.Generic;
using Cohors.Core;
using Cohors.Navigation.Grid;

namespace Cohors.Vision;

/// <summary>
/// What a team can see right now, as <see cref="TeamMemory"/> reads it (#454). Memory is fed only through this,
/// so an enemy the team cannot see never reaches it.
/// </summary>
public interface ITeamSight
{
	int TeamCount { get; }

	/// <summary>True if the tracked entity is visible to the team now.</summary>
	bool IsEntityVisible(ushort team, EntityId id);

	/// <summary>True if the team sees the cell under the plane point (x, y) now; false outside the grid.</summary>
	bool IsPointVisible(ushort team, float x, float y);
}

/// <summary><see cref="ITeamSight"/> over an <see cref="IVisionBackend"/> and the geometry it was configured with.</summary>
public sealed class VisionBackendSight : ITeamSight
{
	private readonly IVisionBackend _backend;
	private readonly NavigationWorld _world;

	public VisionBackendSight(IVisionBackend backend, NavigationWorld world)
	{
		_backend = backend ?? throw new ArgumentNullException(nameof(backend));
		_world = world ?? throw new ArgumentNullException(nameof(world));
	}

	public int TeamCount => _backend.TeamCount;

	public bool IsEntityVisible(ushort team, EntityId id) => _backend.IsEntityVisible(team, id);

	public bool IsPointVisible(ushort team, float x, float y)
	{
		var cell = _world.WorldToCell(x, y);
		return _world.InBounds(cell) && _backend.IsVisible(team, cell);
	}
}

/// <summary>
/// One entity offered to <see cref="TeamMemory.Update"/>: where it really is this tick. <see cref="Kind"/> is the
/// game's own number for what it is (a catalog index, a unit type); <see cref="Permanent"/> marks an entity whose
/// sighting never expires (a building). Memory keeps it only for teams that see it.
/// </summary>
public readonly record struct MemoryObservation(EntityId Id, ushort Team, int Kind, float X, float Y, bool Permanent = false);

/// <summary>What a team last saw of an enemy: the position and tick of the last update it was visible at.</summary>
public readonly record struct Sighting(EntityId Id, ushort Team, int Kind, float X, float Y, ulong Tick, bool Permanent);

/// <summary>
/// Settings of a <see cref="TeamMemory"/>. Sightings: <see cref="UpdateInterval"/> ticks between updates (1 = every
/// tick), <see cref="SightingExpiryTicks"/> after which an unseen sighting is dropped (0: never; permanent ones never).
/// Danger map: a <see cref="DangerWidth"/> × <see cref="DangerHeight"/> grid of <see cref="DangerCellSize"/> world
/// units from (<see cref="OriginX"/>, <see cref="OriginY"/>), each cell fading by <see cref="DangerFadePerTick"/> per
/// tick towards 0 (0: no fade).
/// </summary>
public sealed record TeamMemoryOptions(
	int DangerWidth,
	int DangerHeight,
	float DangerCellSize,
	float OriginX = 0f,
	float OriginY = 0f,
	int UpdateInterval = 1,
	ulong SightingExpiryTicks = 0,
	float DangerFadePerTick = 0f);

/// <summary>
/// Per-team memory for computer players that respect fog (#454): the last known place of every enemy a team has
/// seen (<see cref="Sighting"/>), and a coarse danger grid the game adds to (a loss, a known enemy with its
/// strength and reach) that fades over time.
///
/// Rules (deterministic; no clock, no randomness, reads in ascending packed ID or row-major order):
/// - <see cref="Update"/> runs at most once per <see cref="TeamMemoryOptions.UpdateInterval"/> ticks
///   (<see cref="IsDue"/>). For each team, every observation of another team that the team sees now is written as
///   its sighting, with this tick. Observations it does not see are ignored, so a hidden enemy is never added and a
///   remembered one keeps its last seen place while it moves out of sight.
/// - A sighting not refreshed in this update is dropped when the team sees its place now (the place is empty, or the
///   entity is gone), or when it is older than <see cref="TeamMemoryOptions.SightingExpiryTicks"/> and not permanent.
/// - <see cref="ReportDeath"/> drops the sighting of a dead entity for each team that sees the death (its place or
///   the entity); a team that did not see it keeps the sighting until it looks or the sighting expires.
/// - Danger: <see cref="AddDanger"/> adds an amount with a linear falloff to zero at the radius; cells never go
///   below zero. Each update subtracts <see cref="TeamMemoryOptions.DangerFadePerTick"/> × the ticks since the last one.
/// </summary>
public sealed class TeamMemory
{
	private readonly Dictionary<EntityId, Sighting>[] _sightings;
	private readonly float[][] _danger;
	private readonly List<EntityId> _drop = new();
	private ulong _lastUpdate;
	private bool _updated;

	public TeamMemory(int teamCount, TeamMemoryOptions options)
	{
		ArgumentNullException.ThrowIfNull(options);
		if (teamCount < 1 || teamCount > ushort.MaxValue)
		{
			throw new ArgumentOutOfRangeException(nameof(teamCount), "needs 1 to 65535 teams");
		}
		if (options.DangerWidth < 1 || options.DangerHeight < 1 || !(options.DangerCellSize > 0f) || !float.IsFinite(options.DangerCellSize)
			|| !float.IsFinite(options.OriginX) || !float.IsFinite(options.OriginY))
		{
			throw new ArgumentException("the danger grid needs a width, height and finite cell size above zero and a finite origin", nameof(options));
		}
		if (options.UpdateInterval < 1 || !float.IsFinite(options.DangerFadePerTick) || options.DangerFadePerTick < 0f)
		{
			throw new ArgumentException("UpdateInterval must be at least 1 and DangerFadePerTick finite and not negative", nameof(options));
		}
		Options = options;
		TeamCount = teamCount;
		_sightings = new Dictionary<EntityId, Sighting>[teamCount];
		_danger = new float[teamCount][];
		for (var t = 0; t < teamCount; t++)
		{
			_sightings[t] = new Dictionary<EntityId, Sighting>();
			_danger[t] = new float[options.DangerWidth * options.DangerHeight];
		}
	}

	public TeamMemoryOptions Options { get; }

	public int TeamCount { get; }

	/// <summary>The tick of the last update that ran; 0 before the first.</summary>
	public ulong LastUpdateTick => _lastUpdate;

	/// <summary>True when <see cref="Update"/> would run at <paramref name="tick"/>: never updated, or the interval has passed.</summary>
	public bool IsDue(ulong tick) => !_updated || tick >= _lastUpdate + (ulong)Options.UpdateInterval;

	/// <summary>
	/// Records what every team sees of <paramref name="observations"/> and forgets what it sees is gone; fades the
	/// danger grid. Returns false (and changes nothing) when not <see cref="IsDue"/> or the tick went back.
	/// </summary>
	public bool Update(ulong tick, ITeamSight vision, ReadOnlySpan<MemoryObservation> observations)
	{
		ArgumentNullException.ThrowIfNull(vision);
		if (!IsDue(tick) || (_updated && tick < _lastUpdate))
		{
			return false;
		}
		var elapsed = _updated ? tick - _lastUpdate : 0UL;
		_lastUpdate = tick;
		_updated = true;
		Fade(elapsed);
		var teams = Math.Min(TeamCount, vision.TeamCount);
		for (var t = 0; t < teams; t++)
		{
			var team = (ushort)t;
			var known = _sightings[t];
			foreach (var o in observations)
			{
				if (o.Team != team && float.IsFinite(o.X) && float.IsFinite(o.Y) && vision.IsEntityVisible(team, o.Id))
				{
					known[o.Id] = new Sighting(o.Id, o.Team, o.Kind, o.X, o.Y, tick, o.Permanent);
				}
			}
			_drop.Clear();
			foreach (var s in known.Values)
			{
				if (s.Tick == tick)
				{
					continue; // seen in this update
				}
				var expired = Options.SightingExpiryTicks > 0 && !s.Permanent && tick - s.Tick >= Options.SightingExpiryTicks;
				if (expired || vision.IsPointVisible(team, s.X, s.Y))
				{
					_drop.Add(s.Id);
				}
			}
			foreach (var id in _drop)
			{
				known.Remove(id);
			}
		}
		return true;
	}

	/// <summary>
	/// An entity died at (x, y): every team that sees the place or the entity now forgets it. Returns how many teams
	/// dropped a sighting. Call it before the entity leaves vision, or at least before the next vision compute.
	/// </summary>
	public int ReportDeath(EntityId id, float x, float y, ITeamSight vision)
	{
		ArgumentNullException.ThrowIfNull(vision);
		var dropped = 0;
		var teams = Math.Min(TeamCount, vision.TeamCount);
		for (var t = 0; t < teams; t++)
		{
			var team = (ushort)t;
			if (_sightings[t].ContainsKey(id) && (vision.IsEntityVisible(team, id) || vision.IsPointVisible(team, x, y)))
			{
				_sightings[t].Remove(id);
				dropped++;
			}
		}
		return dropped;
	}

	/// <summary>Forgets one sighting (a game rule: the enemy was converted, or recalled); false when unknown.</summary>
	public bool Forget(ushort team, EntityId id) => team < TeamCount && _sightings[team].Remove(id);

	public int SightingCount(ushort team) => team < TeamCount ? _sightings[team].Count : 0;

	public bool TryGetSighting(ushort team, EntityId id, out Sighting sighting)
	{
		sighting = default;
		return team < TeamCount && _sightings[team].TryGetValue(id, out sighting);
	}

	/// <summary>Every sighting of the team in ascending packed ID.</summary>
	public Sighting[] Sightings(ushort team)
	{
		if (team >= TeamCount)
		{
			return Array.Empty<Sighting>();
		}
		var all = new Sighting[_sightings[team].Count];
		_sightings[team].Values.CopyTo(all, 0);
		Array.Sort(all, (a, b) => a.Id.Packed.CompareTo(b.Id.Packed));
		return all;
	}

	/// <summary>The danger cell under the plane point; out-of-grid points give a cell outside 0..width-1 / 0..height-1.</summary>
	public CellCoord DangerCellOf(float x, float y) => new(
		(int)MathF.Floor((x - Options.OriginX) / Options.DangerCellSize),
		(int)MathF.Floor((y - Options.OriginY) / Options.DangerCellSize));

	/// <summary>The plane centre of a danger cell.</summary>
	public (float X, float Y) DangerCellCenter(CellCoord cell) => (
		Options.OriginX + (cell.X + 0.5f) * Options.DangerCellSize,
		Options.OriginY + (cell.Y + 0.5f) * Options.DangerCellSize);

	public bool DangerInBounds(CellCoord cell) =>
		cell.X >= 0 && cell.Y >= 0 && cell.X < Options.DangerWidth && cell.Y < Options.DangerHeight;

	/// <summary>
	/// Adds <paramref name="amount"/> of danger for <paramref name="team"/> at (x, y): the cell under the point gets
	/// all of it, every cell whose centre is within <paramref name="radius"/> world units gets amount × (1 − d / radius).
	/// A negative amount lowers danger; no cell goes below zero. Returns how many cells changed.
	/// </summary>
	public int AddDanger(ushort team, float x, float y, float amount, float radius = 0f)
	{
		if (team >= TeamCount || !float.IsFinite(x) || !float.IsFinite(y) || !float.IsFinite(amount) || amount == 0f
			|| !float.IsFinite(radius) || radius < 0f)
		{
			return 0;
		}
		var grid = _danger[team];
		var size = Options.DangerCellSize;
		var reach = (int)MathF.Ceiling(radius / size) + 1;
		var centre = DangerCellOf(x, y);
		var changed = 0;
		for (var cy = Math.Max(0, centre.Y - reach); cy <= Math.Min(Options.DangerHeight - 1, centre.Y + reach); cy++)
		{
			for (var cx = Math.Max(0, centre.X - reach); cx <= Math.Min(Options.DangerWidth - 1, centre.X + reach); cx++)
			{
				float weight;
				if (cx == centre.X && cy == centre.Y)
				{
					weight = 1f;
				}
				else
				{
					if (!(radius > 0f))
					{
						continue;
					}
					var (px, py) = DangerCellCenter(new CellCoord(cx, cy));
					var d = MathF.Sqrt((px - x) * (px - x) + (py - y) * (py - y));
					if (d >= radius)
					{
						continue;
					}
					weight = 1f - d / radius;
				}
				var index = cy * Options.DangerWidth + cx;
				var next = Math.Max(0f, grid[index] + amount * weight);
				if (next != grid[index])
				{
					grid[index] = next;
					changed++;
				}
			}
		}
		return changed;
	}

	/// <summary>The team's danger at a plane point; 0 outside the grid.</summary>
	public float DangerAt(ushort team, float x, float y) => DangerAtCell(team, DangerCellOf(x, y));

	public float DangerAtCell(ushort team, CellCoord cell) =>
		team < TeamCount && DangerInBounds(cell) ? _danger[team][cell.Y * Options.DangerWidth + cell.X] : 0f;

	/// <summary>The team's whole danger grid, row by row (read-only view).</summary>
	public ReadOnlySpan<float> DangerCells(ushort team) => team < TeamCount ? _danger[team] : ReadOnlySpan<float>.Empty;

	/// <summary>Sets every danger cell of the team to zero.</summary>
	public void ClearDanger(ushort team)
	{
		if (team < TeamCount)
		{
			Array.Clear(_danger[team]);
		}
	}

	/// <summary>
	/// The safest (<paramref name="safest"/> true: lowest danger) or most dangerous cell whose centre lies in the
	/// plane rectangle (x, y, width, height), or null when no cell centre does. Ties go to the cell closest to the
	/// rectangle's centre, then to the first in row-major order.
	/// </summary>
	public CellCoord? ExtremeCell(ushort team, float x, float y, float width, float height, bool safest)
	{
		if (team >= TeamCount || !float.IsFinite(x) || !float.IsFinite(y) || !float.IsFinite(width) || !float.IsFinite(height)
			|| width < 0f || height < 0f)
		{
			return null;
		}
		var size = Options.DangerCellSize;
		// Cells whose centre c satisfies x <= c <= x + width.
		var x0 = Math.Max(0, (int)MathF.Ceiling((x - Options.OriginX) / size - 0.5f));
		var x1 = Math.Min(Options.DangerWidth - 1, (int)MathF.Floor((x + width - Options.OriginX) / size - 0.5f));
		var y0 = Math.Max(0, (int)MathF.Ceiling((y - Options.OriginY) / size - 0.5f));
		var y1 = Math.Min(Options.DangerHeight - 1, (int)MathF.Floor((y + height - Options.OriginY) / size - 0.5f));
		var midX = x + width * 0.5f;
		var midY = y + height * 0.5f;
		var grid = _danger[team];
		CellCoord? best = null;
		var bestValue = 0f;
		var bestDistance = 0f;
		for (var cy = y0; cy <= y1; cy++)
		{
			for (var cx = x0; cx <= x1; cx++)
			{
				var value = grid[cy * Options.DangerWidth + cx];
				var (px, py) = DangerCellCenter(new CellCoord(cx, cy));
				var distance = (px - midX) * (px - midX) + (py - midY) * (py - midY);
				var better = best == null
					|| (safest ? value < bestValue : value > bestValue)
					|| (value == bestValue && distance < bestDistance);
				if (better)
				{
					best = new CellCoord(cx, cy);
					bestValue = value;
					bestDistance = distance;
				}
			}
		}
		return best;
	}

	private void Fade(ulong elapsed)
	{
		if (elapsed == 0 || Options.DangerFadePerTick <= 0f)
		{
			return;
		}
		var step = (float)Math.Min((double)Options.DangerFadePerTick * elapsed, float.MaxValue);
		foreach (var grid in _danger)
		{
			for (var i = 0; i < grid.Length; i++)
			{
				if (grid[i] > 0f)
				{
					grid[i] = grid[i] > step ? grid[i] - step : 0f;
				}
			}
		}
	}
}

/// <summary>
/// Extra path cost from a team's danger map (#454): entering a navigation cell costs danger × <c>weight</c> on top of
/// its terrain cost, in the same units (100 = one normal cell). Read at the navigation cell's centre.
/// </summary>
public sealed class DangerCostOverlay : IGridCostOverlay
{
	/// <summary>The most a single cell can add, so a huge danger never overflows the path cost.</summary>
	public const long MaxExtraCost = 1_000_000;

	private readonly TeamMemory _memory;
	private readonly ushort _team;
	private readonly NavigationWorld _world;
	private readonly float _weight;

	public DangerCostOverlay(TeamMemory memory, ushort team, NavigationWorld world, float weight)
	{
		_memory = memory ?? throw new ArgumentNullException(nameof(memory));
		_world = world ?? throw new ArgumentNullException(nameof(world));
		_team = team;
		_weight = float.IsFinite(weight) && weight > 0f ? weight : 0f;
	}

	public long ExtraCost(CellCoord cell)
	{
		if (_weight == 0f)
		{
			return 0;
		}
		var (x, y) = _world.CellToWorld(cell);
		var cost = (double)_memory.DangerAt(_team, x, y) * _weight;
		return cost <= 0 ? 0 : cost >= MaxExtraCost ? MaxExtraCost : (long)cost;
	}
}
