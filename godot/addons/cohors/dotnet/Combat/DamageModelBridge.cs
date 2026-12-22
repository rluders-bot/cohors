namespace RTSFramework.Combat;

using Godot;
using Godot.Collections;

/// <summary>
/// GDScript-facing handle on one <see cref="DamageModel"/> (M6-01). Node entities' DamageableComponent
/// owns one and delegates every health rule to it; it holds no health arithmetic of its own. Results
/// cross the boundary as a Dictionary: requested, applied, overkill, remaining, destroyed.
/// </summary>
[GlobalClass]
public partial class DamageModelBridge : RefCounted
{
	private DamageModel _model = new(0);

	public void configure(int maxHealth, bool isRepairable)
	{
		_model = new DamageModel(maxHealth, isRepairable);
	}

	public void set_repairable(bool isRepairable) => _model.IsRepairable = isRepairable;

	public int get_max_health() => _model.MaxHealth;
	public int get_current_health() => _model.CurrentHealth;
	public bool is_alive() => _model.IsAlive;

	public Dictionary apply_damage(int amount)
	{
		var r = _model.Apply(amount);
		return new Dictionary
		{
			["requested"] = r.Requested,
			["applied"] = r.Applied,
			["overkill"] = r.Overkill,
			["remaining"] = r.Remaining,
			["destroyed"] = r.Destroyed,
		};
	}

	/// <summary>Returns the health restored.</summary>
	public int repair(int amount) => _model.Repair(amount);
}
