namespace RTSFramework.Combat;

/// <summary>How a projectile travels. One simulation handles every kind; the kind is data (M6-03).</summary>
public enum ProjectileMotion
{
	/// <summary>Resolves on its first step, whatever the distance.</summary>
	Instant = 0,

	/// <summary>Homes on the target at <see cref="ProjectileSpec.Speed"/> along the ground plane.</summary>
	Travelling = 1,

	/// <summary>Travels like <see cref="Travelling"/>; its height follows a parabola of <see cref="ProjectileSpec.ArcHeight"/>.</summary>
	Arcing = 2,
}

/// <summary>
/// The data that defines a projectile (C-16, M6-03). Instant, travelling and arcing projectiles are
/// values of this struct, not classes. Units are simulation units and seconds.
/// </summary>
/// <param name="Motion">Travel kind.</param>
/// <param name="Speed">Ground-plane units per second (ignored by <see cref="ProjectileMotion.Instant"/>).</param>
/// <param name="HitRadius">The projectile hits when its ground-plane distance to the target is at most this.</param>
/// <param name="Lifetime">Seconds after which an unresolved projectile times out; zero or less means no timeout.</param>
/// <param name="Damage">Raw amount handed to the damage sink on a hit.</param>
/// <param name="ArcHeight">Peak height above the straight line for <see cref="ProjectileMotion.Arcing"/>; presentation only.</param>
/// <param name="DamageType">Damage type of the hit (#337); untyped by default.</param>
/// <param name="Blast">
/// Splash on impact (#341). With an area (<see cref="AreaEffect.IsArea"/>) the hit applies <see cref="Damage"/>
/// as area damage around the target's ground position instead of to the target alone; the default has none.
/// </param>
public readonly record struct ProjectileSpec(
	ProjectileMotion Motion,
	float Speed,
	float HitRadius,
	float Lifetime,
	int Damage,
	float ArcHeight = 0f,
	DamageTypeId DamageType = default,
	AreaEffect Blast = default);
