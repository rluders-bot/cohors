namespace Cohors.Combat;

using System;
using System.Collections.Generic;
using System.Numerics;
using Cohors.Core;

/// <summary>
/// One report of incoming fire (#453). <see cref="Target"/> is the entity the shot was aimed at
/// (<see cref="EntityId.Invalid"/> for an impact on the ground, a miss or a blast); <see cref="Impact"/> is where it
/// landed, in simulation space (X and Z the ground plane, Y the height; 2D passes (x, 0, y)). The target gets
/// <see cref="Amount"/>, and so does every other entity within <see cref="Radius"/> of the impact (3D distance, the
/// edge inclusive). Both come from the weapon; an amount of 0 or less suppresses nobody.
/// </summary>
public readonly record struct FireReport(
	EntityId Source,
	int SourceTeam,
	EntityId Target,
	Vector3 Impact,
	float Amount,
	float Radius);

/// <summary>Where fire reports go (#453): a <see cref="SuppressionField"/>, or a host that wraps one.</summary>
public interface ISuppressionSink
{
	void Report(in FireReport report);
}

/// <summary>
/// The game's per-hit multiplier (#453), for example from cover between the impact and the entity. Called once for
/// each entity a report reaches, after the team filter, with a resistance above 0. A result of 0 or less (or not
/// finite) leaves the entity untouched, as if the shot had not reached it.
/// </summary>
public interface ISuppressionHitModifier
{
	float Multiplier(EntityId entity, in FireReport report);
}

/// <summary>A named suppression level (#453): entered at <see cref="Enter"/> or above, left at <see cref="Exit"/> or below.</summary>
public readonly record struct SuppressionThreshold(string Name, float Enter, float Exit);

/// <summary>An entity entered or left the threshold at index <see cref="Threshold"/> (#453).</summary>
public readonly record struct SuppressionEvent(EntityId Entity, int Threshold, bool Entered);

/// <summary>
/// Suppression from incoming fire (#453): an opt-in value from 0 to 1 per tracked entity. A fire report adds the
/// weapon's amount, times the entity's resistance and the game's hit multiplier, to the shot's target and to every
/// entity within the weapon's radius of the impact; after <see cref="RecoveryDelay"/> seconds without fire it falls
/// by <see cref="RecoveryRate"/> per second. Only enemy fire counts unless <see cref="CountsFriendlyFire"/>; the
/// source never suppresses itself. Named thresholds have hysteresis: an entity enters one when its value reaches
/// <see cref="SuppressionThreshold.Enter"/> and leaves it when the value falls to
/// <see cref="SuppressionThreshold.Exit"/> or when it is untracked (death). Enter and leave events are queued in
/// <see cref="Events"/>, in <see cref="EntityId"/> order and then threshold order.
/// <para>
/// Pure managed code, no Godot types: positions are pushed as data with <see cref="SetPosition"/>. Deterministic:
/// no clocks, no randomness, and every pass runs in <see cref="EntityId"/> order. A report checks every tracked
/// entity (no broad phase), so its cost grows with the number of tracked entities.
/// </para>
/// </summary>
public sealed class SuppressionField : ISuppressionSink
{
	/// <summary>A team that is nobody's: fire from it, or at an entity on it, is always enemy fire.</summary>
	public const int NoTeam = -1;

	private sealed class Entry
	{
		public EntityId Id;
		public int Team;
		public float Resistance;
		public Vector3 Position;
		public float Value;
		public float Quiet;
		public ulong Active;
	}

	/// <summary>The most thresholds a field holds.</summary>
	public const int MaxThresholds = 64;

	private readonly List<Entry> _entries = new();
	private readonly Dictionary<EntityId, Entry> _byId = new();
	private readonly List<SuppressionThreshold> _thresholds = new();
	private readonly List<SuppressionEvent> _events = new();
	private float _recoveryDelay = 2f;
	private float _recoveryRate = 0.25f;

	/// <summary>Seconds without fire before the value starts to fall; 2 by default.</summary>
	public float RecoveryDelay
	{
		get => _recoveryDelay;
		set
		{
			if (!float.IsFinite(value) || value < 0f)
			{
				throw new ArgumentOutOfRangeException(nameof(value), "the recovery delay must be finite and >= 0");
			}
			_recoveryDelay = value;
		}
	}

	/// <summary>How much the value falls per second once it recovers; 0.25 by default (from 1 to 0 in four seconds).</summary>
	public float RecoveryRate
	{
		get => _recoveryRate;
		set
		{
			if (!float.IsFinite(value) || value < 0f)
			{
				throw new ArgumentOutOfRangeException(nameof(value), "the recovery rate must be finite and >= 0");
			}
			_recoveryRate = value;
		}
	}

	/// <summary>Fire from the entity's own team counts too. Off by default: only enemy fire suppresses.</summary>
	public bool CountsFriendlyFire { get; set; }

	/// <summary>
	/// The game's per-hit multiplier (cover), or null for 1. It may track or untrack entities: the report goes on
	/// over the entities tracked when it started, and an entity untracked meanwhile gets nothing.
	/// </summary>
	public ISuppressionHitModifier? HitModifier { get; set; }

	public int Count => _entries.Count;

	public IReadOnlyList<SuppressionThreshold> Thresholds => _thresholds;

	/// <summary>Threshold events since the last <see cref="ClearEvents"/>.</summary>
	public IReadOnlyList<SuppressionEvent> Events => _events;

	public void ClearEvents() => _events.Clear();

	/// <summary>
	/// Adds a threshold and returns its index. <paramref name="enter"/> must be in (0, 1] and
	/// <paramref name="exit"/> in [0, enter); names are unique. Entities already above it enter it with their next report.
	/// </summary>
	public int AddThreshold(string name, float enter, float exit)
	{
		if (string.IsNullOrEmpty(name))
		{
			throw new ArgumentException("a threshold needs a name", nameof(name));
		}
		if (!(enter > 0f && enter <= 1f))
		{
			throw new ArgumentOutOfRangeException(nameof(enter), "enter must be in (0, 1]");
		}
		if (!(exit >= 0f && exit < enter))
		{
			throw new ArgumentOutOfRangeException(nameof(exit), "exit must be in [0, enter)");
		}
		if (IndexOf(name) >= 0)
		{
			throw new ArgumentException($"a threshold named \"{name}\" exists", nameof(name));
		}
		if (_thresholds.Count >= MaxThresholds)
		{
			throw new InvalidOperationException($"a field holds at most {MaxThresholds} thresholds");
		}
		_thresholds.Add(new SuppressionThreshold(name, enter, exit));
		return _thresholds.Count - 1;
	}

	/// <summary>The index of the threshold named <paramref name="name"/>, or -1.</summary>
	public int IndexOf(string name)
	{
		for (int i = 0; i < _thresholds.Count; i++)
		{
			if (_thresholds[i].Name == name)
			{
				return i;
			}
		}
		return -1;
	}

	/// <summary>
	/// Starts tracking <paramref name="id"/> at 0 on <paramref name="team"/> (<see cref="NoTeam"/> for none) with a
	/// <paramref name="resistance"/> multiplier (1 takes every shot in full, 0 is immune: vehicles, buildings). False
	/// for an invalid or already tracked id, or a resistance that is negative or not finite.
	/// </summary>
	public bool Track(EntityId id, int team, float resistance)
	{
		if (!id.IsValid || _byId.ContainsKey(id) || !float.IsFinite(resistance) || resistance < 0f)
		{
			return false;
		}
		var entry = new Entry { Id = id, Team = team, Resistance = resistance };
		int at = _entries.BinarySearch(entry, ById);
		_entries.Insert(~at, entry);
		_byId[id] = entry;
		return true;
	}

	/// <summary>
	/// Stops tracking <paramref name="id"/> (it died or left): it leaves every threshold it is in (queued as events)
	/// and its value is forgotten. False when it was not tracked.
	/// </summary>
	public bool Untrack(EntityId id)
	{
		if (!_byId.Remove(id, out var entry))
		{
			return false;
		}
		_entries.Remove(entry);
		for (int t = 0; t < _thresholds.Count; t++)
		{
			if ((entry.Active & (1UL << t)) != 0)
			{
				_events.Add(new SuppressionEvent(id, t, false));
			}
		}
		return true;
	}

	public bool IsTracked(EntityId id) => _byId.ContainsKey(id);

	/// <summary>Changes the resistance of a tracked entity; false for an unknown one or a bad value.</summary>
	public bool SetResistance(EntityId id, float resistance)
	{
		if (!_byId.TryGetValue(id, out var entry) || !float.IsFinite(resistance) || resistance < 0f)
		{
			return false;
		}
		entry.Resistance = resistance;
		return true;
	}

	public float ResistanceOf(EntityId id) => _byId.TryGetValue(id, out var entry) ? entry.Resistance : 0f;

	/// <summary>Moves a tracked entity (simulation space); false for an unknown one.</summary>
	public bool SetPosition(EntityId id, Vector3 position)
	{
		if (!_byId.TryGetValue(id, out var entry))
		{
			return false;
		}
		entry.Position = position;
		return true;
	}

	/// <summary>The suppression of <paramref name="id"/>, 0 to 1; 0 for an untracked entity.</summary>
	public float ValueOf(EntityId id) => _byId.TryGetValue(id, out var entry) ? entry.Value : 0f;

	/// <summary>Whether <paramref name="id"/> is in the threshold at <paramref name="threshold"/>.</summary>
	public bool IsIn(EntityId id, int threshold) =>
		threshold >= 0 && threshold < _thresholds.Count && _byId.TryGetValue(id, out var entry)
		&& (entry.Active & (1UL << threshold)) != 0;

	/// <summary>
	/// Applies one report: the target and every entity within the radius of the impact that the team filter keeps
	/// gain <c>amount × resistance × multiplier</c> (capped at 1) and restart their recovery delay. Returns how many
	/// entities it suppressed.
	/// </summary>
	public int Apply(in FireReport report)
	{
		if (!(report.Amount > 0f))
		{
			return 0;
		}
		float r2 = report.Radius > 0f && float.IsFinite(report.Radius) ? report.Radius * report.Radius : -1f;
		int affected = 0;
		// The hit modifier is game code and may track or untrack entities: walk a snapshot then, and skip an entry it
		// removed.
		IReadOnlyList<Entry> entries = HitModifier == null ? _entries : _entries.ToArray();
		foreach (var entry in entries)
		{
			if (entry.Id == report.Source || !(entry.Resistance > 0f))
			{
				continue;
			}
			if (!CountsFriendlyFire && report.SourceTeam != NoTeam && entry.Team == report.SourceTeam)
			{
				continue;
			}
			bool reached = entry.Id == report.Target || Vector3.DistanceSquared(entry.Position, report.Impact) <= r2;
			if (!reached)
			{
				continue;
			}
			float multiplier = HitModifier?.Multiplier(entry.Id, report) ?? 1f;
			if (!_byId.TryGetValue(entry.Id, out var current) || !ReferenceEquals(current, entry))
			{
				continue;
			}
			if (!(multiplier > 0f) || !float.IsFinite(multiplier))
			{
				continue;
			}
			entry.Value = MathF.Min(1f, entry.Value + report.Amount * entry.Resistance * multiplier);
			entry.Quiet = 0f;
			affected++;
			for (int t = 0; t < _thresholds.Count; t++)
			{
				ulong bit = 1UL << t;
				if ((entry.Active & bit) == 0 && entry.Value >= _thresholds[t].Enter)
				{
					entry.Active |= bit;
					_events.Add(new SuppressionEvent(entry.Id, t, true));
				}
			}
		}
		return affected;
	}

	/// <summary>
	/// Advances every entity by <paramref name="dt"/> seconds: the time without fire grows, and once it passes
	/// <see cref="RecoveryDelay"/> the value falls by <see cref="RecoveryRate"/> per second of the time past it. An
	/// entity whose value falls to a threshold's exit leaves it.
	/// </summary>
	public void Step(float dt)
	{
		if (!(dt > 0f))
		{
			return;
		}
		foreach (var entry in _entries)
		{
			if (entry.Value <= 0f)
			{
				continue;
			}
			float before = entry.Quiet;
			entry.Quiet += dt;
			float recovering = MathF.Min(dt, entry.Quiet - MathF.Max(before, _recoveryDelay));
			if (recovering > 0f)
			{
				entry.Value = MathF.Max(0f, entry.Value - _recoveryRate * recovering);
			}
			for (int t = 0; t < _thresholds.Count; t++)
			{
				ulong bit = 1UL << t;
				if ((entry.Active & bit) != 0 && entry.Value <= _thresholds[t].Exit)
				{
					entry.Active &= ~bit;
					_events.Add(new SuppressionEvent(entry.Id, t, false));
				}
			}
		}
	}

	void ISuppressionSink.Report(in FireReport report) => Apply(report);

	private static readonly Comparer<Entry> ById = Comparer<Entry>.Create((a, b) => a.Id.Packed.CompareTo(b.Id.Packed));
}
