namespace RTSFramework.Tests;

using System.Collections.Generic;
using System.Linq;
using GdUnit4;
using RTSFramework.Core;
using RTSFramework.Gameplay;
using static GdUnit4.Assertions;

/// <summary>M9-02: generic containment and garrison relationships, independent of squads and the SceneTree.</summary>
[TestSuite]
[RequireGodotRuntime]
public class ContainmentTest
{
	private static readonly EntityId Bunker = new(100, 1);
	private static readonly EntityId Truck = new(101, 1);
	private static readonly EntityId A = new(1, 1);
	private static readonly EntityId B = new(2, 1);
	private static readonly EntityId C = new(3, 1);

	private static ContainmentRegistry Make(int capacity = 2, HashSet<EntityId>? dead = null,
		ContainerDestroyedOutcome outcome = ContainerDestroyedOutcome.Eject, OccupantMode mode = OccupantMode.Active)
	{
		var registry = new ContainmentRegistry(id => id.IsValid && (dead == null || !dead.Contains(id)));
		registry.RegisterContainer(Bunker, new ContainmentRules { Capacity = capacity, OnContainerDestroyed = outcome, OccupantMode = mode });
		registry.RegisterContainer(Truck, new ContainmentRules { Capacity = 1 });
		return registry;
	}

	[TestCase]
	public void EnterRespectsCapacityAndKeepsJoinOrder()
	{
		var r = Make();
		AssertThat(r.Enter(Bunker, A)).IsEqual(ContainmentResult.Ok);
		AssertThat(r.Enter(Bunker, B)).IsEqual(ContainmentResult.Ok);
		AssertThat(r.Enter(Bunker, C)).IsEqual(ContainmentResult.CapacityExceeded);
		var snap = r.Snapshot(Bunker)!;
		AssertThat(snap.Occupants.SequenceEqual(new[] { A, B })).IsTrue();
		AssertThat(r.IsContained(C)).IsFalse();
		AssertThat(r.Events.Count).IsEqual(2);
	}

	[TestCase]
	public void SameTickBatchCannotExceedCapacity()
	{
		var r = Make();
		var results = r.EnterBatch(Bunker, new[] { A, B, C });
		AssertThat(results[0]).IsEqual(ContainmentResult.Ok);
		AssertThat(results[1]).IsEqual(ContainmentResult.Ok);
		AssertThat(results[2]).IsEqual(ContainmentResult.CapacityExceeded);
		AssertThat(r.Snapshot(Bunker)!.Occupants.Count).IsEqual(2);
	}

	[TestCase]
	public void AllOrNothingBatchChangesNothingOnFailure()
	{
		var r = Make();
		var results = r.EnterBatch(Bunker, new[] { A, B, C }, allOrNothing: true);
		AssertThat(results[0]).IsEqual(ContainmentResult.BatchAborted);
		AssertThat(results[2]).IsEqual(ContainmentResult.CapacityExceeded);
		AssertThat(r.Snapshot(Bunker)!.Occupants.Count).IsEqual(0);
		AssertThat(r.Events.Count).IsEqual(0);
	}

	[TestCase]
	public void BatchRejectsDuplicates()
	{
		var r = Make();
		var results = r.EnterBatch(Bunker, new[] { A, A });
		AssertThat(results[1]).IsEqual(ContainmentResult.DuplicateInBatch);
		AssertThat(r.Snapshot(Bunker)!.Occupants.Count).IsEqual(1);
	}

	[TestCase]
	public void EntityCannotOccupyTwoContainers()
	{
		var r = Make();
		r.Enter(Bunker, A);
		AssertThat(r.Enter(Truck, A)).IsEqual(ContainmentResult.AlreadyContained);
		AssertThat(r.Enter(Bunker, A)).IsEqual(ContainmentResult.AlreadyContained);
		AssertThat(r.ContainerOf(A) == Bunker).IsTrue();
	}

	[TestCase]
	public void AcceptancePolicyIsCheckedBeforeMutation()
	{
		var r = new ContainmentRegistry();
		r.RegisterContainer(Bunker, new ContainmentRules { Capacity = 5, Acceptance = (_, o) => o != B });
		AssertThat(r.Enter(Bunker, B)).IsEqual(ContainmentResult.Rejected);
		AssertThat(r.Enter(Bunker, A)).IsEqual(ContainmentResult.Ok);
		AssertThat(r.IsContained(B)).IsFalse();
	}

	[TestCase]
	public void StaleEntitiesCannotEnterOrStay()
	{
		var dead = new HashSet<EntityId>();
		var r = Make(3, dead);
		r.Enter(Bunker, A);
		dead.Add(B);
		AssertThat(r.Enter(Bunker, B)).IsEqual(ContainmentResult.StaleOccupant);
		dead.Add(A);
		AssertThat(r.Sweep()).IsEqual(1);
		AssertThat(r.Snapshot(Bunker)!.Occupants.Count).IsEqual(0);
		AssertThat(r.Events[^1].Kind).IsEqual(ContainmentEventKind.OccupantDestroyed);
		dead.Add(Truck);
		AssertThat(r.Enter(Truck, C)).IsEqual(ContainmentResult.StaleContainer);
	}

	[TestCase]
	public void SelfAndCyclicContainmentAreRejected()
	{
		var r = Make();
		AssertThat(r.Enter(Bunker, Bunker)).IsEqual(ContainmentResult.SelfContainment);
		AssertThat(r.Enter(Bunker, Truck)).IsEqual(ContainmentResult.Ok);
		AssertThat(r.Enter(Truck, Bunker)).IsEqual(ContainmentResult.WouldCreateCycle);
	}

	[TestCase]
	public void ExitIsExactlyOnce()
	{
		var r = Make();
		r.Enter(Bunker, A);
		AssertThat(r.Exit(A)).IsEqual(ContainmentResult.Ok);
		AssertThat(r.Exit(A)).IsEqual(ContainmentResult.NotContained);
		AssertThat(r.Events.Count(e => e.Kind == ContainmentEventKind.Exited)).IsEqual(1);
		AssertThat(r.Enter(Truck, A)).IsEqual(ContainmentResult.Ok);
	}

	[TestCase]
	public void TransferIsAtomic()
	{
		var r = Make();
		r.Enter(Bunker, A);
		r.Enter(Truck, B);
		AssertThat(r.Transfer(A, Truck)).IsEqual(ContainmentResult.CapacityExceeded);
		AssertThat(r.ContainerOf(A) == Bunker).IsTrue();
		AssertThat(r.Transfer(B, Bunker)).IsEqual(ContainmentResult.Ok);
		AssertThat(r.ContainerOf(B) == Bunker).IsTrue();
		var last = r.Events[^1];
		AssertThat(last.Kind).IsEqual(ContainmentEventKind.Transferred);
		AssertThat(last.Container == Truck && last.Other == Bunker).IsTrue();
		AssertThat(r.Transfer(B, Bunker)).IsEqual(ContainmentResult.AlreadyContained);
	}

	[TestCase]
	public void ContainerDestructionEjectsOccupantsOnce()
	{
		var r = Make();
		r.EnterBatch(Bunker, new[] { A, B });
		r.ClearEvents();
		AssertThat(r.NotifyDestroyed(Bunker)).IsTrue();
		AssertThat(r.NotifyDestroyed(Bunker)).IsFalse();
		AssertThat(r.Events.Select(e => e.Kind).SequenceEqual(new[]
		{
			ContainmentEventKind.ContainerDestroyed, ContainmentEventKind.Ejected, ContainmentEventKind.Ejected,
		})).IsTrue();
		AssertThat(r.Events[1].Occupant == A && r.Events[2].Occupant == B).IsTrue();
		AssertThat(r.IsContained(A)).IsFalse();
		AssertThat(r.Snapshot(Bunker) == null).IsTrue();
	}

	[TestCase]
	public void ContainerDestructionCanDestroyOccupantsIncludingNestedContainers()
	{
		var r = Make(2, null, ContainerDestroyedOutcome.Destroy);
		r.Enter(Bunker, Truck);
		r.Enter(Truck, A);
		r.ClearEvents();
		r.NotifyDestroyed(Bunker);
		AssertThat(r.Events.Count(e => e.Kind == ContainmentEventKind.OccupantLost)).IsEqual(1);
		AssertThat(r.IsContainer(Truck)).IsFalse();
		AssertThat(r.IsContained(A)).IsFalse();
		AssertThat(r.Events.Last().Kind).IsEqual(ContainmentEventKind.Ejected);
	}

	[TestCase]
	public void OccupantDestructionFreesCapacity()
	{
		var r = Make(1);
		r.Enter(Bunker, A);
		AssertThat(r.NotifyDestroyed(A)).IsTrue();
		AssertThat(r.NotifyDestroyed(A)).IsFalse();
		AssertThat(r.Enter(Bunker, B)).IsEqual(ContainmentResult.Ok);
	}

	[TestCase]
	public void SnapshotsAreImmutableAndSuspensionIsReported()
	{
		var r = Make(2, null, ContainerDestroyedOutcome.Eject, OccupantMode.Suspended);
		r.Enter(Bunker, A);
		var snap = r.Snapshot(Bunker)!;
		r.Enter(Bunker, B);
		AssertThat(snap.Occupants.Count).IsEqual(1);
		AssertThat(r.IsSuspended(A)).IsTrue();
		AssertThat(r.IsSuspended(C)).IsFalse();
		r.Exit(A);
		AssertThat(r.IsSuspended(A)).IsFalse();
	}

	[TestCase]
	public void EjectAllLeavesInJoinOrder()
	{
		var r = Make();
		r.EnterBatch(Bunker, new[] { B, A });
		r.ClearEvents();
		AssertThat(r.EjectAll(Bunker)).IsEqual(2);
		AssertThat(r.Events[0].Occupant == B && r.Events[1].Occupant == A).IsTrue();
		AssertThat(r.Events.All(e => e.Kind == ContainmentEventKind.Ejected)).IsTrue();
	}
}
