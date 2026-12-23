namespace RTSFramework.Combat;

using System;

/// <summary>
/// What one <see cref="DamageModel.Apply"/> call did (C-16). <see cref="Applied"/> is the health actually
/// removed, <see cref="Overkill"/> the part of the request that exceeded the remaining health, and
/// <see cref="Destroyed"/> is true only for the call that took health to zero.
/// </summary>
public readonly record struct DamageResult(int Requested, int Applied, int Overkill, int Remaining, bool Destroyed)
{
	/// <summary>A request that changed nothing: zero or negative amount, or an already dead target.</summary>
	public bool Ignored => Applied == 0 && !Destroyed;
}

/// <summary>
/// The damage model (C-16, M6-01): maximum health, current health, damage, overkill, death and repair
/// in one place. Pure managed code with no Godot or Node references, so Node entities (through
/// <see cref="DamageModelBridge"/>) and simulation entities (through <see cref="DamageSystem"/>) share
/// it, and a native port can mirror it.
/// </summary>
/// <remarks>
/// Damage types and armor classes (#337) do not live here: an <see cref="IDamageResolver"/> turns the raw
/// amount into the amount passed to <see cref="Apply"/> (see <see cref="DamageSystem.Resolver"/>), so the
/// result shape and the death-once rule stay unchanged.
/// </remarks>
public sealed class DamageModel
{
	public DamageModel(int maxHealth, bool isRepairable = true)
	{
		MaxHealth = Math.Max(maxHealth, 0);
		CurrentHealth = MaxHealth;
		IsRepairable = isRepairable;
	}

	public int MaxHealth { get; private set; }
	public int CurrentHealth { get; private set; }
	public bool IsRepairable { get; set; }

	/// <summary>False once health reached zero. A model created with zero maximum health is dead.</summary>
	public bool IsAlive => CurrentHealth > 0;

	/// <summary>
	/// Removes up to <paramref name="amount"/> health. Zero or negative amounts and dead targets change
	/// nothing. Death is reported by exactly one call.
	/// </summary>
	public DamageResult Apply(int amount)
	{
		if (amount <= 0 || !IsAlive)
		{
			return new DamageResult(amount, 0, 0, CurrentHealth, false);
		}
		int applied = Math.Min(amount, CurrentHealth);
		CurrentHealth -= applied;
		return new DamageResult(amount, applied, amount - applied, CurrentHealth, CurrentHealth == 0);
	}

	/// <summary>
	/// Restores up to <paramref name="amount"/> health, never above the maximum. Returns the health
	/// restored. Dead targets are not revived, and non-repairable models ignore repair.
	/// </summary>
	public int Repair(int amount)
	{
		if (amount <= 0 || !IsRepairable || !IsAlive)
		{
			return 0;
		}
		int restored = Math.Min(amount, MaxHealth - CurrentHealth);
		CurrentHealth += restored;
		return restored;
	}

	/// <summary>Changes the maximum. A live model is clamped to it; a dead one stays dead.</summary>
	public void SetMaxHealth(int maxHealth)
	{
		bool wasFull = CurrentHealth == MaxHealth;
		MaxHealth = Math.Max(maxHealth, 0);
		if (IsAlive)
		{
			CurrentHealth = wasFull ? MaxHealth : Math.Min(CurrentHealth, MaxHealth);
		}
	}
}
