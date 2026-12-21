#pragma warning disable IDE1006 // Method names are snake_case so GDScript can call them.
using System;
using Godot;
using RTSFramework.Core;
using RTSFramework.Environment;
using RTSFramework.Navigation.Grid;

namespace RTSFramework.Vision;

/// <summary>
/// GDScript facade over <see cref="IVisionBackend"/> (C-15, M5-03). It owns one backend and its own
/// <see cref="NavigationWorld"/> for geometry, so blockers are set here and never touch navigation
/// data. Everything crosses the boundary as packed arrays, once per batch (ADR-009): viewers and
/// targets as parallel arrays of packed <c>EntityId</c>s, teams, positions (simulation plane: x, y; x, z
/// in 3D) and radii; results as a Dictionary of E-07 batches; the fog as one byte per cell.
/// </summary>
[GlobalClass]
public partial class VisionGrid : RefCounted
{
	private readonly GridVisionBackend _backend = new();
	private NavigationWorld? _world;
	private EnvironmentGeometryRuntime? _environmentRuntime;

	public int width_cells => _backend.WidthCells;
	public int height_cells => _backend.HeightCells;
	public int team_count => _backend.TeamCount;

	/// <summary>Builds a width × height grid of <paramref name="cell_size"/> world units from <paramref name="origin"/>; clears all state. False on bad arguments.</summary>
	public bool configure(int width, int height, float cell_size, Vector2 origin, int teams)
	{
		if (width < 1 || height < 1 || !(cell_size > 0f) || !float.IsFinite(cell_size) || teams < 1 || teams > ushort.MaxValue
			|| !float.IsFinite(origin.X) || !float.IsFinite(origin.Y))
		{
			GD.PushError("VisionGrid.configure: needs width, height, cell_size and teams above zero and a finite origin");
			return false;
		}
		_world = new NavigationWorld(width, height, cell_size, 16, origin.X, origin.Y);
		_backend.Configure(_world, teams);
		return true;
	}

	/// <summary>Marks cells (x, y as a Vector2 of whole numbers) as sight blockers (walls) or clears them; out-of-grid cells are ignored. Returns how many were applied.</summary>
	public int set_blocked(Vector2[] cells, bool blocked)
	{
		if (_world == null)
		{
			return 0;
		}
		var applied = 0;
		foreach (var c in cells)
		{
			var x = (int)MathF.Floor(c.X);
			var y = (int)MathF.Floor(c.Y);
			if (x >= 0 && y >= 0 && x < _world.WidthCells && y < _world.HeightCells)
			{
				_world.SetBlocked(new CellCoord(x, y), blocked);
				applied++;
			}
		}
		_backend.SyncBlockers(_world);
		return applied;
	}

	/// <summary>Adds or updates viewers from parallel arrays; returns how many were accepted. A size mismatch accepts none.</summary>
	public int update_viewers(long[] ids, int[] teams, Vector2[] positions, float[] radii) =>
		update_viewers_cone(ids, teams, positions, radii, new Vector2[ids.Length], new float[ids.Length]);

	/// <summary>
	/// Like <see cref="update_viewers"/> with a facing vector and a full cone angle (radians) per viewer;
	/// a cone of 0 sees all around (M5-05, so the overlay and the parity tests can use cones).
	/// </summary>
	public int update_viewers_cone(long[] ids, int[] teams, Vector2[] positions, float[] radii, Vector2[] facings, float[] cones) =>
		PushViewers(ids, teams, positions, radii, facings, cones, null);

	/// <summary>
	/// <see cref="update_viewers_cone"/> plus one eye height per viewer (world units above the ground elevation of
	/// its cell); only the height-aware policy reads it. A size mismatch accepts none.
	/// </summary>
	public int update_viewers_3d(long[] ids, int[] teams, Vector2[] positions, float[] radii, Vector2[] facings, float[] cones, float[] eye_heights) =>
		eye_heights.Length != ids.Length ? 0 : PushViewers(ids, teams, positions, radii, facings, cones, eye_heights);

	private int PushViewers(long[] ids, int[] teams, Vector2[] positions, float[] radii, Vector2[] facings, float[] cones, float[]? eyeHeights)
	{
		if (_world == null || ids.Length != teams.Length || ids.Length != positions.Length || ids.Length != radii.Length
			|| ids.Length != facings.Length || ids.Length != cones.Length)
		{
			return 0;
		}
		var viewers = new VisionViewer[ids.Length];
		for (var i = 0; i < ids.Length; i++)
		{
			// A negative team maps to ushort.MaxValue, which the backend rejects.
			var team = teams[i] < 0 ? ushort.MaxValue : (ushort)Math.Min(teams[i], ushort.MaxValue);
			viewers[i] = new VisionViewer(EntityId.FromGodot(ids[i]), team, positions[i].X, positions[i].Y, radii[i],
				facings[i].X, facings[i].Y, cones[i], EyeHeight: eyeHeights?[i] ?? 0f);
		}
		return _backend.UpdateViewers(viewers);
	}

	/// <summary>True when the cell is a sight blocker (a wall); false outside the grid.</summary>
	public bool is_blocked(Vector2I cell) =>
		_world != null && cell.X >= 0 && cell.Y >= 0 && cell.X < _world.WidthCells && cell.Y < _world.HeightCells
		&& _world.GetCell(new CellCoord(cell.X, cell.Y)).Blocked;

	/// <summary>Opts in to the height-aware 2.5D policy (M8-07); false on a negative or non-finite height or before configure.</summary>
	public bool enable_height_aware(float default_blocker_height, float cell_sample_height)
	{
		if (_world == null || !float.IsFinite(default_blocker_height) || default_blocker_height < 0f || !float.IsFinite(cell_sample_height))
		{
			return false;
		}
		_backend.EnableHeightAware(new HeightAwareOptions(default_blocker_height, cell_sample_height));
		return true;
	}

	/// <summary>Back to the default flat policy.</summary>
	public void disable_height_aware()
	{
		if (_world != null)
		{
			_backend.DisableHeightAware();
		}
	}

	public bool is_height_aware() => _backend.Policy == VisionPolicy.HeightAware2_5D;

	/// <summary>
	/// Binds the shared environment geometry (M8-10) the height-aware policy reads: ground elevation, occluder bit and
	/// occluder top. The runtime's committed snapshot is pinned at every <c>compute</c>, so a host commit between ticks
	/// is picked up whole. Null clears it. False (and nothing changes) for another type or a snapshot whose size or
	/// cell layout differs from this grid.
	/// </summary>
	public bool set_environment(GodotObject? runtime)
	{
		if (_world == null)
		{
			return false;
		}
		if (runtime != null && runtime is not EnvironmentGeometryRuntime)
		{
			GD.PushError("VisionGrid.set_environment: expected an EnvironmentGeometryRuntime");
			return false;
		}
		var previous = _environmentRuntime;
		_environmentRuntime = runtime as EnvironmentGeometryRuntime;
		if (!PinEnvironment())
		{
			_environmentRuntime = previous;
			return false;
		}
		return true;
	}

	/// <summary>Hands the runtime's latest committed snapshot to the backend; false when it does not fit this grid.</summary>
	private bool PinEnvironment()
	{
		if (_world == null)
		{
			return true;
		}
		try
		{
			_backend.SetEnvironment(_environmentRuntime?.Snapshot);
			return true;
		}
		catch (ArgumentException error)
		{
			GD.PushError($"VisionGrid: {error.Message}");
			return false;
		}
	}

	/// <summary>
	/// Debug: explains one height-aware sight line. Returns <c>in_bounds</c>, <c>visible</c>, <c>eye_height</c>,
	/// <c>target_height</c>, <c>first_blocker</c> (cell or Vector2I(-1, -1)) and <c>samples</c>: one Dictionary per
	/// sampled cell with <c>cell</c>, <c>t</c>, <c>ray_height</c>, <c>occluder_top</c> and <c>occludes</c>.
	/// </summary>
	public Godot.Collections.Dictionary trace_ray(Vector2I viewer_cell, float eye_height, Vector2I target_cell)
	{
		PinEnvironment();
		var trace = _world == null
			? new VisionRayTrace(false, false, 0, 0, Array.Empty<VisionRaySample>())
			: _backend.TraceRay(new CellCoord(viewer_cell.X, viewer_cell.Y), eye_height, new CellCoord(target_cell.X, target_cell.Y));
		var samples = new Godot.Collections.Array();
		foreach (var s in trace.Samples)
		{
			samples.Add(new Godot.Collections.Dictionary
			{
				["cell"] = new Vector2I(s.Cell.X, s.Cell.Y),
				["t"] = s.T,
				["ray_height"] = s.RayHeight,
				["occluder_top"] = s.OccluderTop,
				["occludes"] = s.Occludes,
			});
		}
		var first = trace.FirstBlocker;
		return new Godot.Collections.Dictionary
		{
			["in_bounds"] = trace.InBounds,
			["visible"] = trace.Visible,
			["eye_height"] = trace.EyeHeight,
			["target_height"] = trace.TargetHeight,
			["first_blocker"] = first.HasValue ? new Vector2I(first.Value.Cell.X, first.Value.Cell.Y) : new Vector2I(-1, -1),
			["samples"] = samples,
		};
	}

	public void remove_viewers(long[] ids)
	{
		foreach (var id in ids)
		{
			_backend.RemoveViewer(EntityId.FromGodot(id));
		}
	}

	/// <summary>Adds or updates tracked entities (their reveal and hide is reported per team); returns how many were accepted.</summary>
	public int update_targets(long[] ids, Vector2[] positions)
	{
		if (_world == null || ids.Length != positions.Length)
		{
			return 0;
		}
		var targets = new VisionTarget[ids.Length];
		for (var i = 0; i < ids.Length; i++)
		{
			targets[i] = new VisionTarget(EntityId.FromGodot(ids[i]), positions[i].X, positions[i].Y);
		}
		return _backend.UpdateTargets(targets);
	}

	public void remove_targets(long[] ids)
	{
		foreach (var id in ids)
		{
			_backend.RemoveTarget(EntityId.FromGodot(id));
		}
	}

	/// <summary>
	/// Recomputes visibility and returns the E-07 batch: <c>tick</c>, <c>vision_changed</c> (per team:
	/// <c>team</c>, <c>revealed</c> and <c>hidden</c> cell indices y * width + x, <c>newly_explored</c>),
	/// <c>entity_revealed</c> and <c>entity_hidden</c> (per team: <c>team</c>, <c>ids</c>). Empty arrays when nothing changed.
	/// </summary>
	public Godot.Collections.Dictionary compute(long tick)
	{
		PinEnvironment();
		var result = new Godot.Collections.Dictionary
		{
			["tick"] = tick,
			["vision_changed"] = new Godot.Collections.Array(),
			["entity_revealed"] = new Godot.Collections.Array(),
			["entity_hidden"] = new Godot.Collections.Array(),
		};
		if (_world == null)
		{
			return result;
		}
		var batch = _backend.Compute((ulong)Math.Max(0, tick));
		var changes = (Godot.Collections.Array)result["vision_changed"];
		foreach (var c in batch.VisionChanged)
		{
			changes.Add(new Godot.Collections.Dictionary
			{
				["team"] = (int)c.Team,
				["revealed"] = c.RevealedCells,
				["hidden"] = c.HiddenCells,
				["newly_explored"] = c.NewlyExploredCount,
			});
		}
		AddEntities((Godot.Collections.Array)result["entity_revealed"], batch.EntityRevealed);
		AddEntities((Godot.Collections.Array)result["entity_hidden"], batch.EntityHidden);
		return result;
	}

	private static void AddEntities(Godot.Collections.Array into, System.Collections.Generic.IReadOnlyList<EntityRevealed> events)
	{
		foreach (var e in events)
		{
			into.Add(Row(e.Team, e.Entities));
		}
	}

	private static void AddEntities(Godot.Collections.Array into, System.Collections.Generic.IReadOnlyList<EntityHidden> events)
	{
		foreach (var e in events)
		{
			into.Add(Row(e.Team, e.Entities));
		}
	}

	private static Godot.Collections.Dictionary Row(ushort team, EntityId[] entities)
	{
		var ids = new long[entities.Length];
		for (var i = 0; i < ids.Length; i++)
		{
			ids[i] = entities[i].ToGodot();
		}
		return new Godot.Collections.Dictionary { ["team"] = (int)team, ["ids"] = ids };
	}

	public bool is_visible(int team, Vector2I cell) =>
		team >= 0 && team < _backend.TeamCount && _backend.IsVisible((ushort)team, new CellCoord(cell.X, cell.Y));

	public bool is_explored(int team, Vector2I cell) =>
		team >= 0 && team < _backend.TeamCount && _backend.IsExplored((ushort)team, new CellCoord(cell.X, cell.Y));

	public bool is_entity_visible(int team, long id) =>
		team >= 0 && team < _backend.TeamCount && _backend.IsEntityVisible((ushort)team, EntityId.FromGodot(id));

	/// <summary>
	/// One byte per cell for a team, row by row: 0 unseen, 1 explored but not visible, 2 visible now.
	/// The fog texture is painted from this, so it always matches the backend state.
	/// </summary>
	public byte[] get_state_bytes(int team)
	{
		var bytes = new byte[_backend.WidthCells * _backend.HeightCells];
		if (team < 0 || team >= _backend.TeamCount)
		{
			return bytes;
		}
		for (var y = 0; y < _backend.HeightCells; y++)
		{
			for (var x = 0; x < _backend.WidthCells; x++)
			{
				var cell = new CellCoord(x, y);
				bytes[y * _backend.WidthCells + x] = _backend.IsVisible((ushort)team, cell) ? (byte)2
					: _backend.IsExplored((ushort)team, cell) ? (byte)1 : (byte)0;
			}
		}
		return bytes;
	}

	/// <summary>
	/// One byte per cell of the rectangle (x, y, width, height), row by row, for the vision overlay:
	/// 0 hidden, 1 explored, 2 visible now, 3 blocked (a wall wins over the rest). Cells outside the
	/// grid read as hidden. One call replaces three per cell.
	/// </summary>
	public byte[] get_overlay_bytes(int team, int x, int y, int width, int height)
	{
		var bytes = new byte[Math.Max(width, 0) * Math.Max(height, 0)];
		var teamOk = team >= 0 && team < _backend.TeamCount;
		for (var row = 0; row < height; row++)
		{
			for (var col = 0; col < width; col++)
			{
				var cx = x + col;
				var cy = y + row;
				if (cx < 0 || cy < 0 || cx >= _backend.WidthCells || cy >= _backend.HeightCells)
				{
					continue;
				}
				var cell = new CellCoord(cx, cy);
				byte state = 0;
				if (_world != null && _world.GetCell(cell).Blocked)
				{
					state = 3;
				}
				else if (teamOk)
				{
					state = _backend.IsVisible((ushort)team, cell) ? (byte)2 : _backend.IsExplored((ushort)team, cell) ? (byte)1 : (byte)0;
				}
				bytes[row * width + col] = state;
			}
		}
		return bytes;
	}

	/// <summary>
	/// RGBA8 pixels (4 bytes per cell, row by row) of one fog layer for a team: <paramref name="color"/>
	/// where the cell's state (see <see cref="get_state_bytes"/>) is at least <paramref name="min_state"/>
	/// (1 = explored or visible, 2 = visible now), transparent elsewhere. The VisionManager turns each
	/// layer into one image, so the fog costs two textures however many units there are.
	/// </summary>
	public byte[] get_layer_pixels(int team, int min_state, Color color)
	{
		var state = get_state_bytes(team);
		var pixels = new byte[state.Length * 4];
		var r = (byte)Math.Round(Math.Clamp(color.R, 0f, 1f) * 255f);
		var g = (byte)Math.Round(Math.Clamp(color.G, 0f, 1f) * 255f);
		var b = (byte)Math.Round(Math.Clamp(color.B, 0f, 1f) * 255f);
		var a = (byte)Math.Round(Math.Clamp(color.A, 0f, 1f) * 255f);
		for (var i = 0; i < state.Length; i++)
		{
			if (state[i] >= min_state)
			{
				pixels[i * 4] = r;
				pixels[i * 4 + 1] = g;
				pixels[i * 4 + 2] = b;
				pixels[i * 4 + 3] = a;
			}
		}
		return pixels;
	}
}
