# 目标 3：实现物理角色控制器（`CharacterController::move`）

> **对应作业要求**：PA03 第三部分（50 分：水平挡墙 25 分 + 空中撞墙正常下落 25 分；碰墙滑行/上台阶等为选做进阶）
> **核心改动文件**：[character_controller.cpp](../engine/source/runtime/function/controller/character_controller.cpp#L30-L95)
> **参考 PDF**：[PA03_Animation_and_Physics.pdf](https://cdn.boomingtech.com/games104_static/upload/PA03%EF%BC%9AAnimation%20and%20Physics.pdf)（第 8–12 页）

---

## 1. 任务目标与验收效果

改写 `CharacterController::move(const Vector3& current_position, const Vector3& displacement)`，利用 `PhysicsScene` 提供的场景查询接口（主要是 `sweep`，也可以结合 `raycast`），实现更真实的角色物理交互：

1. **[必做 · 25 分] 水平移动时可以被墙壁挡住**：向墙壁行走或奔跑时不会穿墙而过。
2. **[必做 · 25 分] 跳起后空中碰到墙壁可以落回地面**：修正当前版本“下落阶段碰到墙壁会卡在墙上掉不下来”的问题，同时保持原有的“可以跳上平台/楼梯”能力不被破坏。
3. **[选做 · 进阶推荐] 碰撞墙壁时自动修正方向沿墙滑行（Wall Sliding）**：斜着撞向墙面时不会直接卡停，而是沿墙面切线方向顺滑移动（注：PDF 提交说明的演示视频里也提到了这个效果，很值得挑战！）。

---

## 2. 先理清物理坐标系、胶囊体与调用链（必读代码）

动手修改前，请务必读懂以下 4 个文件，避免凭直觉写错方向或偏移：

1. **输入 → Motor → Controller 链路**：[motor_component.cpp](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L129-L237)
   - 看清楚 `MotorComponent` 如何维护 `m_jump_state`（`idle` / `rising` / `falling`）以及如何依赖 `m_controller->isTouchGround()`：
     - 第 140–143 行：如果处于 `idle` 但 `isTouchGround() == false` → 转入 `falling`（比如走下平台边缘）。
     - 第 230–233 行：如果处于 `falling` 且 `isTouchGround() == true` → 回到 `idle`（判定落地）。
2. **角色胶囊体的几何定义**：[character_controller.cpp](../engine/source/runtime/function/controller/character_controller.cpp#L12-L28)
   - Pilot 引擎是 **Z 轴向上**（`UNIT_Z` 为上，`NEGATIVE_UNIT_Z` 为下，X/Y 为水平面）。
   - `m_rigidbody_shape.m_local_transform` 已经把胶囊体在局部空间中向上抬了 `half_height + radius`，并绕 X 轴旋转 90° 使胶囊体竖直立起。
   - 因此 `current_position` 代表角色**脚底中心点**，传给 `sweep` 的 `shape_transform` 只需要用脚底世界坐标构造即可（`PhysicsScene::sweep` 内部会自动右乘 `m_local_transform`）。
3. **场景查询接口的实际实现**：[physics_scene.h](../engine/source/runtime/function/physics/physics_scene.h#L24-L84) 和 [physics_scene.cpp](../engine/source/runtime/function/physics/physics_scene.cpp#L200-L328)
   - 仔细阅读 `PhysicsHitInfo` 包含的 4 个字段：`hit_position`、`hit_normal`、`hit_distance`、`body_id`。
   - 仔细阅读 `PhysicsScene::sweep` 返回的 `out_hits` 是按什么排序的（第 284 行 `collector.Sort()` → 按 `hit_distance` 从近到远）。
4. **当前骨架代码的分阶段思路**：[character_controller.cpp](../engine/source/runtime/function/controller/character_controller.cpp#L30-L95)
   - 骨架已分为三个部分：
     1. 接地检测（更新 `m_is_touch_ground`）
     2. `vertical pass`（竖直方向 `sweep`）
     3. `side pass`（水平方向 `sweep` —— 目前被注释掉了）

---

## 3. 核心问题拆解与引导思考（不剧透答案）

### 思考 1：补全 `side pass` 时，4 个参数应该怎么填？
看 [character_controller.cpp](../engine/source/runtime/function/controller/character_controller.cpp#L79-L92) 被注释掉的骨架：
- **`[0]`（起始变换 `shape_transform`）**：在 `vertical pass` 结束之后，角色的 Z 位置已经变到了 `final_position`！如果你仍然用旧的 `world_transform`（还在 `current_position`）去做水平 `sweep`，在跳上平台边缘或空中下落时会发生什么错位？应该用哪个位置构造 `side pass` 的起始变换？
- **`[1]`（扫描方向）与 `[2]`（扫描长度）**：水平位移 `horizontal_displacement` 对应的单位方向和长度分别是什么？
  - **边界检查**：当玩家没按方向键、`horizontal_displacement.length() == 0`（或极小）时，还有必要执行水平 `sweep` 吗？如果传长度为 0 给 `sweep` 会有什么后果？
- **`[3]`（命中后的位移）**：如果只做“撞墙停住”，最多能走多远？但如果真的走到恰好 `hit_distance`（与墙面距离为 `0`），下一帧会发生什么？——请接着看思考 2！

### 思考 2：为什么“跳起后空中碰到墙壁会卡在墙上”？（最核心难点！）
请先用原版（或只补了最简单 `side pass` 的版本）在编辑器里**实测复现**“跳起撞墙卡住”的现象，然后结合代码分析背后**两层原因**：

1. **根因 A：零间隙贴墙 / 轻微穿透导致的下一帧 `sweep` 误判**
   - 当角色水平移动贴到墙面（`hit_distance` 处，甚至因浮点误差轻微嵌入墙体）后，下一帧开始时，角色胶囊体已经和墙壁接触/重叠。
   - 这时执行：
     - `m_is_touch_ground = physics_scene->sweep(..., NEGATIVE_UNIT_Z, 0.105f, hits)`
     - 以及 `vertical pass` 向下 `sweep`
   - Jolt 的 `CastShape` 一旦检测到起始状态就已经和墙壁接触/穿透，就会直接命中那面**垂直的墙**，并且返回 `hit_distance ≈ 0`！
   - 连锁反应：
     - `vertical pass` 以为脚下立刻撞到地面，于是竖直位移变成 `0`（掉不下去）；
     - 同时 `m_is_touch_ground` 被错判成 `true`，`MotorComponent` 把 `m_jump_state` 切回 `idle`（重力停止累积）！
     - 于是角色就死死粘在墙上了。

2. **根因 B：没有区分“撞到的是地面/天花板”还是“擦到的是垂直墙面”**
   - 看看 `PhysicsHitInfo` 里的 **`hit_normal`**！
   - 当胶囊体碰到一个表面时，**地面/平台表面**的法线与 `Vector3::UNIT_Z` 夹角接近 0°（或 180°，取决于法线正负方向），而**垂直墙壁**的法线几乎是水平的（与 `UNIT_Z` 垂直，点积接近 0）！
   - 沿着这个思路思考：
     - 思路方向 1：**保持极小的离墙间隙（Skin Width / 回退安全距离）**，或微调胶囊体/偏移策略，尽量不让胶囊体与墙体处于 0 距离穿透状态。
     - 思路方向 2：**利用 `hit_normal` 过滤命中结果**——在接地检测（`m_is_touch_ground`）与 `vertical pass` 中，遍历 `hits`，只把“真正朝上/朝下（法线 Z 分量足够大，或夹角小于坡度阈值）”的碰撞当成地面或天花板，忽略侧面墙体的擦碰！
     - 思路方向 3：**检查检测顺序与起始微抬**——注意骨架第 39 行接地检测前先把 `world_transform` 向上抬了 `0.1f` 再向下扫 `0.105f`，思考为什么它要这么做？如果 `vertical pass` 或 `side pass` 起点贴地（`z` 距离地面为 `0`），水平 `sweep` 会不会反而把脚下的**地面**给扫到了？
       - **停下来想一想这个问题！这是非常经典的坑！** 如果你站在地板上（脚底和地板距离 = 0），做水平 `sweep` 时把脚下的地板也当成“前面撞到墙了”，你就会寸步难行！该怎么避免水平 `sweep` 被脚底地板挡住？（提示：同样可以从“微抬起点”和/或“用 `hit_normal` 区分墙面与地板”两个角度思考！）

### 思考 3（选做进阶）：如何实现碰墙后沿墙面滑行（Wall Sliding）？
当你已经实现“水平挡墙 + 空中撞墙正常下落”后，如果想让操作手感更像真实游戏（斜着撞墙能顺着墙滑）：
1. 设本帧期望水平位移为 $\vec{d}$，水平 `sweep` 在距离 `hit_distance` 处命中墙面（法线为 $\vec{n}$）。
2. 先走完安全的那一段距离（记得考虑留一点离墙间隙，避免下一帧嵌墙）。
3. 剩下的未完成水平位移是 $\vec{d}_{\text{rem}}$。把 $\vec{d}_{\text{rem}}$ **去掉沿墙面法线（水平分量）的投影**，就得到了沿墙面切线方向的滑行位移 $\vec{d}_{\text{slide}}$。
   - 看看 [vector3.h](../engine/source/runtime/core/math/vector3.h#L429) 里已经提供了 `Vector3::project(normal)`，核对它的数学公式是否需要保证 `normal` 是单位向量且在水平面上。
4. **进阶陷阱**：算出 $\vec{d}_{\text{slide}}$ 后能直接加到 `final_position` 吗？
   - 想一想如果你在 **L 形墙角**（两面墙交界处），沿着第一面墙滑行时可能会一头扎进第二面墙！所以滑行位移也应该再做一次 `sweep`（或者写成最多 2–3 次迭代的循环，类似经典 *Collide and Slide* 算法）。

---

## 4. 真实代码里的 4 个大坑（强烈建议先核对！）

1. **大坑 1：`hit_normal` 的正负方向与直觉相反！**
   - 查看 [physics_scene.cpp](../engine/source/runtime/function/physics/physics_scene.cpp#L297)：`hit.hit_normal = toVec3(sweep_result.mPenetrationAxis.Normalized());`
   - 再去查 Jolt 头文件里的官方注释：[CollideShape.h](../engine/3rdparty/JoltPhysics/Jolt/Physics/Collision/CollideShape.h#L42)！
   - 读完那行注释你会发现：**`mPenetrationAxis` 的方向和通常理解的“表面外法线”刚好相反**（它指向被撞物体内部 / 把 Shape 2 推离冲突的方向）。
   - 做任何涉及 `hit_normal` 符号的判断（比如点积判断正负、沿着法线推离墙面）之前，**务必先用断点或日志打印实际碰撞墙面与地面时的 `hit_normal` 数值**！
2. **大坑 2：不要直接照抄 `PhysicsScene::isOverlap` 而不检查源码**
   - 如果你打算用 `isOverlap`，先看一眼 [physics_scene.cpp](../engine/source/runtime/function/physics/physics_scene.cpp#L309-L326)：它算出了 `shape_global_transform` 却把 `global_transform` 传给了 `CollideShape`，少了胶囊体的局部变换偏移！因此本题优先使用 `sweep`（或 `raycast`）。
3. **大坑 3：`sweep` 传入零长度或零方向向量**
   - 当 `vertical_displacement` 或 `horizontal_displacement` 长度为 `0` 时，`normalisedCopy()` 是 `(0,0,0)`。在调用 `sweep` 前加上长度阈值判断（如 `length() > 1e-5f`），既省性能又避免 Jolt 退化查询。
4. **大坑 4：开启 Jolt 物理调试渲染器来“看见”碰撞体**
   - 调试物理最怕“盲人摸象”。你可以用下面命令开启引擎内置的物理线框调试，直接看到场景中墙壁、平台和楼梯的真实碰撞盒位置：
     ```powershell
     cd games104/homework03-animation-physics
     cmake -S . -B build -DENABLE_PHYSICS_DEBUG_RENDERER=ON
     ```
   - （注意：如果开启后 `TestFramework` 也触发类似 Jolt 的 `/WX` 警告，参考 [CMakeLists.txt](../engine/3rdparty/CMakeLists.txt#L61-L78) 给 `TestFramework` 同步加 `/W4 /WX-` 即可。）

---

## 5. TODO List

- [ ] 阅读 [character_controller.cpp](../engine/source/runtime/function/controller/character_controller.cpp)、[motor_component.cpp](../engine/source/runtime/function/framework/component/motor/motor_component.cpp#L129-L237) 和 [physics_scene.cpp](../engine/source/runtime/function/physics/physics_scene.cpp#L249-L303)
- [ ] 阅读 [CollideShape.h](../engine/3rdparty/JoltPhysics/Jolt/Physics/Collision/CollideShape.h#L40-L45)，并用断点/日志实测一次撞墙和落地时的 `hits[i].hit_normal` 与 `hit_distance`
- [ ] 在改动前先运行现有版本，亲眼复现一次“穿墙”和“跳起下落贴墙卡住”的现象
- [ ] **阶段一（25 分）**：实现水平移动的 `side pass` 碰撞检测
  - [ ] 正确更新 `side pass` 的起始变换位置，避免与 `vertical pass` 脱节
  - [ ] 处理水平位移长度为 0 的边界情况
  - [ ] 确保在平地正常行走时不会被脚下的地面误挡
  - [ ] 验收：正面/斜向走向墙壁与柱子时被稳稳挡住，不会穿模
- [ ] **阶段二（25 分）**：解决“跳起空中撞墙卡墙”问题
  - [ ] 解决接地检测（`m_is_touch_ground`）与 `vertical pass` 把垂直墙面误判为地面的问题
  - [ ] 处理贴墙间隙或法线过滤，确保贴墙起跳/助跑撞墙后在重力作用下顺滑落回地面
  - [ ] 回归测试：仍然可以正常跳上楼梯/平台，走下平台边缘能正常触发下落
- [ ] **阶段三（选做进阶）**：实现沿墙滑行（Collide & Slide）
  - [ ] 推导剩余位移在墙面切线上的投影，并用二次 `sweep`（或小循环）防止墙角穿透
  - [ ] 在斜向撞墙和 90° 墙角处反复测试不卡死、不穿墙
- [ ] 综合压力测试（5 大场景）：
  - [ ] 平地直走 / 奔跑撞墙
  - [ ] 贴墙原地起跳并下落
  - [ ] 助跑起跳在上升阶段和下落阶段分别撞墙
  - [ ] 跳上平台 / 楼梯并在边缘走下
  - [ ] 墙角连续移动与跳跃
- [ ] 整理 `CharacterController::move` 实现思路与代码截图（写入报告），并录制物理交互演示视频

---

## 6. 延伸思考（做完后再想）

- **Auto-stepping（自动上矮台阶）**通常是怎么和 `vertical pass` + `side pass` 配合的？（提示：水平撞到矮障碍时，尝试“先向上抬一个最大步高 → 水平前进 → 再向下贴地”，如果能走通且落点合法就采用，否则退回普通碰墙处理。）
- 如果场景里以后加入了**斜坡**，你用来区分“可站立地面”与“不可攀爬陡壁”的 `hit_normal` 阈值对应的是什么物理概念？（提示：最大可攀爬坡度角 $\theta_{\max}$ 与 $\cos\theta_{\max}$！）
