namespace RTSFramework.Combat;

using Godot;
using RTSFramework.Movement;

/// <summary>
/// GDScript-facing handle on the attack rules (M6-02). The AttackComponent facade owns one: it passes
/// ground positions (3D: x,z; 2D: x,y), height and team, and gets back the failure reason ("" when the
/// attack may go ahead). Damage itself goes through the target's DamageableComponent (M6-01), so this
/// bridge holds only the profile and the cooldown, and no combat arithmetic lives in GDScript.
/// </summary>
[GlobalClass]
public partial class AttackBridge : RefCounted
{
	private AttackModel _model = new(new AttackProfile(0f, 0, 0f));

	/// <summary>
	/// Sets the profile. <paramref name="targetLayers"/> is the <see cref="TargetLayerMask"/> as an int
	/// (<c>TargetLayers.ALL</c>, or -1, accepts every layer).
	/// </summary>
	public void configure(float range, int damage, float cooldownSeconds, float maxHeightDifference, long targetLayers)
	{
		_model = new AttackModel(new AttackProfile(range, damage, cooldownSeconds,
			maxHeightDifference < 0f ? float.PositiveInfinity : maxHeightDifference,
			TargetLayers: TargetLayer.MaskFromGodot(targetLayers)));
	}

	public float get_range() => _model.Profile.Range;
	public int get_damage() => _model.Profile.Damage;
	public long get_target_layers() => (long)_model.Profile.TargetLayers;
	public float get_cooldown_remaining() => _model.CooldownRemaining;

	public void tick(float deltaSeconds) => _model.Tick(deltaSeconds);

	/// <summary>True when the target ground position is within range (boundary inclusive), ignoring height and cooldown.</summary>
	public bool in_range(Vector2 attackerGround, Vector2 targetGround)
	{
		var a = new AttackerState(new Vec2(attackerGround.X, attackerGround.Y), 0f, 0);
		var t = new TargetState(new Vec2(targetGround.X, targetGround.Y), 0f, -1, true, false);
		return AttackRules.Check(a, _model.Profile with { MaxHeightDifference = float.PositiveInfinity }, t, 0f)
			!= AttackFailure.OutOfRange;
	}

	/// <summary>
	/// "" when an attack may start now, otherwise the E-03 reason. Does not start the cooldown.
	/// <paramref name="targetLayer"/> is the target's <see cref="TargetLayer"/> id (ignored for a point).
	/// </summary>
	public string check(Vector2 attackerGround, float attackerHeight, int attackerTeam,
		Vector2 targetGround, float targetHeight, int targetTeam, bool targetAlive, bool targetIsEntity, long targetLayer)
	{
		var a = new AttackerState(new Vec2(attackerGround.X, attackerGround.Y), attackerHeight, attackerTeam);
		var t = new TargetState(new Vec2(targetGround.X, targetGround.Y), targetHeight, targetTeam, targetAlive, targetIsEntity,
			TargetLayer.FromGodot(targetLayer));
		return AttackRules.Reason(AttackRules.Check(a, _model.Profile, t, _model.CooldownRemaining));
	}

	/// <summary>Starts the cooldown after the caller applied the attack.</summary>
	public void start() => _model.Start();
}
