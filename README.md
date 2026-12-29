# Boot Hash Align & Logd Clean (`env_align_clean`)

一个适用于 **KernelSU / APatch / Magisk** 的轻量级开机一次性模块（无常驻后台进程），同时解决以下两类常见环境检测异常，且**不引入 `prop_area` 内存空洞副作用**：

1. **解决春秋 Native Check 报「Boot Hash 不匹配」**：开机后通过 Android KeyStore 实时执行密钥证明，提取证书中 `RootOfTrust.verifiedBootHash`（64 位十六进制），原地对齐 `ro.boot.vbmeta.digest`，无需硬编码哈希值。
2. **解决 Maple 检测报「日志缓冲区属性检测」**：清理 `persist.logd.size`、`persist.logd.size.crash`、`persist.logd.size.system` 等日志缓冲属性。
3. **零空洞（无副作用），同步通过春秋与 Duck Detector**：改用系统原生 `setprop <key> ""` 原地置空，彻底避免传统 `resetprop --delete` 在 `/dev/__properties__/u:object_r:logd_prop:s0` 留下内存空洞，不会触发春秋 `Property Modified` 或 Duck Detector 的 `Custom ROM / System Properties` 警告。

---

## 原理解析：为什么传统清日志模块会导致春秋 & Duck 报错？

在 Android 系统中，系统属性按 SELinux 上下文分文件存放在 `/dev/__properties__/` 下的共享内存映射区域（`prop_area`）中，正常系统由 `init` **只追加（append-only）**分配内存，不会删除已有节点。

市面上常见的「清理 `persist.logd.size`」模块通常存在两个问题：

1. **删不掉持久化记录（Android 9+ 失效）**：Android 9 及以上版本中，所有 `persist.*` 属性均合并保存在 `/data/property/persistent_properties`（protobuf 格式），而非单独文件；脚本中 `rm -f /data/property/persist.logd.size*` 和不带 `-p` 的 `resetprop --delete` 无法清除持久化记录，导致每次重启 `init` 都会重新加载这些属性。
2. **`resetprop --delete` 会在 `prop_area` 中留下内存空洞**：传统 `resetprop --delete` 只将属性节点从字典树（trie）摘除并废弃原内存块，不会紧缩 `prop_area` 布局。删除 3 条 `persist.logd.size*` 属性后，`/dev/__properties__/u:object_r:logd_prop:s0` 会出现 3 处精确对应的空洞：
   ```text
   Found hole in prop area: u:object_r:logd_prop:s0 (3 hole(s)) ranges @0x220+116, @0x2b0+120, @0x3d8+124
   ```
   从而触发 **春秋 `Property Modified(3)`** 与 **Duck Detector `Custom ROM` / `System Properties` 警告**。

### 本模块的解决方案

* **仅在 `service.sh`（`late_start service` 阶段）执行**：避免在 `post-fs-data` 阶段调用 `setprop` 引发开机死锁。
* **原生 `setprop` 原地置空**：`persist.logd.size*` 属于可写属性，通过 `setprop "$k" ""` 由 `init` 合法原地更新为空字符串，**不删除节点、不产生空洞**。
* **实时对齐 Boot Hash**：通过 `boothash.dex`（`app_process64`）实时读取 KeyStore 证明证书中的 `verifiedBootHash`，仅在当前 `ro.boot.vbmeta.digest` 与证明值不一致时原地更新（同为 64 字符，不产生空洞）。
* **支持手动触发（Action）**：在 KernelSU / APatch / Magisk 管理器中点击模块「操作 / Action」按钮即可随时手动复跑并查看输出。

---

## 实测效果对比

### 修复前 / 使用传统 `resetprop --delete` 模块的副作用

| Maple 检测（未清理 `persist.logd.size*`） | 传统模块 `resetprop --delete` 导致春秋 & Duck 报空洞 |
| :---: | :---: |
| <img src="docs/images/before-maple-logd.jpg" width="320" alt="Maple 修复前" /> | <img src="docs/images/before-prop-hole-chunqiu-duck.jpg" width="320" alt="传统模块触发春秋与Duck空洞警告" /> |
| 报 `日志缓冲区属性检测` 可疑（3 条 `persist.logd.size*`） | 春秋报 `Property Modified(3)`；Duck 报 2 条警告（`prop_area` 3 处空洞） |

### 刷入本模块后（三款检测器全部通过）

| Maple 检测（292/292 完美） | 春秋 Native Check（Normal 通过） | Duck Detector（0 危险 / 0 警告） |
| :---: | :---: | :---: |
| <img src="docs/images/after-maple.jpg" width="260" alt="Maple 修复后" /> | <img src="docs/images/after-chunqiu.jpg" width="260" alt="春秋修复后" /> | <img src="docs/images/after-duck.jpg" width="260" alt="Duck Detector 修复后" /> |

---

## 安装与使用

1. 直接下载仓库中的 [env_align_clean_v1.1.zip](release/env_align_clean_v1.1.zip)（或前往 [Releases](../../releases) 查看说明（或克隆仓库后运行 `./build.sh` 自行打包）。
2. 如之前安装过其他「日志缓冲清理」或「Boot Hash 对齐」模块，请先在 Root 管理器中卸载旧模块，避免重复操作属性。
3. 在 **KernelSU / APatch / Magisk** 管理器中刷入 `env_align_clean_v1.1.zip` 并**重启手机**。
4. 开机后等待几秒，查看模块描述变为 `BootHash: ✅ | Logd: Clean ✅` 即表示生效。

### 注意事项

* **USB 调试提示**：检测 Duck Detector 时如果手机正开着「USB 调试」连接电脑，会出现 `ADB Runtime` 与 `persist.sys.usb.config: adb` 两条警告，拔掉数据线并关闭 USB 调试即可恢复全绿。
* **开发者选项**：请勿手动更改系统「开发者选项 → 日志记录器缓冲区大小」，否则系统会重新写入 `persist.logd.size`（若误改，点击模块 Action 或重启即可重新置空）。

---

## 目录结构与自行打包

```text
.
├── build.sh                  # 打包脚本，生成可刷入的模块 zip
├── module/
│   ├── META-INF/             # Magisk 安装脚本
│   ├── module.prop           # 模块元信息（id=env_align_clean）
│   ├── boothash.dex          # 实时读取 KeyStore verifiedBootHash
│   ├── service.sh            # 开机完成后执行置空与 Boot Hash 对齐
│   └── action.sh             # 管理器手动触发脚本
└── docs/images/              # 修复前后实测截图
```

本地打包命令：

```bash
./build.sh
```

---

## 声明

本项目仅用于 Android 系统环境研究与技术学习交流，请勿用于任何违法违规用途。使用本模块产生的任何风险由使用者自行承担。

## License

[MIT](LICENSE)
