# 目标 1：实现动画融合（`AnimationPose::blend`）

> **对应作业要求**：PA03 第二部分（25 分）
> **核心改动文件**：[pose.cpp](../engine/source/runtime/function/animation/pose.cpp#L57-L74)
> **参考 PDF**：[PA03_Animation_and_Physics.pdf](https://cdn.boomingtech.com/games104_static/upload/PA03%EF%BC%9AAnimation%20and%20Physics.pdf)（第 5–8 页）

---

## 1. 任务目标与验收效果

补全 `AnimationPose::blend(const AnimationPose& pose)` 函数，使引擎能够把多个采样好的骨骼姿态（`AnimationPose`）按各自骨骼权重正确混合到一起。

**完成后应观察到的现象**：
- 小白人在静止（`idle`）→ 走路（`walk`）→ 按 `Shift` 加速跑步（`run`）以及松开减速的过程中，动作能够**平滑过渡**，不会出现生硬跳变、肢体扭曲或模型消失/炸裂（NaN）。

---

## 2. 先理清上下游调用链（必读代码）

动手写公式前，先顺着一帧的执行流程把下面 4 处代码串起来看一遍：

1. **速度信号来源**：[motor_component.cpp](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L86-L92)
   - `MotorComponent::tickPlayerMotor` 每帧计算角色当前速度，并通过 `updateSignal("speed", ...)` 传给动画组件。
2. **1D 混合空间算权重**：[animation_component.cpp](../engine/source/runtime/function/framework/component/animation/animation_component.cpp#L18-L75)
   - 看看 `AnimationComponent::blend1D` 是如何结合 [player.animation.json](../engine/asset/objects/character/player/components/animation/player.animation.json#L37-L42) 中的采样点 `values = [0.0, 2.0, 4.0]`（依次对应 `idle`、`walk`、`run`）算出 3 个 clip 的权重 `m_blend_weight` 的。
3. **多 Pose 依次合并入口**：[animation_component.cpp](../engine/source/runtime/function/framework/component/animation/animation_component.cpp#L152-L183)
   - **重点阅读第 161–179 行**：
     - 引擎先把每个 clip 采样成 `AnimationPose`，通过 `m_skeleton.extractPose(pose)` 统一整理到骨架拓扑下标下（此时 `m_bone_poses.size()` 等于骨架总骨骼数）。
     - 然后通过循环，从 `i = 1` 到 `m_clip_count - 1`，**依次调用 `poses[0].blend(poses[i])`** 把后续所有姿态逐个合并进 `poses[0]`！
4. **骨骼权重初始化**：[animation_system.cpp](../engine/source/runtime/function/animation/animation_system.cpp#L125-L158)
   - 确认 `poses[0].m_weight.m_blend_weight[i]` 与 `poses[k].m_weight.m_blend_weight[i]` 各自存的是什么数值。

---

## 3. 核心原理与引导思考（不剧透答案）

### 思考 1：为什么是“增量混合”而不是简单的二元 `lerp`？
`poses[0].blend(poses[i])` 会被**连续调用多次**（例如 3 段动画 `idle / walk / run` 会先混合 `poses[0]` 与 `poses[1]`，再把结果与 `poses[2]` 混合）。

试着在草稿纸上推导：
- 设当前对象（`this`，即 `bone_trans_one`）在第 `i` 根骨骼上已经累积的权重是 $w_1$，姿态是 $P_1$。
- 传入的 `pose`（即 `bone_trans_two`）在第 `i` 根骨骼上的权重是 $w_2$，姿态是 $P_2$。
- 思考下面 4 个问题：
  1. 合并后，这两部分的总权重 `sum_weight` 是多少？
  2. 如果 `sum_weight == 0`（想一想：在 `speed = 4.0` 全速跑步时，`idle` 和 `walk` 的权重分别是多少？此时第一次 `poses[0].blend(poses[1])` 的 `sum_weight` 是多少？），如果不做判断直接做除法会发生什么？
  3. 当 `sum_weight != 0` 时，相对插值比例 `cur_weight` 应该等于 $\frac{w_2}{w_1 + w_2}$ 还是 $\frac{w_1}{w_1 + w_2}$？
     - 用三个边界例子自检你的公式（假设 `lerp(A, B, t) = A + t * (B - A)`）：
       - 情况 A：$w_1 = 0,\; w_2 = 0.6$（前一个 clip 权重为 0，新 clip 有效）→ 结果应该完全等于谁？
       - 情况 B：$w_1 = 0.6,\; w_2 = 0$（前一个 clip 有效，新 clip 权重为 0）→ 结果应该完全等于谁？
       - 情况 C：$w_1 = 0.2,\; w_2 = 0.3$，随后第三段 $w_3 = 0.5$ 进来 → 如果你在第一次混合后**正确更新了 `this->m_weight.m_blend_weight[i]`**，算一下两次增量混合后的最终等效权重是不是恰好等于 $(0.2,\; 0.3,\; 0.5)$？
  4. **关键检查**：`this->m_weight.m_blend_weight[i]` 合并后应该更新成什么值，才能让第 3 个 clip 进来时权重比例依然数学等价于一次性加权平均？

### 思考 2：位移、缩放、旋转各自该怎么插值？
- 查看 [Transform](../engine/source/runtime/core/math/transform.h) 的三个成员变量：`m_position`、`m_scale`、`m_rotation`。
- 对照同文件上方已经写好的参考函数 [AnimationPose::extractFromClip](../engine/source/runtime/function/animation/pose.cpp#L36-L54)，看看引擎如何分别对位置、缩放和旋转做插值。

---

## 4. 真实代码里的常见踩坑点

1. **`Vector3::lerp` 与 `Quaternion::nLerp` 的参数顺序相反！**
   - 检查 [vector3.h](../engine/source/runtime/core/math/vector3.h#L433)：`Vector3::lerp(lhs, rhs, alpha)` —— 插值权重在**最后**。
   - 检查 [quaternion.h](../engine/source/runtime/core/math/quaternion.h#L208)：`Quaternion::nLerp(t, kp, kq, shortest_path)` —— 插值权重在**最前面**！
   - 确认两者在 `t = 0` 时返回谁、`t = 1` 时返回谁，确保你的 `cur_weight` 与两者的方向一致，不要写反。
2. **四元数插值的 `shortest_path` 参数默认是 `false`！**
   - 想想四元数的双重覆盖性质：$q$ 和 $-q$ 代表完全相同的 3D 旋转，但直接线性插值时如果点积为负，会绕远路多转一圈，导致角色手臂或躯干在走路切跑步时突然剧烈甩动/翻转。
   - 思考你在这里应该把 `shortest_path` 设为 `true` 还是 `false`。
3. **浮点零判断**：
   - 虽然框架注释写了 `if (sum_weight != 0)`，但思考一下浮点运算是否存在极小非零值或负权重风险，检查权重值范围是否总是非负。
4. **不要忘了对照 `AnimationComponent::blend` 的第 172–179 行**：
   - 留意 `poses[0]` 和 `poses[i]` 各自的 `m_weight.m_blend_weight` 是怎么赋值的，思考如果只改 `pose.cpp` 是否已经足够让 `idle -> walk -> run` 完整生效。（如果不确定，用 VS 在 `AnimationPose::blend` 打断点，观察 `speed = 0 / 1 / 2 / 3 / 4` 时 `m_weight.m_blend_weight[0]` 和 `pose.m_weight.m_blend_weight[0]` 的实际数值！）

---

## 5. TODO List

- [ ] 通读调用链：`MotorComponent::tickPlayerMotor` → `AnimationComponent::blend1D` → `AnimationComponent::blend` → `AnimationPose::blend`
- [ ] 阅读 [player.animation.json](../engine/asset/objects/character/player/components/animation/player.animation.json) 中的 `BlendState1D` 配置，确认 3 段 clip 对应的 `speed` 节点值
- [ ] 在纸上推导增量加权平均公式，并用 $(w_1, w_2, w_3) = (0, 0.6, 0.4)$ 和 $(0.2, 0.3, 0.5)$ 两组数据手算验证
- [ ] 核对 `Vector3::lerp` 与 `Quaternion::nLerp` 的函数签名、参数顺序及 `shortest_path` 含义
- [ ] 在 [pose.cpp](../engine/source/runtime/function/animation/pose.cpp#L57-L74) 中实现 `AnimationPose::blend`
- [ ] 在 VS2022 中编译通过并运行 `PilotEditor`
- [ ] **运行时验收**：
  - [ ] 静止站立：`idle` 动画正常播放
  - [ ] 按住 `W` 行走：平滑过渡到 `walk` 动画
  - [ ] 同时按住 `W + Shift` 加速奔跑：平滑过渡到 `run` 动画，无骨骼闪烁/反转
  - [ ] 松开 `Shift` 减速回走、再松开 `W` 停下：过渡顺滑无突变
  - [ ] （可选）在 `AnimationPose::blend` 打断点验证 `sum_weight == 0` 分支和 `m_weight` 累加重算是否符合预期
- [ ] 记录实现思路（准备写入报告）并录制“从走路过渡到跑步”演示片段

---

## 6. 延伸思考（做完后再想）

- 本框架用的是 `Quaternion::nLerp`，它和 `sLerp` 在多段动画增量混合时有什么区别？（提示：看看 [quaternion.h](../engine/source/runtime/core/math/quaternion.h#L180-L208) 中的英文注释，关于交换律和速度均匀性。）
- 思考 `AnimationComponent::blend` 中所有 clip 共享同一个归一化进度 `desired_ratio`（相位同步）有什么好处与局限？如果走路周期和跑步周期的左右脚相位没对齐会发生什么？
