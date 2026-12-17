using System;
using System.Collections.Generic;
using RTSFramework.Core;
using RTSFramework.Navigation.Grid;

namespace RTSFramework.Vision;

/// <summary>
/// The C# interim <see cref="IVisionBackend"/> (M5-01): per-viewer Bresenham line of sight over a
/// bitmap of blockers. No Godot types, so the C++ port (M5-02) can mirror it. See the interface for
/// the rules.
/// </summary>
public sealed class GridVisionBackend : IVisionBackend
{
	private const byte Visible = 1;
	private const byte Explored = 2;

	/// <summary>Tolerance that makes the cone edge inclusive despite rounding.</summary>
	private const double ConeEpsilon = 1e-9;

	private int _width;
	private int _height;
	private float _cellSize;
	private float _originX;
	private float _originY;
	private int _teamCount;
	private byte[] _blockers = Array.Empty<byte>();
	private long[] _seenChunkRevisions = Array.Empty<long>();
	private byte[][] _state = Array.Empty<byte[]>();
	private byte[][] _next = Array.Empty<byte[]>();
	private readonly Dictionary<ulong, VisionViewer> _viewers = new();
	private readonly Dictionary<ulong, VisionTarget> _targets = new();
	private HashSet<ulong>[] _visibleTargets = Array.Empty<HashSet<ulong>>();
	private bool _dirty = true;
	private bool _configured;

	public int WidthCells => _width;
	public int HeightCells => _height;
	public int TeamCount => _teamCount;

	public void Configure(NavigationWorld world, int teamCount)
	{
		ArgumentNullException.ThrowIfNull(world);
		if (teamCount < 1 || teamCount > ushort.MaxValue)
		{
			throw new ArgumentOutOfRangeException(nameof(teamCount), "the backend needs between 1 and 65535 teams");
		}
		_width = world.WidthCells;
		_height = world.HeightCells;
		_cellSize = world.CellSize;
		_originX = world.OriginX;
		_originY = world.OriginY;
		_teamCount = teamCount;
		_blockers = new byte[_width * _height];
		_seenChunkRevisions = new long[world.ChunksX * world.ChunksY];
		Array.Fill(_seenChunkRevisions, -1L);
		_state = new byte[teamCount][];
		_next = new byte[teamCount][];
		_visibleTargets = new HashSet<ulong>[teamCount];
		for (var t = 0; t < teamCount; t++)
		{
			_state[t] = new byte[_width * _height];
			_next[t] = new byte[_width * _height];
			_visibleTargets[t] = new HashSet<ulong>();
		}
		_viewers.Clear();
		_targets.Clear();
		_configured = true;
		_dirty = true;
		SyncBlockers(world);
	}

	public void SyncBlockers(NavigationWorld world)
	{
		RequireConfigured();
		if (world.WidthCells != _width || world.HeightCells != _height)
		{
			throw new ArgumentException("the world's size differs from the configured grid", nameof(world));
		}
		var chunkSize = world.ChunkSize;
		for (var cy = 0; cy < world.ChunksY; cy++)
		{
			for (var cx = 0; cx < world.ChunksX; cx++)
			{
				var revision = world.ChunkRevision(new ChunkCoord(cx, cy));
				var slot = cy * world.ChunksX + cx;
				if (revision == _seenChunkRevisions[slot])
				{
					continue;
				}
				_seenChunkRevisions[slot] = revision;
				var x1 = Math.Min(_width, (cx + 1) * chunkSize);
				var y1 = Math.Min(_height, (cy + 1) * chunkSize);
				for (var y = cy * chunkSize; y < y1; y++)
				{
					for (var x = cx * chunkSize; x < x1; x++)
					{
						var blocked = world.GetCell(new CellCoord(x, y)).Blocked ? (byte)1 : (byte)0;
						if (_blockers[y * _width + x] != blocked)
						{
							_blockers[y * _width + x] = blocked;
							_dirty = true;
						}
					}
				}
			}
		}
	}

	public int UpdateViewers(ReadOnlySpan<VisionViewer> viewers)
	{
		RequireConfigured();
		var accepted = 0;
		foreach (var v in viewers)
		{
			if (!v.Id.IsValid || v.Team >= _teamCount || !float.IsFinite(v.X) || !float.IsFinite(v.Y)
				|| !float.IsFinite(v.Radius) || v.Radius < 0f || !float.IsFinite(v.FacingX) || !float.IsFinite(v.FacingY)
				|| !float.IsFinite(v.ConeAngle))
			{
				continue;
			}
			_viewers[v.Id.Packed] = v;
			accepted++;
		}
		if (accepted > 0)
		{
			_dirty = true;
		}
		return accepted;
	}

	public bool RemoveViewer(EntityId id)
	{
		var removed = _viewers.Remove(id.Packed);
		_dirty |= removed;
		return removed;
	}

	public int UpdateTargets(ReadOnlySpan<VisionTarget> targets)
	{
		RequireConfigured();
		var accepted = 0;
		foreach (var t in targets)
		{
			if (!t.Id.IsValid || !float.IsFinite(t.X) || !float.IsFinite(t.Y))
			{
				continue;
			}
			_targets[t.Id.Packed] = t;
			accepted++;
		}
		if (accepted > 0)
		{
			_dirty = true;
		}
		return accepted;
	}

	public bool RemoveTarget(EntityId id)
	{
		var removed = _targets.Remove(id.Packed);
		_dirty |= removed;
		return removed;
	}

	public VisionBatch Compute(ulong tick)
	{
		RequireConfigured();
		var visionChanged = new List<VisionChanged>();
		var revealed = new List<EntityRevealed>();
		var hidden = new List<EntityHidden>();
		if (_dirty)
		{
			_dirty = false;
			for (var t = 0; t < _teamCount; t++)
			{
				Array.Clear(_next[t]);
			}
			foreach (var viewer in _viewers.Values)
			{
				Mark(viewer, _next[viewer.Team]);
			}
			var cellsRevealed = new List<int>();
			var cellsHidden = new List<int>();
			for (var t = 0; t < _teamCount; t++)
			{
				DiffTeam((ushort)t, cellsRevealed, cellsHidden, out var explored);
				if (cellsRevealed.Count > 0 || cellsHidden.Count > 0)
				{
					visionChanged.Add(new VisionChanged(tick, (ushort)t, cellsRevealed.ToArray(), cellsHidden.ToArray(), explored));
				}
				DiffTargets((ushort)t, tick, revealed, hidden);
			}
		}
		return new VisionBatch(tick, visionChanged, revealed, hidden);
	}

	public bool IsVisible(ushort team, CellCoord cell) =>
		team < _teamCount && InBounds(cell.X, cell.Y) && (_state[team][cell.Y * _width + cell.X] & Visible) != 0;

	public bool IsExplored(ushort team, CellCoord cell) =>
		team < _teamCount && InBounds(cell.X, cell.Y) && (_state[team][cell.Y * _width + cell.X] & Explored) != 0;

	public bool IsEntityVisible(ushort team, EntityId id) => team < _teamCount && _visibleTargets[team].Contains(id.Packed);

	// --- Internals -----------------------------------------------------------------------------

	private void RequireConfigured()
	{
		if (!_configured)
		{
			throw new InvalidOperationException("Configure the backend before using it");
		}
	}

	private bool InBounds(int x, int y) => x >= 0 && y >= 0 && x < _width && y < _height;

	private (int X, int Y) CellOf(float x, float y) =>
		((int)MathF.Floor((x - _originX) / _cellSize), (int)MathF.Floor((y - _originY) / _cellSize));

	/// <summary>Marks every cell the viewer sees in <paramref name="grid"/>.</summary>
	private void Mark(in VisionViewer viewer, byte[] grid)
	{
		var (vx, vy) = CellOf(viewer.X, viewer.Y);
		if (!InBounds(vx, vy))
		{
			return;
		}
		var radiusCells = (double)viewer.Radius / _cellSize;
		var limit = radiusCells * radiusCells;
		var reach = (int)Math.Floor(radiusCells);
		var useCone = viewer.ConeAngle > 0f && viewer.ConeAngle < 2 * MathF.PI
			&& (viewer.FacingX != 0f || viewer.FacingY != 0f);
		double fx = 0, fy = 0, cosHalf = 0;
		if (useCone)
		{
			var length = Math.Sqrt((double)viewer.FacingX * viewer.FacingX + (double)viewer.FacingY * viewer.FacingY);
			fx = viewer.FacingX / length;
			fy = viewer.FacingY / length;
			cosHalf = Math.Cos(viewer.ConeAngle / 2.0);
		}
		grid[vy * _width + vx] = Visible;
		var x0 = Math.Max(0, vx - reach);
		var x1 = Math.Min(_width - 1, vx + reach);
		var y0 = Math.Max(0, vy - reach);
		var y1 = Math.Min(_height - 1, vy + reach);
		for (var y = y0; y <= y1; y++)
		{
			for (var x = x0; x <= x1; x++)
			{
				int dx = x - vx, dy = y - vy;
				if ((dx == 0 && dy == 0) || (double)(dx * dx + dy * dy) > limit)
				{
					continue;
				}
				if (useCone && dx * fx + dy * fy < Math.Sqrt(dx * dx + dy * dy) * cosHalf - ConeEpsilon)
				{
					continue;
				}
				if (HasLineOfSight(vx, vy, x, y))
				{
					grid[y * _width + x] = Visible;
				}
			}
		}
	}

	private bool HasLineOfSight(int x0, int y0, int x1, int y1)
	{
		int dx = Math.Abs(x1 - x0), sx = x0 < x1 ? 1 : -1;
		int dy = -Math.Abs(y1 - y0), sy = y0 < y1 ? 1 : -1;
		var err = dx + dy;
		int x = x0, y = y0;
		while (true)
		{
			var e2 = 2 * err;
			var px = x;
			var py = y;
			if (e2 >= dy)
			{
				err += dy;
				x += sx;
			}
			if (e2 <= dx)
			{
				err += dx;
				y += sy;
			}
			// No corner cutting (matches pathfinding): a diagonal step is blocked when both
			// orthogonal neighbours are blockers.
			if (x != px && y != py
				&& _blockers[py * _width + x] != 0 && _blockers[y * _width + px] != 0)
			{
				return false;
			}
			if (x == x1 && y == y1)
			{
				return true;
			}
			if (_blockers[y * _width + x] != 0)
			{
				return false;
			}
		}
	}

	/// <summary>Commits <c>_next[team]</c> into the team's state and lists the cells that changed.</summary>
	private void DiffTeam(ushort team, List<int> revealed, List<int> hidden, out int newlyExplored)
	{
		revealed.Clear();
		hidden.Clear();
		newlyExplored = 0;
		var state = _state[team];
		var next = _next[team];
		for (var i = 0; i < state.Length; i++)
		{
			var wasVisible = (state[i] & Visible) != 0;
			var isVisible = next[i] != 0;
			if (wasVisible == isVisible)
			{
				continue;
			}
			if (isVisible)
			{
				revealed.Add(i);
				if ((state[i] & Explored) == 0)
				{
					newlyExplored++;
				}
				state[i] = Visible | Explored;
			}
			else
			{
				hidden.Add(i);
				state[i] = Explored;
			}
		}
	}

	private void DiffTargets(ushort team, ulong tick, List<EntityRevealed> revealed, List<EntityHidden> hidden)
	{
		var seen = _visibleTargets[team];
		var gained = new List<ulong>();
		var lost = new List<ulong>();
		foreach (var (key, target) in _targets)
		{
			var (x, y) = CellOf(target.X, target.Y);
			var visible = InBounds(x, y) && (_state[team][y * _width + x] & Visible) != 0;
			if (visible && !seen.Contains(key))
			{
				gained.Add(key);
			}
			else if (!visible && seen.Contains(key))
			{
				lost.Add(key);
			}
		}
		foreach (var key in seen)
		{
			if (!_targets.ContainsKey(key))
			{
				lost.Add(key);
			}
		}
		if (gained.Count > 0)
		{
			gained.Sort();
			foreach (var key in gained)
			{
				seen.Add(key);
			}
			revealed.Add(new EntityRevealed(tick, team, gained.ConvertAll(EntityId.FromPacked).ToArray()));
		}
		if (lost.Count > 0)
		{
			lost.Sort();
			foreach (var key in lost)
			{
				seen.Remove(key);
			}
			hidden.Add(new EntityHidden(tick, team, lost.ConvertAll(EntityId.FromPacked).ToArray()));
		}
	}
}
