# Eta 同步（eta-sync）

Android 本地备份与同步工具 · Eta 数据同步

在已 Root 的 Android 设备上，把 **Eta**（以及基于 Eta 的改版包）里的个人数据在本机多个安装包之间互相同步、整体导出为压缩包备份，或从已有备份中恢复。全部操作在本机完成，不经过任何服务器。

- 应用名：Eta 同步（包名 `io.github.etasync`，versionName 2.1）
- 当前版本：**通用版（Universal）** —— 同步脚本 `sync/eta_sync.sh` 不再写死 SELinux 类别槽位（详见下方「通用版改动」）
- 组成：Android 应用（`app/`）+ 设备端同步脚本（`sync/eta_sync.sh`，运行位置 `/data/local/tmp/eta_sync.sh`）+ SQLite 迁移工具 `eta_migrate_sqlite3`
- v2.1 起 APK 自包含：`assets/` 内置 `eta_sync.sh` 与 `eta_migrate_sqlite3`，首次启动自动释放到 `/data/local/tmp`
- 许可：MIT（见 [LICENSE](LICENSE)）

## 功能介绍

- **四项分类同步**：在「同步内容」里按需勾选
  - 对话（可点「查看对话」查看并挑选具体会话，默认勾选）
  - 技能与记忆
  - 工具终端（体积较大，约 4.9G，同步较慢）
  - 模型
- **选择源**：源包决定「原始备份来源」，可选
  - 原版包（`io.github.mangi.eta`）
  - 已识别到的改版包（包名以 `io.github.mangi.eta` 开头且存在 `eta.db`，如 `.mod` / `.coexist` 等）
  - 已导入备份（`tar.gz` 归档）——直接以一份备份作为数据源同步到目标包
- **目标包**：可同时勾选多个已安装的 Eta 系包（含改版包）作为同步目标。
- **对话按源实时刷新**：切换源包 / 已导入备份后，对话列表与会话数量会按当前源实时重新读取，不再沿用旧源的缓存结果。
- **右上角关于页**：展示作者信息、致谢、源码仓库入口；源码仓库地址在构建时由 `REPO_URL` 常量写入，未配置时显示占位提示。
- **导出备份 / 导入备份**：
  - 导出：把所选源包的数据与 App 偏好打包为 `eta_sync_<时间戳>.tar.gz`（默认输出到 `/sdcard/Download/EtaSyncBackup/`），生成 `manifest.json` 并校验。
  - 导入：列出可用备份（目录、`.tar.gz`、`.zip`），二次确认后恢复；恢复前会先把当前状态预留到 `/data/local/tmp/eta_sync_preimport_<时间>` 以便回退。
- **实时日志**：结果区实时滚动显示脚本输出（日志文件 `/data/local/tmp/eta_sync.log`）。

## 当前版本：通用版（Universal）

通用版是修掉「跨手机 SELinux 类别绑定」问题的版本，适用于任意一台已 Root 的手机、任意 SELinux category 槽位分配：

- 原脚本有 11 处 `chcon` 把标签写死为 `u:object_r:app_data_file:s0:c56,c258,c512,c768` 形式（其中第二类类别写死 `c258`）。换一台手机后各 App 拿到的类别槽位不同（例如改版包落在 `c257`），写死的标签贴到目标包的数据目录上会贴错 SELinux 标签，导致改版 Eta 启动即闪退 / 无法读写自己的数据目录。
- 通用版在脚本里新增两个函数：
  - `app_ctx()`：用 `$NS ls -ldZ /data/user/0/<pkg>` 读取目标 App 自身目录的完整 `u:object_r:app_data_file:s0...` 标签并原样返回；
  - `pkg_of_path()`：从 `/data/user/0/<pkg>/...` 路径里取出包名。
- 11 处 `chcon` 全部改为 `chcon "$(app_ctx ...)"`（按目标文件所属的 App 包取其自己的标签贴回），脚本中不再写死任何类别数字；原版包与各改版包各自用自己的标签，互为独立。

### 下载

| 项目 | 值 |
| --- | --- |
| 版本 | v2.1 通用版（versionName 2.1，versionCode 3） |
| 包名 | `io.github.etasync` |
| 签名 | `k.jks`（证书 SHA-256 `80388522ac0e1ac8601838933018ebeed3608f221100b41d77fd06b2388913db`），v1 / v2 / v3 |
| 内容 | APK 内置 `assets/eta_sync.sh`（通用版，md5 `64e4874535d25ad2d5eac3f3e5a00e83`，58766 B）、`assets/eta_migrate_sqlite3` 与 `classes.dex`（md5 `615e225d3d8622e0a7e54d34cb5ebeeb`） |
| MD5 | `713d5f50130ee9a0772ff311ecf1c65b` |
| 大小 | 2191885 字节 |

- **v4.0（最新）**：https://github.com/meng1long/eta-sync/releases/download/v4.0/EtaSync_v4.0.apk —— 大小 2.20 MiB（2,311,138 B），MD5 `f205f124e50b30c9432cd94e391e1584`
- **推荐下载（GitHub Release 直链，k.jks 签名，可无损覆盖历史安装包）**：https://github.com/meng1long/eta-sync/releases/download/v2.1/eta-sync-v2.1.apk
- 备用直链（仓库内文件）：https://github.com/meng1long/eta-sync/raw/main/releases/eta-sync-v2.1.apk
- 也可在 Releases 页面下载：https://github.com/meng1long/eta-sync/releases

### 原始成品 `etasync_universal.apk`（外部 `CN=sn` 签名）

| 项目 | 值 |
| --- | --- |
| 版本 | v2.1 通用版（versionName 2.1，versionCode 3） |
| 包名 | `io.github.etasync` |
| 签名 | 外部 `CN=sn` 证书（SHA-256 `234d6006b17c36c178313dd4c855263070062a61958bdbc087042479c1e7b4cd`） |
| 内容 | `assets/eta_sync.sh`（通用版，md5 `64e4874535d25ad2d5eac3f3e5a00e83`）、`assets/eta_migrate_sqlite3`、`classes.dex`（md5 `615e225d3d8622e0a7e54d34cb5ebeeb`，DEFLATED） |
| MD5 | `2d29eb1da1d1250225f953c000e88475` |
| 大小 | 1098257 字节 |

- Release 链接：https://github.com/meng1long/eta-sync/releases/download/v2.1/etasync_universal.apk
- 仓库 raw 链接：https://github.com/meng1long/eta-sync/raw/main/releases/etasync_universal.apk

> **签名注意**：`etasync_universal.apk` 使用外部 `CN=sn` 证书（SHA-256 `234d6006…`）签名，与本仓库 `k.jks` 签名的历史安装包（证书 SHA-256 `80388522…`）签名不同，不能直接覆盖安装；若装的是 `k.jks` 版，要改用它需先卸载旧版（或用 `adb install -d -k` 等保留数据的方式先卸载再装）。`k.jks` 版 `eta-sync-v2.1.apk` 可无损覆盖历史安装包。两者内容（`classes.dex`、`assets/eta_sync.sh`、`assets/eta_migrate_sqlite3`）完全一致，仅签名证书与 zip 压缩方式不同。

### 源码对应关系

- `app/src/io/github/etasync/MainActivity.java` 是干净可编译的 App 源码（`build_eta_sync.sh` 用它 `javac → D8` 编译）。
- 其编译产物 `classes.dex`（md5 `615e225d3d8622e0a7e54d34cb5ebeeb`，82272 B）与 `etasync_universal.apk` / `eta-sync-v2.1.apk` 内的 `classes.dex` **字节级一致**。
- 原始压缩包里的 `源码/java/MainActivity.java` 是用 jadx 对上述 APK 内的 `classes.dex` 反编译得到的文件，与 `app/src/.../MainActivity.java` 为同一程序（前者只作对照参考，维护请改后者）。

### 旧版：v2.0（需手动放置脚本）

- 下载地址：https://github.com/meng1long/eta-sync/releases/download/v2.0/eta-sync-v2.0.apk
- 备用直链（仓库内文件）：https://github.com/meng1long/eta-sync/raw/main/releases/eta-sync-v2.0.apk
- 另一台手机首次安装：把 `tools/install_on_device.sh` 与 `sync/eta_sync.sh` 一起拷到手机执行 `su -c 'sh install_on_device.sh'`（脚本会自动探测 busybox / sqlite3、安装脚本并做只读自检，详见脚本开头注释）。

| 项目 | 值 |
| --- | --- |
| 版本 | v2.0（versionName 2.0，versionCode 2） |
| 包名 | `io.github.etasync` |
| 签名 | `k.jks`（证书 SHA-256 `80388522…`），v1 / v2 / v3 全部通过 |
| MD5 | `1d9d91bab0a281dce2da14dcd75f0f00` |
| 大小 | 86405 字节 |

## 同步脚本 `sync/eta_sync.sh`

| 项目 | 值 |
| --- | --- |
| 大小 | 58766 字节 |
| MD5 | `64e4874535d25ad2d5eac3f3e5a00e83` |
| 说明 | 通用版：11 处 `chcon` 全部改用 `$(app_ctx ...)` 运行时读取目标 App 自身 SELinux 标签，不再写死 `c258` / `c257` 等类别槽位 |

## 使用前提

- 设备已获取 **Root**（实测环境为 OnePlus / ColorOS + **KernelSU**，Magisk 路径亦有兜底）。
- 脚本通过 busybox 的 `nsenter -t 1 -m` 进入全局挂载命名空间操作其他应用的数据目录，因此需要：
  - `/data/adb/ksu/bin/busybox`（KernelSU）或 `/data/adb/magisk/bin/busybox`（Magisk），且带 `nsenter`；
  - 被同步的 Eta / 改版 Eta 包已安装并至少启动过一次（存在 `/data/user/0/<pkg>/databases/eta.db`）。
- 设备端文件：
  - 同步脚本：`/data/local/tmp/eta_sync.sh`（由本仓库 `sync/eta_sync.sh` 拷贝过去，`chmod 755`）
  - SQLite 工具：`/data/local/tmp/eta_migrate_sqlite3`（可执行文件，用于跨版本列结构差异时迁移 `eta.db`；v2.1 起由 APK 内置并自动释放）
- App 需要授予 Root 权限（通过 `su` 调用 `/data/local/tmp/eta_sync.sh`）。
- v2.1 起这两项由 APK 自动部署，v2.0 及以下仍需手动放置。

## 构建步骤

在装有 Android 构建工具链的 Linux 环境（JDK、`r8.jar`、`aapt2`、`zipalign`、`apksigner`、`android.jar`、python3）中执行：

```sh
sh build_eta_sync.sh
```

产物位于脚本中的 `OUT` 目录：`eta_sync.apk`。脚本会把 `/data/local/tmp/eta_sync.sh` 与 `/data/local/tmp/eta_migrate_sqlite3` 一并打入 `assets/`（ZIP_STORED）。

> **注意**：`build_eta_sync.sh` 中的路径与签名配置是按打包者当时的环境硬编码的，包括：
> - `APP` / `OUT` / `BUILD`（源码工程与输出目录，如 `/data/local/tmp/eta/eta_sync_app`）
> - `LK`（依赖目录 `android.jar`、`r8.jar`）
> - `JAVAC` / `JAVA`（JDK 路径）
> - 签名 keystore `/data/local/tmp/eta/eta-share/k.jks`、别名 `k` 与口令
>
> 在你自己的环境中构建前，请按实际情况改写这些变量与签名参数；`k.jks` 及其口令为打包者本地测试用密钥，发布前请替换为自己的 keystore（或改用 `apksigner sign --ks <你的 keystore>`），不要使用、也不要提交原 keystore。

## 目录结构

```text
eta_sync_github/
├── README.md                       # 本文件
├── LICENSE                         # MIT 许可
├── .gitignore                      # 忽略构建产物、APK、签名 keystore 等
├── build_eta_sync.sh               # App 构建脚本（javac → D8 → aapt2 → zipalign → apksigner）
├── create_repo.sh                  # 一键在 GitHub 创建公开仓库并推送本目录
├── app/
│   ├── AndroidManifest.xml         # 应用清单（io.github.etasync / 2.1 / versionCode 3）
│   └── src/io/github/etasync/
│       └── MainActivity.java       # App 全部界面与逻辑（可编译源码，含 REPO_URL 常量）
├── releases/
│   ├── eta-sync-v2.1.apk           # v2.1 通用版（k.jks 签名，可无损覆盖）
│   ├── etasync_universal.apk       # v2.1 通用版原始成品（CN=sn 签名）
│   └── eta-sync-v2.0.apk           # 旧版 v2.0
├── sync/
│   └── eta_sync.sh                 # 设备端同步脚本（通用版，放在 /data/local/tmp/eta_sync.sh）
├── tools/
│   ├── set_repo_url.sh             # 把仓库地址写入 MainActivity.java 的 REPO_URL 并重建
│   └── install_on_device.sh        # 新手机一键安装/自检脚本（探测 busybox / sqlite3、装脚本、跑 list）
└── docs/
    ├── README.md                   # 源工程归档索引
    ├── 对话交接.md                  # 项目交接说明（功能、约束、实测结论、遗留）
    └── 实现文档.md                  # 脚本与 App 实现细节、测试清单、故障排查
```

## 发布 / 设置仓库地址

```sh
# 一键创建 GitHub 公开仓库 eta-sync 并推送（token 只需 repo 权限，不会打印到终端）
GITHUB_USER=meng1long GITHUB_TOKEN=<pat> sh create_repo.sh

# 仅更新应用内「关于页」里的源码仓库地址并重建 App
sh tools/set_repo_url.sh https://github.com/meng1long/eta-sync
```

## 致谢与作者

- 原作者：**蛮吉（Mangi-11）** — Eta：https://github.com/Mangi-11/Eta
- 作者酷安：https://www.coolapk.com/u/3960658 （酷安 ID 3960658）
- 本工具基于 Eta 的本地数据目录结构开发，感谢蛮吉带来的 Eta。

## 许可

本项目采用 [MIT License](LICENSE) 开源。
