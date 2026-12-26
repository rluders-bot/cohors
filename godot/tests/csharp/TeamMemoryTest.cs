namespace Cohors.Tests;

using System;
using System.Collections.Generic;
using System.Linq;
using GdUnit4;
using Cohors.Core;
using Cohors.Navigation.Grid;
using Cohors.Vision;
using static GdUnit4.Assertions;

/// <summary>#454: per-team memory of seen enemies and the danger map, fed by the real grid vision backend.</summary>
[TestSuite]
public class TeamMemoryTest
{
	private const ushort Blue = 0;
	private const ushort Red = 1;

	private static EntityId Id(uint i) => new(i, 1);

	/// <summary>A 32 × 32 world of 1-unit cells; Blue sees around (5, 5) with radius 4, Red around (26, 26) with radius 4.</summary>
	private sealed class Scene
	{
		public readonly NavigationWorld World = new(32, 32, 1f, 8);
		public readonly GridVisionBackend Vision = new();
		public readonly ITeamSight Sight;
		public readonly TeamMemory Memory;
		private readonly Dictionary<EntityId, MemoryObservation> _entities = new();

		public Scene(ulong expiry = 0, float fade = 0f, int interval = 1)
		{
			Vision.Configure(World, 2);
			Sight = new VisionBackendSight(Vision, World);
			Memory = new TeamMemory(2, new TeamMemoryOptions(8, 8, 4f, 0f, 0f, interval, expiry, fade));
			Vision.UpdateViewers(new[]
			{
				new VisionViewer(Id(1), Blue, 5.5f, 5.5f, 4f),
				new VisionViewer(Id(2), Red, 26.5f, 26.5f, 4f),
			});
		}

		public void Place(uint id, ushort team, float x, float y, int kind = 7, bool permanent = false)
		{
			_entities[Id(id)] = new MemoryObservation(Id(id), team, kind, x, y, permanent);
			Vision.UpdateTargets(new[] { new VisionTarget(Id(id), x, y) });
		}

		public void Remove(uint id)
		{
			_entities.Remove(Id(id));
			Vision.RemoveTarget(Id(id));
		}

		public void MoveViewer(uint id, ushort team, float x, float y) =>
			Vision.UpdateViewers(new[] { new VisionViewer(Id(id), team, x, y, 4f) });

		public bool Step(ulong tick)
		{
			Vision.Compute(tick);
			return Memory.Update(tick, Sight, _entities.Values.OrderBy(o => o.Id.Packed).ToArray());
		}
	}

	[TestCase]
	public void SeenEnemyIsRememberedWithPositionTickKindAndTeam()
	{
		var s = new Scene();
		s.Place(100, Red, 7.5f, 5.5f, kind: 3);
		s.Step(1);
		AssertThat(s.Memory.TryGetSighting(Blue, Id(100), out var seen)).IsTrue();
		AssertThat(seen.X).IsEqual(7.5f);
		AssertThat(seen.Y).IsEqual(5.5f);
		AssertThat(seen.Tick).IsEqual(1UL);
		AssertThat(seen.Kind).IsEqual(3);
		AssertThat((int)seen.Team).IsEqual((int)Red);
		// A team never remembers its own entities.
		AssertThat(s.Memory.SightingCount(Red)).IsEqual(0);
	}

	[TestCase]
	public void HiddenEnemyNeverAppears()
	{
		var s = new Scene();
		s.Place(100, Red, 16.5f, 16.5f); // in nobody's sight
		for (ulong tick = 1; tick <= 5; tick++)
		{
			s.Step(tick);
		}
		AssertThat(s.Memory.SightingCount(Blue)).IsEqual(0);
		AssertThat(s.Memory.TryGetSighting(Blue, Id(100), out _)).IsFalse();
	}

	[TestCase]
	public void EnemyMovedWhileHiddenKeepsItsLastSeenPlace()
	{
		var s = new Scene();
		s.Place(100, Red, 8.5f, 5.5f);
		s.Step(1);
		s.MoveViewer(1, Blue, 1.5f, 1.5f); // Blue pulls back: (8, 5) is out of its sight
		s.Place(100, Red, 12.5f, 5.5f);
		s.Step(2);
		s.Place(100, Red, 16.5f, 9.5f); // still hidden, further away
		s.Step(3);
		AssertThat(s.Memory.TryGetSighting(Blue, Id(100), out var seen)).IsTrue();
		AssertThat(seen.X).IsEqual(8.5f);
		AssertThat(seen.Y).IsEqual(5.5f);
		AssertThat(seen.Tick).IsEqual(1UL);
	}

	[TestCase]
	public void PlaceSeenEmptyForgetsTheSighting()
	{
		var s = new Scene();
		s.Place(100, Red, 8.5f, 5.5f);
		s.Step(1);
		s.MoveViewer(1, Blue, 1.5f, 28.5f); // Blue looks away
		s.Place(100, Red, 20.5f, 5.5f);
		s.Step(2);
		AssertThat(s.Memory.TryGetSighting(Blue, Id(100), out _)).IsTrue();
		s.MoveViewer(1, Blue, 8.5f, 8.5f); // looks at the old place again: it is empty
		s.Step(3);
		AssertThat(s.Memory.TryGetSighting(Blue, Id(100), out _)).IsFalse();
	}

	[TestCase]
	public void SeenAgainElsewhereMovesTheSighting()
	{
		var s = new Scene();
		s.Place(100, Red, 8.5f, 5.5f);
		s.Step(1);
		s.Place(100, Red, 5.5f, 8.5f);
		s.Step(2);
		AssertThat(s.Memory.TryGetSighting(Blue, Id(100), out var seen)).IsTrue();
		AssertThat(seen.X).IsEqual(5.5f);
		AssertThat(seen.Y).IsEqual(8.5f);
		AssertThat(seen.Tick).IsEqual(2UL);
	}

	[TestCase]
	public void SeenDyingForgetsTheSightingEvenWhereItWasLastSeenElsewhere()
	{
		var s = new Scene(interval: 10);
		s.Place(100, Red, 2.5f, 5.5f);
		s.Step(1);
		// Before the next memory update the enemy walks into Red's base and Blue scouts it there.
		s.MoveViewer(1, Blue, 22.5f, 25.5f);
		s.Place(100, Red, 25.5f, 25.5f);
		AssertThat(s.Step(2)).IsFalse(); // vision computed, memory not due
		AssertThat(s.Memory.TryGetSighting(Blue, Id(100), out var old)).IsTrue();
		AssertThat(old.X).IsEqual(2.5f);
		// Blue sees it die there, far from where it remembers it.
		AssertThat(s.Memory.ReportDeath(Id(100), 25.5f, 25.5f, s.Sight)).IsEqual(1);
		AssertThat(s.Memory.TryGetSighting(Blue, Id(100), out _)).IsFalse();
	}

	[TestCase]
	public void DeathNobodySawLeavesTheSighting()
	{
		var s = new Scene();
		s.Place(100, Red, 8.5f, 5.5f);
		s.Step(1);
		s.MoveViewer(1, Blue, 1.5f, 28.5f);
		s.Place(100, Red, 16.5f, 16.5f);
		s.Step(2);
		AssertThat(s.Memory.ReportDeath(Id(100), 16.5f, 16.5f, s.Sight)).IsEqual(0);
		s.Remove(100);
		s.Step(3);
		AssertThat(s.Memory.TryGetSighting(Blue, Id(100), out var seen)).IsTrue();
		AssertThat(seen.X).IsEqual(8.5f);
	}

	[TestCase]
	public void UnseenSightingExpiresButAPermanentOneStays()
	{
		var s = new Scene(expiry: 10);
		s.Place(100, Red, 8.5f, 5.5f);
		s.Place(101, Red, 5.5f, 8.5f, permanent: true); // a building
		s.Step(1);
		s.MoveViewer(1, Blue, 1.5f, 28.5f);
		s.Step(10);
		AssertThat(s.Memory.SightingCount(Blue)).IsEqual(2);
		s.Step(11); // 10 ticks unseen
		AssertThat(s.Memory.TryGetSighting(Blue, Id(100), out _)).IsFalse();
		AssertThat(s.Memory.TryGetSighting(Blue, Id(101), out var building)).IsTrue();
		AssertThat(building.Permanent).IsTrue();
		s.Step(1000);
		AssertThat(s.Memory.TryGetSighting(Blue, Id(101), out _)).IsTrue();
	}

	[TestCase]
	public void TwoTeamsKeepDifferentKnowledge()
	{
		var s = new Scene();
		s.Place(100, Red, 7.5f, 5.5f); // seen by Blue
		s.Place(200, Blue, 24.5f, 26.5f); // seen by Red
		s.Place(201, Blue, 16.5f, 16.5f); // seen by nobody
		s.Step(1);
		AssertThat(s.Memory.Sightings(Blue).Select(x => x.Id).ToArray()).ContainsExactly(Id(100));
		AssertThat(s.Memory.Sightings(Red).Select(x => x.Id).ToArray()).ContainsExactly(Id(200));
	}

	[TestCase]
	public void UpdatesRunOnlyAtTheInterval()
	{
		var s = new Scene(interval: 5);
		s.Place(100, Red, 7.5f, 5.5f);
		AssertThat(s.Step(1)).IsTrue();
		s.Place(101, Red, 5.5f, 7.5f);
		AssertThat(s.Step(3)).IsFalse();
		AssertThat(s.Memory.TryGetSighting(Blue, Id(101), out _)).IsFalse();
		AssertThat(s.Step(6)).IsTrue();
		AssertThat(s.Memory.TryGetSighting(Blue, Id(101), out _)).IsTrue();
		AssertThat(s.Memory.LastUpdateTick).IsEqual(6UL);
	}

	[TestCase]
	public void DangerFadesLinearlyPerTickToZero()
	{
		var s = new Scene(fade: 0.5f);
		s.Step(1);
		s.Memory.AddDanger(Blue, 10f, 10f, 4f);
		AssertThat(s.Memory.DangerAt(Blue, 10f, 10f)).IsEqual(4f);
		s.Step(3);
		AssertThat(s.Memory.DangerAt(Blue, 10f, 10f)).IsEqual(3f);
		s.Step(8);
		AssertThat(s.Memory.DangerAt(Blue, 10f, 10f)).IsEqual(0.5f);
		s.Step(20);
		AssertThat(s.Memory.DangerAt(Blue, 10f, 10f)).IsEqual(0f);
	}

	[TestCase]
	public void DangerFallsOffWithRadiusAndIsPerTeam()
	{
		var s = new Scene();
		// Cells of 4 units: the point (10, 10) is in cell (2, 2), centre (10, 10).
		var changed = s.Memory.AddDanger(Blue, 10f, 10f, 10f, 8f);
		AssertThat(changed).IsGreater(1);
		AssertThat(s.Memory.DangerAt(Blue, 10f, 10f)).IsEqual(10f);
		AssertThat(s.Memory.DangerAtCell(Blue, new CellCoord(3, 2))).IsEqual(5f); // 4 units away: half
		AssertThat(s.Memory.DangerAtCell(Blue, new CellCoord(4, 2))).IsEqual(0f); // at the radius: none
		AssertThat(s.Memory.DangerAt(Red, 10f, 10f)).IsEqual(0f);
		s.Memory.AddDanger(Blue, 10f, 10f, -100f);
		AssertThat(s.Memory.DangerAt(Blue, 10f, 10f)).IsEqual(0f);
		AssertThat(s.Memory.DangerAt(Blue, -5f, 10f)).IsEqual(0f);
	}

	[TestCase]
	public void SafestAndMostDangerousCellInAnArea()
	{
		var s = new Scene();
		s.Memory.AddDanger(Blue, 6f, 6f, 5f); // cell (1, 1)
		s.Memory.AddDanger(Blue, 14f, 6f, 9f); // cell (3, 1)
		// Area covering cells 0..3 in x and 0..1 in y (centres 2..14 and 2..6).
		AssertThat(s.Memory.ExtremeCell(Blue, 0f, 0f, 16f, 8f, safest: false)).IsEqual(new CellCoord(3, 1));
		// Every other cell is 0: the tie goes to the cells nearest the area's centre (8, 4): (1, 0), (2, 0), (2, 1); then row-major.
		AssertThat(s.Memory.ExtremeCell(Blue, 0f, 0f, 16f, 8f, safest: true)).IsEqual(new CellCoord(1, 0));
		AssertThat(s.Memory.ExtremeCell(Blue, 100f, 100f, 4f, 4f, safest: true)).IsNull();
	}

	[TestCase]
	public void DangerCostOverlayRoutesAPathAroundDanger()
	{
		var world = new NavigationWorld(16, 16, 1f, 8);
		var memory = new TeamMemory(1, new TeamMemoryOptions(16, 16, 1f));
		var finder = new GridPathfinder();
		var start = new CellCoord(0, 8);
		var goal = new CellCoord(15, 8);
		var plain = finder.Find(world, start, goal, GridSearchAlgorithm.AStar, DiagonalPolicy.NoCornerCutting, 100_000);
		AssertThat(plain.Cells.Any(c => c == new CellCoord(8, 8))).IsTrue();
		memory.AddDanger(0, 8.5f, 8.5f, 10f, 4f);
		var overlay = new DangerCostOverlay(memory, 0, world, 10_000f);
		var safe = finder.Find(world, start, goal, GridSearchAlgorithm.AStar, DiagonalPolicy.NoCornerCutting, 100_000, overlay);
		AssertThat(safe.Found).IsTrue();
		AssertThat(safe.Cells.Any(c => memory.DangerAtCell(0, c) > 0f)).IsFalse();
		// Without danger the overlay changes nothing.
		var none = finder.Find(world, start, goal, GridSearchAlgorithm.AStar, DiagonalPolicy.NoCornerCutting, 100_000,
			new DangerCostOverlay(new TeamMemory(1, new TeamMemoryOptions(16, 16, 1f)), 0, world, 100f));
		AssertThat(none.Cells.SequenceEqual(plain.Cells)).IsTrue();
		AssertThat(none.Cost).IsEqual(plain.Cost);
	}

	private sealed class ConstantOverlay(long extra) : IGridCostOverlay
	{
		public long ExtraCost(CellCoord cell) => extra;
	}

	[TestCase]
	public void AnOverlayCostIsClampedSoThePathCostCannotOverflow()
	{
		var world = new NavigationWorld(4, 1, 1f, 8);
		var finder = new GridPathfinder();
		var start = new CellCoord(0, 0);
		var goal = new CellCoord(3, 0);
		var huge = finder.Find(world, start, goal, GridSearchAlgorithm.AStar, DiagonalPolicy.NoCornerCutting, 1_000,
			new ConstantOverlay(long.MaxValue / 1000));
		var capped = finder.Find(world, start, goal, GridSearchAlgorithm.AStar, DiagonalPolicy.NoCornerCutting, 1_000,
			new ConstantOverlay(IGridCostOverlay.MaxExtraCost));
		AssertThat(huge.Found).IsTrue();
		AssertThat(huge.Cost > 0).IsTrue();
		AssertThat(huge.Cost).IsEqual(capped.Cost);
		var negative = finder.Find(world, start, goal, GridSearchAlgorithm.AStar, DiagonalPolicy.NoCornerCutting, 1_000,
			new ConstantOverlay(-500));
		var plain = finder.Find(world, start, goal, GridSearchAlgorithm.AStar, DiagonalPolicy.NoCornerCutting, 1_000);
		AssertThat(negative.Cost).IsEqual(plain.Cost);
	}

	[TestCase]
	public void SameInputsGiveTheSameMemory()
	{
		string Run()
		{
			var s = new Scene(expiry: 6, fade: 0.25f);
			for (ulong tick = 1; tick <= 40; tick++)
			{
				var x = 2.5f + (tick % 13);
				s.Place(100, Red, x, 5.5f);
				s.Place(101, Red, 5.5f, x);
				s.Place(200, Blue, 30f - (tick % 9), 26.5f);
				s.MoveViewer(1, Blue, 5.5f + (tick % 5), 5.5f);
				if (tick % 7 == 0)
				{
					s.Memory.AddDanger(Blue, x, 5.5f, 3f, 6f);
				}
				s.Step(tick);
			}
			var parts = new List<string>();
			for (ushort team = 0; team < 2; team++)
			{
				parts.AddRange(s.Memory.Sightings(team).Select(x => $"{team}:{x.Id.Packed}@{x.X},{x.Y},{x.Tick}"));
				parts.Add(string.Join(",", s.Memory.DangerCells(team).ToArray()));
			}
			return string.Join("|", parts);
		}
		AssertThat(Run()).IsEqual(Run());
	}

	[TestCase]
	public void RejectsBadOptions()
	{
		AssertThrown(() => new TeamMemory(0, new TeamMemoryOptions(4, 4, 1f))).IsInstanceOf<ArgumentOutOfRangeException>();
		AssertThrown(() => new TeamMemory(2, new TeamMemoryOptions(0, 4, 1f))).IsInstanceOf<ArgumentException>();
		AssertThrown(() => new TeamMemory(2, new TeamMemoryOptions(4, 4, 1f, UpdateInterval: 0))).IsInstanceOf<ArgumentException>();
		AssertThrown(() => new TeamMemory(2, new TeamMemoryOptions(4, 4, 1f, DangerFadePerTick: -1f))).IsInstanceOf<ArgumentException>();
	}
}
