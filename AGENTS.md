# Repository Guidelines

## Project Structure & Module Organization
This repository contains a Flutter client and a small Go backend.

- `lib/`: Flutter app code (`pages/`, `services/`, `providers/`, `widgets/`, `models/`).
- `test/`: Dart/Flutter tests, including widget and service tests (`*_test.dart`).
- `assets/`: app assets and site definitions (`assets/sites/` + generated `assets/sites_manifest.json`).
- `server/`: Go API service (`main.go`, `cmd/`, `migrations/`, `admin/`).
- Platform folders: `android/`, `ios/`, `linux/`, `macos/`, `windows/`, `web/`.

## Build, Test, and Development Commands
- `flutter pub get`: install Flutter dependencies.
- `flutter run`: run app in debug mode.
- `flutter build apk --release`: build Android release APK.
- `flutter analyze`: run static analysis with configured lints.
- `flutter test`: run all Flutter tests.
- `./generate_sites_manifest.sh`: regenerate site manifest after editing `assets/sites/*`.
- `cd server && go run .`: run backend locally.
- `cd server && go test ./...`: run backend tests.

## Coding Style & Naming Conventions
- Follow `analysis_options.yaml` (`flutter_lints`); keep analyzer warnings at zero.
- Use Dart formatting defaults (`dart format .`): 2-space indentation, trailing commas where helpful.
- File names: `snake_case.dart`; classes/enums: `PascalCase`; methods/variables: `camelCase`.
- Keep feature code grouped by domain (for example, adapter logic under `lib/services/api/`).

## PT Mate 信鸽视觉规范

以 [设计语言与三套原稿](design/home/README.md) 为基准，参看[大小屏评审稿](design/review/README.md)。主题与组件统一使用共享样式，保留原有站点能力和交互。

### 色彩与层次

| 用途 | 晴空 · 默认浅色 | 蓝天 · 可选浅色 | 月夜 · 默认深色 |
| --- | --- | --- | --- |
| 页头 → 页面背景 | `#FFDA50` → `#FFF6E9` | `#69C7FF` → `#EAF7FF` | `#151945` → `#0D1230` |
| 卡片、搜索框、次按钮 | `#FFFCF8` | `#FFFFFF` | `#1C2452` |
| 标题、主要图标 | `#101E46` | `#101E46` | `#FFF8EE` |
| 正文、统计数字 | `#343942` | `#303C4D` | `#E4E8FF` |
| 副标题、时间、提示 | `#606572` | `#536579` | `#BBC4E2` |
| 做种 ↑ / 下载 ↓ | `#238335` / `#BB5000` | `#167937` / `#B94B00` | `#85E991` / `#FFA451` |

- 光线从左上方照入。信鸽、云和纸飞机立体感最强，按钮次之。卡片圆角 16 dp，浅色用偏暖或偏冷的柔影（下移 2、模糊 8 dp、透明度约 10%），深色用 1 dp 蓝紫亮边。文字、数字保持平面。
- 使用略圆润的无衬线字体。页标题 22 sp / 700，资源标题 16 sp / 700，正文与副标题 14 sp / 400，统计和标签 12 sp / 500–600。速度、空间和表格数字用等宽数字，右对齐。

### 按钮与状态

- 搜索框和排序键等高、相互独立。搜索框用卡片底色和放大镜图标。排序、下载用橙色胶囊（上 `#FFBB50`、下 `#FF861A`），当前分类和选中导航用金黄实底 `#FFD338`。三套主题的亮色按钮都用藏蓝字和图标 `#101E46`。
- 胶囊高 40–44 dp，圆角为高度的一半，左右内边距 16 dp，图文间隔 6 dp。顶边轻微提亮，按下时减弱阴影。触控热区至少 48 × 48 dp。键盘焦点使用清晰外描边，禁用时去阴影并降低饱和度。
- 收藏用橙色心形，未收藏空心、已收藏实心。分类带下拉箭头。快捷筛选用短文字和彩色圆角底，选中加勾或加强描边，超宽横滚。版本标签保留文字，免费用绿、4K 用金黄、置顶用橙色图钉。

### 消息条幅

- 浮动通知用 `NotificationHelper`，页内反馈用 `PigeonNotice`。卡片采用主题纸面、18 dp 圆角和左侧淡色渐变。错误、警告、成功和普通提示分别用珊瑚红感叹号、琥珀色三角、绿色勾和蓝色信息图标。文字左对齐，短提示尽量一行，出错时分开显示标题和原因。仅在有对应操作时提供「重试」「去登录」等按钮。
- 小屏首页与下载管理的加载错误放在筛选区下方。成功和普通提示悬浮于底部安全区或软键盘上方 64 dp。大屏浮动通知顶部居中，最大宽度 520 dp。短提示默认 3 秒，允许点击关闭或滑动消除。

### 输入控件

- 表单、下拉、密钥和多行输入统一继承 `PigeonFields.theme`，圆角 14 dp，内边距 14 dp。浅色使用暖白或冷白纸面，月夜使用深靛底。常态细描边，聚焦用 2 dp 深橙或金色描边，错误用主题错误色并保留校验文字，禁用和只读降低底色对比。
- 搜索输入使用 `PigeonSearchField` 的胶囊轮廓、左侧放大镜和浅阴影。清除、密钥显隐等操作放右侧。页面只配置内容、行为和必要的状态，不重复指定边框、底色或内边距。
- 选择框统一用 `PigeonDropdown`，可编辑路径等复合控件使用 `PigeonMenu`。菜单与触发框等宽，圆角 16 dp，选中项用淡金底和金色勾。按可用空间上下展开，长列表内部滚动。仅目录和下载分类使用文件夹图标，下载器用客户端标识，网址用星标或链接，普通选项用文字。
- 下载种子小屏用底部面板，大屏用居中双栏，底部固定操作。小屏默认展示两行标签，展开后可搜索。分类路径仅在下载器提供时预览，手动输入路径单独保留。

### 页面与大小屏

- 沿用 `ScreenUtils` 的宽度判断，≤768 dp 为小屏，>768 dp 为大屏。小屏页边距 12 dp、卡片间隔 8 dp，大屏分别为 24、16 dp。大屏使用侧导航，内容宽度不足时保留单列，避免压缩字号。
- 设置页使用信鸽页头。外观仅提供「晴空」「蓝天」「月夜」三张预览卡，默认晴空，金色勾标记用户选择。默认开启「跟随系统深色模式」，系统深色时临时使用月夜，恢复浅色后使用原选择。手选月夜时始终深色。无定时、动态取色或自定义强调色。
- 首页切换站点用小屏底部面板和大屏居中弹窗。网格分别为三列和五列，列表展示站点状态。金色勾选与健康状态分别表达。
- 首页左侧放菜单、独立信鸽轮廓及站点切换，右侧分两行显示速度和剩余空间。云朵靠边，空间紧张先缩短虚线再隐藏纸飞机。勿将方形 Logo 底图带入页头。小屏依次放搜索与排序、分类与收藏、快捷筛选。宽屏可将搜索移入页头，合并两行筛选。
- 资源卡左海报、右信息。依次为版本标签、粗体标题、常规中文副标题、统计。标题与副标题各最多两行，优先保留集数、分辨率和编码。统计顺序固定为做种、下载、大小、发布时间、评论。宽屏可排双列，每张卡仍维持左图右文。
- 详情小屏在摘要下横排下载、收藏、评论，大屏左栏放海报和操作，右栏放版本信息、简介及评论。按站点能力显示操作，保留原有可用入口。
- 下载管理小屏用任务卡，大屏用表格。进度条配百分比，下载中、已暂停、做种中分别用橙、灰、绿文字标签区分。暂停与恢复图标按状态互换。
- 站点列表采用第二版，小屏用两行展示上传、下载、魔力值和分享率，大屏用表格。最后访问与数据刷新分开，缺失访问时间显示「—」。金黄「当前」标明选用站点，连接状态另用图标和文字表达。添加时先选预设或自定义，再与编辑页共用表单。字段标题置于输入框上方，颜色选择带勾，密钥默认遮蔽。小屏底部保留操作，大屏并排展示基本信息和功能配置。
- 关于页用全屏天空和信鸽插画，省去常规页头与侧栏。小屏上下排列插画与品牌信息，大屏左图右文。版本号置于 PT Mate 下方，检查更新用橙色主按钮，GitHub 用次按钮并带外链图标。版本选项、开源协议、指南与社区链接放在主视觉下方的两张卡片里，小屏纵向排列，大屏并排。长说明按需折叠。

## Testing Guidelines
- Flutter tests use `flutter_test`; backend uses Go’s built-in `testing` package.
- Name tests with `*_test.dart` and `*_test.go`.
- Add or update tests for behavior changes in adapters, parsing, storage, and widgets.
- Run both app and server tests before opening a PR when touching both modules.
- No fixed coverage gate is enforced; prioritize meaningful assertions for changed paths.

## Commit & Pull Request Guidelines
- Use Conventional Commit-style prefixes seen in history: `feat:`, `fix:`, `refactor:`, `chore:`, `release:`.
- Keep commits focused and descriptive (example: `feat: add Unit3D category mapping`).
- PRs should include:
  - clear summary of behavior changes,
  - linked issue/PR number when applicable (for example `#93`),
  - screenshots/GIFs for UI changes,
  - notes for config/data updates (especially `assets/sites/` and manifest regeneration).
