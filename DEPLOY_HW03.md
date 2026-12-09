# 作业 3（Animation & Physics）部署说明

本目录已经从 <https://github.com/Kriasua/MyPiccoloEngine> 克隆并构建完成，对应分支
`games104/homework03-animation-physics`（HEAD: `0ac0aa5`，文档提交）。

## 1. 本机构建环境

| 项 | 实际值 |
| :- | :- |
| 编译器 | Visual Studio Community 2026，MSVC 19.52（`E:\Applications\VS2026\VS2026`） |
| CMake | 4.3.1（VS 自带：`E:\Applications\VS2026\VS2026\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe`） |
| Windows SDK | 10.0.26100.0 |
| 图形 API | Vulkan（`C:\Windows\System32\vulkan-1.dll` 已存在），已验证在 RTX 3050 Laptop 上正常渲染 |
| 依赖 | 全部以源码形式内置在 `engine/3rdparty`（imgui / glm / glfw / spdlog / stb / tinyobjloader / JoltPhysics / VulkanSDK），不需要 vcpkg |

## 2. 构建（Release）

在仓库根目录 `D:\MyProjects\PiccoloEngine` 执行：

```powershell
$cmake = 'E:\Applications\VS2026\VS2026\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
& $cmake -S . -B build "-DCMAKE_POLICY_VERSION_MINIMUM=3.5"
& $cmake --build build --config Release -- /m
```

两次参数的原因：

- `-DCMAKE_POLICY_VERSION_MINIMUM=3.5`：CMake 4.x 默认拒绝 `cmake_minimum_required(VERSION 3.0/3.2)`
  这类老写法，而 `engine/3rdparty` 里的 glm、tinyobjloader 用的就是老写法。加这个参数让 CMake 4
  以兼容模式处理它们。**直接跑仓库自带的 `build_windows.bat` 会在这一步 configure 失败。**
- `-- /m` 交给 MSBuild 并行编译。

## 3. 为跑通构建所做的一处改动

`engine/3rdparty/JoltPhysics/Jolt/Core/JobSystemThreadPool.cpp` 顶部补了一行
`#include <chrono>`：

```cpp
JPH_SUPPRESS_WARNINGS_STD_BEGIN
#include <algorithm>
#include <chrono> // needed for std::chrono_literals (100us); newer MSVC STL no longer includes <chrono> via <thread>
JPH_SUPPRESS_WARNINGS_STD_END
```

原因：该文件用了 `this_thread::sleep_for(100us)`，但只靠 `<thread>` 间接引入 `<chrono>`。
VS2022 时代的 MSVC STL 里 `<thread>` 会带进 `<chrono>`，14.52（VS2026）不再带，于是报
`C3688: 文本后缀"us"无效`、`C2672: sleep_for 未找到匹配的重载函数`。
这不影响引擎逻辑，只是编译期兼容性修复，未提交（`git status` 里就这一个文件是 modified）。

## 4. 产物与运行

- 可执行文件：`bin\PilotEditor.exe`（构建后自动复制，资源同步到 `bin\asset`、`bin\resource`）
- 启动方式（**工作目录必须是 `bin`**，`PilotEditor.ini` 里的 `AssetFolder=asset` 是相对路径）：

```powershell
cd D:\MyProjects\PiccoloEngine\bin
.\PilotEditor.exe
```

或双击仓库根目录的 `run_editor.bat`。

- 用 Visual Studio 打开工程：`build\Pilot.sln`，启动项目已设为 `PilotEditor`。

## 5. 验证结果

- 构建：Release 全量通过，0 error（引擎和第三方库共 113 条 warning，均为类型收窄类告警，不影响运行）。
- 运行：`PilotEditor.exe` 启动后标题栏显示 `Pilot - 275 FPS` 左右，`World Objects` 列表、
  `Player` 角色和场景正常渲染（截图：`hw03-editor.png`）。
- 编辑器模式下组件 tick 白名单只放行 `TransformComponent` / `MeshComponent`，要看动画和角色
  控制器效果，需要在编辑器里点 **Play** 进入 Game Mode。

## 6. 作业里可能需要重新构建的场景

- 打开物理碰撞体线框调试（见 `hw03-guides/03_character_controller_physics.md` 第 4 节）：

  ```powershell
  $cmake = 'E:\Applications\VS2026\VS2026\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
  & $cmake -S . -B build-physics "-DCMAKE_POLICY_VERSION_MINIMUM=3.5" -DENABLE_PHYSICS_DEBUG_RENDERER=ON
  & $cmake --build build-physics --config Release -- /m
  ```

  用独立 `build-physics` 目录，避免把当前 `build` 的缓存改掉；产物同样是 `bin\PilotEditor.exe`
  （两套配置会互相覆盖，切换时重新构建即可）。

- Debug 配置：`& $cmake --build build --config Debug -- /m`（断点调试用）。
