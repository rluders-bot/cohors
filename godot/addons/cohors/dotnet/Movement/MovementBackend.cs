#pragma warning disable IDE1006 // Contract method names are snake_case so GDScript can call them.
using System;
using Godot;

namespace RTSFramework.Movement;

/// <summary>
/// The GDScript-facing movement backend (C-09, M3-01): one call computes the desired velocities of a
/// whole batch of agents from packed arrays, and one call integrates them. It only converts packed
/// data and loops over agents in index order; the formulas live in <see cref="SteeringPipeline"/>
/// and <see cref="MovementIntegrator"/>.
///
/// Packed layout (every per-agent array has one entry per agent, in the same order):
/// <list type="bullet">
/// <item><c>positions</c>, <c>velocities</c>, <c>targets</c>: Vector2 (2D) or Vector3 (3D; steering
/// uses x and z, the output y is 0 for velocities and kept from the input for positions).</item>
/// <item><c>modes</c>: one byte per agent, <see cref="TargetMode"/> (0 none, 1 seek, 2 arrive).</item>
/// <item><c>neighbor_offsets</c> (agents + 1 entries) and <c>neighbor_indices</c>: agent i's
/// neighbours are <c>neighbor_indices[offsets[i] .. offsets[i + 1]]</c>, indices into the same batch,
/// applied in that order. Both empty means no neighbours. An agent listed as its own neighbour is
/// ignored. The agent index is the separation tie-break key.</item>
/// <item><c>obstacles</c>: circles shared by the batch, three floats each: x, y (z in 3D), radius.</item>
/// </list>
/// An unprepared backend returns an empty array. Malformed input (mismatched sizes, a bad offset or
/// index) returns an empty array and pushes an error; nothing is partially computed.
///
/// The profile's <c>steering_backend</c> (M3-05) selects where the desired velocities are computed:
/// the C# <see cref="SteeringPipeline"/> (managed) or the C++ kernels (<see cref="NativeSteering"/>,
/// the same stages and order in one boundary call per batch). Integration always runs in C#.
/// </summary>
[GlobalClass]
public partial class MovementBackend : Node
{
	private SteeringNeighbor[] _neighborScratch = Array.Empty<SteeringNeighbor>();
	private NativeSteering? _native;

	/// <summary>The MovementProfile bound by <see cref="prepare"/>, or null.</summary>
	public Resource? Profile { get; private set; }

	/// <summary>The configuration read from <see cref="Profile"/> at <see cref="prepare"/>.</summary>
	public SteeringConfig Config { get; private set; } = SteeringConfig.Default;

	/// <summary>The steering implementation read from the profile's <c>steering_backend</c> at <see cref="prepare"/>.</summary>
	public SteeringImplementation Implementation { get; private set; } = SteeringImplementation.Auto;

	/// <summary>True when desired velocities run natively: the prepared native kernels are in use.</summary>
	public bool UsesNative => _native != null;

	public bool is_prepared() => Profile != null;

	/// <summary>"native" or "managed": what the next desired-velocity batch uses.</summary>
	public string get_steering_backend() => UsesNative ? "native" : "managed";

	/// <summary>
	/// Binds a MovementProfile and reads its values; call again after editing the profile. False (and
	/// unprepared) when the profile is null or invalid, or when it asks for the native backend and
	/// the cohors_native extension is not loaded.
	/// </summary>
	public bool prepare(Resource? profile)
	{
		Profile = null;
		_native = null;
		if (profile == null)
		{
			return false;
		}
		var config = ConfigFrom(profile);
		var implementation = ImplementationFrom(profile);
		if (config.Validate().Count > 0 || !Enum.IsDefined(implementation))
		{
			return false;
		}
		NativeSteering? native = null;
		if (implementation == SteeringImplementation.Native
			|| (implementation == SteeringImplementation.Auto && NativeSteering.Available))
		{
			native = NativeSteering.Create();
			if (native == null)
			{
				return Fail("steering_backend is Native but the cohors_native extension (CohorsSteering) is not loaded");
			}
			if (!native.Configure(config))
			{
				return Fail("the native steering kernels rejected the profile");
			}
		}
		Config = config;
		Implementation = implementation;
		_native = native;
		Profile = profile;
		return true;
	}

	/// <summary>The profile's <c>steering_backend</c>; Auto when the resource has no such property.</summary>
	public static SteeringImplementation ImplementationFrom(Resource profile)
	{
		var value = profile.Get("steering_backend");
		return value.VariantType == Variant.Type.Nil ? SteeringImplementation.Auto : (SteeringImplementation)value.AsInt32();
	}

	/// <summary>Reads a MovementProfile (or any Resource with the same properties) into plain data.</summary>
	public static SteeringConfig ConfigFrom(Resource profile) => new(
		MaxSpeed: (float)profile.Get("max_speed"),
		MaxAcceleration: (float)profile.Get("max_acceleration"),
		ArrivalRadius: (float)profile.Get("arrival_radius"),
		ArrivalTolerance: (float)profile.Get("arrival_tolerance"),
		WaypointTolerance: (float)profile.Get("waypoint_tolerance"),
		AgentRadius: (float)profile.Get("agent_radius"),
		SeparationRadius: (float)profile.Get("separation_radius"),
		SeparationWeight: (float)profile.Get("separation_weight"),
		AvoidanceLookahead: (float)profile.Get("avoidance_lookahead"),
		AvoidanceWeight: (float)profile.Get("avoidance_weight"));

	/// <summary>Desired velocities for a 2D batch; see the class summary for the layout.</summary>
	public Vector2[] compute_desired_velocities_2d(Vector2[] positions, Vector2[] velocities, Vector2[] targets,
		byte[] modes, int[] neighbor_offsets, int[] neighbor_indices, float[] obstacles)
	{
		if (_native != null && IsReady())
		{
			return _native.Compute2D(positions, velocities, targets, modes, neighbor_offsets, neighbor_indices, obstacles);
		}
		var n = positions.Length;
		if (!CheckBatch(n, velocities.Length, targets.Length, modes.Length, neighbor_offsets, neighbor_indices, obstacles))
		{
			return Array.Empty<Vector2>();
		}
		var pos = new Vec2[n];
		for (var i = 0; i < n; i++)
		{
			pos[i] = new Vec2(positions[i].X, positions[i].Y);
		}
		var output = new Vector2[n];
		var obstacleData = Obstacles(obstacles);
		for (var i = 0; i < n; i++)
		{
			var v = Desired(i, pos, new Vec2(velocities[i].X, velocities[i].Y), new Vec2(targets[i].X, targets[i].Y),
				modes[i], neighbor_offsets, neighbor_indices, obstacleData);
			output[i] = new Vector2(v.X, v.Y);
		}
		return output;
	}

	/// <summary>Desired velocities for a 3D batch on the (x, z) plane; output y is 0.</summary>
	public Vector3[] compute_desired_velocities_3d(Vector3[] positions, Vector3[] velocities, Vector3[] targets,
		byte[] modes, int[] neighbor_offsets, int[] neighbor_indices, float[] obstacles)
	{
		if (_native != null && IsReady())
		{
			return _native.Compute3D(positions, velocities, targets, modes, neighbor_offsets, neighbor_indices, obstacles);
		}
		var n = positions.Length;
		if (!CheckBatch(n, velocities.Length, targets.Length, modes.Length, neighbor_offsets, neighbor_indices, obstacles))
		{
			return Array.Empty<Vector3>();
		}
		var pos = new Vec2[n];
		for (var i = 0; i < n; i++)
		{
			pos[i] = new Vec2(positions[i].X, positions[i].Z);
		}
		var output = new Vector3[n];
		var obstacleData = Obstacles(obstacles);
		for (var i = 0; i < n; i++)
		{
			var v = Desired(i, pos, new Vec2(velocities[i].X, velocities[i].Z), new Vec2(targets[i].X, targets[i].Z),
				modes[i], neighbor_offsets, neighbor_indices, obstacleData);
			output[i] = new Vector3(v.X, 0f, v.Y);
		}
		return output;
	}

	/// <summary>
	/// The integration step for a 2D batch: returns <c>[positions, velocities, facings]</c> (three
	/// PackedVector2Array; facings are unit vectors, kept from the input while an agent is stopped).
	/// </summary>
	public Godot.Collections.Array integrate_2d(Vector2[] positions, Vector2[] velocities, Vector2[] desired, Vector2[] facings, float delta)
	{
		var n = positions.Length;
		if (!CheckIntegrate(n, velocities.Length, desired.Length, facings.Length))
		{
			return new Godot.Collections.Array();
		}
		var outPositions = new Vector2[n];
		var outVelocities = new Vector2[n];
		var outFacings = new Vector2[n];
		for (var i = 0; i < n; i++)
		{
			var r = MovementIntegrator.Step(new Vec2(positions[i].X, positions[i].Y), new Vec2(velocities[i].X, velocities[i].Y),
				new Vec2(facings[i].X, facings[i].Y), new Vec2(desired[i].X, desired[i].Y), Config, delta);
			outPositions[i] = new Vector2(r.Position.X, r.Position.Y);
			outVelocities[i] = new Vector2(r.Velocity.X, r.Velocity.Y);
			outFacings[i] = new Vector2(r.Facing.X, r.Facing.Y);
		}
		return new Godot.Collections.Array { outPositions, outVelocities, outFacings };
	}

	/// <summary>
	/// The integration step for a 3D batch on the (x, z) plane: returns <c>[positions, velocities,
	/// facings]</c> (three PackedVector3Array); positions keep their y, velocities and facings have y 0.
	/// </summary>
	public Godot.Collections.Array integrate_3d(Vector3[] positions, Vector3[] velocities, Vector3[] desired, Vector3[] facings, float delta)
	{
		var n = positions.Length;
		if (!CheckIntegrate(n, velocities.Length, desired.Length, facings.Length))
		{
			return new Godot.Collections.Array();
		}
		var outPositions = new Vector3[n];
		var outVelocities = new Vector3[n];
		var outFacings = new Vector3[n];
		for (var i = 0; i < n; i++)
		{
			var r = MovementIntegrator.Step(new Vec2(positions[i].X, positions[i].Z), new Vec2(velocities[i].X, velocities[i].Z),
				new Vec2(facings[i].X, facings[i].Z), new Vec2(desired[i].X, desired[i].Z), Config, delta);
			outPositions[i] = new Vector3(r.Position.X, positions[i].Y, r.Position.Y);
			outVelocities[i] = new Vector3(r.Velocity.X, 0f, r.Velocity.Y);
			outFacings[i] = new Vector3(r.Facing.X, 0f, r.Facing.Y);
		}
		return new Godot.Collections.Array { outPositions, outVelocities, outFacings };
	}

	/// <summary>
	/// Neighbour lists for a batch on the simulation plane (M3-02 interim; the spatial hash, M3-03,
	/// replaces it): for every agent, each other agent closer than <paramref name="radius"/>, in
	/// ascending index order, as <c>[neighbor_offsets, neighbor_indices]</c> (PackedInt32Array, the
	/// layout <see cref="compute_desired_velocities_2d"/> takes). A uniform grid of radius-sized cells
	/// keeps it linear in the batch size. A radius at or below zero, or fewer than two agents, gives two
	/// empty arrays (no neighbours). It reads no profile, so it also works unprepared.
	/// </summary>
	public Godot.Collections.Array neighbor_lists_2d(Vector2[] positions, float radius)
	{
		var n = positions.Length;
		if (n < 2 || !(radius > 0f) || !float.IsFinite(radius))
		{
			return new Godot.Collections.Array { Array.Empty<int>(), Array.Empty<int>() };
		}
		var cells = new System.Collections.Generic.Dictionary<(int, int), System.Collections.Generic.List<int>>();
		var keys = new (int, int)[n];
		for (var i = 0; i < n; i++)
		{
			var key = ((int)MathF.Floor(positions[i].X / radius), (int)MathF.Floor(positions[i].Y / radius));
			keys[i] = key;
			if (!cells.TryGetValue(key, out var bucket))
			{
				bucket = new System.Collections.Generic.List<int>();
				cells[key] = bucket;
			}
			bucket.Add(i);
		}
		var offsets = new int[n + 1];
		var indices = new System.Collections.Generic.List<int>(n * 4);
		var found = new System.Collections.Generic.List<int>();
		var radiusSquared = radius * radius;
		for (var i = 0; i < n; i++)
		{
			found.Clear();
			var (cx, cy) = keys[i];
			for (var dy = -1; dy <= 1; dy++)
			{
				for (var dx = -1; dx <= 1; dx++)
				{
					if (!cells.TryGetValue((cx + dx, cy + dy), out var bucket))
					{
						continue;
					}
					foreach (var j in bucket)
					{
						if (j != i && positions[j].DistanceSquaredTo(positions[i]) < radiusSquared)
						{
							found.Add(j);
						}
					}
				}
			}
			found.Sort();
			indices.AddRange(found);
			offsets[i + 1] = indices.Count;
		}
		return new Godot.Collections.Array { offsets, indices.ToArray() };
	}

	private Vec2 Desired(int i, Vec2[] positions, Vec2 velocity, Vec2 target, byte mode,
		int[] offsets, int[] indices, SteeringObstacle[] obstacles)
	{
		var count = 0;
		if (offsets.Length > 0)
		{
			var start = offsets[i];
			var end = offsets[i + 1];
			if (_neighborScratch.Length < end - start)
			{
				_neighborScratch = new SteeringNeighbor[end - start];
			}
			for (var k = start; k < end; k++)
			{
				var j = indices[k];
				if (j != i)
				{
					_neighborScratch[count++] = new SteeringNeighbor(positions[j], j);
				}
			}
		}
		return SteeringPipeline.DesiredVelocity(positions[i], velocity, i, target, (TargetMode)mode,
			_neighborScratch.AsSpan(0, count), obstacles, Config);
	}

	private static SteeringObstacle[] Obstacles(float[] data)
	{
		var obstacles = new SteeringObstacle[data.Length / 3];
		for (var k = 0; k < obstacles.Length; k++)
		{
			obstacles[k] = new SteeringObstacle(new Vec2(data[3 * k], data[3 * k + 1]), data[3 * k + 2]);
		}
		return obstacles;
	}

	private bool CheckBatch(int n, int velocities, int targets, int modes, int[] offsets, int[] indices, float[] obstacles)
	{
		if (!IsReady())
		{
			return false;
		}
		if (velocities != n || targets != n || modes != n)
		{
			return Fail($"positions, velocities, targets and modes must have the same size ({n}, {velocities}, {targets}, {modes})");
		}
		if (obstacles.Length % 3 != 0)
		{
			return Fail($"obstacles must hold x, y, radius triples (size {obstacles.Length})");
		}
		if (offsets.Length == 0)
		{
			return indices.Length == 0 || Fail("neighbor_indices without neighbor_offsets");
		}
		if (offsets.Length != n + 1 || offsets[0] != 0 || offsets[n] != indices.Length)
		{
			return Fail($"neighbor_offsets must have {n + 1} entries, start at 0 and end at {indices.Length}");
		}
		for (var i = 0; i < n; i++)
		{
			if (offsets[i + 1] < offsets[i])
			{
				return Fail($"neighbor_offsets must not decrease (at {i})");
			}
		}
		foreach (var j in indices)
		{
			if (j < 0 || j >= n)
			{
				return Fail($"neighbor index {j} is outside the batch of {n}");
			}
		}
		return true;
	}

	private bool CheckIntegrate(int n, int velocities, int desired, int facings)
	{
		if (!IsReady())
		{
			return false;
		}
		return (velocities == n && desired == n && facings == n)
			|| Fail($"positions, velocities, desired and facings must have the same size ({n}, {velocities}, {desired}, {facings})");
	}

	/// <summary>Unprepared is a defined state (empty results, no error), as for navigation backends.</summary>
	private bool IsReady() => is_prepared();

	private static bool Fail(string message)
	{
		GD.PushError($"MovementBackend: {message}");
		return false;
	}
}
