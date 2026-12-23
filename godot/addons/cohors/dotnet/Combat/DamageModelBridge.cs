namespace RTSFramework.Combat;

using Godot;
using Godot.Collections;
using RTSFramework.Core;

/// <summary>
/// GDScript-facing handle on one <see cref="DamageModel"/> (M6-01). Node entities' DamageableComponent
/// owns one and delegates every health rule to it; it holds no health arithmetic of its own. Results
/// cross the boundary as a Dictionary: raw (before resolution), requested (after), applied, overkill, remaining, destroyed.
/// With <see cref="set_damage_types"/> (#337), every hit first goes through a
/// <see cref="DamageTypeMatrixResolver"/> for this entity's armor class: the same seam, resolved once, as
/// <see cref="DamageSystem"/>. Without it the raw amount is applied unchanged.
/// </summary>
[GlobalClass]
public partial class DamageModelBridge : RefCounted
{
	private sealed class FixedArmor : IArmorClassSource
	{
		public ArmorClassId Armor;

		public ArmorClassId ArmorClassOf(EntityId entity) => Armor;
	}

	private DamageModel _model = new(0);
	// The damage type names the bound matrix was compiled with: ids stay consistent if the resource changes later.
	private string[]? _typeNames;
	private IDamageResolver? _resolver;
	private readonly System.Collections.Generic.HashSet<string> _warned = new();

	public void configure(int maxHealth, bool isRepairable)
	{
		_model = new DamageModel(maxHealth, isRepairable);
	}

	public void set_repairable(bool isRepairable) => _model.IsRepairable = isRepairable;

	public int get_max_health() => _model.MaxHealth;
	public int get_current_health() => _model.CurrentHealth;
	public bool is_alive() => _model.IsAlive;

	/// <summary>
	/// Resolves hits through <paramref name="types"/> against <paramref name="armorClass"/> ("" = no armor).
	/// Null removes the resolver. Warns when the armor class is not listed in the table. The table is read
	/// once, here: call it again after editing the resource.
	/// </summary>
	public void set_damage_types(DamageTypeMatrixResource? types, string armorClass)
	{
		_warned.Clear();
		if (types == null)
		{
			_resolver = null;
			_typeNames = null;
			return;
		}
		if (!types.has_armor_class(armorClass))
		{
			GD.PushWarning($"DamageModelBridge: armor class \"{armorClass}\" is not in the damage type table; the entity takes unmodified damage.");
		}
		var matrix = types.ToMatrix();
		_typeNames = (string[])types.DamageTypes.Clone();
		_resolver = new DamageTypeMatrixResolver(matrix, new FixedArmor { Armor = types.ArmorClassOf(armorClass) });
	}

	/// <summary>
	/// Resolves one hit (once) and applies it. <paramref name="damageType"/> is a name of the damage type
	/// table ("" = untyped), <paramref name="sourceKind"/> a <see cref="DamageSourceKind"/> value, and
	/// <paramref name="source"/>/<paramref name="target"/> are EntityIds (the request's attacker and target).
	/// An unknown damage type name is untyped and warns once.
	/// </summary>
	public Dictionary apply_typed_damage(int amount, long source, long target, string damageType, int sourceKind)
	{
		int resolved = amount;
		if (_resolver != null && _typeNames != null)
		{
			var type = new DamageTypeId(DamageTypeMatrixResource.IdOf(_typeNames, damageType));
			if (type.IsUntyped && !string.IsNullOrEmpty(damageType) && _warned.Add(damageType))
			{
				GD.PushWarning($"DamageModelBridge: damage type \"{damageType}\" is not in the damage type table; treated as untyped.");
			}
			var request = new DamageRequest(EntityId.FromGodot(source), EntityId.FromGodot(target), amount, type,
				(DamageSourceKind)sourceKind);
			resolved = _resolver.Resolve(request);
		}
		var r = _model.Apply(resolved);
		return new Dictionary
		{
			["raw"] = amount,
			["requested"] = r.Requested,
			["applied"] = r.Applied,
			["overkill"] = r.Overkill,
			["remaining"] = r.Remaining,
			["destroyed"] = r.Destroyed,
		};
	}

	/// <summary>An untyped hit: <see cref="apply_typed_damage"/> with no damage type, so a table leaves it unchanged.</summary>
	public Dictionary apply_damage(int amount) =>
		apply_typed_damage(amount, EntityId.Invalid.ToGodot(), EntityId.Invalid.ToGodot(), "", (int)DamageSourceKind.Attack);

	/// <summary>Returns the health restored.</summary>
	public int repair(int amount) => _model.Repair(amount);
}
