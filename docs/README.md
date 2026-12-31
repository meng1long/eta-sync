# Eta 同步项目 · 源码与成品备份

归档时间：2026-12-30

## 文档索引

- `对话交接.md` — 给下一个会话的交接说明：项目背景、硬约束、当前版本与实测结论、关键路径/包名/uid/列数、子命令速查、App 功能现状、已知遗留与下一步待办。
- `实现文档.md` — 按模块的实现细节：脚本变量/函数清单/子命令流程/manifest 字段/parts 逻辑/restore 与回滚/权限修复/EXIT trap，App 结构/控件/prefs/弹窗流程/命令拼接，构建安装步骤、测试清单与故障排查。

## 目录结构

```text
归档目录：/storage/emulated/0/DeepSeek模块源码/eta备份/
├── 源码.zip                   # 仅源码与文档，顶层 源码/，不含任何 .apk、build/、out/
└── eta_sync.apk               # 独立成品 APK，与 eta_sync_app/out/eta_sync.apk 一致

源码.zip 内部结构（顶层 源码/）：
源码/
├── README.md                  # 本索引
├── 对话交接.md                 # 会话交接
├── 实现文档.md                 # 实现细节
├── build_eta_sync.sh          # 构建脚本（Linux 环境执行）
├── eta_sync.sh                # 设备端同步脚本（原位 /data/local/tmp/eta_sync.sh）
├── eta_sync.sh.new_20261230_225741       # 设备端 ../eta_sync.sh.bak_20261230_225741 快照（49880 B，md5 0bf3bc3226d7fdfc3ab6e4f7dd361f7f，projects 实验前）
├── eta_sync_dev_20261230_225741.sh       # 设备端当前脚本快照（1078 行，md5 ab044c177ce60140c70137d6d2cb0014，projects 同步实验版，非 r7 基线）
└── eta_sync_app/              # App 源码工程（原样保留相对结构）
    ├── AndroidManifest.xml
    └── src/io/github/etasync/
        ├── MainActivity.java（当前生效源码）
        └── MainActivity.java.bak.*  # 历史源码备份
```

## 说明

- `eta_sync.sh` 在设备上的运行位置为 `/data/local/tmp/eta_sync.sh`；需要恢复时拷回该路径并按原方式使用。脚本日志 `/data/local/tmp/eta_sync.log`，sqlite3 工具 `/data/local/tmp/eta_migrate_sqlite3`。
- 构建：在 Linux 环境（`/workspace` 与 `/data/local/tmp/eta` 为同一 bind mount）运行 `build_eta_sync.sh`，源工程 `/workspace/eta_sync_app/`，产物 `/workspace/eta_sync_app/out/eta_sync.apk`。
- `eta_sync_app/` 按原目录结构整体拷贝，因此 `src/io/github/etasync/` 下保留了原有 `MainActivity.java.bak.*` 历史备份；当前生效源码为 `MainActivity.java`。
- 重打归档 zip：在 Linux 侧用 python3 `zipfile` 遍历本目录（排除 `.apk` 与 `build/`、`out/`），顶层前缀 `源码/`，写回后 `testzip()` 校验并核对条目数与 md5。
- 2026-12-30：App 界面美化（卡片圆角、主按钮、深色结果区），功能与命令不变
- 2026-12-30 r4：备份导出改为 `.tar.gz` 压缩包（脚本打包 + 校验后删临时目录；`backups` 支持目录/.tar.gz/.zip；`restore` 新增 tar.gz 分支）；App 导出成功文案改为「已导出备份压缩包 → <out>.tar.gz」，命令不变


- 2026-12-30 r6：修复备份第二轮失败（`/sdcard` FUSE 不支持 symlink 与 1.5G `tar -czf` 直写卡死 → `/data/local/tmp` 分区解包/打包后搬入 FUSE）；修复 memory 漏同步（`$NS test -f` + 三个附加文件从 `files/` 根取）；新增 `fix_app_dir` 统一目标包目录 owner/mode/SELinux context。App 与 `MainActivity.java` 未改，APK 由重打流程重建。
- 2026-12-30 r7：修复改版包 `io.github.mangi.eta.mod` 4.0.8 清数据重同步 chat 失败（源 `conversations` 13 列 vs 目标 16 列，`SELECT *` 报错）；chat 三表按源/目标 `PRAGMA table_info` 求列交集自适应、目标多出 NOT NULL 无默认列按类型补值、打印差异行、`agent_text_chunks` 源列带 `c.` 别名；`CR != 0` 置 `SYNC_RC=1` 并打 `FAILED rc=`，成功才 `done`；删 sync 模式早置 `SYNC_DONE=1`，末尾 `exit ${SYNC_RC:-0}`，EXIT trap 恢复 `=== DONE (rc=N) ===` 与成功/未完成文案。

## 最新版本：r8 + ui_r1（2026-12-30 23:xx 验收）

- 归档基线（脚本）：`eta_sync.sh` 49880 B，md5 `51d7b776acda728930af264422e4dafc`，1069 行，`sh -n` rc=0。注意：设备运行中的 `/data/local/tmp/eta_sync.sh` 已是后续 projects 同步实验版（1078 行，md5 `ab044c177ce60140c70137d6d2cb0014`）；该版本及中间备份本快照（`eta_sync.sh.bak_20261230_225741`，49880 B，md5 `0bf3bc3226d7fdfc3ab6e4f7dd361f7f`）已以 `eta_sync_dev_20261230_225741.sh` / `eta_sync.sh.new_20261230_225741` 一并打入本 zip 供后续恢复；`eta_sync.sh` 基线与 `/data/local/tmp/eta_sync.sh` 未被本次归档改动。
- App（ui_r1）：`MainActivity.java` 63669 B，md5 `514c049ae86bff4831f82756fd25edb6`；备份 `MainActivity.java.bak.20261230_ui_r1` 59332 B md5 `8c425c62c769cc40521cca3a35dccdf6`。
- 成品：`eta_sync.apk` 61829 B，md5 `4580cd452cbd3828fa91122107deb9de`，Manifest `versionCode=2 / versionName=2.0`，已安装 `io.github.etasync`（lastUpdateTime 2026-12-30 23:05:17）。
- `源码.zip`：顶层 `源码/`，只含源码与文档，排除 `.apk`、`build/`、`out/`；非 ASCII 文件名 `flag_bits 0x800`；`testzip()` None；条目数/大小/md5 以归档目录最终文件实测为准。

### UI 验收（ui_ui_r1.xml 26864 B，2026-12-30 23:0x；屏幕 1440×3168）

| 控件 | bounds | 说明 |
|---|---|---|
| 标题「Eta 同步」/「Eta 数据同步」 | [56,211][324,304] / [98,433][977,536] | 22sp 加粗 |
| 状态徽章「本地同步 · 已就绪」 | [977,447][1342,521] | 高 74px |
| 「同步内容」标题 | [98,801][1342,957] | |
| CheckBox 对话 / 查看对话 按钮 | [98,985][1034,1097] / [1034,957][1342,1125] | 高 112 / 168px |
| 「已选择 114 条对话」 | [98,1129][1342,1207] | |
| CheckBox 技能与记忆 / 工具终端 / 模型 | [98,1207][1342,1319] / [98,1323][1342,1435] / [98,1439][1342,1551] | 各 112px，未裁切 |
| 「改版 Eta 包（识别结果）」标题 / 「识别到 3 个包」/ 刷新识别 | [98,1677][1342,1833] / [98,1888][1034,1945] / [1034,1833][1342,2001] | |
| 「原始备份（源）：io.github.mangi.eta（原版）」/ 选择源 | [98,2081][1034,2138] / [1034,2026][1342,2194] | |
| 「立即同步」按钮 | [42,2223][1398,2405] | 高 182px，首屏完整可见 |
| 上次同步日志（ScrollView + TextView） | [42,2433][1398,3133] | 高 700px，末行贴底 [3168]，未裁切；首行为「上次同步日志\n=== ETA SYNC v3 2026-12-30 23:03:00 +0800 …」 |
| 「备份与恢复」卡片/导出备份/导入备份 | **未出现在本次首屏 dump** | 代码中 `backupCard` 仍挂在 `topScroll` 末尾（`MainActivity.java` L258–L276，`sectionLabel("备份与恢复", "导出当前数据或导入已有备份")`），在「改版 Eta 包」卡片之后，需滚动 `topScroll` [42,391][1398,2202] 才能看到；dump 时 topScroll 首屏仅显示到「选择源」行（topScroll 视口已被撑满），非布局移除，也非 0 高度 |
| 截图 | `/storage/emulated/0/etasync_ui_beautify.png` 1369533 B，md5 `284273d77e188b6139b12622e508f69d` | 23:06 生成 |

三条包行的 `io.github.mangi.eta.coexist · … 4.8.1-coexist` 完整显示说明：`pkgList` 无内层 ScrollView、包行 CheckBox `setSingleLine(false)` / `setMaxLines(Integer.MAX_VALUE)` / `setEllipsize(null)`（代码核实），但包行位于 topScroll 视口下方，需滚动后才在 UI dump 中出现，当前 dump 未包含其 bounds。

### r8 · projects 同步转正（2026-12-30 晚）

- 同步脚本 `eta_sync.sh` 转正为设备当前实测通过版：1078 行，50974 B，md5 `ab044c177ce60140c70137d6d2cb0014`（与设备 `/data/local/tmp/eta_sync.sh` 一致，`sh -n` rc=0；原 r7 基线 49880 B md5 `51d7b776acda728930af264422e4dafc` 留存为 `eta_sync.sh.bak.20261230_r7_baseline`）。
- 内容：`chat_apply` 以内含 r7 的 chat 三表列交集自适应，另增 `projects` 全表列交集复制（`INSERT OR REPLACE INTO projects ($PJ_COLS) SELECT $PJ_SEL FROM src.projects`）与 `conversations.project_id` 回填（`UPDATE conversations SET project_id = (SELECT src.conversations.project_id FROM src.conversations WHERE src.conversations.id = conversations.id) WHERE id IN (...)`）；projects 列交集为空时告警跳过并置 `SYNC_RC=1`。
- 实测：2 会话同步成功，`projects` 4 行，`project_id` 回填正确。
- staging 中两份重复快照（`eta_sync_dev_20261230_225741.sh`、`eta_sync.sh.new_20261230_225741`）已删除，历史统一由 `.bak` 文件保留。
- zip 自身大小/md5 仍不写回（避免自引用矛盾），以归档目录 `源码.zip` 实测为准。
