namespace RTSFramework.Combat;

using RTSFramework.Movement;

/// <summary>
/// Cover classification of an attacker-target pair (M8-09). A descriptor of geometry only: the
/// framework attaches no damage, accuracy or penetration meaning; the consuming game's
/// <see cref="ICombatFactsPolicy{TModifier}"/> does. Thresholds are in <see cref="CoverQuery"/>.
/// </summary>
public enum CoverClass : byte
{
	/// <summary>Every sample ray reaches the target.</summary>
	None = 0,
	/// <summary>Some rays are blocked and at least <see cref="CoverQuery.LightExposureThreshold"/> of them get through.</summary>
	Light,
	/// <summary>Most rays are blocked but at least one gets through.</summary>
	Heavy,
	/// <summary>Every sample ray is blocked.</summary>
	Full,
}

/// <summary>Outcome of a query. Anything other than <see cref="Ok"/> leaves the value fields at their defaults.</summary>
public enum EnvironmentQueryStatus : byte
{
	Ok = 0,
	/// <summary>A coordinate or radius is NaN/infinite, or the radius is negative.</summary>
	InvalidInput,
	/// <summary>A position lies outside the grid (the same floor/boundary rule as NavigationWorld, C-08).</summary>
	OutOfBounds,
}

/// <summary>
/// One cell of environment data as the combat queries read it. Occlusion is optional per cell:
/// <see cref="HasOccluder"/> false means "no data", never "infinite wall" and never "open air by
/// authority"; it contributes no cover. A zero <see cref="OccluderTopHeight"/> with
/// <see cref="HasOccluder"/> true is a real, flat occluder, distinct from missing data.
/// <see cref="TerrainTag"/> is an opaque id owned by the map; null is unknown.
/// </summary>
public readonly record struct EnvironmentCell(
	bool InBounds,
	float Elevation,
	bool Blocked,
	bool HasOccluder,
	float OccluderTopHeight,
	string? TerrainTag);

/// <summary>
/// Read-only environment data for the combat queries. <see cref="Revision"/> changes whenever any cell
/// would read differently; a batch reads it once. Implementations are the world-data source (the
/// shared geometry snapshot, or <see cref="CoverGeometry"/> over NavigationWorld).
/// 2D uses (x, y) ground coordinates; 3D uses (x, z) with height in a separate value.
/// </summary>
public interface ICoverGeometry
{
	ulong Revision { get; }
	float CellSize { get; }
	/// <summary>The cell index containing a ground position: floor semantics, negative coordinates included (C-08).</summary>
	(int X, int Y) WorldToCell(Vec2 ground);
	EnvironmentCell GetCell(int x, int y);
}

/// <summary>An attacker-target pair. Heights are absolute world heights (3D y; 0 in 2D). Radius is the target footprint.</summary>
public readonly record struct CoverRequest(Vec2 AttackerGround, float AttackerHeight, Vec2 TargetGround, float TargetHeight, float TargetRadius);

/// <summary>
/// Directional exposure of a target from one attacker. <see cref="Exposure"/> is the fraction of
/// sample rays that reach the target, in [0,1]. <see cref="FirstBlockingCell"/> is the blocker hit by
/// the first blocked sample in sample order (centre first), or (-1,-1) when nothing blocks.
/// </summary>
public readonly record struct CoverResult(
	EnvironmentQueryStatus Status,
	ulong Revision,
	float Exposure,
	CoverClass Class,
	int SampleCount,
	int BlockedSamples,
	int FirstBlockingCellX,
	int FirstBlockingCellY);

/// <summary>Generic terrain facts for one position. No balance values; navigation cost is deliberately absent.</summary>
public readonly record struct TerrainFacts(
	EnvironmentQueryStatus Status,
	ulong Revision,
	float Elevation,
	/// <summary>Steepest-gradient angle in degrees from the neighbouring elevations, in [0,90).</summary>
	float SlopeDegrees,
	bool Blocked,
	/// <summary>Opaque map-owned id; null when the map supplies none (unknown, never inferred from cost).</summary>
	string? Tag);

/// <summary>
/// The game-owned extension point: maps generic facts to the game's own modifier type (damage
/// multiplier, accuracy, a struct, anything). Cohors ships no implementation with numbers.
/// </summary>
public interface ICombatFactsPolicy<out TModifier>
{
	TModifier Evaluate(in CoverResult cover, in TerrainFacts attackerTerrain, in TerrainFacts targetTerrain);
}
