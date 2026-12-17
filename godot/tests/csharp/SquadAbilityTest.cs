namespace RTSFramework.Tests;

using System.Collections.Generic;
using GdUnit4;
using RTSFramework.Combat;
using RTSFramework.Core;
using RTSFramework.Formation;
using RTSFramework.Gameplay;
using RTSFramework.Movement;
using static GdUnit4.Assertions;

/// <summary>M6-06: squads and abilities (C-19) over formation (C-11) and damage (C-16).</summary>
[TestSuite]
[RequireGodotRuntime]
public class SquadAbilityTest
{
	private static readonly EntityId A = new(1, 1);
	private static readonly EntityId B = new(2, 1);
	private static readonly EntityId C = new(3, 1);
	private static readonly EntityId Enemy = new(9, 1);
	private static readonly EntityId Friend = new(8, 1);

	private sealed class Sink : ISquadOrderSink
	{
		public readonly List<(EntityId, PlanePoint)> Moves = new();
		public readonly List<(EntityId, EntityId)> Attacks = new();
		public void Move(EntityId member, PlanePoint destination) => Moves.Add((member, destination));
		public void Attack(EntityId member, EntityId target) => Attacks.Add((member, target));
	}

	private sealed class Targets : ITargetSource
	{
		public readonly Dictionary<EntityId, TargetState> States = new();
		public bool TryGetTarget(EntityId id, out TargetState state) => States.TryGetValue(id, out state);
	}

	private static Squad Make(HashSet<EntityId>? dead = null)
	{
		var squad = new Squad(1, id => dead == null || !dead.Contains(id));
		squad.Add(A);
		squad.Add(B);
		squad.Add(C);
		return squad;
	}

	[TestCase]
	public void AddIsUniqueAndFirstMemberLeads()
	{
		var squad = Make();
		AssertThat(squad.Add(A)).IsFalse();
		AssertThat(squad.Members.Count).IsEqual(3);
		AssertThat(squad.Leader == A).IsTrue();
		AssertThat(squad.AddedEvents.Count).IsEqual(3);
	}

	[TestCase]
	public void AttackOrderReachesEveryLiveMemberOnce()
	{
		var dead = new HashSet<EntityId> { C };
		var squad = Make(dead);
		var sink = new Sink();
		AssertThat(squad.IssueAttack(sink, Enemy)).IsEqual(2);
		AssertThat(sink.Attacks.Count).IsEqual(2);
		AssertThat(sink.Attacks[0].Item1 == A && sink.Attacks[1].Item1 == B).IsTrue();
		AssertThat(squad.OrderEvents[0].Recipients).IsEqual(2);
	}

	[TestCase]
	public void MoveOrderUsesFormationSlotsAndFallsBackToAnchor()
	{
		var squad = Make();
		var sink = new Sink();
		var slots = new[] { new PlanePoint(0, 0), new PlanePoint(10, 0) };
		var anchor = new PlanePoint(5, 5);
		squad.IssueMove(sink, anchor, slots, id => id == A ? new PlanePoint(0, 1) : id == B ? new PlanePoint(10, 1) : new PlanePoint(50, 50));
		AssertThat(sink.Moves.Count).IsEqual(3);
		AssertThat(sink.Moves[0].Item2).IsEqual(new PlanePoint(0, 0));
		AssertThat(sink.Moves[1].Item2).IsEqual(new PlanePoint(10, 0));
		AssertThat(sink.Moves[2].Item2).IsEqual(anchor);
	}

	[TestCase]
	public void RemovedMemberGetsNoFurtherOrders()
	{
		var squad = Make();
		AssertThat(squad.Remove(B)).IsTrue();
		AssertThat(squad.Remove(B)).IsFalse();
		var sink = new Sink();
		squad.IssueAttack(sink, Enemy);
		AssertThat(sink.Attacks.Count).IsEqual(2);
		foreach (var (member, _) in sink.Attacks)
		{
			AssertThat(member == B).IsFalse();
		}
	}

	[TestCase]
	public void LeaderDeathElectsNextOrReportsNone()
	{
		var squad = Make();
		squad.NotifyDestroyed(A);
		AssertThat(squad.Leader == B).IsTrue();
		squad.Remove(B);
		squad.Remove(C);
		AssertThat(squad.Leader.IsValid).IsFalse();
		AssertThat(squad.LeaderEvents[^1].Leader.IsValid).IsFalse();
	}

	private static (Ability Ability, DamageSystem Damage, Targets Targets) MakeAbility(float cooldown = 2f, float range = 10f,
		AbilityTargetRule rule = AbilityTargetRule.Hostile)
	{
		var def = new AbilityDefinition { Id = "bolt", CooldownSeconds = cooldown, Range = range, TargetRule = rule, Amount = 3 };
		var damage = new DamageSystem();
		damage.Register(Enemy, 10);
		damage.Register(Friend, 10);
		var targets = new Targets();
		targets.States[Enemy] = new TargetState(new Vec2(3, 4), 0, 1, true);
		targets.States[Friend] = new TargetState(new Vec2(1, 1), 0, 0, true);
		return (new Ability(def, new DamageBoltEffect()), damage, targets);
	}

	private static AttackerState Caster => new(new Vec2(0, 0), 0f, 0);

	[TestCase]
	public void AbilityFiresOncePerCooldownAndAppliesDamage()
	{
		var (ability, damage, targets) = MakeAbility();
		AssertThat(ability.TryUse(A, Caster, Enemy, targets, damage)).IsEqual(AbilityFailure.None);
		AssertThat(ability.TryUse(A, Caster, Enemy, targets, damage)).IsEqual(AbilityFailure.OnCooldown);
		damage.TryGetModel(Enemy, out var model);
		AssertThat(model.CurrentHealth).IsEqual(7);
		AssertThat(damage.AppliedEvents.Count).IsEqual(1);
		ability.Tick(1f);
		AssertThat(ability.TryUse(A, Caster, Enemy, targets, damage)).IsEqual(AbilityFailure.OnCooldown);
		ability.Tick(1f);
		AssertThat(ability.TryUse(A, Caster, Enemy, targets, damage)).IsEqual(AbilityFailure.None);
		AssertThat(model.CurrentHealth).IsEqual(4);
		AssertThat(ability.UsedEvents.Count).IsEqual(2);
	}

	[TestCase]
	public void InvalidTargetsAreRefusedWithoutCooldownOrEffect()
	{
		var (ability, damage, targets) = MakeAbility();
		AssertThat(ability.TryUse(A, Caster, Friend, targets, damage)).IsEqual(AbilityFailure.InvalidTarget);
		AssertThat(ability.TryUse(A, Caster, new EntityId(77, 1), targets, damage)).IsEqual(AbilityFailure.TargetMissing);
		targets.States[Enemy] = new TargetState(new Vec2(3, 4), 0, 1, false);
		AssertThat(ability.TryUse(A, Caster, Enemy, targets, damage)).IsEqual(AbilityFailure.TargetDead);
		targets.States[Enemy] = new TargetState(new Vec2(30, 40), 0, 1, true);
		AssertThat(ability.TryUse(A, Caster, Enemy, targets, damage)).IsEqual(AbilityFailure.OutOfRange);
		AssertThat(ability.CooldownRemaining).IsEqual(0f);
		AssertThat(damage.AppliedEvents.Count).IsEqual(0);
		AssertThat(ability.FailedEvents[0].Reason).IsEqual("invalid_target");
	}

	[TestCase]
	public void RangeBoundaryIsInclusive()
	{
		var (ability, damage, targets) = MakeAbility(range: 5f);
		AssertThat(ability.TryUse(A, Caster, Enemy, targets, damage)).IsEqual(AbilityFailure.None);
	}
}
