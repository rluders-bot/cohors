---
title: Core Systems
description: The controller, raycaster, and camera foundations.
---


Core systems provide the foundational logic and structure for the game. These systems interact with each other to coordinate high-level gameplay.

- [RTSController](./rts_controller.md): The central orchestrator for RTS-specific mechanics, such as unit selection and command issuance.
- [Raycaster](./raycaster.md): Handles raycasting for object detection, used for unit selection, targeting, and other interactions.
- [CameraController](./camera_controller.md): Published reference page; its implementation belongs to [features/camera/camera_controller.gd](https://github.com/rluders/cohors/blob/main/addons/rts_framework/features/camera/camera_controller.gd), not the core directory.

## Diagram

```mermaid
flowchart TD
    subgraph RTSController
        SelectionManager
        CommandManager
        Raycaster
    end
    PlayerInput --> RTSController
    RTSController --> SelectionManager
    RTSController --> CommandManager
    RTSController --> Raycaster
    SelectionManager -->|Selects Units| Entities
    CommandManager -->|Issues Commands| Entities
    Raycaster -->|Provides Target Info| CommandManager

```