# Survive（测试版）

🌐 [🇬🇧 English](README.md) · [🇷🇺 Русский](README.ru.md) · **🇨🇳 中文** · [🇯🇵 日本語](README.ja.md) · [🇫🇷 Français](README.fr.md) · [🇪🇸 Español](README.es.md) · [🇩🇪 Deutsch](README.de.md) · [🇮🇹 Italiano](README.it.md) · [🇵🇱 Polski](README.pl.md) · [🇰🇷 한국어](README.ko.md) · [🇸🇦 العربية](README.ar.md)

> 英文文档的中文翻译。命令、路径和文件名保持原样。

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz" title="下载 Linux 版"><img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="56" height="56"></a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip" title="下载 Windows 版"><img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="56" height="56"></a>
</p>

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz"><img src="https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD_Linux_%E7%89%88-x86__64-1f6f43?style=for-the-badge&logo=linux&logoColor=white" alt="下载 Linux 版"></a>
  &nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip"><img src="https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD_Windows_%E7%89%88-x86__64-0078d6?style=for-the-badge&logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyBmaWxsPSIjZmZmZmZmIiByb2xlPSJpbWciIHZpZXdCb3g9IjAgMCAyNCAyNCIgeG1sbnM9Imh0dHA6Ly93d3cudzMub3JnLzIwMDAvc3ZnIj48dGl0bGU%2BV2luZG93cyAxMTwvdGl0bGU%2BPHBhdGggZD0iTTAsMEgxMS4zNzdWMTEuMzcySDBaTTEyLjYyMywwSDI0VjExLjM3MkgxMi42MjNaTTAsMTIuNjIzSDExLjM3N1YyNEgwWm0xMi42MjMsMEgyNFYyNEgxMi42MjMiLz48L3N2Zz4%3D&logoColor=white" alt="下载 Windows 版"></a>
</p>

> [!NOTE]
> **支持的平台：<img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="20" height="20"> 和 <img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="20" height="20">。** 便携包中已包含预编译的 Rust 引擎（Windows 版本还附带便携式 Ruby 3.3 运行时）。点击上方按钮即可下载对应系统的压缩包。

## 目录

- [快速开始](#快速开始)
- [便携包](#便携包)
- [操作](#操作)
- [玩法](#玩法)
- [保存与持久化](#保存与持久化)
- [渲染与性能](#渲染与性能)
- [设置与本地化](#设置与本地化)
- [平台支持](#平台支持)
- [开发](#开发)
- [环境变量](#环境变量)

## 快速开始

**需求**

- **CRuby 3.3**（MRI），不需要 JRuby 或 Java。
- **Rust 引擎**：Linux x86_64 已附带 `vendor/linux-x86_64/survive_engine.so`，也可本地构建。
- **Python 3**（可选）：后台训练怪物寻路模型。
- **Vulkan**（可选）：GPU 渲染世界。
- **GTK3 + Cairo**（Linux/BSD）：启用原生 Cairo 绘制。

**运行**

```sh
bash bin/run          # Linux / macOS
bin\run.bat           # Windows
```

启动脚本会查找 CRuby，优先使用 `rust_engine/target/release/` 或 `vendor/<os>-<arch>/` 中的引擎，并通过 Bundler 安装缺失的 gem。引擎文件名：`survive_engine.so`、`survive_engine.dylib`/`.bundle`、`survive_engine.dll`。

**构建引擎**

```sh
bash bin/build-rust-engine        # Linux / macOS
bin\build-rust-engine.bat         # Windows
```

需要 Rust（`cargo`）、C 编译器/链接器（Ubuntu/Debian 的 `build-essential`、macOS 的 Xcode 命令行工具、Windows 的 Visual Studio C++ 工具）、CRuby 头文件和 `libclang`（路径不标准时设置 `LIBCLANG_PATH`）。脚本会显式选择 CRuby，在缺少 `cc` 时回退到可用链接器，将源码路径重映射为 `/build`（二进制中不含个人路径），缺少编译器时给出安装提示。

**手动安装 gem**

```sh
bundle install
PATH="/usr/bin:/bin:$PATH" BUNDLE_PATH="$HOME/.local/share/gem/bundle/cruby/3.3.0" \
  /usr/bin/bundle3.3 install
```

## 便携包

```sh
bash bin/package-release           # Linux / macOS
bin\package-release.bat            # Windows
```

输出：

- `dist/SurviveGame-<os>-<arch>/` — 可直接复制的文件夹；
- `dist/SurviveGame-<os>-<arch>.tar.gz` 与 `.zip`（Linux/macOS）；
- `dist/SurviveGame-windows-<arch>/` 与 `.zip`（Windows）。
- **桌面应用**：`SurviveGame`（Linux）、`SurviveGame.exe`（Windows）、`SurviveGame.app`（macOS 应用包，含 `Info.plist`、`AppIcon.icns` 和 `Contents/MacOS/SurviveGame`）。
- **引擎随包**：`vendor/<os>-<arch>/` 存放 Linux、Windows 和 macOS 的预构建引擎；`bin/build-vendor`（Windows 为 `bin\build-vendor.bat`）更新当前系统引擎，CI `.github/workflows/vendor.yml` 构建所有平台的引擎与桌面应用。
- **在 Linux 上构建 Windows 版**：`bash bin/package-release-windows` 交叉构建 `dist/SurviveGame-windows-x86_64/`（预构建的 `vendor/windows-x86_64/survive_engine.dll`、`SurviveGame.exe`、便携式 Windows Ruby 3.3 和 Windows gem），`bash bin/run-wine` 通过 Wine 启动。 `bash bin/build-rust-engine-windows` 在 Linux 上用 MinGW-w64（UCRT）重新构建 `vendor/windows-x86_64/survive_engine.dll`。

包内只包含应用（`lib`、`assets`、`locales`、`bin`、测试、README、Gemfile）、Rust 源码、对应平台的预编译引擎（`vendor/<os>-<arch>/`）和 Ruby gem 包（`vendor/gems/`）。不会包含 `.idea`、`.dsh`、`.vscode`、`.gigacode`、`.run` 或 `rust_engine/target`；脚本会剥离本地路径并检查包内不含开发者主目录路径。解压到任意位置后运行 `bash bin/run` 或 `bin\run.bat`。

包与平台相关（引擎与原生 gem 按目标系统/架构和 Ruby ABI 构建）：Linux/macOS 运行 `bash bin/package-release`；Windows 运行 `bin\package-release.bat`（收集 `vendor\windows-<arch>\survive_engine.dll` 和 Windows gem，再用 PowerShell 打包 ZIP）。

## 操作

| 操作 | 按键 |
| --- | --- |
| 移动（含斜向） | `WASD` 或方向键 |
| 奔跑 | 按住 `Alt` |
| 采集 / 攻击 / 使用物品 | 左键点击附近物体或怪物 |
| 放置 / 点火 / 烹饪 / 上船 / 进食 | 右键（在角色上按住右键进食） |
| 打开背包 | `E` |
| 选择快捷栏 | 点击或 `1`–`9` |
| 吃下当前食物 | `F` |
| 采集最近灌木 / 挖掘最近石头 | `I` |
| 用现有材料制作斧头 | `C` |
| FPS 计数器（左上角） | 始终开启 |
| 缩放镜头（最大视野扩大一倍） | `Z` 或鼠标滚轮 |
| 暂停菜单 / 控制设置 / 世界列表 | `Escape` |

可在暂停菜单中重新绑定按键（选择动作后按拉丁字母或数字，`Escape` 取消）；若按键已占用则交换绑定。方向键始终可用于移动。绑定保存在 `$XDG_CONFIG_HOME/survive/controls.json`（或 `~/.config/survive/controls.json`）。

## 玩法

### 世界与模式

- **创建世界**：季节、月份、时间段、昼夜与季节长度、世界类型、资源/动物/怪物密度、游戏模式、难度、初始结构（未点燃的营火）、奖励箱、死亡保留背包、世界名称。
- **模式**：生存、创造、冒险。创造模式下生命和饥饿保持满值，免疫饥饿、溺水与温度伤害，隐藏状态条（暂无限量物品栏）。冒险模式禁止采集和狩猎，但可以自卫。
- **种子与生成**：种子决定地形与资源，同种子的不同世界 ID 不同。Rust 引擎并行生成确定性 8×8 区块，保留 5×5 活动窗口（最多缓存 256 个区块），坐标限制 ±1,000,000,000。游戏地图暂不与生成 PNG 预览一致。
- **世界列表**：SQLite 文件 `$XDG_DATA_HOME/survive/worlds.sqlite3`（或 `~/.local/share/survive/worlds.sqlite3`）。删除世界会清理状态、子区块缓存和预览并压缩数据库。

### 采集、动物与食物

- 点击灌木 1 次获得浆果；点击树木 5 次获得木头和苹果；点击石头 5 次获得石头（有镐时 2 次）。进度会保存。
- 铁矿石产出 2 石头 + 1 铁；铁镐一击挖矿。手持斧或镐还能提高对动物的伤害。
- 和平动物每秒移动一次，会吃草，被攻击后逃跑。点击 3 次获得生肉；用剪刀可获得羊毛。生肉恢复 8 饥饿，熟肉恢复 25。
- 进食还会按恢复的饥饿值比例治疗。饥饿 ≥ 50 且体温安全时，生命会缓慢恢复。
- 每 40 次成功动作消耗 1 点饥饿（包括行走）；饥饿耗尽会扣血。

### 背包与合成

按 `E` 打开三栏界面：左侧配方书；中间 3×3 合成格、结果格、27 个背包格和快捷栏；右侧角色面板（角色图像、副手「ВТОРАЯ РУКА」、四个护甲槽「БРОНЯ」：头盔、胸甲、护腿、靴子）。

- 左键拾取/放置/合并/交换；右键拿一半或放一个；按住左键可拖动。
- 按住右键移动可向经过的槽位各放一个物品。
- 合成结果可像普通物品一样移到光标（需空光标）；配方可在网格内平移和镜像。
- 唯一物品（工具、打火机、剪刀、各护甲件）只能拥有一件；护甲槽只接受对应部件。
- 背包、副手、合成格、选择栏和光标都会保存；旧布局会自动迁移（旧的单个 `wool_armor` 变为胸甲）。

基础配方（3×3，每个标记消耗一个物品）：

```text
Stone axe (1 axe)      Stone pickaxe (1 pickaxe)    Iron versions
stone stone .          stone stone stone            replace stone with iron
wood  wood  .          .     wood  .                 in the same pattern
.     wood  .          .     wood  .
```

```text
Planks (4)      Campfire (1)          Lighter (1)    Oar (1)          Boat (1)
wood  .  .      stone . stone         stone  .  .    .  planks .      oar    .  .
.     .  .      .     .     .         planks .  .    .  planks .      planks .  planks
.     .  .      planks planks planks  .      .  .    .  .      .      planks planks planks
```

暂无独立工作台。制作船会消耗船桨，需要再做一个来掌舵。

煤矿与铁矿相似：用镐开采会掉落煤和石头。煤和一块木板可在合成格中制作四支火把。

### 剪刀、羊毛与护甲

```text
Iron shears (1, 2 iron ingots):
. . iron
. iron .
. . .
```

将剪刀放在快捷栏并左键点击相邻的羊：获得 1–3 羊毛，羊受到惊吓但不会死亡，被标记为已剪毛，并切换为剪毛后的图像（粉色皮肤、较瘦、无羊毛）。60 个游戏刻（1 分钟）后羊毛重新长出；计时器随动物与区块缓存一起保存。

羊毛护甲为四件套（Minecraft 风格配方）：

| 部件 | 花费 | 形状 |
| --- | --- | --- |
| 羊毛头盔 | 5 羊毛 | `XXX / X.X` |
| 羊毛胸甲 | 8 羊毛 | `X.X / XXX / XXX` |
| 羊毛护腿 | 7 羊毛 | `XXX / X.X / X.X` |
| 羊毛靴子 | 4 羊毛 | `X.X / X.X` |

整套需要 24 羊毛。每件都是唯一物品，只能放进对应护甲槽并随背包保存。

### 营火、船与旅行

- 右键在相邻空格放置营火；选择打火机右键点燃；选择生肉右键开始烹饪，5 秒后右键取走熟肉。只有营火在玩家附近的活跃区块中才会继续烹饪。
- 探索会确定性地生成浅河、湖泊和海洋。河流可步行通过；在湖泊/海洋中不坐船每秒损失 5 点生命，暂停时停止受伤。
- 选择船右键点击相邻水面放置，右键点击船登船；用移动键划船，右键点击角色在空闲相邻岸边下船。冰面可防止溺水并让步行减速 80%，船仍可正常行驶。
- 将火把选入快捷栏（或放在副手）时会在玩家手中燃烧：像篝火一样照亮道路（半径更小），只能略微取暖（远比篝火弱），并驱赶敌对生物。用打火机点击已点燃的篝火可将其熄灭。
- 帐篷用羊毛按三角形合成（上排三块羊毛，中间和下方各一块），右键放在相邻空格，左键收回。右键点击帐篷会让玩家钻进去睡觉：屏幕变为纯黑（黑色背景上只保留顶部时钟和状态栏），时钟指针快速转过 8 个游戏小时，然后玩家醒来（只能在 20:00 之后上床睡觉）。玩家钻进帐篷时的体温会被保存，睡眠期间保持不变。睡眠期间不会生成新怪物；现有的动物和敌对生物由 C 睡眠策略传送到它们本应到达的位置（一次 C 模拟，不影响 FPS）；敌对生物在清晨按原有规则消失。

### 怪物与寻路

- 僵尸、骷髅、蜘蛛、吸血鬼夜间出现，靠近并近战攻击。吸血鬼最强，僵尸和骷髅较弱。难度影响伤害；和平难度不生成敌对生物。黎明或距离过远时消失。
- 生成只发生在活跃区块内完全可见的空地，且距离玩家至少 3 格。和平动物最多每 10 秒一只（上限 8/12/16）；敌对生物上限 4/6/8，生成间隔 8/5/3 秒。
- 怪物决策来自小型 C11 模块（局部转向，无全局寻路），Rust 负责校验和落点。每种怪物都有多方向 2D 动画（行走、攻击、受伤、死亡）。
- 后台 Python 3 训练共享寻路模型（5×5 地图、Dijkstra 标签、平均感知机）。权重缓存在 `$XDG_CACHE_HOME/survive/navigation`（或 `~/.cache/survive/navigation`），带独占锁、原子替换，以及覆盖训练脚本与 `mob_learning.py` 的 SHA-256 校验。Rust 提供 9×9 视野，C 搜索可达格，排序模型在等代价路径中选择。无模型或出错时使用原策略。详见 `rust_engine/native/NAVIGATION.md`。 另一个 Python 脚本为敌对生物训练避火模型（离开篝火和玩家火把的光照区域）：`rust_engine/native/train_fire_avoidance.py` 将权重缓存到 `$XDG_CACHE_HOME/survive/fire_avoidance`，C 策略直接使用训练好的权重并用滞后机制平滑选择，使怪物平稳离开光照区而不乱窜。
- 敌对生物惧怕火焰：会逃离点燃的篝火和手持火把的玩家，绝不进入被火光照亮的区域；动物也会避开点燃的篝火。怪物朝左的帧是真正的水平镜像，因此任何方向都不会倒立。

### 季节、天气与温度

- **时钟**：一个游戏日 4 分钟；默认季节 30 天（3 个月）；一天各时段长度为随季节平滑变化的权重（春晨、夏日、秋暮、冬夜）。时间、日历和年份（1 月 1 日递增）都会保存。暂停时世界停止，打开背包时动物和烹饪继续。
- **树叶与降水**：每棵树有固定的秋色（黄、橙、红）。9 月初树叶仍为绿色，入秋后变黄、变红，并在 10 月逐渐落叶；4 月树叶同样逐渐长回，到 5 月恢复满冠。冬季保持沃罗涅日型温和气候（寒冷多雪的冬季、多雨开花的春季、多风干燥的秋季），而夏季则如沙特阿拉伯般酷热干燥：6–8 月滴雨不下，只有烈日（+40…+50 °C）。天气由种子和日期确定。
- **树冠积雪与落叶**：降雪时雪也会落在树冠和灌木上（气温高于零度时融化，越暖越快，+10 °C 及以上立即消失）。落叶与游戏世界中的树木绑定，而不是与屏幕绑定；落到地面的树叶会保留 4 天，之后再用 4 天变干枯发褐，然后消失。
- **积雪**：只有下雪时（气温低于零度）才会出现积雪，并一点一点逐渐累积；不下雪时地面不会积雪（在 11 月至 4 月开始的雪季世界一开始就有积雪）；气温为正时积雪即消融，越暖越快（下雨更快），+10 °C 及以上瞬间消失；5 月完全消失。雪是独立几何模型层（浅蓝雪块、带阴影的雪堆、玩家/动物/敌对生物脚印）；脚印会随时间淡出并在融雪时消失。
- **温度**：冬季空气在 1 月中旬迅速降至 -20 °C（12 月 1 日和 2 月底仍约为 -5 °C）；5 月和 9 月保持经典温度（5 月最后一天和 9 月 1 日为 +22 °C）。6 月 1 日气温已达 +25 °C，随后平滑而迅速地升到 7 月的 +45 °C，7 月中旬达到 +50 °C，8 月 10 日回落到 +25 °C，9 月 1 日回到 +22 °C。中暑现在从 +25 °C 就开始（原来是 +35 °C）：低于 0 °C 或达到 +25 °C 超过 15 秒后，每 5 秒损失 2 点生命；创造模式免疫。
- **羊毛护甲**：每件始终增加保暖（头盔 +5 °C、胸甲 +10 °C、护腿 +7 °C、靴子 +3 °C）。整套 +25 °C 并提供 +5 °C 舒适下限，加热速度随套数增加。该加成在任意气温下生效，因此非严寒天气穿羊毛护甲会升温超过 +25 °C 并中暑；脱下后体温回落。暂无庇护所。
- **粒子**：雨为多层密集斜向雨丝，长度、速度、透明度各异；雪为不同大小的分层雪花，摆动漂移，近处雪花有明亮核心。密度随窗口面积和「Частицы」设置缩放，并以少量 Cairo 路径批量绘制。
- **太阳阴影**：按游戏时间东升、经南、西落；夏季更高（7 月约 60°），冬季更低（1 月约 30°）。阴影在日出日落时淡入淡出，不互相重叠，夜晚消失。 阴影会重现自身物体的轮廓：生物投下与自己形状相同的影子，树木投下树冠和树干的影子。
- **夜晚与篝火光照**：清晨和傍晚是薄暮，夜晚最暗。点燃的篝火会在夜色中切出一个亮度半径：火堆周围明亮如昼，随距离增加黑暗平滑回归（半径为此前光晕的两倍，场景上不再叠加彩色光斑）。在 Vulkan 路径中，夜色与篝火光圈由片元着色器计算，因此点燃篝火不会增加 Cairo 开销。

## 保存与持久化

- **后台写入**：每次变化都会将快照排队到后台 SQLite 写入，未写入的快照会合并；「Сохранить и выйти」和关闭窗口会等待最新快照。保存失败时游戏暂停并提供重试。
- **区块存储**：每个 8×8 区块分为四行 4×4 子区块，只写入发生变化的行。实体、敌对生物、采矿、营火、船、掉落物、水、海岸线和活动雪地脚印等字段按子区块拆分、记录顺序并用 zlib 压缩。
- **Rust 区块缓存**：活跃实体/采矿/雪地脚印保存在引擎中；离开 5×5 活动窗口的区块会压缩存入缓存（含 `animals`、`iron_ore`、`tree_colors`、`snow_tracks`）。缓存同样按子区块拆分，只重写变化部分。
- **迁移**：旧存档加载时自动迁移（副手和护甲槽、旧版 `wool_armor`、雪层与脚印）；旧的 `world.json`/`game-state.json` 会导入 SQLite 并保留为备份。
- **死亡**：点击「Возродиться」在出生点附近满状态复活。默认背包会掉落在死亡位置，可在同格或相邻格拾取（需能容纳全部掉落，唯一工具不会复制）。「Сохранять инвентарь」可禁用掉落，可在创建世界或「Редактировать」中修改。

## 渲染与性能

- **Vulkan 路径**（Linux/BSD + GTK/Cairo 且有 Vulkan）：地面、水/岸/冰与精灵以实例化四边形提交，离屏渲染后一次 Cairo 绘制到屏幕。雨滴、雪花和落叶同样是 GPU 实例，夜色与篝火光圈是同一着色器的 uniform 参数，因此降雪和点燃的篝火不会改变帧开销。图集 UV、静态地面层会被缓存，帧内存复用，雪层按状态/视窗在帧间缓存。
- **回退路径**：macOS/Windows 或没有 Vulkan 时使用 Cairo/Glimmer，玩法不变。
- **裁剪**：Rust 返回保守可见的实体/掉落物索引；在 GTK/Cairo 上还会有第二遍裁剪，跳过被不透明精灵像素完全遮住的物体（缓存 PNG 透明度，考虑绘制顺序和动画，玩家始终保留）。只过滤绘制列表，不影响模拟和存档。
- **性能指标**：CPU 动作吞吐约为原始的 5 倍（`bin/bench-cpu`）；GPU 帧耗时约为旧 Cairo 路径的 2.5 分之一（`bin/bench-frame`：Vulkan 0.77 ms + 1.00 ms 合成，对比 Cairo 2.48 ms）。
- **统计**：FPS 计数器始终显示在左上角，只展示一个 FPS 数值——真实渲染速度（游戏逻辑仍以 30 Hz 运行）。
- **刷新**：游戏逻辑以 30 Hz 运行，但世界中的画面会按帧开销允许的速度尽快重绘——左上角的 FPS 就是真实渲染速度，因此优化会直接体现在上面；静态或暂停画面不持续重绘；天气和落叶最高 15 Hz；如果安装了 Numo::NArray，雪层与脚印会以向量化计算（`SURVIVE_NO_NUMO=1` 可禁用）。JIT 在打开世界后延迟启用（`SURVIVE_JIT=0` 可禁用）。
- **资源**：离开世界时释放生成的树木、地面纹理和 Cairo 表面；游戏退出时停止并分离声音子进程。

## 设置与本地化

设置窗口（`lib/settings_window.rb`）包含常规、图形、音频、控制、语言和辅助功能。设置由 `lib/settings_manager.rb` 保存到 `$XDG_CONFIG_HOME/survive/settings.json`（或平台配置目录）并立即生效：全屏、提示、失焦暂停、渲染距离、粒子（最少/减少/全部）、平滑光照、音量、鼠标灵敏度、反转鼠标、自动跳跃、字幕、高对比度、屏幕震动和界面语言。

- 支持 **41 种语言**（`locales/*-language.json`），语言名称始终使用其自身拼写。
- 默认界面语言为俄语，游戏不会自动切换到西班牙语或其他语言。
- 语言文件只包含本地母语翻译；缺失键加载时回退到俄语源词典（英语使用完整词典），因此英语不会泄漏到其他语言。用 `ruby bin/check-locales` 校验。
- 音效与环境音由 `lib/sound_player.rb` 通过平台音频后端播放。

## 平台支持

`lib/platform.rb` 隔离了系统检测、原生库搜索（`.so`/`.dylib`/`.dll`、Homebrew）、配置/数据/缓存目录、可执行文件查找、音频后端和引擎库命名。

- **Linux/BSD**：有 Cairo 时使用 GTK/Cairo 原生绘制；自动注册 Wayland 桌面项与 `Game.png` 图标。
- **macOS/Windows**：使用 Glimmer/LibUI 绘制。启动脚本 `bin/run` / `bin/run.bat`；构建 `bin/build-rust-engine` / `.bat`；打包 `bin/package-release` / `.bat`。
- 图标为透明 PNG emoji 精灵：GTK 上由 Cairo 绘制，其他平台使用 Glimmer `image` 控件。

## 开发

```text
lib/          Ruby 游戏代码（会话、背包、渲染、菜单、设置）
locales/      JSON 本地化词典
assets/       精灵、图标、音效、地面纹理
rust_engine/  Rust 引擎（玩法、区块、可见性、Vulkan 渲染器）
bin/          启动、构建、打包、基准测试与资源生成脚本
test/         Minitest（Ruby）与 Python 寻路测试
```

**语言边界**

每种语言只有一项职责；游戏规则绝不放在 C 或 Python 层。

| 语言 | 职责 | 位置 |
| --- | --- | --- |
| **Ruby** | 游戏流程与界面：会话状态、背包与物品、合成配方、菜单、设置与本地化、保存调度、输入处理、HUD 绘制（Cairo/Glimmer）、音效播放 | `lib/`、`bin/`（Ruby 脚本） |
| **Rust** | 游戏引擎：状态与规则（`game/mod.rs`）、世界生成（`game/world.rs`）、天气、积雪与落叶（`game/weather.rs`）、区块打包（`game/storage.rs`）、怪物模拟、生成与睡眠快进（`game/ai.rs`）、玩家操作（`game/actions.rs`）、引擎测试（`game/tests.rs`）、Vulkan 渲染器（`renderer.rs`）、可见性剔除（`visibility.rs`）、Ruby FFI 入口（`lib.rs`） | `rust_engine/src/` |
| **C** | 仅低层怪物 AI：游荡/逃跑/吃草决策、使用 Python 训练权重的局部 Dijkstra 寻路与避火，以及该模型的稳定化（光照分级、迟滞）。不含游戏规则、渲染或模拟循环 | `rust_engine/native/mob_ai.c` + `mob_ai.h` |
| **Python** | 仅离线训练：拟合寻路与避火权重并缓存到 `$XDG_CACHE_HOME/survive/<model>/model.json`。共享感知机、锁、原子替换与缓存失效都在 `mob_learning.py` 中；摘要覆盖训练脚本与该模块，因此只有 Python 源码变化时才重新训练。缓存有效时 Ruby worker 直接安装权重，完全不启动 Python（约 0.3 ms，而非启动训练器） | `rust_engine/native/mob_learning.py`、`train_navigation.py`、`train_fire_avoidance.py` |

`bin/launcher-windows.c` 是 Windows 原生入口（`SurviveGame.exe` 启动 `bin\run.bat`），属于打包基础设施而非游戏逻辑。

**构建与测试**

```sh
bash bin/build-rust-engine
PATH="/usr/bin:/bin:$PATH" RUBY=/usr/bin/ruby \
  cargo test --release --manifest-path rust_engine/Cargo.toml

bash bin/check-locales
GEM_PATH="$HOME/.local/share/gem/ruby/3.3.0:$HOME/.local/share/gem/bundle/ruby/3.3.0" \
  /usr/bin/ruby test/shearing_armor_test.rb

/usr/bin/ruby bin/bench-cpu
/usr/bin/ruby bin/bench-frame
python3 test/mob_navigation_test.py
```

每个 `test/*_test.rb` 都是独立的 Minitest 测试集。未编译 YJIT/RJIT 的 CRuby 会自动退回解释器，测试仍然通过。

**重新生成资源**

- `ruby bin/build-animation-frames` — 玩家、动物及剪毛后的 `animal_sheared_*` 帧（需要 ImageMagick）。
- `ruby bin/build-leaf-sprites` — 树叶（ImageMagick）。
- `ruby bin/build-season-sprites` — 季节树木（ChunkyPNG + ImageMagick）。
- `ruby bin/build-hostile-sprites` — 敌对怪物帧（ChunkyPNG）。

角色、动物、物体和物品精灵均为原创 2D 插画。地面使用 Poly Haven 的 [Aerial Grass Rock](https://polyhaven.com/a/aerial_grass_rock) 缩放纹理（[CC0](https://polyhaven.com/license)）。

## 环境变量

| 变量 | 作用 |
| --- | --- |
| `SURVIVE_JIT=0` | 禁用延迟启用 YJIT/RJIT |
| `SURVIVE_STARTUP_TIMING=1` | 输出 Ruby 加载、窗口创建和首帧耗时 |
| `LIBCLANG_PATH` | 构建引擎时 `libclang` 路径 |
| `RUBY`, `CARGO`, `CC`, `CXX` | 覆盖脚本使用的工具链 |
| `BUNDLE_PATH` | 覆盖 Bundler 的 gem 目录 |
| `RAYON_NUM_THREADS` | 限制/覆盖 Rayon 线程数 |
| `WAYLAND_DISPLAY` | Linux 下用于选择 Wayland 窗口/图标路径 |
| `GDK_BACKEND` | 在 Wayland 会话中游戏会选择 X11（XWayland），避免分数缩放下渲染缓慢；可用 `GDK_BACKEND=wayland` 覆盖 |
| `SURVIVE_NO_NUMO` | 禁用雪层的 Numo::NArray 加速（回退到纯 Ruby 路径） |
