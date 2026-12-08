# Pilot 引擎单帧 Tick 调用链全景梳理（基于 `games104/homework03-animation-physics`）

> 本文档对应代码分支：`games104/homework03-animation-physics`
> 目标：自顶向下梳理引擎**完整一帧**从 `main` 主循环到逻辑、动画、物理、数据交换、渲染与输入事件的全部调用链，并标注每一环的精确源码位置，方便做 PA03 作业时建立全局视角。

---

## 1. 单帧全景流程图

```mermaid
flowchart TD
    A["PilotEditor::run() 主循环"] --> B["calculateDeltaTime() 计算 dt"]
    B --> C["EditorSceneManager::tick(dt)"]
    C --> D["EditorInputManager::tick(dt)"]
    D --> E["PilotEngine::tickOneFrame(dt)"]

    E --> F["1. logicalTick(dt)"]
    F --> F1["WorldManager::tick(dt)"]
    F1 --> F2["Level::tick(dt)"]
    F2 --> F2a["遍历 m_gobjects -> GObject::tick(dt)"]
    F2 --> F2b["GameMode: Character::tick(dt)"]
    F2 --> F2c["PhysicsScene::tick(dt)"]
    F --> F3["InputSystem::tick()"]

    E --> G["2. calculateFPS(dt)"]
    G --> H["3. RenderSystem::swapLogicRenderData()"]
    H --> I["4. rendererTick() -> RenderSystem::tick()"]
    I --> I1["processSwapData() 消费渲染侧缓冲"]
    I1 --> I2["prepareContext / updatePerFrameBuffer / updateVisibleObjects"]
    I2 --> I3["preparePassData -> forwardRender / deferredRender"]

    I --> J["5. (可选) PhysicsManager::renderPhysicsWorld(dt)"]
    J --> K["6. WindowSystem::pollEvents() 触发键鼠回调"]
    K --> L["7. setTile(FPS) & shouldClose()"]
    L -->|未关闭| B
```

---

## 2. 逐层详细调用链（附源码位置）

### 阶段 0：程序入口与编辑器主循环

| 顺序 | 调用函数 | 职责说明 | 源码位置 |
| :-: | :--- | :--- | :--- |
| 0.1 | `main()` | 启动引擎 `startEngine` → `initialize` → 初始化 `PilotEditor` → 进入 `editor->run()` | [main.cpp](../engine/source/editor/source/main.cpp#L14-L38) |
| 0.2 | `PilotEditor::PilotEditor()` | 注册编辑器模式下允许 Tick 的组件白名单：`TransformComponent`、`MeshComponent` | [editor.cpp](../engine/source/editor/source/editor.cpp#L15-L24) |
| 0.3 | `PilotEditor::run()` | 死循环驱动每一帧：算 `dt` → 编辑器 Scene/Input Tick → 调 `PilotEngine::tickOneFrame(dt)` | [editor.cpp](../engine/source/editor/source/editor.cpp#L51-L64) |
| 0.4 | `PilotEngine::calculateDeltaTime()` | 用 `steady_clock` 计算当前帧与上一帧的时间差 `delta_time` | [engine.cpp](../engine/source/runtime/engine.cpp#L53-L66) |
| 0.5 | `EditorSceneManager::tick(dt)` | 编辑器场景 Tick（当前版本为空实现） | [editor_scene_manager.cpp](../engine/source/editor/source/editor_scene_manager.cpp#L25-L28) |
| 0.6 | `EditorInputManager::tick(dt)` | 调用 `processEditorCommand()`，处理编辑器自由相机移动及删除选中物体 | [editor_input_manager.cpp](../engine/source/editor/source/editor_input_manager.cpp#L21-L90) |

---

### 阶段 1：引擎单帧总控 `PilotEngine::tickOneFrame(delta_time)`

入口：[engine.cpp](../engine/source/runtime/engine.cpp#L68-L91)

这一函数把一帧清晰划分为 7 步：
1. `logicalTick(delta_time)` —— [engine.cpp](../engine/source/runtime/engine.cpp#L93-L97)
2. `calculateFPS(delta_time)` —— [engine.cpp](../engine/source/runtime/engine.cpp#L105-L120)
3. `m_render_system->swapLogicRenderData()` —— [render_system.cpp](../engine/source/runtime/function/render/render_system.cpp#L123)
4. `rendererTick()` —— [engine.cpp](../engine/source/runtime/engine.cpp#L99-L103)
5. （宏 `ENABLE_PHYSICS_DEBUG_RENDERER` 开启时）`m_physics_manager->renderPhysicsWorld(delta_time)` —— [engine.cpp](../engine/source/runtime/engine.cpp#L79-L81)
6. `m_window_system->pollEvents()` —— [window_system.cpp](../engine/source/runtime/function/render/window_system.cpp#L49)
7. 更新窗口标题 FPS 并检查 `shouldClose()` —— [engine.cpp](../engine/source/runtime/engine.cpp#L86-L90)

---

### 阶段 2：逻辑更新 `logicalTick(delta_time)`

入口：[engine.cpp](../engine/source/runtime/engine.cpp#L93-L97)

#### 2.1 `WorldManager::tick(dt)` → `Level::tick(dt)`

| 顺序 | 调用函数 | 职责说明 | 源码位置 |
| :-: | :--- | :--- | :--- |
| 2.1.1 | `WorldManager::tick(dt)` | 若世界尚未加载则先 `loadWorld()`，然后调用当前激活关卡 `active_level->tick(dt)` | [world_manager.cpp](../engine/source/runtime/function/framework/world/world_manager.cpp#L40-L53) |
| 2.1.2 | `Level::tick(dt)` — 步骤 1 | 遍历 `m_gobjects`，对场景中每个游戏对象调用 `gobject->tick(dt)` | [level.cpp](../engine/source/runtime/function/framework/level/level.cpp#L146-L153) |
| 2.1.3 | `Level::tick(dt)` — 步骤 2 | **仅 Game Mode（`!g_is_editor_mode`）**：调用 `m_current_active_character->tick(dt)`，把 `Character` 的朝向写入 `TransformComponent`，并同步 `MotorComponent::getTargetPosition()` 到 `Character::m_position` | [level.cpp](../engine/source/runtime/function/framework/level/level.cpp#L154-L157) / [character.cpp](../engine/source/runtime/function/character/character.cpp#L40-L77) |
| 2.1.4 | `Level::tick(dt)` — 步骤 3 | 调用 `PhysicsScene::tick(dt)`：推进 Jolt 物理世界（固定步长 `1.f / m_update_frequency`）并销毁 `m_pending_remove_bodies` 中的刚体 | [level.cpp](../engine/source/runtime/function/framework/level/level.cpp#L159-L163) / [physics_scene.cpp](../engine/source/runtime/function/physics/physics_scene.cpp#L180-L198) |

#### 2.2 `GObject::tick(dt)` 内部的组件过滤与执行顺序（重点！）

- **过滤规则**：[object.cpp](../engine/source/runtime/function/framework/object/object.cpp#L20-L50)
  - 处于 Editor Mode 时：`shouldComponentTick` 只允许 `TransformComponent` 和 `MeshComponent` 执行。
  - 点击 Play 进入 Game Mode（`g_is_editor_mode == false`）后：放行所有组件，**严格按 `m_components` 向量顺序遍历执行**。

以主角 **Player** 为例，其组件列表定义在 [player.object.json](../engine/asset/objects/character/player/player.object.json#L2-L192)，Game Mode 下每帧依次执行以下 **5 个组件**：

##### ① `TransformComponent::tick(dt)`
- **位置**：[transform_component.cpp](../engine/source/runtime/function/framework/component/transform/transform_component.cpp#L37-L51)
- **做了什么**：
  - `std::swap(m_current_index, m_next_index)`：将**上一帧**写入 `m_next_index` 的变换切换为本帧可读的 `m_current_index`。
  - 若 `m_is_dirty` 为真，调用 `tryUpdateRigidBodyComponent()` 把最新位置同步给物理刚体（如有）。

##### ② `AnimationComponent::tick(dt)` ★ 含作业目标 1 & 2
- **位置**：[animation_component.cpp](../engine/source/runtime/function/framework/component/animation/animation_component.cpp#L76-L133)
- **做了什么**：
  1. 根据 `m_animation_fsm.getCurrentClipBaseName()` 找到当前 ClipBase 及其长度 `length`，计算 `desired_ratio = m_ratio + delta_time / length`。
  2. 若 `desired_ratio >= 1.f`，取小数部分并 `updateSignal("clip_finish", true)`，否则置 `false`（[L88-L96](../engine/source/runtime/function/framework/component/animation/animation_component.cpp#L88-L96)）。
  3. 调用 **`AnimationFSM::update(m_signal)`**（★ **作业目标 2**，[animation_FSM.cpp](../engine/source/runtime/function/animation/animation_FSM.cpp#L24-L69)）：
     - 若发生状态切换（返回 `true`），将 `m_ratio` 重置为 `0`；否则 `m_ratio = desired_ratio`（[L97-L105](../engine/source/runtime/function/framework/component/animation/animation_component.cpp#L97-L105)）。
  4. 再次调用 `getCurrentClipBaseName()` 拿到新状态对应的 ClipBase，按类型分发（[L110-L132](../engine/source/runtime/function/framework/component/animation/animation_component.cpp#L110-L132)）：
     - `BlendSpace1D` → `blend1D()`（[L18-L75](../engine/source/runtime/function/framework/component/animation/animation_component.cpp#L18-L75)）按 `"speed"` 计算各 Clip 权重，再调 `blend()`；
     - `BlendState` → `blend()`（[L152-L183](../engine/source/runtime/function/framework/component/animation/animation_component.cpp#L152-L183)）采样所有 `AnimationPose`，循环调用 **`poses[0].blend(poses[i])`**（★ **作业目标 1**，[pose.cpp](../engine/source/runtime/function/animation/pose.cpp#L57-L74)），再 `applyPose` 并 `outputAnimationResult()`；
     - `BasicClip` → `animateBasicClip()`（[L137-L151](../engine/source/runtime/function/framework/component/animation/animation_component.cpp#L137-L151)）单段采样并输出骨骼矩阵到 `m_animation_result`。

##### ③ `MeshComponent::tick(dt)`
- **位置**：[mesh_component.cpp](../engine/source/runtime/function/framework/component/mesh/mesh_component.cpp#L59-L105)
- **做了什么**：
  - 检查 `transform_component->isDirty()`（[L68](../engine/source/runtime/function/framework/component/mesh/mesh_component.cpp#L68)）。
  - 若为脏：
    - 从刚才第 ② 步的 `AnimationComponent::getResult()` 读取所有骨骼的蒙皮矩阵（[L73-L80](../engine/source/runtime/function/framework/component/mesh/mesh_component.cpp#L73-L80)）；
    - 结合 `TransformComponent::getMatrix()` 计算各 SubMesh 世界矩阵（[L91-L92](../engine/source/runtime/function/framework/component/mesh/mesh_component.cpp#L91-L92)）；
    - 将打包好的 `GameObjectDesc` 写入 `RenderSwapContext::getLogicSwapData().addDirtyGameObject(...)`（[L98-L101](../engine/source/runtime/function/framework/component/mesh/mesh_component.cpp#L98-L101)）；
    - 重置 `transform_component->setDirtyFlag(false)`（[L103](../engine/source/runtime/function/framework/component/mesh/mesh_component.cpp#L103)）。

##### ④ `MotorComponent::tick(dt)` ★ 含作业目标 3
- **位置**：[motor_component.cpp](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L50-L93)
- **做了什么**（内部调用 `tickPlayerMotor(dt)`）：
  1. 从 `InputSystem::getGameCommand()` 获取玩家当前按键位掩码（[L73-L76](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L73-L76)）。
  2. 依次计算：
     - 水平速度倍率 `calculatedDesiredHorizontalMoveSpeed()`（[L95-L127](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L95-L127)）
     - 竖直速度与跳跃状态 `calculatedDesiredVerticalMoveSpeed()`（[L129-L166](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L129-L166)）
     - 水平移动方向 `calculatedDesiredMoveDirection()`（[L168-L202](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L168-L202)）
     - 期望总位移 `calculateDesiredDisplacement()`（[L204-L211](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L204-L211)）
  3. 调用 `calculateTargetPosition()`（[L213-L237](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L213-L237)）：
     - 调用 **`CharacterController::move(current_position, m_desired_displacement)`**（★ **作业目标 3**，[character_controller.cpp](../engine/source/runtime/function/controller/character_controller.cpp#L30-L95)），内部通过 `PhysicsScene::sweep`（[physics_scene.cpp](../engine/source/runtime/function/physics/physics_scene.cpp#L249-L303)）更新 `m_is_touch_ground` 并返回碰撞修正后的最终位置；
     - 若 `m_jump_state == JumpState::falling && m_controller->isTouchGround()`，将跳跃状态切回 `JumpState::idle`（[L230-L233](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L230-L233)）。
  4. 调用 `transform_component->setPosition(m_target_position)`（[L84](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L84)）：写入 `m_next_index` 并将 `m_is_dirty` 重新置为 `true`。
  5. 向 `AnimationComponent` 发送 `"speed"` 和 `"jumping"` 信号（[L86-L92](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L86-L92)），供**下一帧**的 `AnimationComponent::tick` 使用。

##### ⑤ `CameraComponent::tick(dt)`
- **位置**：[camera_component.cpp](../engine/source/runtime/function/framework/component/camera/camera_component.cpp#L48-L74) → `tickThirdPersonCamera`（[L110-L145](../engine/source/runtime/function/framework/component/camera/camera_component.cpp#L110-L145)）
- **做了什么**：
  - 读取 `InputSystem` 中的 `m_cursor_delta_yaw` / `m_cursor_delta_pitch`，更新角色朝向 `current_character->setRotation(...)` 与第三人称相机 `ViewMatrix`，并写入 `RenderSwapContext::getLogicSwapData().m_camera_swap_data`。

#### 2.3 `InputSystem::tick()`
- **位置**：[input_system.cpp](../engine/source/runtime/function/input/input_system.cpp#L152-L166)
- **做了什么**：
  - `calculateCursorDeltaAngles()`：把本帧累计的鼠标像素偏移转成 `m_cursor_delta_yaw / pitch`（供下一帧 `CameraComponent` 读取）。
  - `clear()`：清零 `m_cursor_delta_x / y`。
  - 根据窗口是否处于 Focus Mode，设置或清除 `GameCommand::invalid` 标志位。

---

### 阶段 3：逻辑与渲染数据交换 `swapLogicRenderData()`

- **位置**：[render_system.cpp](../engine/source/runtime/function/render/render_system.cpp#L123) → [render_swap_context.cpp](../engine/source/runtime/function/render/render_swap_context.cpp#L29-L69)
- **做了什么**：
  - 检查上一帧的渲染侧数据是否已消费完毕（`isReadyToSwap()`），若已清空，则 `std::swap(m_logic_swap_data_index, m_render_swap_data_index)`，把本帧 `MeshComponent` / `CameraComponent` 写入的 `LogicSwapData` 交给渲染线程/阶段作为 `RenderSwapData` 消费。

---

### 阶段 4：渲染更新 `rendererTick()` → `RenderSystem::tick()`

- **入口**：[render_system.cpp](../engine/source/runtime/function/render/render_system.cpp#L90-L121)

| 顺序 | 调用函数 | 职责说明 | 源码位置 |
| :-: | :--- | :--- | :--- |
| 4.1 | `RenderSystem::processSwapData()` | 消费 `RenderSwapData`：把 `dirty_mesh_parts` 中的世界矩阵 `m_model_matrix` 和蒙皮骨骼矩阵 `m_joint_matrices` 更新到 `RenderScene::m_render_entities`；按需加载新 Mesh/Material 到 GPU；更新 `RenderCamera` 视角矩阵 | [render_system.cpp](../engine/source/runtime/function/render/render_system.cpp#L209-L371) |
| 4.2 | `m_rhi->prepareContext()` | 准备当前帧的 Vulkan 上下文 | [render_system.cpp](../engine/source/runtime/function/render/render_system.cpp#L96) |
| 4.3 | `m_render_resource->updatePerFrameBuffer(...)` | 更新每帧 UBO（相机 VP 矩阵、光照参数等） | [render_system.cpp](../engine/source/runtime/function/render/render_system.cpp#L99) |
| 4.4 | `m_render_scene->updateVisibleObjects(...)` | 视锥裁剪，更新各 Pass 可见渲染节点（包含把 `m_joint_matrices` 传递给渲染节点） | [render_system.cpp](../engine/source/runtime/function/render/render_system.cpp#L102-L103) |
| 4.5 | `m_render_pipeline->preparePassData(...)` | 为 Shadow / MainCamera / PostProcess 等 Pass 准备渲染数据 | [render_system.cpp](../engine/source/runtime/function/render/render_system.cpp#L106) |
| 4.6 | `forwardRender()` / `deferredRender()` | 等待 Fence → 重置 CommandPool → 依次执行 `DirectionalLightShadowPass` → `PointLightShadowPass` → `MainCameraPass`（含 `ToneMapping`、`ColorGrading`、`FXAA`、`UI`、`CombineUI`）→ `submitRendering` 提交并 Present 到屏幕 | [render_pipeline.cpp](../engine/source/runtime/function/render/render_pipeline.cpp#L100-L175) |

---

### 阶段 5：物理调试绘制 & 窗口事件轮询

| 顺序 | 调用函数 | 职责说明 | 源码位置 |
| :-: | :--- | :--- | :--- |
| 5.1 | `PhysicsManager::renderPhysicsWorld(dt)` | 仅当 CMake 开启 `ENABLE_PHYSICS_DEBUG_RENDERER` 时生效，在独立调试窗口绘制 Jolt 碰撞体线框 | [engine.cpp](../engine/source/runtime/engine.cpp#L79-L81) |
| 5.2 | `WindowSystem::pollEvents()` | 调用 `glfwPollEvents()`，触发已注册的键盘/鼠标回调（`InputSystem::onKey` / `onCursorPos` 及 `EditorInputManager` 回调），把玩家按键写入 `InputSystem::m_game_command` 供**下一帧**消费 | [window_system.cpp](../engine/source/runtime/function/render/window_system.cpp#L49) / [input_system.cpp](../engine/source/runtime/function/input/input_system.cpp#L17-L110) |
| 5.3 | `setTile()` & `shouldClose()` | 在窗口标题栏显示 FPS；若用户关闭窗口则返回 `false` 退出 `PilotEditor::run()` 主循环 | [engine.cpp](../engine/source/runtime/engine.cpp#L86-L90) |

---

## 3. 理解这条 Tick 链的关键架构细节（对做作业很有帮助）

### 细节 A：`TransformComponent` 的双缓冲读写分离
- 源码：[transform_component.h](../engine/source/runtime/function/framework/component/transform/transform_component.h#L21-L46)、[transform_component.cpp](../engine/source/runtime/function/framework/component/transform/transform_component.cpp#L16-L51)
- `setPosition` / `setRotation` 写的是 `m_transform_buffer[m_next_index]`，而 `getPosition` / `getMatrix` 读的是 `m_transform_buffer[m_current_index]`。
- 这就是为什么 [motor_component.cpp](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L84-L90) 里**先调用 `setPosition(m_target_position)`、后面再用 `m_target_position.distance(transform_component->getPosition()) / delta_time` 算速度，结果不是 `0`**：因为此时 `getPosition()` 读到的仍是当前帧的旧位置！

### 细节 B：跨帧流水线（为什么 Motor 排在 Animation 和 Mesh 后面也能工作）
观察 Player 的组件顺序：`Transform → Animation → Mesh → Motor → Camera`：

```text
第 N-1 帧尾：pollEvents() 捕获按下 W / Space，写入 InputSystem::m_game_command
   ↓
第 N 帧：
  ├─ MotorComponent::tick() 消费按键 → CharacterController::move 算出新位置
  │    ├─ setPosition() 写入 Transform 的 next 缓冲并置 dirty = true
  │    └─ updateSignal("speed", ...) / updateSignal("jumping", ...) 写入 AnimationComponent::m_signal
  ↓
第 N+1 帧：
  ├─ TransformComponent::tick() swap 双缓冲 → 新位置生效到 current
  ├─ AnimationComponent::tick() 消费第 N 帧的 speed/jumping → FSM::update → Pose::blend → 产出新骨骼矩阵
  ├─ MeshComponent::tick() 看到 dirty == true → 打包新位置 + 新骨骼矩阵写入 LogicSwapData，清 dirty = false
  ├─ swapLogicRenderData() 交换到渲染侧
  └─ RenderSystem::tick() 上传新骨骼矩阵并渲染到屏幕
```

### 细节 C：角色原地不动时，为什么 `idle` 动画依然会每帧更新？
- [MeshComponent::tick](../engine/source/runtime/function/framework/component/mesh/mesh_component.cpp#L68) 只有在 `transform_component->isDirty() == true` 时才会把 `AnimationComponent::getResult()` 提交给渲染系统。
- 而 [MotorComponent::tickPlayerMotor](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L84) 每帧都会无条件执行 `transform_component->setPosition(m_target_position)`，每次都会把 `m_is_dirty` 重新置为 `true`——所以哪怕角色站着不动，下一帧 `MeshComponent` 依然会把最新的 `idle` 骨骼姿态传给 GPU。
