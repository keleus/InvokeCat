# InvokeCat

轻量、快捷、纯原生 macOS 效率工具（Swift + SwiftUI + AppKit，无 Electron、无插件系统）。

## 功能一览

- **全局快速启动器 (`⌥Space`)**
  - **搜索应用程序**：扫描本机应用，支持英文名、中文名、拼音全拼/首字母及缩写模糊匹配，按使用频率自动排序；`↩` 启动，`⌘↩` 在 Finder 中显示。
  - **中文数字转大写**：直接输入数字（如 `12345.67`、`¥1,000.05`、`-8800`）或前缀 `dx 12345`，实时输出「中文大写金额（会计标准）」「中文大写数字」「中文小写数字」，`↑/↓` 选择、`↩` 一键复制。
  - **时间与时间戳转换**：搜索「时间转换」进入插件（留空即显示当前时间），输入任意格式时间（如 `2026-12-23 14:22:10`、`2026年12月23日`、`ISO 8601`、`now + 2h`、`昨天`）或秒/毫秒/微秒/纳秒时间戳，一键转为秒/毫秒时间戳、本地时间、UTC、ISO 8601、中文日期等格式；在主启动器直接粘贴日期或输入 `ts <时间>` 也可即时转换。
  - **Base64 / URL / Hash 等快捷编解码**：在搜索栏粘贴密文自动识别解码，或输入 `b64 / url / md5 / sha256 / hex / uni / html <文本>` 编码。
  - **本地加密常用词 / 备忘**：AES-256-GCM 硬件绑定加密，在启动器直接搜索并隐私粘贴（不入剪切板历史）。
  - **候选框排序策略**：直接计算结果（时间/大写数字/编解码）优先，其后是安装的应用；内置工具入口、应用设置与常用词/备忘自动降权排在应用之后，空闲列表中内置项统一置底。设置类候选标题精简为「应用设置」「输入法设置」「划词设置」「翻译设置」「云同步设置」「自动化设置」。
- **剪切板历史管理 (`⇧⌘V` 或在启动器按 `Tab`)**
  - 后台静默记录文本、图片、文件（自动跳过密码管理器的敏感/临时条目），支持自定义最大保留条数（可选「不限制」）与按保留时间自动清理未置顶记录。
  - 左侧可搜索列表 + 右侧实时预览，支持置顶 (`⌘P`)、一键添加为备忘 (`⌥P`)、`⌘K` 操作菜单（添加为备忘 / 密文、置顶、删除、清空历史）、删除 (`⌘⌫`)、按 `↩` 直接粘贴回上一个活动应用。
- **鼠标划词翻译与解码**
  - 支持悬浮图标（悬停 / 点击）、长按鼠标按键（中键 / 侧键）、自定义快捷键四种触发方式，并支持按应用禁用。
  - 自动检测语言，支持 **Bilibili 翻译**、**Google 翻译**、**macOS 内置词典** 与自定义多 **大模型 API** 渠道（可调整优先级）。
  - 智能识别 Base64、URL、JWT、Unicode、HTML、Hex、Unix 时间戳，并支持 `→` 二级菜单链式转换；选中非外语普通文本通过鼠标长按/快捷键触发时，呼出快捷动作菜单（支持 Bilibili 模型流式 **AI 总结**、Base64 编码、其他编解码与按需翻译）。
- **按应用自动切换输入法**（整合自 InputPrimary）
  - 切换前台应用时静默切换至指定输入法（不显示任何输入法浮窗），支持为单个应用指定规则以及配置其他应用默认输入法；可在菜单栏一键配置，也可在「偏好设置 → 输入法」管理。
- **快捷键与自动化**
  - **快捷键**（偏好设置 → 快捷键）支持在同一列表中搜索和录制启动器、剪切板历史、划词浮窗和各个应用的全局快捷键。按 Esc 取消录制，重复组合键会提示占用的操作。划词快捷键需在「划词」中启用「自定义快捷键触发」。
  - **应用窗口呼出与聚焦** 在列表中找到应用，点击「录制快捷键」即可绑定。按下快捷键可启动或聚焦应用，再按一次隐藏前台应用。默认自带 Rex `⌃⌘T`，可在对应行修改或移除。
  - **指定 Wi-Fi 自动静音输出设备**（位于「自动化」设置页，**默认关闭**，用户主动开启时才请求定位权限）：**默认不预填任何 SSID**，可逐条添加多个「静音网络 SSID」与「取消静音网络 SSID」（列表为空则对应动作不触发）。连入静音列表网络时静音用户勾选的输出设备（多选，按 CoreAudio DeviceUID 记录，默认仅勾选内建扬声器），连入取消静音列表网络时取消静音并可恢复音量（默认 50%，可设为 0% 不改音量）。开启后如需读取 Wi-Fi SSID，需按系统提示授予 InvokeCat 定位权限。
  - **耳机 / AirPods 自动音量**（**默认关闭**）：开启后，当系统默认输出切换为名称包含指定关键词（默认 `Celeus AirPods`）的设备时，自动设置目标音量（默认 30%）。
- **Hosts 管理**
  - 在「偏好设置 → Hosts 管理」或启动器搜索 `hosts`，添加项目或环境分组。每行填写一条映射，例如 `127.0.0.1 api.test web.test`，支持 IPv4、IPv6 和 `#` 注释。新分组默认关闭，仅保存在本机。
  - 多组可以同时启用。关闭会移除该组映射并保留本地内容，删除会一并移除本地分组。修改 `/etc/hosts` 时需管理员授权，退出应用后已启用的映射仍然有效。卸载前请先关闭分组。
  - InvokeCat 只改动自己的标记区块。其他工具修改了区块内容时，请先核对文件，再点击刷新查看启用状态。
- **清洁模式**
  - 一键锁定键盘与媒体键输入并全屏黑屏，方便擦拭屏幕与键盘；移动鼠标即浮现「退出清洁模式」按钮。支持从菜单栏独立入口、「偏好设置 → 清洁模式」或启动器搜索「清洁模式」触发。
- **端到端加密文件夹云同步**
  - 支持直接选择 **iCloud Drive 目录**（无需苹果付费开发者账号）或坚果云 / Dropbox / OneDrive / Syncthing 等自定义同步目录。
  - 使用用户主密码通过 PBKDF2-HMAC-SHA256 + AES-256-GCM 整包加密同步偏好设置（含大模型与 Google API Key）与加密常用词（按条目合并并支持软删除同步），主密码安全保存在本机钥匙串。
  - **仅本机保留、绝不同步**：按应用切换输入法规则、应用呼出与 Wi-Fi 静音自动化规则、剪切板历史与图片、启动器应用使用频率与本机同步路径。
- **GitHub Releases 内置检查与一键更新**
  - 支持在菜单栏「检查更新…」或「偏好设置 → 通用 → 软件更新」直接检查最新 GitHub Release、校验 SHA-256 并下载 DMG 自动替换重启，**后续更新无需再次执行 `xattr` 解除隔离**。

## 下载与安装（DMG）

> 适用系统：macOS 14.0+（Universal 通用包，同时支持 Apple Silicon 与 Intel Mac）

### 方式一：下载 DMG 并通过命令行解除隔离

1. 前往 [GitHub Releases](https://github.com/keleus/InvokeCat/releases/latest) 下载 `InvokeCat-v*-universal.dmg`。
2. 双击挂载 DMG，将 `InvokeCat.app` 拖入 **Applications（应用程序）** 文件夹。
3. 由于公开版使用免费 ad-hoc 签名（未经过 Apple Developer ID 公证），通过浏览器下载的应用会带有 macOS 隔离属性，请在「终端」执行一次以下命令解除隔离：

```bash
xattr -cr /Applications/InvokeCat.app
```

4. 正常打开 **InvokeCat**，首次使用**鼠标划词**、**剪切板自动粘贴**与**清洁模式**功能时，在「系统设置 → 隐私与安全性 → 辅助功能」中勾选 **InvokeCat**。

### 方式二：终端一键安装最新 Release（免手动 `xattr`）

```bash
DMG_URL="$(curl -fsSL https://api.github.com/repos/keleus/InvokeCat/releases/latest | grep -oE 'https://[^"]+universal\.dmg' | head -n1)" && \
curl -fL "$DMG_URL" -o /tmp/InvokeCat.dmg && \
hdiutil attach -nobrowse -readonly -mountpoint /tmp/InvokeCatMount /tmp/InvokeCat.dmg && \
rm -rf /Applications/InvokeCat.app && \
ditto /tmp/InvokeCatMount/InvokeCat.app /Applications/InvokeCat.app && \
hdiutil detach /tmp/InvokeCatMount -force && \
rm -f /tmp/InvokeCat.dmg && \
xattr -dr com.apple.quarantine /Applications/InvokeCat.app 2>/dev/null || true && \
open /Applications/InvokeCat.app
```

### 关于后续更新与权限说明

- **不需要再执行 `xattr`**：通过 InvokeCat 内置「检查更新」自动下载安装时，不会触发 macOS 隔离拦截。
- **辅助功能权限提示**：由于公开版为 ad-hoc 签名，新版本二进制哈希变更后 macOS 可能会要求重新勾选一次「辅助功能」权限；更新重启后应用会自动检测并提供一键「重置旧记录并打开辅助功能设置」引导。

## 从源码构建与打包 DMG

```bash
# 1. 首次在当前 Mac 上初始化本机固定代码签名证书（仅需执行一次，仅限本机开发）
#    签名固定后，后续本机重新打包更新 InvokeCat.app 不会丢失「辅助功能」权限
./scripts/setup-signing.sh

# 2. 运行核心单元测试
swift test

# 3. 编译并打包成 dist/InvokeCat.app（加 --install 可直接安装到 /Applications 并启动）
./scripts/bundle.sh --install

# 4. 打包 Universal（arm64 + x86_64）发布版 DMG 及 SHA-256 校验文件
./scripts/package-dmg.sh
```
