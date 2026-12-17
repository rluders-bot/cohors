namespace RTSFramework.Gameplay;

using System;
using System.Collections.Generic;
using Godot;
using RTSFramework.Combat;
using RTSFramework.Core;

/// <summary>Who an ability may target, relative to the caster's team.</summary>
public enum AbilityTargetRule : byte
{
	Hostile = 0,
	Friendly,
	Any,
}

/// <summary>Why an ability was refused. <see cref="Ability.Reason"/> gives the E-03 string.</summary>
public enum AbilityFailure : byte
{
	None = 0,
	OnCooldown,
	TargetMissing,
	TargetDead,
	/// <summary>The target's team does not satisfy the definition's <see cref="AbilityTargetRule"/>.</summary>
	InvalidTarget,
	OutOfRange,
}

/// <summary>
/// An ability's data (C-19, M6-06): authored in the editor, no logic. <see cref="EffectId"/> names the
/// <see cref="IAbilityEffect"/> a game registered; the framework never interprets it.
/// </summary>
[GlobalClass]
public partial class AbilityDefinition : Resource
{
	[Export] public string Id { get; set; } = "";
	[Export] public float CooldownSeconds { get; set; } = 1f;
	[Export] public float Range { get; set; } = 5f;
	[Export] public AbilityTargetRule TargetRule { get; set; } = AbilityTargetRule.Hostile;
	[Export] public string EffectId { get; set; } = "";
	/// <summary>A magnitude the effect may use (damage, heal amount...).</summary>
	[Export] public int Amount { get; set; } = 1;
}

/// <summary>What an effect receives when an ability fires.</summary>
public readonly record struct AbilityContext(AbilityDefinition Definition, EntityId Caster, EntityId Target, DamageSystem Damage);

/// <summary>
/// The extension point for game-specific abilities: implement it with public contracts only
/// (damage, economy, commands) and register it by id with <see cref="AbilityLibrary"/>.
/// </summary>
public interface IAbilityEffect
{
	void Apply(in AbilityContext context);
}

public readonly record struct AbilityUsed(EntityId Caster, EntityId Target, string Ability);
public readonly record struct AbilityFailed(EntityId Caster, EntityId Target, string Ability, AbilityFailure Failure, string Reason);

/// <summary>An ability bound to one caster slot: definition, cooldown, target rule and effect hook (C-19).</summary>
public interface IAbility
{
	AbilityDefinition Definition { get; }
	float CooldownRemaining { get; }
	void Tick(float deltaSeconds);
	AbilityFailure TryUse(EntityId caster, in AttackerState casterState, EntityId target, ITargetSource targets, DamageSystem damage);
}

/// <summary>Maps <see cref="AbilityDefinition.EffectId"/> to the game's effect hook.</summary>
public sealed class AbilityLibrary
{
	private readonly Dictionary<string, IAbilityEffect> _effects = new();

	public void Register(string effectId, IAbilityEffect effect) => _effects[effectId] = effect;
	public bool TryGet(string effectId, out IAbilityEffect effect) => _effects.TryGetValue(effectId, out effect!);
}

/// <summary>
/// Default <see cref="IAbility"/>. Check order: cooldown, target exists, alive, team rule, range.
/// A refused use never starts the cooldown; a successful one starts it and runs the effect once.
/// </summary>
public sealed class Ability : IAbility
{
	private readonly IAbilityEffect _effect;
	private readonly List<AbilityUsed> _used = new();
	private readonly List<AbilityFailed> _failed = new();

	public Ability(AbilityDefinition definition, IAbilityEffect effect)
	{
		Definition = definition;
		_effect = effect;
	}

	public AbilityDefinition Definition { get; }
	public float CooldownRemaining { get; private set; }

	public IReadOnlyList<AbilityUsed> UsedEvents => _used;
	public IReadOnlyList<AbilityFailed> FailedEvents => _failed;

	public void Tick(float deltaSeconds) => CooldownRemaining = MathF.Max(0f, CooldownRemaining - deltaSeconds);

	public AbilityFailure TryUse(EntityId caster, in AttackerState casterState, EntityId target, ITargetSource targets, DamageSystem damage)
	{
		var failure = Check(casterState, target, targets);
		if (failure != AbilityFailure.None)
		{
			_failed.Add(new AbilityFailed(caster, target, Definition.Id, failure, Reason(failure)));
			return failure;
		}
		CooldownRemaining = Definition.CooldownSeconds;
		_effect.Apply(new AbilityContext(Definition, caster, target, damage));
		_used.Add(new AbilityUsed(caster, target, Definition.Id));
		return AbilityFailure.None;
	}

	public void ClearEvents()
	{
		_used.Clear();
		_failed.Clear();
	}

	private AbilityFailure Check(in AttackerState caster, EntityId target, ITargetSource targets)
	{
		if (CooldownRemaining > 0f)
		{
			return AbilityFailure.OnCooldown;
		}
		if (!target.IsValid || !targets.TryGetTarget(target, out var state))
		{
			return AbilityFailure.TargetMissing;
		}
		if (!state.Alive)
		{
			return AbilityFailure.TargetDead;
		}
		var friendly = state.Team == caster.Team;
		if ((Definition.TargetRule == AbilityTargetRule.Hostile && friendly)
			|| (Definition.TargetRule == AbilityTargetRule.Friendly && !friendly))
		{
			return AbilityFailure.InvalidTarget;
		}
		var dx = state.Ground.X - caster.Ground.X;
		var dy = state.Ground.Y - caster.Ground.Y;
		return dx * dx + dy * dy > Definition.Range * Definition.Range ? AbilityFailure.OutOfRange : AbilityFailure.None;
	}

	public static string Reason(AbilityFailure failure) => failure switch
	{
		AbilityFailure.OnCooldown => "on_cooldown",
		AbilityFailure.TargetMissing => "target_missing",
		AbilityFailure.TargetDead => "target_dead",
		AbilityFailure.InvalidTarget => "invalid_target",
		AbilityFailure.OutOfRange => "out_of_range",
		_ => "",
	};
}

/// <summary>
/// The minimal example effect: removes <see cref="AbilityDefinition.Amount"/> health from the target
/// through <see cref="DamageSystem"/> (C-16), so it emits the usual E-04 events. It is generic (no unit
/// names); a game registers it, or its own effect, under an effect id.
/// </summary>
public sealed class DamageBoltEffect : IAbilityEffect
{
	public void Apply(in AbilityContext context) =>
		context.Damage.Apply(context.Target, context.Definition.Amount, context.Caster);
}
