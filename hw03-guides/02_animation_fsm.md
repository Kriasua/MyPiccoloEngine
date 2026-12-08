# 目标 2：实现机器人走跑跳状态机（`AnimationFSM::update`）

> **对应作业要求**：PA03 第一部分（25 分）
> **核心改动文件**：[animation_FSM.cpp](../engine/source/runtime/function/animation/animation_FSM.cpp#L24-L69)
> **参考 PDF**：[PA03_Animation_and_Physics.pdf](https://cdn.boomingtech.com/games104_static/upload/PA03%EF%BC%9AAnimation%20and%20Physics.pdf)（第 1–5 页，**重点看第 5 页的状态机示意图**）

---

## 1. 任务目标与验收效果

补全 `AnimationFSM::update(const json11::Json::object& signals)` 中 `[0]` 到 `[9]` 共 10 个状态的转移逻辑，严格对应 PDF 第 5 页的状态机示意图与边优先级。

**完成后应观察到的现象**：
- 原地按空格跳跃：能够依次完整播放 **起跳（`jump_start`）→ 腾空循环（`jump_loop`）→ 落地（`jump_stop`）→ 回到静止（`_idle`）**。
- 移动/奔跑中按空格跳跃：能够依次播放 **起跳 → 腾空 → 落地 → 回到行进状态（`_walk_run`）**。
- 静止起步与行进切换按状态机预期运转，不再一直锁死在 `_idle`。

---

## 2. 先理清信号流与状态机工作机制（必读代码）

动手填 `switch-case` 之前，先看清状态机是如何被驱动的：

1. **状态定义与 Clip 映射**：[animation_FSM.h](../engine/source/runtime/function/animation/animation_FSM.h#L10-L25) 和 [animation_FSM.cpp](../engine/source/runtime/function/animation/animation_FSM.cpp#L71-L95)
   - 看 `getCurrentClipBaseName()`：
     - `_idle` 和 `_walk_run` 返回的都是 `"idle_walk_run"`（一个 `BlendSpace1D`）。
     - `_walk_start` → `"walk_start"`，`_walk_stop` → `"walk_stop"`。
     - 两组跳跃状态分别映射到 `"jump_start"`、`"jump_loop"`、`"jump_stop"`。
   - 思考：既然两组跳跃播放的是同一套 clip 名字，**为什么要区分 `*_from_idle` 和 `*_from_walk_run`？**（看看它们落地结束后分别要回到什么状态！）
2. **每个信号的真实来源**：
   - `"speed"` 和 `"jumping"`：来自 [motor_component.cpp](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L88-L92)
     - 注意 `"jumping"` 的值其实是 `m_jump_state != JumpState::idle`：也就是说从起跳上升（`rising`）一直到空中下落（`falling`），`"jumping"` 都是 `true`；**直到落地接触地面后**，`MotorComponent` 把 `m_jump_state` 置回 `idle`，`"jumping"` 才变为 `false`！
   - `"clip_finish"`：来自 [animation_component.cpp](../engine/source/runtime/function/framework/component/animation/animation_component.cpp#L85-L96)
     - 当当前动画播放进度 `desired_ratio >= 1.f`（完整播完一遍）时，该帧 `"clip_finish"` 为 `true`，其余帧为 `false`。
3. **状态切换如何重置动画进度**：[animation_component.cpp](../engine/source/runtime/function/framework/component/animation/animation_component.cpp#L97-L105)
   - `AnimationFSM::update` 返回 `last_state != m_state`。
   - 只要状态发生变化，返回 `true`，`AnimationComponent` 就会自动将 `m_ratio = 0`，让新状态对应的动画从头播放。

---

## 3. 读图与逻辑梳理提示（不剧透答案）

请打开 [PA03_Animation_and_Physics.pdf](https://cdn.boomingtech.com/games104_static/upload/PA03%EF%BC%9AAnimation%20and%20Physics.pdf) 第 5 页，**放大仔细核对状态机示意图中的每一条有向边**，按下面 3 个模块逐一列成状态转移表：

### 模块 A：地面移动状态（4 个状态：`[0]` ~ `[3]`）
涉及状态：`_idle`、`_walk_start`、`_walk_run`、`_walk_stop`

核对问题清单：
- 图中节点 `walk end` 对应代码里的哪个枚举值？（注意命名差异！）
- `_idle` 有几条出边？分别在什么条件下转到哪里？哪条优先级更高？
- `_walk_start` 播完后转到哪里？思考一下：如果在 `_walk_start` 期间按下跳跃或停下来，原图里有没有画对应的边？（以原图为准，先严格还原原图！）
- `_walk_run` 有几条出边？看清 `[1]`、`[2]`、`[3]` 三条边的条件和目标状态：
  - 注意代码第 31 行已经声明了 `bool start_walk_end = false;`——对照图中的边条件，理解它为什么会出现在 `_walk_run` 的转移判断中。
- `_walk_stop`（图中 `walk end`）的出边条件是什么？注意有没有同时包含多个条件（`&&` / `!`）？

### 模块 B：原地起跳分支（3 个状态：`[4]` ~ `[6]`）
涉及状态：`_jump_start_from_idle` → `_jump_loop_from_idle` → `_jump_end_from_idle`

核对问题清单：
- 起跳动画播完（`is_clip_finish`）后进入哪个状态？
- 在腾空循环状态（`jump_loop`）中，**什么时候**应该离开循环进入落地（`jump_end`）？（结合上一节你读到的 `jumping` 信号语义思考：落地瞬间 `is_jumping` 是 `true` 还是 `false`？）
- 落地动画播完（`is_clip_finish`）后回到哪个状态？

### 模块 C：行进中起跳分支（3 个状态：`[7]` ~ `[9]`）
涉及状态：`_jump_start_from_walk_run` → `_jump_loop_from_walk_run` → `_jump_end_from_walk_run`

核对问题清单：
- 对比模块 B，这三个状态的转移逻辑与模块 B 几乎对称，唯一的区别在哪个环节？

---

## 4. 真实代码里的常见踩坑点

1. **优先级 `[1] > [2] > [3]` 必须用 `if / else if` 表达！**
   - 如果写成多个并列的独立 `if`，假设某帧同时满足 `[1]`（比如 `is_jumping`）和 `[2]`（比如 `is_moving`），后面的 `if` 会把前面高优先级的 `m_state` 覆盖掉！
2. **注意图名与枚举名的一处不一致**：
   - PDF 示意图里写的是 `walk end`，但 `animation_FSM.h` 中的枚举名是 `States::_walk_stop`。
3. **注意取反符号 `!`**：
   - 仔细放大看 PDF 第 5 页示意图里哪些条件前面有 `!`（例如 `!is_jumping`、`!is_moving`），漏掉一个 `!` 会导致角色永远卡在起跳/腾空或一落地就切错状态。
4. **不要漏掉某条边导致“死状态”**：
   - 写完 10 个 `case` 后，检查是否每一个状态至少有一条在正常玩法下能触发的出边（避免进入某个状态后永远回不到 `_idle` 或 `_walk_run`）。
   - 特别检查：如果玩家在 `_walk_stop`（`walk end`）播放结束那一帧又按住了方向键（`is_moving == true`），按原图逻辑会发生什么？（如果发现边条件没有覆盖，先严格按图实现，并在测试中观察是否会卡住、记录你的分析！）
5. **与目标 1、目标 3 的联动**：
   - 跳跃能否正常从 `jump_loop` 切到 `jump_end`，依赖 `MotorComponent` 是否收到 `m_controller->isTouchGround() == true` 并把 `m_jump_state` 改回 `idle`。如果测试中对着墙跳并卡在墙上导致动画异常，那属于目标 3 要解决的物理问题。

---

## 5. TODO List

- [ ] 阅读 [animation_FSM.h](../engine/source/runtime/function/animation/animation_FSM.h)、[animation_FSM.cpp](../engine/source/runtime/function/animation/animation_FSM.cpp) 与 [animation_component.cpp](../engine/source/runtime/function/framework/component/animation/animation_component.cpp#L76-L133)
- [ ] 阅读 [motor_component.cpp](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L86-L92) 确认 `speed` 与 `jumping` 信号的定义
- [ ] 对照 PDF 第 5 页状态机示意图，自己整理一份 10 个状态的转移表（含状态名、优先级、条件、目标状态）
- [ ] 在 [animation_FSM.cpp](../engine/source/runtime/function/animation/animation_FSM.cpp#L33-L67) 中补全 `[0]` ~ `[9]` 共 10 个 `case`
- [ ] 在 VS2022 中编译通过并运行 `PilotEditor`
- [ ] **运行时验收**（建议临时加日志或断点观察状态转移序列）：
  - [ ] 原地按空格跳跃：观察到 `_idle -> _jump_start_from_idle -> _jump_loop_from_idle -> _jump_end_from_idle -> _idle`
  - [ ] 按 `W` 移动起步：观察到 `_idle -> _walk_start -> _walk_run`
  - [ ] 在移动/跑步状态下按空格跳跃：观察到 `_walk_run -> _jump_start_from_walk_run -> _jump_loop_from_walk_run -> _jump_end_from_walk_run -> _walk_run`
  - [ ] 连续多次跳跃（原地跳、跑动跳、跳上平台再跳下）：动画切换流畅，没有卡死在某一帧
- [ ] 整理状态转移思路（准备写入报告）并录制“跳跃包含起跳、腾空、落地”的演示片段

---

## 6. 延伸思考（做完后再想）

- 如果跳跃高度很低，导致 `jump_start` 还没播完角色就已经落地了，当前状态机会出现什么表现？真实的商业引擎状态机通常怎么处理这类“短跳/抢断”问题？
- 当前状态机直接硬切 `m_ratio = 0`，没有做状态之间的 **Cross-Fade（交叉淡入淡出）**。结合目标 1 的 `AnimationPose::blend`，想一想如果要在两个状态切换时做 0.15s 的平滑过渡，需要额外保存哪些信息？
