namespace RTSFramework.Combat;

using Godot;
using RTSFramework.Movement;
using RTSFramework.Navigation.Grid;

/// <summary>
/// GDScript-facing handle on the cover and terrain queries (M8-09): the same contract as
/// <see cref="CoverQuery"/>, over a grid this bridge owns. GDScript passes ground positions
/// (3D: x,z; 2D: x,y) and heights, and gets plain Dictionaries of facts back; mapping them to damage
/// or accuracy stays in the game's script. One call per pair or per batch, never per entity per frame.
/// </summary>
[GlobalClass]
public partial class CoverBridge : RefCounted
{
	private NavigationWorld _world = new(1, 1, 1f, 1);
	private CoverGeometry _geometry;

	public CoverBridge()
	{
		_geometry = new CoverGeometry(_world);
	}

	/// <summary>Builds an empty grid. Replaces any earlier data.</summary>
	public void Configure(int widthCells, int heightCells, float cellSize, Vector2 origin)
	{
		_world = new NavigationWorld(widthCells, heightCells, cellSize, 16, origin.X, origin.Y);
		_geometry = new CoverGeometry(_world);
	}

	public bool SetElevation(Vector2I cell, float elevation) => _world.SetElevation(new CellCoord(cell.X, cell.Y), elevation);
	public bool SetOccluder(Vector2I cell, float topHeight) => _geometry.SetOccluder(cell.X, cell.Y, topHeight);
	public bool ClearOccluder(Vector2I cell) => _geometry.ClearOccluder(cell.X, cell.Y);
	public bool SetTerrainTag(Vector2I cell, string tag) => _geometry.SetTerrainTag(cell.X, cell.Y, tag);
	public long GetRevision() => (long)_geometry.Revision;

	/// <summary>Keys: status ("ok", "invalid_input", "out_of_bounds"), revision, exposure, cover_class ("none","light","heavy","full"), samples, blocked_samples, first_blocking_cell.</summary>
	public Godot.Collections.Dictionary Query(Vector2 attackerGround, float attackerHeight, Vector2 targetGround, float targetHeight, float targetRadius)
	{
		var r = CoverQuery.Evaluate(_geometry, new CoverRequest(
			new Vec2(attackerGround.X, attackerGround.Y), attackerHeight,
			new Vec2(targetGround.X, targetGround.Y), targetHeight, targetRadius));
		return new Godot.Collections.Dictionary
		{
			["status"] = StatusName(r.Status),
			["revision"] = (long)r.Revision,
			["exposure"] = r.Exposure,
			["cover_class"] = r.Class.ToString().ToLowerInvariant(),
			["samples"] = r.SampleCount,
			["blocked_samples"] = r.BlockedSamples,
			["first_blocking_cell"] = new Vector2I(r.FirstBlockingCellX, r.FirstBlockingCellY),
		};
	}

	/// <summary>Keys: status, revision, elevation, slope_degrees, blocked, tag ("" when unknown).</summary>
	public Godot.Collections.Dictionary GetTerrainFacts(Vector2 ground)
	{
		var f = CoverQuery.GetTerrainFacts(_geometry, new Vec2(ground.X, ground.Y));
		return new Godot.Collections.Dictionary
		{
			["status"] = StatusName(f.Status),
			["revision"] = (long)f.Revision,
			["elevation"] = f.Elevation,
			["slope_degrees"] = f.SlopeDegrees,
			["blocked"] = f.Blocked,
			["tag"] = f.Tag ?? "",
		};
	}

	private static string StatusName(EnvironmentQueryStatus s) => s switch
	{
		EnvironmentQueryStatus.Ok => "ok",
		EnvironmentQueryStatus.InvalidInput => "invalid_input",
		_ => "out_of_bounds",
	};
}
