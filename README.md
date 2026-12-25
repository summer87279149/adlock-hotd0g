# AdLock — iOS 27.3 开屏广告精准封锁

**Erosion 在 iOS 27.3 正式版上已经失效，AdLock 把它救回来了。**

原版走的 worse_query 链在 27.3 被苹果封死，扫描直接归零。AdLock 只提取
Erosion-CN 的开屏广告精准封锁功能，整条链换成 **hotd0g**，在 iOS 27.3
正式版真机上跑通：carrier 自动发现、免选文件夹，扫描一次认出 **25 项
已锁定**的广告缓存，容器名逐个对应到 App，不再满屏「未知容器」。

不做 MobileGestalt，不做别的系统修改——就一件事：开屏广告，锁死。

> 本仓库（[summer87279149/adlock-hotd0g](https://github.com/summer87279149/adlock-hotd0g)）Fork 自 [muzifafa/adlock-hotd0g](https://github.com/muzifafa/adlock-hotd0g)（GPL-3.0），在原版 iOS 27.3 开屏广告精准封锁的基础上，新增跨 App 沙盒文件浏览器、可视化广告目录选择器和更多开屏广告规则，可直接构建或从 Actions 下载未签名 IPA 供自签使用。

## 本 Fork 新增改动（基于 muzifafa/adlock-hotd0g）

1. **跨 App 沙盒「文件」浏览器**（`Sources/SandboxBrowser/`）：
   - 新增「文件」Tab，按应用与 AppGroup 容器分类浏览沙盒目录，支持搜索应用名 / Bundle ID、路径导航、目录排序、查看文件详情与预览（文本 / JSON / Plist / 图片）、一键复制路径。
   - 「锁死」页中的扫描结果支持直接点击「在『文件』中查看目录」或「浏览沙盒目录」，方便核对广告缓存实际内容。
2. **自定义广告目录可视化选择与即时锁死**：
   - 「自定义」页新增「浏览 App 沙盒选择广告目录…」，可直接钻进目标 App 沙盒点选广告目录，不用手敲容器 UUID。
   - 支持「校验加入并立即锁死」，以及对单条自定义路径直接执行「锁死 / 恢复」；所有操作仍走统一安全校验（拒绝容器根、系统容器与受保护目录）。
3. **扩充开屏广告规则与中文应用名**（`Sources/AdRules.swift`）：
   - 新增内置 App 候选路径：**钉钉**（`Documents/splash_screen`、`Library/Caches/exclusive_operation_screen`）、**京东快递**（`Library/Caches/startADImage`、`JADYun`、`JDAdSDK`）。
   - 新增 13 条第三方广告 SDK 缓存目录规则：穿山甲/优量汇变体（`com.csjadsdk.bumedia`、`gdt_sdk_caches`、`com_qq_e_download`）以及智数 / Taku ADX（`SmartdigimktSDK`）、创见（`CJMobileAd`）、旺脉（`WangMai` / `U_adwangmai_sdk`）、趣盟（`QuMengAdSDK`）、美数（`MSAdSDK`）、章鱼（`OctAdSDK`）、聚量（`PTGAdSDK`）、领烨（`LYJTAdSDK` / `LingYeAdSDK`）。
   - 补齐 46 个常用 App 的中文显示名（微信、QQ、企业微信、支付宝、抖音、快手、拼多多、钉钉、飞书、京东快递、海雀等），减少裸 Bundle ID 显示。

## 致谢与来源

- [muzifafa/adlock-hotd0g](https://github.com/muzifafa/adlock-hotd0g)：本 Fork 的直接上游，完成了 iOS 27.3 hotd0g 链路适配、carrier 自动发现与容器名识别。

- [jailbreakdotparty/Erosion](https://github.com/jailbreakdotparty/Erosion)：上游原作。
- [Kianuni/Erosion-CN](https://github.com/Kianuni/Erosion-CN)：开屏广告精准封锁
  （扫描广告 SDK 缓存、清素材、目录锁 `0555`、`.erosion_adlock` 哨兵）源自此 fork。
- [kolbicz/WQFiles](https://github.com/kolbicz/WQFiles)：hotd0g 链容器枚举与跨容器
  `chmod` 的实现参考；hotd0g 原始研究见 [lostfnm/hotd0g](https://github.com/lostfnm/hotd0g)。
- 图标源自 Erosion 原项目的 PreviewIcon。

## 这版做了什么

1. **只提取开屏广告封锁**：保留 Erosion-CN 的扫描规则、路径库、白名单、
   清素材、哨兵与权限逻辑；不含 MobileGestalt 等其它功能。
2. **适配 iOS 27.3 正式版**：Erosion/Erosion-CN 原用的 worse_query 链在
   iOS 27.3 已失效，改为 hotd0g 链（iOS 27.3 正式版可用）。
3. **carrier 自动发现**：自签名环境下文件夹选择器点「打开」无反应，
   改为按 WQFiles 的做法自动发现 carrier（自身 Documents、Mobile
   Documents、File Provider Storage 等），免手动选文件夹；选择器保留为兜底。
4. **容器名识别**：用 containermanager xattr + `container_query` 枚举
   对应容器与 App，不再大面积显示「未知容器」。
5. **签名注意**：包内默认 Bundle ID 为 `com.muzifafa.adlock`；若签名证书
   不是通配证书，签名时必须把 Bundle ID 改成证书
   application-identifier 的后缀，否则 hotd0g 会以 XPC 4097 拒绝
   （签名识别与安装 ID 不一致）。改后会与同证书的其它 hotd0g 工具
   共用同一位置、互相覆盖。
6. 图标以 base64 文本存 `assets/AppIcon.png.b64`（快照推送只带 UTF-8），
   构建脚本在编译前解码写入 AppIcon。

## 许可证

GNU General Public License v3.0，全文见 `LICENSE`；来源与归因见
`NOTICE.md`。分发修改版须保留版权与许可证声明并标明修改。

---

## 构建未签名 IPA

仓库根目录即本目录（`AdLock.xcodeproj`、`Sources/`、`scripts/` 在顶层）。

GitHub Actions：push 到 `main` 或手动触发 `Build unsigned IPA`
（`.github/workflows/build-unsigned-ipa.yml`），在已核实的 `xcode-27`
runner 上构建，产物 artifact 名为 `AdLock-unsigned-ipa`
（内含 `AdLock-unsigned.ipa`）；失败时上传 `AdLock-build-logs`。

本地（需 macOS + Xcode 27.1 或更高）：

```sh
bash scripts/build-unsigned-ipa.sh
# 产物：build/AdLock-unsigned.ipa
```

脚本与 workflow 共用同一逻辑：选 Xcode、打印
`xcodebuild`/SDK 版本、Release + iphoneos 未签名构建、打包
`Payload/AdLock.app`、校验 zip 完整性、Info.plist 的 Bundle ID、
以及包内 `AdLock.entitlements`（App Group + Siri）。

为什么必须是 iOS 27.1+ SDK：下游签名/运行链路（WQ）要求构建的
SDK stamp ≥ 27.1。用 iOS 26 SDK（例如 GitHub 的 `macos-26` /
`macos-latest` runner，只有 Xcode 26.x）构建出的包 stamp 不达标，
可能被拒或行为异常。脚本默认在 SDK < 27.1 时直接失败；
`ALLOW_OLDER_SDK=1` 仅供本地临时验证，不要拿这种包去签名使用。
runner 核实证据见 `docs/BUILD_NOTES.md`。

## 签名设置（拿到未签名 IPA 之后）

未签名包不能直接安装，必须用自己的证书/签名工具签名。签名时逐项确认：

1. **Bundle ID 与证书一致**：包内默认 `com.muzifafa.adlock`；通配证书
   可保持不变，非通配证书签名时必须改成证书 application-identifier
   的后缀，否则 hotd0g XPC 4097 拒绝（见上文修复说明第 5 条）。
2. **App Group 必须保留且一致**：entitlements 含
   `com.apple.security.application-groups = [group.com.muzifafa.adlock]`。
   证书/描述文件需支持 App Group；签名工具里与 App Group 相关的
   开关按工具说明设置，最终以签完后包内 entitlements 实测为准，
   不要只看开关名字。
3. **Siri entitlement 必须保留**：
   `com.apple.developer.siri = true`。不要让签名工具把未知
   entitlement 剥掉。
4. 包内附带了 `AdLock.entitlements`（未签名构建不嵌入
   entitlements，此文件供签名工具/人工核对要应用的权限集）；
   签名后可用工具导出 entitlements 复核上述三项再安装。
5. 签名失败或装上闪退时，先复核 1–3 项，再怀疑代码；entitlement
   被剥是这类包最常见的失效原因。

## carrier 说明

carrier 不是证书，也不是 App Group。它是 hotd0g 需要的一份真实
FileProvider 书签。本修复版会自动发现 carrier（见上文第 3 条），
状态显示“carrier 已就绪”后即可扫描；自动发现失败时可在 App 内
手动选择文件夹兜底（自签名环境下选择器可能点「打开」无反应，
这正是改自动发现的原因）。

签名三项与 carrier 是两件事：Bundle ID 按证书类型处理（见上）、
App Group 保持 `group.com.muzifafa.adlock`、尽量保留 Siri
entitlement；carrier 由 App 自动发现，一般无需手动设置。

## 单项测试与回滚

首次只测一个不重要、已知有开屏广告的 App，不要一键全锁：

1. 设置 carrier，确认状态为已就绪；扫描并截图保存结果。
2. 只锁一个目标，确认目录变为 `0555` 且存在
   `.erosion_adlock` sentinel（`0444`）；杀掉目标 App 后重开
   两次，观察开屏广告与闪退情况。
3. 在 AdLock 内恢复该项，确认目录回到 `0755`、sentinel 已删，
   再重开目标 App 确认正常。单项通过后再考虑批量；白名单默认
   保留 `com.smzdm.client.ios`。

回滚：

1. 优先在 AdLock 内逐项恢复。卸载 AdLock 不会自动恢复已锁目录。
2. 若 AdLock 打不开，用 WQ Files 手动把目标目录权限改回 `0755`
   并删除 `.erosion_adlock`；单文件配置改回 `0644`。
3. 锁死会清空广告素材且不可逆，恢复只恢复权限，目标 App 会
   自行重建缓存。个别 App 锁后闪退时先恢复该项并加入白名单。

## 范围与排除项

- 只做开屏广告锁定；不做其它系统修改功能。
- **明确排除 MobileGestalt**：本工程不包含、不读取、不修改
  MobileGestalt 相关键值，也不依赖它实现锁定。任何引入
  MobileGestalt 的改动都超出本项目范围，需单独评审。

## 许可证与来源

本项目以 GNU General Public License v3.0 发布，全文见 `LICENSE`。
来源与归因说明见 `NOTICE.md`：本项目基于 GPL-3.0 的上游工作
（Erosion-CN、WQFiles 与 hotd0g）二次开发，衍生作品按 GPL-3.0
同等条件分发，源码随包提供。分发修改版时须保留版权与许可证
声明并标明修改。
