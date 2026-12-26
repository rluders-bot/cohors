#pragma warning disable IDE1006 // Method names are snake_case so GDScript can call them.
using System;
using Godot;
using Cohors.Core;
using Cohors.Navigation;

namespace Cohors.Vision;

/// <summary>
/// GDScript facade over <see cref="TeamMemory"/> (#454): per-team sightings and danger map. It reads what each team
/// sees from a <see cref="VisionGrid"/>, so only what a team can see reaches its memory. Entities cross the boundary
/// as parallel packed arrays, once per update (ADR-009). A <c>VisionManager</c> with <c>team_memory</c> set feeds it
/// at its interval; a game with its own vision loop calls <see cref="update"/> itself.
/// </summary>
[GlobalClass]
public partial class TeamMemoryBridge : RefCounted
{
	private TeamMemory? _memory;
	private MemoryObservation[] _buffer = Array.Empty<MemoryObservation>();
	private long _lastRun = -1;

	/// <summary>The memory, for C# consumers; null before <see cref="configure"/>.</summary>
	internal TeamMemory? Memory => _memory;

	public int team_count => _memory?.TeamCount ?? 0;
	public int danger_width => _memory?.Options.DangerWidth ?? 0;
	public int danger_height => _memory?.Options.DangerHeight ?? 0;
	public float danger_cell_size => _memory?.Options.DangerCellSize ?? 0f;
	public Vector2 danger_origin => _memory == null ? Vector2.Zero : new Vector2(_memory.Options.OriginX, _memory.Options.OriginY);
	public int update_interval => _memory?.Options.UpdateInterval ?? 0;

	/// <summary>
	/// Clears all memory and sets it up for <paramref name="teams"/> teams: a danger grid of
	/// <paramref name="danger_size"/> cells of <paramref name="danger_cell_size"/> world units from
	/// <paramref name="origin"/> (plane: x, y; x, z in 3D), an update every <paramref name="interval_ticks"/> ticks,
	/// sightings dropped after <paramref name="sighting_expiry_ticks"/> unseen ticks (0: never; permanent entities
	/// never), danger fading by <paramref name="danger_fade_per_tick"/> per tick (0: never). False on bad arguments.
	/// </summary>
	public bool configure(int teams, Vector2I danger_size, float danger_cell_size, Vector2 origin, int interval_ticks,
		long sighting_expiry_ticks, float danger_fade_per_tick)
	{
		if (sighting_expiry_ticks < 0)
		{
			GD.PushError("TeamMemoryBridge.configure: sighting_expiry_ticks must not be negative");
			return false;
		}
		try
		{
			_memory = new TeamMemory(teams, new TeamMemoryOptions(danger_size.X, danger_size.Y, danger_cell_size, origin.X, origin.Y,
				interval_ticks, (ulong)sighting_expiry_ticks, danger_fade_per_tick));
			_lastRun = -1;
			return true;
		}
		catch (ArgumentException error)
		{
			GD.PushError($"TeamMemoryBridge.configure: {error.Message}");
			return false;
		}
	}

	/// <summary>True when an <see cref="update"/> at <paramref name="tick"/> would run.</summary>
	public bool is_due(long tick) => _memory != null && tick >= 0 && _memory.IsDue((ulong)tick);

	/// <summary>The tick of the last update that ran; -1 before the first.</summary>
	public long get_last_update_tick() => _lastRun;

	/// <summary>
	/// Records, for each team, every entity of another team that the team sees in <paramref name="vision"/> (a
	/// <see cref="VisionGrid"/> already computed for this tick), and forgets what it sees is gone. Parallel arrays: packed
	/// IDs, teams, the game's kind numbers, plane positions, and a nonzero byte for an entity whose sighting never
	/// expires (a building). False when not due, before configure, on another vision type, or on a size mismatch.
	/// </summary>
	public bool update(long tick, GodotObject vision, long[] ids, int[] teams, int[] kinds, Vector2[] positions, byte[] permanent)
	{
		if (_memory == null || tick < 0 || Visibility(vision, "update") is not { } visibility)
		{
			return false;
		}
		var n = ids.Length;
		if (teams.Length != n || kinds.Length != n || positions.Length != n || permanent.Length != n)
		{
			GD.PushError("TeamMemoryBridge.update: ids, teams, kinds, positions and permanent must have the same size");
			return false;
		}
		if (_buffer.Length < n)
		{
			_buffer = new MemoryObservation[Math.Max(n, _buffer.Length * 2)];
		}
		var accepted = 0;
		for (var i = 0; i < n; i++)
		{
			if (teams[i] < 0 || teams[i] > ushort.MaxValue)
			{
				continue;
			}
			_buffer[accepted++] = new MemoryObservation(EntityId.FromGodot(ids[i]), (ushort)teams[i], kinds[i], positions[i].X, positions[i].Y,
				permanent[i] != 0);
		}
		if (!_memory.Update((ulong)tick, visibility, _buffer.AsSpan(0, accepted)))
		{
			return false;
		}
		_lastRun = tick;
		return true;
	}

	/// <summary>
	/// An entity died at <paramref name="position"/>: each team that sees it (or the place) in <paramref name="vision"/>
	/// forgets it now. Call before the vision grid stops tracking it. Returns how many teams forgot it.
	/// </summary>
	public int report_death(long id, Vector2 position, GodotObject vision) =>
		_memory != null && Visibility(vision, "report_death") is { } visibility
			? _memory.ReportDeath(EntityId.FromGodot(id), position.X, position.Y, visibility) : 0;

	/// <summary>Forgets one sighting; false when the team does not remember the entity.</summary>
	public bool forget(int team, long id) => Team(team) is { } t && _memory!.Forget(t, EntityId.FromGodot(id));

	public int get_sighting_count(int team) => Team(team) is { } t ? _memory!.SightingCount(t) : 0;

	public bool has_sighting(int team, long id) => Team(team) is { } t && _memory!.TryGetSighting(t, EntityId.FromGodot(id), out _);

	/// <summary>The team's sighting of an entity (see <see cref="get_sightings"/>); empty when it has none.</summary>
	public Godot.Collections.Dictionary get_sighting(int team, long id) =>
		Team(team) is { } t && _memory!.TryGetSighting(t, EntityId.FromGodot(id), out var s) ? Row(s) : new Godot.Collections.Dictionary();

	/// <summary>
	/// Every sighting of the team in ascending packed ID: <c>id</c>, <c>team</c> (the enemy's), <c>kind</c>,
	/// <c>position</c> (plane Vector2, where it was last seen), <c>tick</c> (when) and <c>permanent</c>.
	/// </summary>
	public Godot.Collections.Array get_sightings(int team)
	{
		var rows = new Godot.Collections.Array();
		if (Team(team) is { } t)
		{
			foreach (var s in _memory!.Sightings(t))
			{
				rows.Add(Row(s));
			}
		}
		return rows;
	}

	/// <summary>The last known positions of the team's sightings, in the order of <see cref="get_sightings"/> (for "last seen here" marks).</summary>
	public Vector2[] get_sighting_positions(int team)
	{
		if (Team(team) is not { } t)
		{
			return Array.Empty<Vector2>();
		}
		var all = _memory!.Sightings(t);
		var points = new Vector2[all.Length];
		for (var i = 0; i < all.Length; i++)
		{
			points[i] = new Vector2(all[i].X, all[i].Y);
		}
		return points;
	}

	/// <summary>
	/// Adds danger for <paramref name="team"/> at a plane point: all of <paramref name="amount"/> in its cell, falling
	/// linearly to zero at <paramref name="radius"/> world units. Negative lowers it (never below zero). Returns the cells changed.
	/// </summary>
	public int add_danger(int team, Vector2 position, float amount, float radius) =>
		Team(team) is { } t ? _memory!.AddDanger(t, position.X, position.Y, amount, radius) : 0;

	/// <summary>The team's danger at a plane point; 0 outside the grid.</summary>
	public float get_danger(int team, Vector2 position) => Team(team) is { } t ? _memory!.DangerAt(t, position.X, position.Y) : 0f;

	/// <summary>The team's danger grid, row by row (danger_width × danger_height floats); empty for an unknown team.</summary>
	public float[] get_danger_cells(int team) => Team(team) is { } t ? _memory!.DangerCells(t).ToArray() : Array.Empty<float>();

	/// <summary>The highest danger of the team's grid; 0 when it is empty.</summary>
	public float get_max_danger(int team)
	{
		var max = 0f;
		if (Team(team) is { } t)
		{
			foreach (var value in _memory!.DangerCells(t))
			{
				max = Math.Max(max, value);
			}
		}
		return max;
	}

	public void clear_danger(int team)
	{
		if (Team(team) is { } t)
		{
			_memory!.ClearDanger(t);
		}
	}

	/// <summary>
	/// The centre of the cell with the lowest danger whose centre lies in the plane rectangle <paramref name="area"/>;
	/// ties go to the cell nearest the area's centre. Vector2.INF when no cell centre is inside.
	/// </summary>
	public Vector2 find_safest_point(int team, Rect2 area) => Extreme(team, area, true);

	/// <summary>Like <see cref="find_safest_point"/>, for the cell with the highest danger.</summary>
	public Vector2 find_most_dangerous_point(int team, Rect2 area) => Extreme(team, area, false);

	/// <summary>
	/// A path from <paramref name="from"/> to <paramref name="to"/> on a <see cref="GridNavigationBackend"/> where each
	/// entered cell also costs the team's danger there × <paramref name="weight"/> (100 = one normal cell), so a scout or
	/// worker goes around a place where others died. Same result type and limits as the backend's <c>find_path</c>;
	/// always runs on the managed pathfinder. An empty path for another backend or an unknown team.
	/// </summary>
	public Variant find_path(GodotObject navigation, int team, Variant from, Variant to, float weight)
	{
		if (navigation is not GridNavigationBackend backend)
		{
			GD.PushError("TeamMemoryBridge.find_path: expected a GridNavigationBackend");
			return Array.Empty<Vector2>();
		}
		if (Team(team) is not { } t || backend.World is not { } world)
		{
			return backend.find_path(default, default);
		}
		return backend.FindPathWithOverlay(from, to, new DangerCostOverlay(_memory!, t, world, weight));
	}

	private Vector2 Extreme(int team, Rect2 area, bool safest)
	{
		if (Team(team) is not { } t)
		{
			return Vector2.Inf;
		}
		var cell = _memory!.ExtremeCell(t, area.Position.X, area.Position.Y, area.Size.X, area.Size.Y, safest);
		if (cell is not { } c)
		{
			return Vector2.Inf;
		}
		var (x, y) = _memory.DangerCellCenter(c);
		return new Vector2(x, y);
	}

	private ushort? Team(int team) => _memory != null && team >= 0 && team < _memory.TeamCount ? (ushort)team : null;

	private static ITeamSight? Visibility(GodotObject vision, string method)
	{
		if (vision is not VisionGrid grid)
		{
			GD.PushError($"TeamMemoryBridge.{method}: expected a VisionGrid");
			return null;
		}
		return grid.Sight;
	}

	private static Godot.Collections.Dictionary Row(Sighting s) => new()
	{
		["id"] = s.Id.ToGodot(),
		["team"] = (int)s.Team,
		["kind"] = s.Kind,
		["position"] = new Vector2(s.X, s.Y),
		["tick"] = (long)s.Tick,
		["permanent"] = s.Permanent,
	};
}
