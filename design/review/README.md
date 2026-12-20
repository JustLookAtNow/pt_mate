# PT Mate · 晴空评审稿

每张图左侧是小屏，右侧是大屏。对照[原始设计语言](../home/README.md)与[拟定规范](../../AGENTS.md)。本轮重点是页面布局与操作层级，海报、统计、评论和窗口控件均为示意。生成图中不同页面的页头高度、样例数字及部分文字存在差异，实际数据与功能以应用为准。

应用只打包 `assets/pigeon/` 下的 WebP 插画。原始 PNG 保存在 `design/home/illustrations/`。信鸽与两张天空图使用以下命令按原尺寸编码，保留透明通道。纸飞机轨迹沿用现有 WebP。

```sh
for name in bird dawn night; do
  ffmpeg -i "design/home/illustrations/$name.png" -c:v libwebp -quality 97 -compression_level 6 "assets/pigeon/$name.webp"
done
```

<details>
<summary>应用插画素材与生成提示词（内置 ImageGen）</summary>

**assets/pigeon/bird.webp**

Extract only the exact happy white pigeon head with navy cap and folded orange beak from reference as clean fully isolated large high resolution 3D asset, facing right, retain silhouette, fabric shading. Transparent background, no shadow outside silhouette, NO trail or airplane or text, fill square.

**assets/pigeon/trail.webp**

Extract the white dashed looping flight path and tiny orange folded paper airplane at its RIGHT end from reference, as a wide transparent 3:1 isolated UI ornament. White dotted curvy line visible from left, one loop in center and bright orange origami airplane at right tip pointing upper right. No other objects, no bird, no text. Fit whole width with very little vertical padding.

**assets/pigeon/dawn.webp**

Remove all foreground elements from this image and recompose as one uninterrupted wide 16:9 background of glowing soft yellow sky with plush ivory 3D clouds framing around periphery and especially bottom. Preserve magical light and texture. Empty center. No bird, no trail, no airplane, no text, no icons, no back arrow, no divider, no buttons or UI.

**assets/pigeon/night.webp**

Create one 16:9 wide atmospheric midnight version of this cloud background alone, gradient dark indigo sky, tiny glittering stars, small crescent moon upper right, layered 3D plush blue violet clouds at lower edges. Dark center. No bird, no trail, no airplane, no text, no icons, no divider, no UI.

</details>

## 切换站点与设置

[移动端网格与列表](site-switch-mobile.png) · [桌面端站点选择](site-switch-desktop.png) · [设置页昼夜对照](settings-appearance.png)

设置稿中的主题名已简化为晴空、蓝天、月夜。自动切换默认开启，跟随系统深色模式，无固定时段。

## 首页

![首页大小屏对照](home.png)

## 种子详情

![种子详情大小屏对照](detail.png)

## 下载管理

![下载管理大小屏对照](tasks.png)

## 站点配置

### 方案二 · 常显统计与访问时间

小屏两行展示上传、下载、魔力值和分享率，卡片底部分列最后访问与数据刷新时间。大屏将两种时间独立成列。最后访问来自站点的 `lastAccess`，缺失显示「—」。刷新时间来自 `updatedAt`。两者都不能证明用户何时登录。

![站点列表完整信息版](sites-v2.png)

<details>
<summary>内置 imagegen 修订提示词（参考 sites.png）</summary>

Use case: ui-mockup. Create one 2:1 comparison board with two edge-to-edge screenshots of PT Mate 站点配置 side by side as in reference. Reference is exact existing design to revise. Preserve header mascot, cloud palette, nav, toolbar, tactile materials, typography, warm shadows, selected site and style. Phone left 24% desktop right 76%. Change ONLY site list information layout, enlarge cards to fit. Important: show only THREE complete tall cards on phone. Each card has first row site icon name M-Team, 当前 gold, green 正常, pencil and ellipsis. Below a strict 2x2 grid, row one 上传 12.80 TB on left and 下载 2.56 TB on right; row two 魔力值 86,250 on left and 分享率 5.00 on right. Thin divider then explicit footer "最后访问 12-19 18:30" on left and "2 分钟前刷新" on right. Repeat same labels for BTSCHOOL and HDFans with other data, BTSCHOOL date 11-08 09:20 amber warning and HDFans 最后访问 —. Desktop show 5 roomy rows, shrink sidebar slightly. CRITICAL desktop table header exactly in this order 站点信息 | 状态 | 上传 | 下载 | 魔力值 | 分享率 | 最后访问 | 更新 | 操作. Keep separate 最后访问 date with time below and 更新 relative e.g. 2 分钟前. First row M-Team / 正常 / 12.80 TB / 2.56 TB / 86,250 / 5.00 / 12-19 18:30 / 2 分钟前 / edit and ellipsis icons. Second BTSCHOOL amber warning last access 11-08 09:20. Third HDFans last access —. Keep all fields legible. No extra text.

</details>

### 方案一 · 紧凑列表

小屏优先展示当前站点、连接状态和分享率。大屏增加魔力值和更新时间，方便逐行比较。站点图标、类型和数据仅作示意。

![站点列表大小屏对照](sites.png)

## 添加站点

先搜索预设或选择自定义，再进入与编辑页共用的配置表单。新增时主按钮为「添加」。

![添加站点大小屏对照](add.png)

## 编辑站点

以 M-Team 的 API 密钥配置为例。小屏底部保留取消和保存，大屏并排显示基本信息与功能配置。

![编辑站点大小屏对照](edit.png)

## 关于 PT Mate

全屏天空替代常规页头和侧栏。用航迹把信鸽与操作区连起来，版本号跟随安装版本。除返回外，仅保留检查更新和前往 [GitHub 仓库](https://github.com/JustLookAtNow/pt_mate)。

![关于页大小屏对照](about.png)

<details>
<summary>第二轮内置 imagegen 生成提示词</summary>

参考图为 `../home/pigeon-light.png`。前三张共用以下前缀，关于页使用独立提示词。

Use case: ui-mockup. Create a landscape 2:1 design comparison board for PT Mate. Input is visual reference for exact pigeon, header, cloud texture, typography, materials and palette. Two separate full bleed app screenshots side by side aligned top and bottom, one narrow mobile screenshot on left (23% of width), thin neutral gutter, one wide desktop screenshot on right (76%). No hardware, no perspective, no outer margins or design annotations. Both show the SAME page in Simplified Chinese. Match the reference's golden yellow sky fading to warm cream white, dimensional cute white pigeon with navy cap and orange origami beak at left, dotted flight path to tiny orange paper airplane, ivory clouds at edges, bold ink navy flat typography, tactile orange capsule action and golden selected capsule, delicate warm shadows. Keep sky header compact. Desktop has slim left navigation below header with icons and labels 首页, 聚合搜索, 下载管理, 站点配置, 设置, highlight 站点配置 in gold. Ensure crisp Chinese, balanced professional native app screenshots, no marketing copy.

**sites.png**

站点配置 site management page. In both layouts draw a toolbar with 搜索站点名称, 刷新 circular arrow, 排序, and prominent orange + 添加站点. Desktop clean white rounded table with neat column headers 站点信息, 状态, 上传, 下载, 魔力值, 分享率, 更新时间, 操作. Show six rows M-Team, BTSCHOOL, HDFans, DICMusic, Audiences, HD Dolby with distinct small colorful square monogram icons. M-Team first row selected with golden 当前 chip, five green check 正常 badges and one orange warning 连接超时. Realistic numeric samples like 12.80 TB, 2.56 TB, 86,250, 5.00, 2 分钟前. Pencil edit and ellipsis icons on right. Phone use compact stacked white site cards with colored icon, name and health badge, upload/download stats and ratio, pencil and overflow controls. Keep relaxed spacing and precise grid.

**add.png**

添加站点 page with back arrow, preset picker before filling form. On BOTH layouts, show heading 添加站点 with back arrow, prominent rounded search 搜索预设站点, below it a tidy catalog of selectable site presets, colorful rounded square monogram icon left, clear site name bold and muted small adapter type below, right chevron. First item special dashed border plus icon 自定义 and subtitle 手动配置站点信息. Other items M-Team, BTSCHOOL, HDFans, DICMusic, Audiences, HD Dolby, FRDS, FreeFarm, PTerClub, AGSVPT, HHClub. Subtitle type M-Team for M-Team, NexusPHP for others. Desktop three columns four rows of ivory cards inside main area with generous spacing. Mobile one column vertical scroll. No credentials, no metrics, no unnecessary buttons. This is the choose-preset screen.

**edit.png**

编辑站点 page with back arrow. Clean filled-in configuration form for M-Team. Two ivory rounded panels with quiet subtle field outlines, labels above inputs, no decorative icons except controls. Desktop two columns, mobile stacked. Left panel 基本信息 includes 网站类型 dropdown M-Team, 站点名称 field M-Team, 站点颜色 row with six color circles and blue selected check, Base URL field https://api.m-team.cc/ and API 密钥 masked password field with dots and eye icon. Right panel 功能配置 with neatly aligned switch rows 用户资料, 种子浏览, 种子搜索, 种子详情, 下载功能, 收藏功能, 显示封面, 评论详情. Gold active switches, one gray off. At bottom right ivory 取消 and orange 保存. Phone shows first panel and first few switches with bottom save action bar. No extraneous text.

**about.png**

Use case: ui-mockup. A 2:1 landscape board consisting of two complete edge to edge app screenshots side by side with a hairline gutter, no device frames, no margins. Left 23% width is narrow portrait phone About page, right 77% is wide desktop About page. Same PT Mate About design, recompose for each aspect ratio. Reference is ONLY for exact mascot identity, brand palette and button material. Create a beautiful premium immersive brand illustration, no normal app header, NO sidebar, no navigation except a small subtle back arrow top left on each screen. Full bleed luminous butter yellow dawn sky fading into creamy ivory, layered plush sculpted clouds drifting in from corners, tiny glowing motes, soft golden rim light, fine paper texture. Hero is an exquisite large floating 3D sculpted head of the reference happy white messenger pigeon with swept feathers, navy newsboy cap, large glossy eye and orange folded paper airplane beak, facing right. A delicate looping dashed white flight path sweeps to a small orange origami airplane. Desktop asymmetric editorial composition: large mascot floats over clouds in left half with sweeping trail across lower sky, right half clear negative space with elegant oversized heavy rounded navy wordmark "PT Mate", small understated version "v2.29.9" underneath, then two side-by-side tactile capsule buttons: orange with circular arrow icon "检查更新" and ivory with black GitHub mark "GitHub ↗". Mobile vertically centered composition: mascot above, then wordmark, version and two stacked buttons. Generous breathing room. No text except the exact wordmark, version and two button labels, no extra links, no watermark. Enchanting sunrise, sophisticated art direction, immaculate cinematic soft light.

</details>

<details>
<summary>首轮内置 imagegen 生成提示词</summary>

参考图为 `../home/pigeon-light.png`。每次使用通用提示词加对应页面提示词。

Use case: ui-mockup. Create a landscape 2:1 design comparison board for PT Mate. Input is visual reference for exact pigeon, header, cloud texture, typography, materials and palette. Two separate full bleed app screenshots side by side aligned top and bottom, one narrow mobile screenshot on left (23% of width), thin neutral gutter, one wide desktop screenshot on right (76%). No hardware, no perspective, no outer margins or design annotations. Both show the SAME page in Simplified Chinese. Match the reference's golden yellow sky fading to warm cream white, dimensional cute white pigeon with navy cap and orange origami beak at left, dotted flight path to tiny orange paper airplane, ivory clouds at edges, bold ink navy flat typography, tactile orange capsule action and golden selected capsule, delicate warm shadows. Keep sky header compact. Desktop has slim left navigation below header with icons and labels 首页, 聚合搜索, 下载管理, 设置, highlight current page in yellow. Ensure crisp Chinese, balanced professional native app screenshots, no marketing copy.

**home.png**

首页 M-Team. Faithfully retain reference phone layout with search 搜索资源 and 排序, 综合 and 收藏, pastel filters HOT 官方 中字 繁体 国语 DIY 完结. Use nature documentary posters. Desktop place search and sort in header center between pigeon M-Team and upload/download speed and free storage. Two equal columns of horizontal white resource cards, 4 rows. Each card has vivid poster on left and FREE 9h, 4K, WEB-DL, 中字 tags above bold release filename, Chinese subtitle then green up and orange down stats, size, time and comments. First title Blue Planet II 2160p WEB-DL H.265, blue whale poster, 蓝色星球 第二季, 18.42 GB. Other titles Planet Earth II, Frozen Planet, Our Forests, Wild China, Desert Life, Ocean Deep, Green World.

**detail.png**

种子详情 with back arrow. No search or filters. Both screens show a single documentary Blue Planet II 2160p WEB-DL H.265-MWeb with stunning blue whale underwater portrait poster from bottom of reference, Chinese title 蓝色星球 第二季, FREE 9h, 4K, WEB-DL, 中字 badges, 18.42 GB, 做种 1.2K, 下载 328, 评论 12. Orange 下载 button, ivory 收藏 with hollow orange heart, 评论. Phone stack compact poster and title side by side then actions then 影片简介 with a cinematic panoramic underwater reef still and short synopsis, then 用户评论. Desktop put poster and actions in left column, title stats and description including large wide underwater reef still and comments on right. Elegant editorial spacing. No extra posters.

**tasks.png**

下载管理. Replace resource list with transfer manager. NO POSTERS. Header with pigeon, 下载管理, qBittorrent dropdown, refresh icon, live speeds ↑ 3.2 MB/s ↓ 18.6 MB/s and 剩余空间 62.40 GB. Search 搜索任务, orange 排序, 仅显示活跃 toggle. Mobile vertical task cards each with bold filename, status, progress bar and percent, sizes, speed, pause or play button and ellipsis. Desktop highlight 下载管理 and use precise clean roomy aligned table in rounded white panel with columns 名称, 状态, 进度, 大小, 下载速度, 上传速度, 操作. Six realistic nature documentary tasks including Blue Planet II 2160p WEB-DL at 68% of 18.42 GB, Planet Earth II 42%, Frozen Planet 23%, Our Forests paused 15%, Wild China and Ocean Deep seeding 100%. Use orange progress bars 下载中, gray 已暂停, green 做种中. No graphs.

</details>
