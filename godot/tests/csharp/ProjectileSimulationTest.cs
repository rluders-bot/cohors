namespace RTSFramework.Tests;

using System.Collections.Generic;
using System.Numerics;
using GdUnit4;
using RTSFramework.Combat;
using RTSFramework.Core;
using static GdUnit4.Assertions;

/// <summary>M6-03: projectile simulation (C-16): hit, miss, target death, timeout, shared targets, 2D/3D parity.</summary>
[TestSuite]
public class ProjectileSimulationTest
{
	private sealed class Targets : IProjectileTargetView
	{
		public readonly Dictionary<EntityId, Vector3> Live = new();

		public bool TryGetPosition(EntityId target, out Vector3 position) => Live.TryGetValue(target, out position);
	}

	private sealed class Sink : IProjectileDamageSink
	{
		public readonly List<(EntityId Target, int Amount, EntityId Source)> Calls = new();
		public readonly Dictionary<EntityId, int> Health = new();

		public int Apply(in DamageRequest request)
		{
			var (target, amount, source) = (request.Target, request.Amount, request.Attacker);
			AssertThat(request.Source).IsEqual(DamageSourceKind.Projectile);
			Calls.Add((target, amount, source));
			if (!Health.TryGetValue(target, out int hp)) return 0;
			int applied = System.Math.Min(hp, amount);
			Health[target] = hp - applied;
			return applied;
		}
	}

	private static readonly EntityId Attacker = new(1, 1);
	private static readonly EntityId Victim = new(2, 1);
	private static readonly ProjectileSpec Bolt = new(ProjectileMotion.Travelling, Speed: 10f, HitRadius: 0.5f, Lifetime: 5f, Damage: 7);

	private static (ProjectileSimulation Sim, Targets Targets, Sink Sink) Make(Vector3 targetAt)
	{
		var targets = new Targets();
		targets.Live[Victim] = targetAt;
		var sink = new Sink();
		sink.Health[Victim] = 100;
		return (new ProjectileSimulation(targets, sink), targets, sink);
	}

	[TestCase]
	public void TravellingProjectileDamagesOnlyOnHit()
	{
		var (sim, _, sink) = Make(new Vector3(10, 0, 0));
		sim.Spawn(Bolt, Vector3.Zero, Victim, Attacker);
		for (int i = 0; i < 9; i++) sim.Step(0.1f); // 9 units travelled, 1 left: inside the hit radius only next step
		AssertThat(sink.Calls.Count).IsEqual(0);
		AssertThat(sim.Count).IsEqual(1);
		sim.Step(0.1f);
		AssertThat(sim.Count).IsEqual(0);
		AssertThat(sink.Calls.Count).IsEqual(1);
		AssertThat(sink.Calls[0]).IsEqual((Victim, 7, Attacker));
		AssertThat(sim.Events.Count).IsEqual(1);
		AssertThat(sim.Events[0].Outcome).IsEqual(ProjectileOutcome.Hit);
		AssertThat(sim.Events[0].Applied).IsEqual(7);
	}

	[TestCase]
	public void TargetDyingInFlightCleansUpWithoutDamage()
	{
		var (sim, targets, sink) = Make(new Vector3(10, 0, 0));
		sim.Spawn(Bolt, Vector3.Zero, Victim, Attacker);
		sim.Step(0.1f);
		targets.Live.Remove(Victim);
		sim.Step(0.1f);
		AssertThat(sim.Count).IsEqual(0);
		AssertThat(sink.Calls.Count).IsEqual(0);
		AssertThat(sim.Events[0].Outcome).IsEqual(ProjectileOutcome.TargetLost);
		AssertThat(sim.Events[0].Applied).IsEqual(0);
	}

	[TestCase]
	public void TimeoutCleansUpAndReportsWithoutDamage()
	{
		var (sim, _, sink) = Make(new Vector3(1000, 0, 0));
		sim.Spawn(Bolt with { Lifetime = 0.5f }, Vector3.Zero, Victim, Attacker);
		for (int i = 0; i < 4; i++) sim.Step(0.1f);
		AssertThat(sim.Count).IsEqual(1);
		sim.Step(0.1f);
		AssertThat(sim.Count).IsEqual(0);
		AssertThat(sink.Calls.Count).IsEqual(0);
		AssertThat(sim.Events.Count).IsEqual(1);
		AssertThat(sim.Events[0].Outcome).IsEqual(ProjectileOutcome.Timeout);
	}

	[TestCase]
	public void MissWhenTargetMovesAwayFasterThanTheProjectile()
	{
		var (sim, targets, sink) = Make(new Vector3(5, 0, 0));
		sim.Spawn(Bolt with { Lifetime = 1f }, Vector3.Zero, Victim, Attacker);
		for (int i = 0; i < 10; i++)
		{
			targets.Live[Victim] += new Vector3(2f, 0, 0); // 20 u/s versus 10 u/s
			sim.Step(0.1f);
		}
		AssertThat(sink.Calls.Count).IsEqual(0);
		AssertThat(sim.Events[0].Outcome).IsEqual(ProjectileOutcome.Timeout);
	}

	[TestCase]
	public void FastProjectileDoesNotTunnelThroughTheTarget()
	{
		var (sim, _, sink) = Make(new Vector3(10, 0, 0));
		sim.Spawn(Bolt with { Speed = 1000f }, Vector3.Zero, Victim, Attacker);
		sim.Step(0.1f);
		AssertThat(sink.Calls.Count).IsEqual(1);
	}

	[TestCase]
	public void InstantProjectileResolvesOnItsFirstStep()
	{
		var (sim, _, sink) = Make(new Vector3(500, 0, 500));
		sim.Spawn(new ProjectileSpec(ProjectileMotion.Instant, 0f, 0f, 0f, 9), Vector3.Zero, Victim, Attacker);
		AssertThat(sink.Calls.Count).IsEqual(0); // spawning never applies damage
		sim.Step(0.033f);
		AssertThat(sink.Calls.Count).IsEqual(1);
		AssertThat(sink.Health[Victim]).IsEqual(91);
	}

	[TestCase]
	public void ArcingProjectilePeaksMidFlightAndHitsLikeAFlatOne()
	{
		var (sim, _, sink) = Make(new Vector3(10, 0, 0));
		sim.Spawn(new ProjectileSpec(ProjectileMotion.Arcing, 10f, 0.5f, 5f, 7, ArcHeight: 4f), Vector3.Zero, Victim, Attacker);
		for (int i = 0; i < 5; i++) sim.Step(0.1f); // 5 units: halfway
		AssertThat(sim.States[0].Position.Y).IsEqualApprox(4f, 0.05f);
		for (int i = 0; i < 4; i++) sim.Step(0.1f);
		AssertThat(sink.Calls.Count).IsEqual(0);
		sim.Step(0.1f);
		AssertThat(sink.Calls.Count).IsEqual(1);
		AssertThat(sim.Events[0].Position.Y).IsEqual(0f); // lands on the target
	}

	[TestCase]
	public void ManyProjectilesShareOneTargetReference()
	{
		var (sim, targets, sink) = Make(new Vector3(5, 0, 0));
		for (int i = 0; i < 3; i++) sim.Spawn(Bolt, Vector3.Zero, Victim, Attacker);
		sim.Step(0.1f);
		targets.Live[Victim] = new Vector3(5, 0, 3); // one move is seen by every projectile
		AssertThat(sim.States.Count).IsEqual(3);
		for (int i = 0; i < 10; i++) sim.Step(0.1f);
		AssertThat(sink.Calls.Count).IsEqual(3);
		AssertThat(sink.Health[Victim]).IsEqual(100 - 21);
		AssertThat(sim.Count).IsEqual(0);
	}

	private sealed class CancellingSink : IProjectileDamageSink
	{
		public ProjectileSimulation? Sim;
		public EntityId Cancel;
		public EntityId? Also;

		public int Apply(in DamageRequest request)
		{
			Sim!.Cancel(Cancel);
			if (Also is { } also) Sim.Cancel(also);
			return request.Amount;
		}
	}

	[TestCase]
	public void SinkCancellingDuringAHitDoesNotCorruptTheStep()
	{
		var targets = new Targets();
		targets.Live[Victim] = new Vector3(1, 0, 0);
		var sink = new CancellingSink();
		var sim = new ProjectileSimulation(targets, sink);
		sink.Sim = sim;
		var first = sim.Spawn(Bolt, Vector3.Zero, Victim, Attacker);
		var second = sim.Spawn(Bolt, new Vector3(0, 0, 50), Victim, Attacker);
		sink.Cancel = first;
		sim.Step(0.1f);
		AssertThat(sim.Events.Count).IsEqual(1);
		AssertThat(sim.Count).IsEqual(1);
		AssertThat(sim.States[0].Id == second).IsTrue();
	}

	[TestCase]
	public void SinkCancellingEarlierAndCurrentProjectilesStillAdvancesTheRest()
	{
		var targets = new Targets();
		targets.Live[Victim] = new Vector3(1, 0, 0);
		var sink = new CancellingSink();
		var sim = new ProjectileSimulation(targets, sink);
		sink.Sim = sim;
		var far = new Vector3(0, 0, 50);
		var a = sim.Spawn(Bolt, far, Victim, Attacker);
		var b = sim.Spawn(Bolt, Vector3.Zero, Victim, Attacker);
		var c = sim.Spawn(Bolt, far, Victim, Attacker);
		sink.Cancel = a;
		sink.Also = b;
		sim.Step(0.1f);
		AssertThat(sim.Count).IsEqual(1);
		AssertThat(sim.States[0].Id == c).IsTrue();
		AssertThat(sim.States[0].Position != sim.States[0].PreviousPosition).IsTrue();
	}

	[TestCase]
	public void CancelRemovesAProjectileSilently()
	{
		var (sim, _, sink) = Make(new Vector3(10, 0, 0));
		var id = sim.Spawn(Bolt, Vector3.Zero, Victim, Attacker);
		AssertThat(sim.Cancel(id)).IsTrue();
		AssertThat(sim.Cancel(id)).IsFalse();
		sim.Step(1f);
		AssertThat(sink.Calls.Count).IsEqual(0);
		AssertThat(sim.Events.Count).IsEqual(0);
	}

	[TestCase]
	public void TwoDAndThreeDWorldsResolveIdentically()
	{
		// 2D: everything at height 0. 3D: the same ground-plane scenario at different heights.
		var log2 = Run(heightOffset: 0f);
		var log3 = Run(heightOffset: 3.5f);
		AssertThat(log3.Count).IsEqual(log2.Count);
		for (int i = 0; i < log2.Count; i++)
		{
			AssertThat(log3[i].Outcome).IsEqual(log2[i].Outcome);
			AssertThat(log3[i].Applied).IsEqual(log2[i].Applied);
			AssertThat(log3[i].Position.X).IsEqual(log2[i].Position.X);
			AssertThat(log3[i].Position.Z).IsEqual(log2[i].Position.Z);
		}
		AssertThat(log2.Count).IsEqual(3);
	}

	private static List<ProjectileEvent> Run(float heightOffset)
	{
		var (sim, targets, _) = Make(new Vector3(8, heightOffset, 2));
		var other = new EntityId(3, 1);
		targets.Live[other] = new Vector3(-30, heightOffset, 0);
		sim.Spawn(Bolt, new Vector3(0, heightOffset, 0), Victim, Attacker);
		sim.Spawn(new ProjectileSpec(ProjectileMotion.Arcing, 6f, 0.5f, 1f, 3, ArcHeight: 2f), new Vector3(0, heightOffset, 0), other, Attacker);
		sim.Spawn(new ProjectileSpec(ProjectileMotion.Instant, 0, 0, 0, 1), new Vector3(0, heightOffset, 0), Victim, Attacker);
		var log = new List<ProjectileEvent>();
		for (int i = 0; i < 100 && sim.Count > 0; i++)
		{
			targets.Live[Victim] += new Vector3(0.02f, 0, 0);
			sim.Step(0.05f);
			log.AddRange(sim.Events);
			sim.ClearEvents();
		}
		return log;
	}
}
