# Tasks (C-23, M8-01)

A generic task lifecycle and scheduler: the layer between commands and game-specific behavior. The
scheduler owns **task state and who holds which task**. It never owns behavior: a handler registered per
task kind does the work through capabilities the game injected (movement, economy). No worker, harvest or
build concept exists here; those are consumers (#215, #216, #217).

## Pieces

| Piece | Where (`addons/cohors/dotnet/Tasks/`) | Role |
|---|---|---|
| `TaskScheduler` | `TaskScheduler.cs` | Lifecycle, staged calls, deterministic exclusive assignment, events. Plain C#, no Node. |
| Types, `ITaskHandler`, `ITaskProvider`, `TaskLifecycle` | `TaskTypes.cs` | The contract a game implements, the event and result records, the transition table. |
| `TaskSchedulerModel` | `TaskSchedulerModel.cs` | GDScript face: handler and provider objects, packed-`int` IDs, one `task_event` signal. |

## Lifecycle

```
Pending ──assign──▶ Assigned ──first tick──▶ Running ──▶ Completed | Failed | Cancelled
   ▲  ▲                 │                        │
   │  └── owner lost ───┴────────────────────────┤  (policy Resume)
   │                                              │
Suspended ◀── suspend / interrupt (policy Resume) ┘      Pending ──▶ Suspended (hold back)
   └─resume─▶ Pending
```

`TaskLifecycle.CanTransition` is the whole table; the scheduler throws if its own code ever asks for a
transition outside it, and rejects a bad *request* (below). Terminal states never transition.

| From | May move to |
|---|---|
| Pending | Assigned, Suspended, Failed, Cancelled |
| Assigned | Running, Pending, Suspended, Failed, Cancelled |
| Running | Completed, Failed, Cancelled, Suspended, Pending |
| Suspended | Pending, Failed, Cancelled |
| Completed, Failed, Cancelled | nothing |

## Ownership and claims

- An **owner** is an `EntityId` registered with `AddOwner`. It holds at most one task (Assigned or Running);
  a task has at most one owner. Claims are exclusive; shared tasks are not supported in this slice.
- Claims happen only inside `Step`, one after another, so two owners can never claim the same task, even
  when both are eligible in the same tick.
- Eligibility is `ITaskHandler.IsEligible(owner, task)`, a pure function. `TaskRequest.RequiredOwner`
  additionally pins a task to one owner.
- An owner that is unregistered (`RemoveOwner`) or reported dead by the optional `isAlive` check passed to
  the constructor loses its task by the task's interrupt policy (below).

## Scheduling order

Per tick, pending tasks are ordered by: **priority descending → provider registration sequence (direct
submissions are provider 0) → task creation sequence → `Subject.Packed`**. Each task takes the eligible free
owner with the lowest `EntityId.Packed`. Nothing depends on dictionary order, the wall clock or a global RNG.
Task and event IDs come from counters, so the same staged calls and ticks give the same event stream. (This is
not a claim of full lockstep determinism of the surrounding game.)

## Tick

Every external call is **staged** and applied at the start of the next `Step(tick, fixedDelta)`, in call
order: `Submit` (returns its `TaskId` immediately), `Cancel`, `Suspend`, `Interrupt`, `Resume`, `Assign`,
`AddOwner`/`RemoveOwner`, `AddProvider`/`RemoveProvider`. A handler that calls the scheduler therefore never
re-enters it. Then `Step` runs: providers publish → stale owners dropped → pending tasks assigned → each
active task runs `Update` once (a task assigned this tick runs this tick) → old results trimmed.

Progress counts **ticks** (`TaskContext.TicksRunning`); `FixedDelta` is the tick length for handlers that need
seconds. There is no `_process`, no SceneTree and no frame delta. The host that owns the simulation tick calls
`Step` (e.g. after `SimulationWorld.Step`).

## Cancel, interrupt, suspend, resume

- **Cancel** is terminal (`Cancelled`) from any unfinished state.
- **Suspend** holds a task back: owner released, state `Suspended`, handler state retained. **Resume** returns
  it to `Pending`, where it competes again by priority; the handler's next `Update` has `Resumed = true`
  (possibly with a different owner).
- **Interrupt** applies the task's `TaskRequest.OnInterrupt` policy: `Resume` → suspend, `Discard` → cancel.
  Owner loss applies the same policy, except `Resume` returns the task straight to `Pending` (`Unassigned`).
- `ITaskHandler.OnInterrupted` is called when work that had started is interrupted; `OnEnded` on every
  terminal state, so a handler can release what it held.

## Cost

Each tick collects and sorts the pending tasks (O(live tasks) plus the sort). A pending task nobody accepts costs one
`IsEligible` call per free owner, so the scan is O(pending × free owners). `TaskPolicy.MaxEligibilityChecksPerStep`
(default 10,000; 0 = unlimited) caps the calls per `Step`; when it is hit the rest wait and the next tick resumes at the
task it stopped on, after the last owner it checked for that task, so every task and owner is reached and none starves (priority order holds within a pass, not across the cut). Make `IsEligible` cheap,
or pin work with `RequiredOwner` (one check). Measurements: [performance/task-scheduler/report.md](performance/task-scheduler/report.md).

## Providers

`ITaskProvider.Publish(tick, sink)` runs at the start of every `Step`. `sink.Offer(key, request)`: the
`key` is stable per provider, and an offer is ignored while an unfinished task from that provider and key
exists, so a provider can re-offer all its available work each tick. An offer that fails validation (unknown kind, bad
priority) fails once; while the provider keeps offering the same key it is ignored, and it is judged again after a tick
without it. A provider that throws yields a `rejected` event (`provider_exception: …`) and the tick continues. Removing a provider cancels its
unfinished tasks (`provider_removed`).

## Events

`TaskEvent(Sequence, Kind, Task, TaskKind, Owner, Subject, State, Tick, Reason)` is delivered synchronously
and in order to the `TaskEventSink`; in GDScript, the `task_event` signal with the same fields. IDs are stable:
`TaskId` never changes or repeats. Events fire on transitions only, never per tick of progress.

| Kind | Meaning |
|---|---|
| `created` | Task exists, `pending` |
| `assigned`, `started` | Claimed; first run tick (`started` reason `resumed` after an interruption) |
| `suspended`, `unassigned`, `resumed` | Held back; owner released back to pending; `suspended` → `pending` |
| `completed`, `failed`, `cancelled` | Terminal, with the reason |
| `rejected` | A request was refused; the state is unchanged |

Reasons: handler-supplied for completion/failure (defaults `completed`, `failed`); caller-supplied for
cancel/suspend/interrupt; built-in: `unknown_kind`, `invalid_priority`, `invalid_interrupt_policy`,
`invalid_handler_result`, `handler_exception: …`, `owner_lost`, `owner_unregistered`, `provider_removed`. `rejected`
reasons: `unknown_task`, `already_terminal`, `invalid_transition`, `not_suspended`, `not_pending`,
`unknown_owner`, `owner_busy`, `owner_not_allowed`, `not_eligible`.

After the end, `TryGetResult(task)` returns the terminal `TaskResult` (the last `RetainedResults` tasks, default 1024).

## A custom task in C#

```csharp
sealed class WalkTo : ITaskHandler          // game code; the framework knows nothing about walking
{
    private readonly IMover _mover;         // a capability the game injects (e.g. over MovementBackend)
    public WalkTo(IMover mover) => _mover = mover;

    public TaskOutcome Update(in TaskContext t) =>
        t.TicksRunning == 0 ? Order(t) : _mover.Arrived(t.Owner) ? TaskOutcome.Completed() : TaskOutcome.Running;

    private TaskOutcome Order(in TaskContext t) { _mover.MoveTo(t.Owner, t.Payload); return TaskOutcome.Running; }
}

var scheduler = new TaskScheduler(sink: (in TaskEvent e) => Log(e), isAlive: registry.IsAlive);
scheduler.RegisterHandler("walk_to", new WalkTo(mover));
scheduler.AddOwner(unit);
var id = scheduler.Submit(new TaskRequest("walk_to", Payload: cell, Priority: 5));
scheduler.Step(tick, 1.0 / 30.0);           // once per simulation tick
```

## A custom task in GDScript

```gdscript
class Chop extends RefCounted:
	func update(task: int, owner: int, payload: int, tick: int, ticks_running: int, resumed: bool) -> Variant:
		return 1 if ticks_running >= 30 else 0   # 0 running, 1 completed, 2 failed, or a String = failed with that reason

var tasks: RefCounted = load("res://addons/cohors/dotnet/Tasks/TaskSchedulerModel.cs").new()
tasks.register_handler("chop", Chop.new())
tasks.add_owner(worker_id)
var task: int = tasks.submit("chop", tree_id, 0, -1, -1, false)   # kind, payload, priority, subject, required_owner, discard
tasks.task_event.connect(func(seq, kind, task, task_kind, owner, subject, state, tick, reason): print(kind, " ", reason))
tasks.step(tick, 1.0 / 30.0)                # from the simulation tick, never _process
```

Optional handler methods: `is_eligible(owner, task, payload, subject) -> bool`, `on_interrupted(task, owner, reason)`,
`on_ended(task, owner, state, reason)`. A provider object has `publish(tick) -> Array` of dictionaries
`{key, kind, payload, priority, subject, required_owner, discard_on_interrupt}`. Godot does not forward default
arguments from GDScript, so every method argument is required. Use `add_owners`/`remove_owners` to batch.
The GDScript handler runs per active task per tick, so keep hot task kinds in C#.

## Not here

Worker roles, harvesting and building rules, behavior trees or utility AI, UI. See
[performance/task-scheduler/report.md](performance/task-scheduler/report.md) for scheduler cost.

Tests: `tests/csharp/TaskSchedulerTest.cs`, `tests/gdscript/test_task_scheduler.gd`.
