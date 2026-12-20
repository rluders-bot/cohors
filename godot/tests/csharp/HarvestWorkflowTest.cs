namespace RTSFramework.Tests;

using System.Collections.Generic;
using System.Linq;
using GdUnit4;
using RTSFramework.Core;
using RTSFramework.Economy;
using RTSFramework.Gameplay;
using static GdUnit4.Assertions;

/// <summary>M8-03: the harvesting workflow over the economy (C-17) with a test host and policy.</summary>
[TestSuite]
public class HarvestWorkflowTest
{
	private static readonly EntityId WorkerA = new(10, 1);
	private static readonly EntityId WorkerB = new(11, 1);
	private static readonly EntityId Mine1 = new(1, 1);
	private static readonly EntityId Mine2 = new(2, 1);
	private static readonly EntityId Base1 = new(20, 1);
	private static readonly EntityId Base2 = new(21, 1);

	private sealed class Host : IHarvestHost
	{
		public readonly HashSet<EntityId> Dead = new();
		public readonly HashSet<EntityId> Unreachable = new();
		public readonly Dictionary<EntityId, EntityId> At = new();
		public bool IsAlive(EntityId entity) => !Dead.Contains(entity);
		public bool MoveTo(EntityId collector, EntityId target)
		{
			if (Unreachable.Contains(target)) { return false; }
			At[collector] = target; // arrives instantly; the next Step sees it in range
			return true;
		}
		public bool InRange(EntityId collector, EntityId target, float range) => At.TryGetValue(collector, out var t) && t == target;
	}

	private sealed class Policy : IHarvestPolicy
	{
		public readonly List<EntityId> Nodes = new();
		public readonly Dictionary<EntityId, ResourceStock> Stocks = new();
		public ResourceEconomy Economy = null!;
		public int Cap = 10;
		public int Chunk = 4;
		public int MaxDeliveries = 1;

		public EntityId SelectNode(EntityId collector, string carriedType, ISet<EntityId> excluded) =>
			Nodes.FirstOrDefault(n => !excluded.Contains(n) && !Economy.IsDepleted(n) && Economy.HasNode(n));
		public int Capacity(EntityId collector) => Cap;
		public int CollectAmount(EntityId collector, EntityId node) => Chunk;
		public float InteractionRange(EntityId collector, EntityId target) => 1f;
		public EntityId SelectDropOff(EntityId collector, string type, ISet<EntityId> excluded) =>
			Stocks.Keys.FirstOrDefault(k => !excluded.Contains(k));
		public ResourceStock? StockOf(EntityId dropOff, string type) => Stocks.GetValueOrDefault(dropOff);
		public bool ShouldContinue(EntityId collector, int deliveries) => deliveries < MaxDeliveries;
	}

	private static (ResourceEconomy, Host, Policy) Make(int mine1 = 100, int mine2 = 100, int stockCap = ResourceStock.Unlimited)
	{
		var economy = new ResourceEconomy();
		economy.AddNode(Mine1, "gold", mine1);
		economy.AddNode(Mine2, "gold", mine2);
		var policy = new Policy { Economy = economy };
		policy.Nodes.Add(Mine1);
		policy.Nodes.Add(Mine2);
		policy.Stocks[Base1] = new ResourceStock(stockCap);
		return (economy, new Host(), policy);
	}

	private static void Run(HarvestWorkflow flow, int maxTicks = 200)
	{
		for (var i = 0; i < maxTicks && flow.Step(); i++) { }
	}

	[TestCase]
	public void CollectorGathersAndDeliversOneLoad()
	{
		var (economy, host, policy) = Make();
		var flow = new HarvestWorkflow(WorkerA, economy, host, policy);
		Run(flow);
		AssertThat(flow.Result).IsEqual(HarvestResult.Completed);
		AssertThat(policy.Stocks[Base1].Amount("gold")).IsEqual(10);
		AssertThat(economy.Remaining(Mine1)).IsEqual(90);
		AssertThat(flow.Carried).IsEqual(0);
	}

	[TestCase]
	public void RepeatsUntilThePolicyStops()
	{
		var (economy, host, policy) = Make();
		policy.MaxDeliveries = 3;
		var flow = new HarvestWorkflow(WorkerA, economy, host, policy);
		Run(flow);
		AssertThat(policy.Stocks[Base1].Amount("gold")).IsEqual(30);
		AssertThat(flow.Deliveries).IsEqual(3);
		AssertThat(flow.Events.Count(e => e.Kind == HarvestEventKind.Delivered)).IsEqual(3);
	}

	[TestCase]
	public void PartialLoadFromDepletedNodeIsDeliveredExactly()
	{
		var (economy, host, policy) = Make(mine1: 6, mine2: 0);
		policy.MaxDeliveries = 5;
		var flow = new HarvestWorkflow(WorkerA, economy, host, policy);
		Run(flow);
		AssertThat(flow.Result).IsEqual(HarvestResult.NoNodeAvailable);
		AssertThat(policy.Stocks[Base1].Amount("gold")).IsEqual(6);
		AssertThat(flow.Carried).IsEqual(0);
		AssertThat(economy.IsDepleted(Mine1)).IsTrue();
	}

	[TestCase]
	public void MovesOnToTheNextNodeWhenOneDepletes()
	{
		var (economy, host, policy) = Make(mine1: 3);
		var flow = new HarvestWorkflow(WorkerA, economy, host, policy);
		Run(flow);
		AssertThat(policy.Stocks[Base1].Amount("gold")).IsEqual(10);
		AssertThat(economy.Remaining(Mine1)).IsEqual(0);
		AssertThat(economy.Remaining(Mine2)).IsEqual(93);
	}

	[TestCase]
	public void TwoCollectorsNeverTakeMoreThanTheNodeHolds()
	{
		var (economy, host, policy) = Make(mine1: 12, mine2: 0);
		policy.MaxDeliveries = 5;
		var a = new HarvestWorkflow(WorkerA, economy, host, policy);
		var b = new HarvestWorkflow(WorkerB, economy, host, policy);
		for (var i = 0; i < 200 && (a.Step() | b.Step()); i++) { }
		AssertThat(policy.Stocks[Base1].Amount("gold")).IsEqual(12);
		AssertThat(a.Carried + b.Carried).IsEqual(0);
		AssertThat(economy.Remaining(Mine1)).IsEqual(0);
	}

	[TestCase]
	public void UnreachableNodeIsSkippedThenReportedWhenNoneRemain()
	{
		var (economy, host, policy) = Make();
		host.Unreachable.Add(Mine1);
		var flow = new HarvestWorkflow(WorkerA, economy, host, policy);
		Run(flow);
		AssertThat(policy.Stocks[Base1].Amount("gold")).IsEqual(10);
		AssertThat(economy.Remaining(Mine1)).IsEqual(100);

		host.Unreachable.Add(Mine2);
		var stuck = new HarvestWorkflow(WorkerB, economy, host, policy);
		Run(stuck);
		AssertThat(stuck.Result).IsEqual(HarvestResult.NodeUnreachable);
	}

	[TestCase]
	public void DestroyedNodeIsNotGathered()
	{
		var (economy, host, policy) = Make();
		host.Dead.Add(Mine1);
		var flow = new HarvestWorkflow(WorkerA, economy, host, policy);
		Run(flow);
		AssertThat(economy.Remaining(Mine1)).IsEqual(100);
		AssertThat(economy.Remaining(Mine2)).IsEqual(90);
	}

	[TestCase]
	public void InvalidDropOffIsConfigurableAndKeepsTheLoad()
	{
		var (economy, host, policy) = Make();
		policy.Stocks.Clear();
		var flow = new HarvestWorkflow(WorkerA, economy, host, policy);
		Run(flow);
		AssertThat(flow.Result).IsEqual(HarvestResult.NoDropOffAvailable);
		AssertThat(flow.Carried).IsEqual(10);
		AssertThat(economy.Remaining(Mine1)).IsEqual(90);
	}

	[TestCase]
	public void FullStockSendsTheRemainderToAnotherDropOff()
	{
		var (economy, host, policy) = Make();
		policy.Stocks[Base1] = new ResourceStock(4);
		policy.Stocks[Base2] = new ResourceStock();
		var flow = new HarvestWorkflow(WorkerA, economy, host, policy);
		Run(flow);
		AssertThat(policy.Stocks[Base1].Amount("gold")).IsEqual(4);
		AssertThat(policy.Stocks[Base2].Amount("gold")).IsEqual(6);
		AssertThat(economy.Remaining(Mine1)).IsEqual(90);
	}

	[TestCase]
	public void CancelKeepsTheLoadAndResumeDeliversItOnce()
	{
		var (economy, host, policy) = Make();
		var flow = new HarvestWorkflow(WorkerA, economy, host, policy);
		for (var i = 0; i < 6 && flow.Carried < 4; i++) { flow.Step(); }
		AssertThat(flow.Carried).IsEqual(4);
		flow.Cancel();
		AssertThat(flow.Result).IsEqual(HarvestResult.Cancelled);
		AssertThat(policy.Stocks[Base1].Amount("gold")).IsEqual(0);
		AssertThat(flow.Step()).IsFalse();

		flow.Resume();
		Run(flow);
		AssertThat(policy.Stocks[Base1].Amount("gold")).IsEqual(4);
		AssertThat(economy.Remaining(Mine1)).IsEqual(96);
		AssertThat(flow.Carried).IsEqual(0);
	}

	[TestCase]
	public void ReassignKeepsTheLoadWithoutDuplicatingIt()
	{
		var (economy, host, policy) = Make();
		var flow = new HarvestWorkflow(WorkerA, economy, host, policy);
		for (var i = 0; i < 6 && flow.Carried < 4; i++) { flow.Step(); }
		AssertThat(flow.Assign(Mine2)).IsTrue();
		Run(flow);
		AssertThat(policy.Stocks[Base1].Amount("gold")).IsEqual(10);
		var taken = (100 - economy.Remaining(Mine1)) + (100 - economy.Remaining(Mine2));
		AssertThat(taken).IsEqual(10);
	}

	[TestCase]
	public void AssignRejectsDepletedNodes()
	{
		var (economy, host, policy) = Make(mine2: 0);
		var flow = new HarvestWorkflow(WorkerA, economy, host, policy);
		AssertThat(flow.Assign(Mine2)).IsFalse();
	}

	[TestCase]
	public void DeadCollectorCancelsAndKeepsTheLoad()
	{
		var (economy, host, policy) = Make();
		var flow = new HarvestWorkflow(WorkerA, economy, host, policy);
		for (var i = 0; i < 6 && flow.Carried < 4; i++) { flow.Step(); }
		host.Dead.Add(WorkerA);
		flow.Step();
		AssertThat(flow.Result).IsEqual(HarvestResult.Cancelled);
		AssertThat(flow.TakeCarried(out var type)).IsEqual(4);
		AssertThat(type).IsEqual("gold");
		AssertThat(flow.Carried).IsEqual(0);
	}

	[TestCase]
	public void WorkflowEventsAreDeterministic()
	{
		string Trace()
		{
			var (economy, host, policy) = Make();
			policy.MaxDeliveries = 2;
			var flow = new HarvestWorkflow(WorkerA, economy, host, policy);
			Run(flow);
			return string.Join("|", flow.Events.Select(e => $"{e.Kind}:{e.Amount}:{e.Result}"));
		}
		AssertThat(Trace()).IsEqual(Trace());
	}
}
