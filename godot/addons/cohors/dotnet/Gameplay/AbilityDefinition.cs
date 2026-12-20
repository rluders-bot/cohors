namespace RTSFramework.Gameplay;

using Godot;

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
