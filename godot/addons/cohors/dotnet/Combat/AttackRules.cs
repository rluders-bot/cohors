namespace Cohors.Combat;

using System;
using Cohors.Core;
using Cohors.Environment;
using Cohors.Movement;

/// <summary>Why an attack was refused (C-16, M6-02). <see cref="AttackRules.Reason"/> gives the E-03 string.</summary>
public enum AttackFailure : byte
{
	None = 0,
	/// <summary>The <see cref="AttackTarget"/> holds nothing.</summary>
	NoTarget,
	/// <summary>The target entity no longer exists, or the host cannot resolve it.</summary>
	TargetMissing,
	TargetDead,
	/// <summary>The target is on the attacker's team (or is the attacker).</summary>
	TargetFriendly,
	OutOfRange,
	/// <summary>In range on the ground plane, but the height difference exceeds the profile limit (3D only).</summary>
	HeightOutOfRange,
	OnCooldown,
	/// <summary>A direct-fire attack whose straight path to the target is obstructed (M8-08). Never starts the cooldown.</summary>
	LineOfFireBlocked,
	/// <summary>A direct-fire attack that could not be checked: no geometry snapshot, bad coordinates, out of bounds, or unknown geometry. Fails closed.</summary>
	LineOfFireUnavailable,
	/// <summary>The target's <see cref="TargetLayer"/> is not in the profile's <see cref="AttackProfile.TargetLayers"/> (#338). Checked before range.</summary>
	TargetLayer,
}

/// <summary>
/// Tunable numbers of one attacker. <see cref="Range"/> is a ground-plane distance in world units
/// (pixels in 2D, metres in 3D). <see cref="MaxHeightDifference"/> is the 3D height rule: the vertical
/// gap an attack can bridge. The default is infinity, so height is ignored (2D, or flat 3D maps);
/// set it for units that cannot hit targets on a cliff or in the air. <see cref="RequiresLineOfFire"/> opts a
/// weapon into the direct-fire obstruction check (M8-08); melee and other weapons leave it off.
/// <see cref="DamageType"/> (#337) is handed to the damage resolver with every hit; the default is untyped.
/// <see cref="TargetLayers"/> (#338) is the set of target layers the weapon may engage (for example
/// <c>Ground | Water</c> for a rifle, <c>Air</c> for an anti-air gun); the default accepts all layers.
/// </summary>
public readonly record struct AttackProfile(
	float Range,
	int Damage,
	float CooldownSeconds,
	float MaxHeightDifference = float.PositiveInfinity,
	bool RequiresLineOfFire = false,
	DamageTypeId DamageType = default,
	TargetLayerMask TargetLayers = TargetLayerMask.All);

/// <summary>An attacker's position on the ground plane (2D: x,y; 3D: x,z), its height (3D y; 0 in 2D) and team.</summary>
public readonly record struct AttackerState(Vec2 Ground, float Height, int Team);

/// <summary>
/// The ground-plane shape a target occupies (#380), around its <see cref="TargetState.Ground"/> position: a
/// <see cref="Radius"/> (a unit), a rectangle of half sizes <see cref="HalfSize"/> aligned with the ground axes (a
/// building footprint), or both (the rectangle grown by the radius). The default is a point. Range, target
/// acquisition, the leash and the line of fire measure to <see cref="NearestPoint"/>, so a melee unit beside a wall
/// reaches the building although its centre is farther away. Negative and non-finite sizes count as 0.
/// </summary>
public readonly record struct TargetExtent(float Radius, Vec2 HalfSize)
{
	/// <summary>A point: range is measured to the target's position (the behaviour without an extent).</summary>
	public static readonly TargetExtent None = default;

	/// <summary>A circle of <paramref name="radius"/> world units.</summary>
	public static TargetExtent Circle(float radius) => new(radius, Vec2.Zero);

	/// <summary>A rectangle of <paramref name="size"/> world units (full width and depth), centred on the target.</summary>
	public static TargetExtent Rectangle(Vec2 size) => new(0f, new Vec2(size.X * 0.5f, size.Y * 0.5f));

	/// <summary>True when the extent is a point.</summary>
	public bool IsPoint => Positive(Radius) == 0f && Positive(HalfSize.X) == 0f && Positive(HalfSize.Y) == 0f;

	/// <summary>The farthest any point of the extent lies from its centre: how far a scan by centre must reach beyond its radius.</summary>
	public float BoundingRadius
	{
		get
		{
			float hx = Positive(HalfSize.X);
			float hy = Positive(HalfSize.Y);
			return Positive(Radius) + MathF.Sqrt(hx * hx + hy * hy);
		}
	}

	/// <summary>
	/// The point of the extent, centred on <paramref name="center"/>, nearest to <paramref name="from"/>:
	/// <paramref name="from"/> itself when it lies inside, <paramref name="center"/> for a point extent.
	/// </summary>
	public Vec2 NearestPoint(Vec2 center, Vec2 from)
	{
		float hx = Positive(HalfSize.X);
		float hy = Positive(HalfSize.Y);
		float x = Math.Clamp(from.X, center.X - hx, center.X + hx);
		float y = Math.Clamp(from.Y, center.Y - hy, center.Y + hy);
		float r = Positive(Radius);
		if (r > 0f)
		{
			float dx = from.X - x;
			float dy = from.Y - y;
			float d = MathF.Sqrt(dx * dx + dy * dy);
			if (d <= r)
			{
				return from;
			}
			x += dx * (r / d);
			y += dy * (r / d);
		}
		return new Vec2(x, y);
	}

	/// <summary>
	/// The squared distance from <paramref name="from"/> to the nearest point of the extent centred on
	/// <paramref name="center"/>: 0 inside. Uses the offsets outside the rectangle and subtracts the radius from their
	/// length, so it never subtracts a rounded <see cref="NearestPoint"/>.
	/// </summary>
	public float DistanceSquared(Vec2 center, Vec2 from)
	{
		float dx = MathF.Max(MathF.Abs(from.X - center.X) - Positive(HalfSize.X), 0f);
		float dy = MathF.Max(MathF.Abs(from.Y - center.Y) - Positive(HalfSize.Y), 0f);
		float d2 = dx * dx + dy * dy;
		float r = Positive(Radius);
		if (r == 0f)
		{
			return d2;
		}
		float d = MathF.Sqrt(d2) - r;
		return d > 0f ? d * d : 0f;
	}

	private static float Positive(float value) => value > 0f && float.IsFinite(value) ? value : 0f;
}

/// <summary>
/// What a target looks like to the attack rules, read fresh on every check. A point target
/// (<see cref="IsEntity"/> false) has no team, cannot die and has no layer; it is range-checked only.
/// <see cref="Layer"/> (#338) is the entity's target layer; the default is <see cref="TargetLayer.Ground"/>.
/// <see cref="Extent"/> (#380) is the shape range is measured to; the default is a point at <see cref="Ground"/>.
/// </summary>
public readonly record struct TargetState(Vec2 Ground, float Height, int Team, bool Alive, bool IsEntity = true, TargetLayer Layer = default,
	TargetExtent Extent = default)
{
	/// <summary>The point of the target's <see cref="Extent"/> nearest to <paramref name="from"/>: its <see cref="Ground"/> without an extent.</summary>
	public Vec2 NearestPoint(Vec2 from) => Extent.NearestPoint(Ground, from);
}

/// <summary>Where the attack rules read target position, team, liveness and layer (the simulation, or a Node-side adapter).</summary>
public interface ITargetSource
{
	bool TryGetTarget(EntityId id, out TargetState state);
}

/// <summary>
/// The shared target handle (C-16). Many attackers or projectiles hold the same instance instead of
/// copying a position or an entity: it stores only the <see cref="EntityId"/> (or a fixed point), and
/// every check resolves it through an <see cref="ITargetSource"/>, so all holders see the target move
/// or die, and <see cref="Retarget"/> switches every holder at once. Not thread-safe; the tick owns it.
/// </summary>
public sealed class AttackTarget
{
	private Vec2 _pointGround;
	private float _pointHeight;
	private bool _isPoint;

	public EntityId Entity { get; private set; } = EntityId.Invalid;

	public bool HasTarget => _isPoint || Entity.IsValid;

	public static AttackTarget ForEntity(EntityId id) => new() { Entity = id };

	public static AttackTarget ForPoint(Vec2 ground, float height = 0f) =>
		new() { _isPoint = true, _pointGround = ground, _pointHeight = height };

	public void Retarget(EntityId id)
	{
		_isPoint = false;
		Entity = id;
	}

	public void Clear()
	{
		_isPoint = false;
		Entity = EntityId.Invalid;
	}

	/// <summary>Reads the target's current state, or the failure that explains why there is none.</summary>
	public AttackFailure Resolve(ITargetSource source, out TargetState state)
	{
		if (_isPoint)
		{
			state = new TargetState(_pointGround, _pointHeight, -1, true, false);
			return AttackFailure.None;
		}
		state = default;
		if (!Entity.IsValid)
		{
			return AttackFailure.NoTarget;
		}
		return source.TryGetTarget(Entity, out state) ? AttackFailure.None : AttackFailure.TargetMissing;
	}
}

/// <summary>
/// The pure attack checks (C-16, M6-02), shared by the simulation path (<see cref="AttackSystem"/>)
/// and the Node path (<see cref="AttackBridge"/>). No Godot types, no clocks.
/// </summary>
/// <remarks>
/// Range rule: the distance between the attacker's ground position and the nearest point of the target's
/// <see cref="TargetState.Extent"/> (#380; the target's ground position when it has none) is compared as squared
/// lengths, <c>dx² + dy² &lt;= Range²</c>, so a target exactly at <see cref="AttackProfile.Range"/> is in
/// range, and an attacker inside the extent is at distance 0. The attacker's own size is not added. Height rule: the ground distance alone decides range; only when
/// <see cref="AttackProfile.MaxHeightDifference"/> is finite is <c>|Δheight|</c> also required to be
/// within it. Layer rule (#338): an entity target's <see cref="TargetState.Layer"/> must be in
/// <see cref="AttackProfile.TargetLayers"/>; a point target has no layer. Check order: dead, friendly,
/// layer, range, height, cooldown, so neither range nor a cooldown hides a target the weapon can never hit.
/// </remarks>
public static class AttackRules
{
	public static AttackFailure Check(in AttackerState attacker, in AttackProfile profile, in TargetState target, float cooldownRemaining)
	{
		if (target.IsEntity)
		{
			if (!target.Alive)
			{
				return AttackFailure.TargetDead;
			}
			if (target.Team == attacker.Team)
			{
				return AttackFailure.TargetFriendly;
			}
			if (!target.Layer.IsIn(profile.TargetLayers))
			{
				return AttackFailure.TargetLayer;
			}
		}
		if (!InRange(attacker.Ground, target, profile.Range))
		{
			return AttackFailure.OutOfRange;
		}
		if (MathF.Abs(target.Height - attacker.Height) > profile.MaxHeightDifference)
		{
			return AttackFailure.HeightOutOfRange;
		}
		return cooldownRemaining > 0f ? AttackFailure.OnCooldown : AttackFailure.None;
	}

	/// <summary>
	/// The range rule alone (#380): true when the nearest point of <paramref name="target"/>'s extent lies within
	/// <paramref name="range"/> of <paramref name="from"/>, edge inclusive. <see cref="Check"/> and
	/// <see cref="TargetAcquisition"/> (scan, reach and the attack decision) use it.
	/// </summary>
	public static bool InRange(Vec2 from, in TargetState target, float range) =>
		DistanceSquared(from, target) <= range * range;

	/// <summary>
	/// The squared ground distance from <paramref name="from"/> to the nearest point of <paramref name="target"/>'s extent.
	/// Computed from the offsets to the target's centre, never from a rounded world-space nearest point, so boundary
	/// cases stay exact; for a point target it is <c>dx² + dy²</c>, as before.
	/// </summary>
	public static float DistanceSquared(Vec2 from, in TargetState target) => target.Extent.DistanceSquared(target.Ground, from);

	/// <summary>
	/// The direct-fire segment of an attack (M8-08, #380): from the attacker to the nearest point of the target's
	/// extent, at their heights, so a building's own walls never block a shot at it. Without an extent the segment
	/// ends at the target's position.
	/// </summary>
	public static LineOfFireQuery LineOfFireSegment(in AttackerState attacker, in TargetState target,
		EntityId attackerId = default, EntityId targetId = default) =>
		new(attacker.Ground, attacker.Height, target.NearestPoint(attacker.Ground), target.Height, attackerId, targetId);

	/// <summary>
	/// The direct-fire rule (M8-08) of a weapon that <see cref="AttackProfile.RequiresLineOfFire"/>, shared by
	/// <see cref="AttackSystem"/> and <see cref="AttackBridge"/>: the segment from the attacker to the target
	/// (<see cref="LineOfFireSegment"/>), at their heights, against <paramref name="geometry"/>. Fails closed: no snapshot, or any outcome other than
	/// clear or blocked (invalid input, out of bounds, unknown occluder top), is
	/// <see cref="AttackFailure.LineOfFireUnavailable"/>. <paramref name="answer"/> is null when no query ran.
	/// Visibility is never an input. Callers run it after <see cref="Check"/>, so a blocked attempt never starts the cooldown.
	/// </summary>
	public static AttackFailure CheckLineOfFire(EnvironmentGeometrySnapshot? geometry, in LineOfFireQuery query, out LineOfFireResult? answer)
	{
		answer = null;
		if (geometry == null)
		{
			return AttackFailure.LineOfFireUnavailable;
		}
		var result = LineOfFire.Query(geometry, query, LineOfFirePolicy.Default);
		answer = result;
		return result.Outcome switch
		{
			LineOfFireOutcome.Clear => AttackFailure.None,
			LineOfFireOutcome.Blocked => AttackFailure.LineOfFireBlocked,
			_ => AttackFailure.LineOfFireUnavailable,
		};
	}

	/// <summary>The E-03 <c>ORDER_FAILED</c> payload reason for a failure ("" for <see cref="AttackFailure.None"/>).</summary>
	public static string Reason(AttackFailure failure) => failure switch
	{
		AttackFailure.NoTarget => "no_target",
		AttackFailure.TargetMissing => "target_missing",
		AttackFailure.TargetDead => "target_dead",
		AttackFailure.TargetFriendly => "target_friendly",
		AttackFailure.OutOfRange => "out_of_range",
		AttackFailure.HeightOutOfRange => "height_out_of_range",
		AttackFailure.OnCooldown => "on_cooldown",
		AttackFailure.LineOfFireBlocked => "line_of_fire_blocked",
		AttackFailure.LineOfFireUnavailable => "line_of_fire_unavailable",
		AttackFailure.TargetLayer => "target_layer",
		_ => "",
	};
}
