namespace RTSFramework.Tests;

using System;
using System.Linq;
using GdUnit4;
using RTSFramework.Core;
using RTSFramework.Navigation.Grid;
using RTSFramework.Vision;
using static GdUnit4.Assertions;

/// <summary>M8-07: the opt-in height-aware 2.5D policy of the grid vision backend. Pure C#, no Godot types.</summary>
[TestSuite]
public class GridVisionHeightTest
{
	private static EntityId Id(uint i) => new(i, 1);
	private static CellCoord C(int x, int y) => new(x, y);

	private static (NavigationWorld World, GridVisionBackend Vision) Setup(bool heightAware = true, HeightAwareOptions? options = null)
	{
		var world = new NavigationWorld(24, 24, 1f, 8);
		var vision = new GridVisionBackend();
		vision.Configure(world, 2);
		if (heightAware)
		{
			vision.EnableHeightAware(options);
		}
		return (world, vision);
	}

	private static VisionViewer Viewer(uint id, int cx, int cy, float eye, float radius = 20f, ushort team = 0) =>
		new(Id(id), team, cx + 0.5f, cy + 0.5f, radius, EyeHeight: eye);

	private static void Raise(NavigationWorld world, GridVisionBackend vision, int x, int y, float elevation)
	{
		world.SetElevation(C(x, y), elevation);
		vision.SyncBlockers(world);
	}

	private static bool Sees(GridVisionBackend vision, VisionViewer viewer, int tx, int ty)
	{
		vision.UpdateViewers(new[] { viewer });
		vision.Compute(1);
		return vision.IsVisible(viewer.Team, C(tx, ty));
	}

	[TestCase]
	public void FlatPolicyIgnoresElevationAndHeights()
	{
		var (world, vision) = Setup(heightAware: false);
		Raise(world, vision, 8, 12, 50f);
		vision.SetOccluderTop(C(9, 12), 99f);
		AssertThat(vision.Policy).IsEqual(VisionPolicy.Flat);
		AssertThat(Sees(vision, Viewer(1, 2, 12, 1.6f), 14, 12)).IsTrue();
	}

	[TestCase]
	public void RidgeBlocksLowViewerButNotElevatedViewer()
	{
		var (world, vision) = Setup();
		for (var y = 0; y < 24; y++)
		{
			world.SetElevation(C(8, y), 5f);
		}
		vision.SyncBlockers(world);
		AssertThat(Sees(vision, Viewer(1, 2, 12, 1.6f), 14, 12)).IsFalse();
		AssertThat(Sees(vision, Viewer(1, 2, 12, 1.6f), 7, 12)).IsTrue();
		AssertThat(Sees(vision, Viewer(1, 2, 12, 1.6f), 8, 12)).IsTrue(); // the ridge's own cell is seen
		// Elevated viewer: standing on a 20-unit hill sees over the 5-unit ridge.
		var (world2, vision2) = Setup();
		for (var y = 0; y < 24; y++)
		{
			world2.SetElevation(C(8, y), 5f);
		}
		world2.SetElevation(C(2, 12), 20f);
		vision2.SyncBlockers(world2);
		AssertThat(Sees(vision2, Viewer(1, 2, 12, 1.6f), 14, 12)).IsTrue();
	}

	[TestCase]
	public void ElevatedTargetBehindLowGroundIsSeenAndDeepTargetIsNot()
	{
		var (world, vision) = Setup();
		world.SetElevation(C(8, 12), 3f); // low rise between
		world.SetElevation(C(14, 12), 6f); // target on a platform above the rise
		vision.SyncBlockers(world);
		AssertThat(Sees(vision, Viewer(1, 2, 12, 1.6f), 14, 12)).IsTrue();
		AssertThat(Sees(vision, Viewer(1, 2, 12, 1.6f), 12, 12)).IsFalse(); // ground-level cell behind the rise
	}

	[TestCase]
	public void StraightRampDoesNotOccludeItself()
	{
		var (world, vision) = Setup();
		for (var x = 0; x < 24; x++)
		{
			for (var y = 0; y < 24; y++)
			{
				world.SetElevation(C(x, y), x * 0.5f);
			}
		}
		vision.SyncBlockers(world);
		AssertThat(Sees(vision, Viewer(1, 2, 12, 1.6f), 20, 12)).IsTrue();
		AssertThat(vision.IsVisible(0, C(20, 12))).IsTrue();
	}

	[TestCase]
	public void ObstacleHeightDecidesAndRayExactlyAtTheTopPasses()
	{
		var wall = C(4, 12);
		// Blocked wall of top 2 between viewer (x=0) and target (x=8): the ray is at t=0.5 over the wall.
		var (world, v2) = Setup();
		world.SetBlocked(wall, true);
		v2.SetOccluderTop(wall, 2f);
		v2.SyncBlockers(world);
		AssertThat(Sees(v2, Viewer(1, 0, 12, 1f), 8, 12)).IsFalse(); // ray 0.5 < 2
		AssertThat(Sees(v2, Viewer(1, 0, 12, 4f), 8, 12)).IsTrue(); // ray exactly 2.0: inclusive, passes
		AssertThat(Sees(v2, Viewer(1, 0, 12, 3.999f), 8, 12)).IsFalse(); // just under
		AssertThat(Sees(v2, Viewer(1, 0, 12, 1f), 4, 12)).IsTrue(); // the wall itself is seen
	}

	[TestCase]
	public void BlockedCellWithoutHeightDataUsesFiniteDefaultNotInfiniteWall()
	{
		var (world, vision) = Setup(options: new HeightAwareOptions(DefaultBlockerHeight: 2f));
		world.SetBlocked(C(4, 12), true);
		vision.SyncBlockers(world);
		AssertThat(Sees(vision, Viewer(1, 0, 12, 0.5f), 8, 12)).IsFalse();
		AssertThat(Sees(vision, Viewer(1, 0, 12, 10f), 8, 12)).IsTrue();
	}

	[TestCase]
	public void SameCellOutOfBoundsAndCornerRules()
	{
		var (world, vision) = Setup();
		AssertThat(Sees(vision, Viewer(1, 5, 5, 0f), 5, 5)).IsTrue();
		vision.UpdateViewers(new[] { new VisionViewer(Id(2), 1, -40f, -40f, 10f, EyeHeight: 5f) });
		vision.Compute(2);
		AssertThat(vision.IsVisible(1, C(0, 0))).IsFalse();
		// Two touching low occluders on a diagonal: no leak through the shared corner; one alone lets it pass.
		world.SetBlocked(C(13, 12), true);
		world.SetBlocked(C(12, 13), true);
		vision.SyncBlockers(world);
		AssertThat(Sees(vision, Viewer(3, 12, 12, 0.5f), 13, 13)).IsFalse();
		AssertThat(Sees(vision, Viewer(3, 12, 12, 0.5f), 14, 14)).IsFalse();
		world.SetBlocked(C(12, 13), false);
		vision.SyncBlockers(world);
		AssertThat(Sees(vision, Viewer(3, 12, 12, 0.5f), 13, 13)).IsTrue();
	}

	[TestCase]
	public void StagedGeometryEditsApplyAtNextComputeAsOneBatch()
	{
		var (_, vision) = Setup();
		vision.UpdateTargets(new[] { new VisionTarget(Id(50), 12.5f, 12.5f) });
		vision.UpdateViewers(new[] { Viewer(1, 4, 12, 1.6f) });
		AssertThat(vision.Compute(1).EntityRevealed.Single().Entities).IsEqual(new[] { Id(50) });
		vision.SetOccluderTop(C(8, 12), 6f);
		AssertThat(vision.IsEntityVisible(0, Id(50))).IsTrue(); // not yet: staged
		var batch = vision.Compute(2);
		var change = batch.VisionChanged.Single();
		AssertThat(change.Team).IsEqual((ushort)0);
		AssertThat(change.HiddenCells).Contains(12 * 24 + 12);
		AssertThat(change.RevealedCells.Length).IsEqual(0);
		AssertThat(batch.EntityHidden.Single().Entities).IsEqual(new[] { Id(50) });
		vision.SetOccluderTop(C(8, 12), float.NaN); // cleared: visible again, explored kept
		var back = vision.Compute(3);
		AssertThat(back.EntityRevealed.Single().Entities).IsEqual(new[] { Id(50) });
		AssertThat(back.VisionChanged.Single().NewlyExploredCount).IsEqual(0);
	}

	[TestCase]
	public void ElevationChangeAfterSyncInvalidatesVisibility()
	{
		var (world, vision) = Setup();
		vision.UpdateViewers(new[] { Viewer(1, 2, 12, 1.6f) });
		vision.Compute(1);
		AssertThat(vision.IsVisible(0, C(14, 12))).IsTrue();
		Raise(world, vision, 8, 12, 9f);
		vision.Compute(2);
		AssertThat(vision.IsVisible(0, C(14, 12))).IsFalse();
	}

	[TestCase]
	public void ConeAndTeamsStillApplyAndResultIsDeterministic()
	{
		var (world, vision) = Setup();
		Raise(world, vision, 8, 12, 9f);
		vision.UpdateViewers(new[]
		{
			new VisionViewer(Id(1), 0, 2.5f, 12.5f, 20f, 1f, 0f, MathF.PI / 2f, 1.6f),
			Viewer(2, 2, 12, 1.6f, team: 1),
		});
		vision.Compute(1);
		AssertThat(vision.IsVisible(0, C(1, 12))).IsFalse(); // behind the cone
		AssertThat(vision.IsVisible(1, C(1, 12))).IsTrue(); // team 1 has no cone
		AssertThat(vision.IsVisible(0, C(14, 12))).IsFalse(); // ridge
		var again = new GridVisionBackend();
		again.Configure(world, 2);
		again.EnableHeightAware();
		again.UpdateViewers(new[]
		{
			Viewer(2, 2, 12, 1.6f, team: 1),
			new VisionViewer(Id(1), 0, 2.5f, 12.5f, 20f, 1f, 0f, MathF.PI / 2f, 1.6f),
		});
		again.Compute(1);
		for (var i = 0; i < 24 * 24; i++)
		{
			var cell = C(i % 24, i / 24);
			AssertThat(again.IsVisible(0, cell)).IsEqual(vision.IsVisible(0, cell));
			AssertThat(again.IsVisible(1, cell)).IsEqual(vision.IsVisible(1, cell));
		}
	}

	[TestCase]
	public void TraceRayExplainsTheBlockingCell()
	{
		var (world, vision) = Setup();
		Raise(world, vision, 8, 12, 5f);
		var trace = vision.TraceRay(C(2, 12), 1.6f, C(14, 12));
		AssertThat(trace.Visible).IsFalse();
		var blocker = trace.FirstBlocker;
		AssertThat(blocker.HasValue).IsTrue();
		AssertThat(blocker!.Value.Cell).IsEqual(C(8, 12));
		AssertThat(blocker.Value.OccluderTop).IsEqual(5d);
		AssertThat(blocker.Value.RayHeight < 5d).IsTrue();
		AssertThat(trace.Samples.Count).IsEqual(11);
		AssertThat(vision.TraceRay(C(2, 12), 12f, C(14, 12)).Visible).IsTrue();
		AssertThat(vision.TraceRay(C(-1, 0), 1f, C(3, 3)).InBounds).IsFalse();
	}

	[TestCase]
	public void OffAxisPlanarRampDoesNotOccludeItself()
	{
		var world = new NavigationWorld(5, 3, 1f, 8);
		var vision = new GridVisionBackend();
		vision.Configure(world, 2);
		vision.EnableHeightAware();
		for (var x = 0; x < 5; x++)
		{
			for (var y = 0; y < 3; y++)
			{
				world.SetElevation(C(x, y), 2f + 0.5f * x - y);
			}
		}
		vision.SyncBlockers(world);
		// Terrain along the segment (0,0)->(4,2) stays at height 2, the ray starts 1.6 above it.
		AssertThat(Sees(vision, Viewer(1, 0, 0, 1.6f, 5f), 4, 2)).IsTrue();
		AssertThat(vision.TraceRay(C(0, 0), 1.6f, C(4, 2)).FirstBlocker.HasValue).IsFalse();
	}

	[TestCase]
	public void FirstBlockerIgnoresOccluderTheCornerRuleLetsPass()
	{
		var (_, vision) = Setup();
		vision.SetOccluderTop(C(1, 0), 5f);
		var trace = vision.TraceRay(C(0, 0), 1.6f, C(1, 1));
		AssertThat(trace.Visible).IsTrue();
		AssertThat(trace.Samples.Any(s => s.Occludes)).IsTrue();
		AssertThat(trace.FirstBlocker.HasValue).IsFalse();
	}

	[TestCase]
	public void NonFiniteEyeHeightIsRejected()
	{
		var (_, vision) = Setup();
		AssertThat(vision.UpdateViewers(new[] { Viewer(1, 2, 12, float.NaN) })).IsEqual(0);
		AssertThat(vision.TraceRay(C(2, 12), float.NaN, C(14, 12)).InBounds).IsFalse();
	}
}
