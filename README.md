# AdLock

基于 **hotd0g** 链路的 iOS 开屏广告缓存封锁与跨 App 沙盒文件浏览工具，当前支持 **iOS 17.0 – iOS 27.3 正式版**（需使用 iOS 27.1+ SDK 构建，自签安装）。

专注做一件事：扫描并锁死各应用及第三方广告 SDK 的本地开屏广告缓存目录；**不包含、不修改 MobileGestalt** 或其他系统配置。

---

## 主要功能

- **开屏广告精准封锁**
  - 自动发现 carrier（免手动选择文件夹，保留文档选择器兜底），识别应用与 AppGroup 容器对应的中文名称。
  - 扫描内置 29 款常用 App 候选路径及 100+ 常见广告 SDK 目录名（穿山甲、优量汇、快手、百度百青藤、TopOn、智数、旺脉、趣盟、美数、章鱼、聚量、领烨等，含钉钉、京东快递等内置路径）。
  - 锁死方式：清空目标目录内广告素材，写入 `0444` 哨兵文件 `.erosion_adlock` 并将目录设为 `0555` 只读；单文件广告配置写回最小合法空结构后设为 `0444`。支持单项或批量锁死与一键恢复。
- **跨 App 沙盒「文件」浏览器**
  - 在「文件」Tab 按 App 与 AppGroup 浏览沙盒目录，支持按应用名 / Bundle ID 搜索、排序、查看文件详情、预览文本 / JSON / Plist / 图片与一键复制路径。
  - 在「锁死」页可直接跳转查看任意扫描结果对应的沙盒目录，方便核对缓存内容。
- **自定义目录可视化选择**
  - 在「自定义」页可直接浏览 App 沙盒点选任意广告目录（无需手敲容器 UUID），支持「校验加入并立即锁死」及单项锁死 / 恢复。
  - 所有操作均经过安全校验：禁止锁定容器根目录、系统容器以及 `Documents`、`Library/Caches`、`Preferences`、`WebKit` 等受保护目录。
- **白名单与操作日志**
  - 支持按 Bundle ID 或精确路径设置白名单（默认内置 `com.smzdm.client.ios` 防止闪退），加入白名单时自动尝试恢复已锁路径。
  - 完整记录扫描、授权、锁死与恢复日志，支持复制诊断信息。

---

## 获取与构建未签名 IPA

### 1. 直接下载（推荐）

前往 [Releases](https://github.com/summer87279149/adlock-hotd0g/releases) 下载最新版本的 `AdLock-unsigned.ipa`（Release 未签名包，不含签名与描述文件），使用自己的证书或签名工具签名后安装。

### 2. GitHub Actions 构建

推送到 `main` 或手动运行 `.github/workflows/build-unsigned-ipa.yml`，在 `xcode-27` runner 上自动产出 `AdLock-unsigned-ipa` artifact。

### 3. 本地构建

需要 macOS + **Xcode 27.1 及以上（iOS 27.1+ SDK）**：

```sh
bash scripts/build-unsigned-ipa.sh
# 产物：build/AdLock-unsigned.ipa
```

> 说明：下游签名与运行链路要求包内 SDK 版本号 `>= 27.1`。脚本默认在 SDK `< 27.1` 时报错退出（`ALLOW_OLDER_SDK=1` 仅用于本地临时验证，不建议用于真机签名）。构建脚本会在打包前自动解码 `assets/AppIcon.png.b64` 并通过 `xcrun strip -S` 剥离本地调试路径符号。

---

## 签名注意事项

未签名 IPA 无法直接安装，签名时请核对以下三项：

1. **Bundle ID 与证书一致**：包内默认 `com.muzifafa.adlock`。使用通配证书时可保持不变；使用非通配证书时，必须将 Bundle ID 改为证书 `application-identifier` 对应的后缀，否则 hotd0g 会因签名标识不一致返回 `XPC 4097` 拒绝。
2. **保留 App Group**：entitlements 含 `com.apple.security.application-groups = [group.com.muzifafa.adlock]`（若证书支持请保留并与签名工具配置一致）。
3. **保留 Siri 权限声明**：entitlements 含 `com.apple.developer.siri = true`（勿被签名工具剥离）。

包内附带 `AdLock.entitlements` 供签名工具或人工核对权限集；若签名后出现闪退或授权失败，优先导出已签包体中的 entitlements 复核上述配置。

---

## 使用建议与回滚

### 首次使用建议

首次建议先对**单个非核心、已知有开屏广告的 App** 测试，确认正常后再批量操作：

1. 打开 AdLock，确认状态显示「carrier 已就绪」（自动发现失败时可手动选文件夹兜底），点击扫描。
2. 仅锁死一个目标目录，杀掉目标 App 重开两次，确认开屏广告消失且无闪退。
3. 在 AdLock 内点击恢复，确认目标 App 正常；随后再按需批量锁死。

### 回滚方法

- **优先在 AdLock 内恢复**：点击单项「恢复」或「一键恢复」，卸载 AdLock **不会**自动恢复已锁目录。
- **App 闪退时**：恢复该路径并将其加入白名单。
- **手动兜底**：若 AdLock 无法打开，可用 WQ Files 等工具将对应目录改回 `0755` 并删除 `.erosion_adlock`；单文件配置改回 `0644`。
- 锁死会清空缓存素材且不可逆；恢复权限后，目标 App 会按需重新生成缓存。

---

## 致谢与来源

本仓库（[summer87279149/adlock-hotd0g](https://github.com/summer87279149/adlock-hotd0g)）Fork 自 [muzifafa/adlock-hotd0g](https://github.com/muzifafa/adlock-hotd0g)，基于下列开源项目二次开发：

- [muzifafa/adlock-hotd0g](https://github.com/muzifafa/adlock-hotd0g)：直接上游仓库。
- [jailbreakdotparty/Erosion](https://github.com/jailbreakdotparty/Erosion)：原始上游项目（App 图标源自其 `PreviewIcon`）。
- [Kianuni/Erosion-CN](https://github.com/Kianuni/Erosion-CN)：开屏广告缓存扫描规则、目录只读封锁与 `.erosion_adlock` 哨兵方案来源。
- [kolbicz/WQFiles](https://github.com/kolbicz/WQFiles) 与 [lostfnm/hotd0g](https://github.com/lostfnm/hotd0g)：hotd0g 容器访问与跨容器权限修改机制参考。

## 许可证

本项目采用 **GNU General Public License v3.0（GPL-3.0）** 发布，全文见 [LICENSE](LICENSE)，详细来源与归因见 [NOTICE.md](NOTICE.md)。分发修改版时须保留版权与许可证声明并标明修改。
