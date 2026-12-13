---
title: State System
description: Reusable states and state-machine transitions.
---

> [!WARNING]
> **Historical reference — not the current module layout.** The implementation now lives in [the feature-oriented addon source](https://github.com/rluders/cohors/tree/main/addons/rts_framework/features/state_machine). Use the source as authoritative; see the [repository structure guide](https://github.com/rluders/cohors/blob/main/docs/STRUCTURE.md).



The State System provides a flexible and reusable way to manage entity behavior. It uses a `StateMachine` to coordinate transitions between individual `State` instances.

- [StateMachine](./state_machine.md): Controls the active state of an entity.
- [State](./state.md): Represents an individual behavior, such as moving, attacking, or collecting resources.

## Diagram

```mermaid
stateDiagram-v2
    [*] --> IdleState
    IdleState --> MoveState: Move Command
    MoveState --> IdleState: Destination Reached
    MoveState --> AttackState: Enemy In Range
    AttackState --> IdleState: Target Destroyed
    IdleState --> CollectState: Collect Command
    CollectState --> IdleState: Collection Complete
```