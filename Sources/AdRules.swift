// SPDX-License-Identifier: GPL-3.0-or-later
// AdLock (com.muzifafa.adlock) — splash-ad cache locking only. No MobileGestalt.
//
// Provenance: the rule *concepts* (ad-SDK directory names, per-app splash
// paths, sentinel + 0555/0444 locking, whitelist/custom-path model) are
// derived from Erosion-CN's AdCacheBlockerView.swift (GPL-3.0,
// github.com/Kianuni/Erosion-CN) as audited in AUDIT.md. This file is an
// original re-implementation written for AdLock; no upstream code is copied
// verbatim. Directory/file names below are factual identifiers of third-party
// ad SDKs and apps.

import Foundation

/// Static rule tables for splash-ad detection. All name matching is
/// case-insensitive; keys are stored lowercased.
enum AdRules {

    /// Sentinel file written inside a locked directory so the parent cannot
    /// simply rmdir/removeItem the (otherwise empty) directory away.
    static let sentinelName = ".erosion_adlock"

    static let appContainersRoot = "/private/var/mobile/Containers/Data/Application"
    static let appGroupContainersRoot = "/private/var/mobile/Containers/Shared/AppGroup"

    /// Standard subdirectories shallow-scanned inside every container.
    static let shallowScanRoots = ["Documents", "Library/Caches", "Library/Application Support", "tmp"]

    /// How deep below a shallow-scan root generic matching may descend.
    /// Root children are depth 1.
    static let shallowScanMaxDepth = 3
    /// AppGroup container roots are also scanned directly (depth 1..2),
    /// skipping the standard top-level subdirectories handled separately.
    static let appGroupRootScanMaxDepth = 2

    // MARK: - Protection lists

    /// Containers that are never scanned or touched, by identifier.
    static let protectedIdentifiers: Set<String> = [
        "com.apple.posterboard",
        "com.apple.springboard",
        "com.apple.preferences",
        "com.apple.mobilephone",
        "com.jbdotparty.erosion"
    ]

    /// AppGroup identifier prefixes that are never scanned (system groups and
    /// proxy/VPN tools whose shared containers must not be disturbed).
    static let ignoredAppGroupPrefixes: [String] = [
        "group.com.apple.",
        "systemgroup.",
        "group.com.jbdotparty.",
        "group.com.muzifafa.adlock",
        "group.com.nssurge.",
        "group.com.liguangming.",
        "group.com.luo.",
        "group.com.loon",
        "group.ws.stash."
    ]

    /// Directory names we never match and never descend into: launch
    /// snapshots, WebKit/cookie stores, user downloads, databases, etc.
    static let neverTouchNames: Set<String> = [
        "splashboard", "webkit", "fscacheddata", "com.apple.nsurlsessiond",
        "cookies", "httpstorages", "preferences", "saved application state",
        "cloudkit", "snapshots", "flutter_assets", "downloads", "download",
        "uploads", "upload", "preload", "shaders", "shadercache",
        "metadata", "payload", "avatars", "database", "databases",
        "systemdata", "system", "bundle"
    ]

    /// Last-component names that may never be a lock target themselves
    /// (container roots and other dangerous roots), even via custom paths.
    static let forbiddenTargetNames: Set<String> = [
        "documents", "library", "caches", "tmp", "preferences",
        "application support", "splashboard", "webkit", "fscacheddata",
        "com.apple.nsurlsessiond", "cookies", "httpstorages",
        "saved application state", "cloudkit", "snapshots",
        "flutter_assets", "downloads", "download", "uploads", "upload",
        "databases", "database", "system", "bundle", "systemdata"
    ]

    /// Relative paths (inside a container) that are dangerous roots and may
    /// never be locked as a whole.
    static let forbiddenRelativeRoots: Set<String> = [
        "", ".", "documents", "library", "library/caches",
        "library/application support", "library/preferences", "tmp",
        "library/cookies", "library/httpstorages",
        "library/saved application state", "library/webkit",
        "library/splashboard", "systemdata"
    ]

    // MARK: - Generic ad-SDK directory names

    /// Lowercased directory name -> Chinese label shown in the UI.
    static let adDirectoryNames: [String: String] = [
        // 快手 / Kwai
        "ksadsdk": "快手广告 SDK (KSAdSDK)",
        "ksadcache": "快手广告缓存",
        "ksad_cache": "快手广告缓存",
        "com.kwad.sdk": "快手联盟 (Kwad)",
        "kwadsdk": "快手联盟 SDK",
        // 穿山甲 / Pangle / 字节
        "buadsdk": "穿山甲广告 (BUAdSDK)",
        "csjadsdk": "穿山甲广告 SDK",
        "csjadcache": "穿山甲广告缓存",
        "pangle_sdk": "穿山甲 Pangle SDK",
        "panglesdk": "穿山甲 Pangle SDK",
        "bytedancead": "字节广告缓存",
        "ttadsdk": "字节穿山甲 (TTAdSDK)",
        "pangolinad": "穿山甲广告 (Pangolin)",
        "gromoread": "GroMore 聚合广告",
        "ttadsplashsimplecache": "穿山甲开屏广告缓存 (TTAdSplashSimpleCache)",
        "com.csjadsdk.bumedia": "穿山甲媒体缓存 (CSJAdSDK)",
        "com.buadsdk.bumedia": "穿山甲媒体缓存 (BUAdSDK)",
        "com.pangle.bumedia": "穿山甲媒体缓存 (Pangle)",
        "com.hackemist.csjsdimagecache": "穿山甲图片缓存 (CSJSDImageCache)",
        "com.bytedance.adunion.bu_sdimagecache": "穿山甲联盟图片缓存 (BU_SDImageCache)",
        "csj_spalshcaches": "穿山甲开屏广告缓存 (csj_spalshCaches)",
        "csj_rewardfullcaches": "穿山甲激励/全屏广告缓存 (csj_rewardfullCaches)",
        "bu_rewardcaches": "穿山甲激励广告缓存 (bu_rewardCaches)",
        "cn_buadsdk_file_cache": "菜鸟穿山甲文件缓存 (cn_buadsdk_file_cache)",
        // 腾讯优量汇 / TAD
        "gdtmobsdk": "腾讯优量汇 (GDTMobSDK)",
        "gdt_splash": "优量汇开屏缓存",
        "gdtsplash": "优量汇开屏缓存",
        "gdtadcache": "优量汇广告缓存",
        "gdtnetcache": "优量汇网络缓存",
        "gdt_sdk_caches": "优量汇广告缓存 (GDT_SDK_Caches)",
        "com_qq_e_download": "优量汇广告下载缓存",
        "tadcache": "腾讯广告缓存 (TADCache)",
        "tencentad": "腾讯广告缓存",
        "qq_ad_cache": "腾讯广告缓存",
        "ylhadsdk": "优量汇广告 SDK",
        // 百度百青藤
        "baidumobad": "百度百青藤广告 (BaiduMobAd)",
        "bd_ad_cache": "百度广告缓存",
        "baidusplashad": "百度开屏广告",
        "bdsplashad": "百度开屏广告缓存 (BDSplashAd)",
        // 其他国内 SDK
        "beizisdk": "倍孜开屏广告 (BeiZi)",
        "beiziad": "倍孜广告缓存 (BeiZi)",
        "octopusad": "章鱼广告 (OctopusAd)",
        "jadyun": "京东直投广告 (JADYun)",
        "jdadsdk": "京东广告 SDK",
        "startadimage": "开屏广告图片缓存 (startADImage)",
        "sigmob": "Sigmob 广告 SDK",
        "windadsdk": "Sigmob / WindAd",
        "windad": "WindAd 广告缓存",
        "anythinksdk": "TopOn 聚合广告 (AnyThink)",
        "toponsdk": "TopOn 聚合广告 SDK",
        "tradplus": "TradPlus 聚合广告",
        "mintegral": "Mintegral 广告 SDK",
        "mtgadcache": "Mintegral 广告缓存",
        "tanxad": "阿里妈妈 Tanx 广告",
        "tanxsdk": "阿里妈妈 Tanx SDK",
        "sakuraad": "樱花广告 SDK",
        "ubixad": "优比客思广告 (UbixAd)",
        "qumengad": "趣盟广告 (QuMeng)",
        "qumengadsdk": "趣盟广告 SDK (QuMengAdSDK)",
        "smartdigimktsdk": "智数 / Taku ADX 广告 (SmartdigimktSDK)",
        "cjmobilead": "创见广告 (CJMobileAd)",
        "wangmai": "旺脉广告 (WangMai)",
        "u_adwangmai_sdk": "旺脉广告 SDK",
        "msadsdk": "美数广告 SDK (MSAdSDK)",
        "octadsdk": "章鱼广告 SDK (OctAdSDK)",
        "ptgadsdk": "聚量广告 SDK (PTGAdSDK)",
        "lyjtadsdk": "领烨广告 SDK (LYJTAdSDK)",
        "lingyeadsdk": "领烨广告 SDK (LingYeAdSDK)",
        // 海外 SDK
        "googlemobileads": "Google Mobile Ads",
        "gadcache": "Google AdMob 缓存",
        "unityads": "Unity Ads 缓存",
        "unityadscache": "Unity Ads 缓存",
        "vunglecache": "Vungle 广告缓存",
        "vungle_cache": "Vungle 广告缓存",
        "applovin": "AppLovin 广告缓存",
        "chartboost": "Chartboost 广告缓存",
        "inmobicache": "InMobi 广告缓存",
        "ironsource": "ironSource 广告缓存",
        // 通用开屏/启动广告目录名
        "splashad": "开屏广告缓存",
        "splashads": "开屏广告缓存",
        "splashadcache": "开屏广告缓存",
        "splash_ad": "开屏广告缓存",
        "splash_ads": "开屏广告缓存",
        "splashscreenad": "开屏广告缓存",
        "launchad": "启动开屏广告",
        "launchads": "启动开屏广告",
        "launchadcache": "启动广告缓存",
        "launch_ad": "启动广告缓存",
        "xhlaunchadcache": "XHLaunchAd 开屏广告",
        "xhlaunchad": "XHLaunchAd 开屏广告",
        "jwlaunchad": "JWLaunchAd 开屏广告",
        "openscreenad": "开屏广告目录",
        "open_screen_ad": "开屏广告目录",
        "adsplash": "开屏广告目录",
        "adcache": "应用内广告缓存",
        "adscache": "应用内广告缓存",
        "ad_cache": "应用内广告缓存",
        "ads_cache": "应用内广告缓存",
        "advertisingcache": "广告缓存目录",
        "startupad": "启动广告缓存",
        "startupads": "启动广告缓存",
        "bootad": "开机广告缓存",
        // 应用自有广告缓存目录名
        "wb_ad_cache": "微博开屏广告缓存",
        "wbadcache": "微博广告缓存",
        "zhadcache": "知乎广告缓存",
        "xyadcache": "小红书广告缓存",
        "qmadcache": "QQ音乐广告缓存",
        "xmlyadcache": "喜马拉雅广告缓存",
        "com.pinterest.pindiskcache.cnlaunchsplashfilediskcache": "菜鸟开屏广告缓存 (CNLaunchSplash)",
        "com.pinterest.cnsplashdiskcache.cnghomesecondfloordiskfilecache": "菜鸟开屏/首页二楼缓存 (CNSplashDiskCache)",
        "cnadrecommendflyvideoview": "菜鸟飞萤推荐视频广告缓存",
        "cnadrecommendvideoview": "菜鸟推荐视频广告缓存",
        "cnadrecommendvideo": "菜鸟推荐视频广告缓存",
        "adx_prefetch_data": "菜鸟 ADX 预加载广告缓存 (adx_prefetch_data)",
        "com.aweme.ad.twistimage": "抖音广告图片缓存 (com.aweme.ad.twistImage)",
        "com.aweme.commerce": "抖音商业化广告缓存 (com.aweme.commerce)",
        "tmeadcachefinder": "QQ音乐 TMEAd 广告索引缓存",
        "tmeadhybrid": "QQ音乐 TMEAd 混合广告缓存",
        "tmeadmob": "QQ音乐 TMEAd 广告缓存",
        "tmeadnative": "QQ音乐 TMEAd 原生广告缓存",
        "tmeadoperatescache": "QQ音乐 TMEAd 运营广告缓存",
        "tmeadreward": "QQ音乐 TMEAd 激励广告缓存",
        "tmeadvectorlayout": "QQ音乐 TMEAd 广告布局缓存",
        "tencent_gdtmob": "优量汇广告 SDK 缓存 (tencent_gdtmob)",
        "tencent_gdtimg": "优量汇广告图片缓存 (tencent_gdtimg)",
        "gdttangramsplash-mosaic": "优量汇动态开屏渲染组件 (GDTTangramSplash-mosaic)",
        "tmeadmedia": "TMEAd 临时广告素材",
        "tmeadsplash": "TMEAd 临时开屏广告素材",
        "gdtmedia": "优量汇临时广告素材",
        "topview": "抖音 TopView 联动开屏视频缓存",
        "aweme_splash_preload_resource": "抖音开屏互动动效预加载资源"
    ]

    // MARK: - Single-file splash/ad configs

    /// Lowercased exact file name -> label.
    static let adConfigFileNames: [String: String] = [
        "splash_ad.json": "开屏广告配置 (JSON)",
        "splashad.json": "开屏广告配置 (JSON)",
        "splash_ads.json": "开屏广告配置 (JSON)",
        "splash_cache.json": "开屏广告索引 (JSON)",
        "launch_ad.json": "启动广告配置 (JSON)",
        "launchad.json": "启动广告配置 (JSON)",
        "open_screen_ad.json": "开屏广告配置 (JSON)",
        "ad_splash.json": "开屏广告配置 (JSON)",
        "wb_splash_ad.json": "微博开屏配置 (JSON)",
        "splash_ad.plist": "开屏广告配置 (Plist)",
        "splashad.plist": "开屏广告配置 (Plist)",
        "launch_ad.plist": "启动广告配置 (Plist)",
        "xhlaunchad.plist": "XHLaunchAd 配置 (Plist)",
        "ad_splash.plist": "开屏广告配置 (Plist)",
        "wb_ad_cache.plist": "微博广告配置 (Plist)",
        "cnglaunchsplashprefetchads.plist": "菜鸟开屏预加载广告配置 (Plist)"
    ]

    /// Extensions eligible for the pattern-based single-file match
    /// (name tokens contain splash/launch + ad). Deliberately narrow so
    /// images and media are never matched.
    static let adConfigPatternExtensions: Set<String> = ["json", "plist"]

    // MARK: - Per-app built-in paths

    struct PerAppPath: Sendable {
        let relativePath: String
        let label: String
    }

    /// Bundle ID -> candidate relative paths inside that app's data container.
    /// Only reported when the path actually exists on disk.
    static let perAppPaths: [String: [PerAppPath]] = [
        "com.sina.weibo": [
            .init(relativePath: "Documents/wb_ad_cache", label: "微博开屏广告缓存"),
            .init(relativePath: "Library/Caches/wb_ad_cache", label: "微博开屏广告缓存"),
            .init(relativePath: "Documents/WBAdCache", label: "微博广告素材缓存"),
            .init(relativePath: "Library/Caches/WBAdCache", label: "微博广告素材缓存"),
            .init(relativePath: "Library/Caches/wbad_splash", label: "微博开屏素材")
        ],
        "com.sina.weibolite": [
            .init(relativePath: "Documents/wb_ad_cache", label: "微博轻享版广告缓存"),
            .init(relativePath: "Library/Caches/wb_ad_cache", label: "微博轻享版广告缓存"),
            .init(relativePath: "Library/Caches/WBAdCache", label: "微博广告缓存")
        ],
        "com.zhihu.ios": [
            .init(relativePath: "Library/Caches/ZHAdCache", label: "知乎开屏广告缓存"),
            .init(relativePath: "Library/Caches/ZHSplashAd", label: "知乎开屏广告"),
            .init(relativePath: "Documents/ZHAdCache", label: "知乎广告缓存"),
            .init(relativePath: "Library/Caches/LaunchAdCache", label: "知乎启动广告缓存")
        ],
        "com.netease.cloudmusic": [
            .init(relativePath: "Library/Caches/NEAdCache", label: "网易云开屏广告缓存"),
            .init(relativePath: "Library/Caches/AdCache", label: "网易云广告缓存"),
            .init(relativePath: "Documents/AdCache", label: "网易云广告缓存")
        ],
        "com.tencent.QQMusic": [
            .init(relativePath: "Library/Application Support/com.tencent.QQMusic/iData/iFlashScreen",
                  label: "QQ音乐开屏广告素材 (iFlashScreen)"),
            .init(relativePath: "Library/Application Support/com.tencent.QQMusic/iData/iAD",
                  label: "QQ音乐广告配置 (iAD)"),
            .init(relativePath: "Library/Application Support/com.tencent.QQMusic/iData/iAdStatInfo",
                  label: "QQ音乐广告统计 (iAdStatInfo)"),
            .init(relativePath: "Library/Application Support/com.tencent.QQMusic/iData/ADStat",
                  label: "QQ音乐广告统计 (ADStat)"),
            .init(relativePath: "Library/Application Support/com.tencent.QQMusic/iData/TmeAd",
                  label: "QQ音乐 TMEAd 广告配置 (TmeAd)"),
            .init(relativePath: "Library/Application Support/com.tencent.QQMusic/iData/playerTurnOverAd",
                  label: "QQ音乐播放器翻转广告 (playerTurnOverAd)"),
            .init(relativePath: "Library/Caches/TMEAdCacheFinder",
                  label: "QQ音乐 TMEAd 广告索引缓存 (TMEAdCacheFinder)"),
            .init(relativePath: "Library/TMEAdHybrid", label: "QQ音乐 TMEAd 混合广告缓存"),
            .init(relativePath: "Library/TMEAdMob", label: "QQ音乐 TMEAd 广告缓存 (TMEAdMob)"),
            .init(relativePath: "Library/TMEAdNative", label: "QQ音乐 TMEAd 原生广告缓存"),
            .init(relativePath: "Library/TMEAdOperatesCache", label: "QQ音乐 TMEAd 运营广告缓存"),
            .init(relativePath: "Library/TMEAdReward", label: "QQ音乐 TMEAd 激励广告缓存"),
            .init(relativePath: "Library/TMEAdVectorLayout", label: "QQ音乐 TMEAd 广告布局缓存"),
            .init(relativePath: "Library/tencent_gdtmob", label: "QQ音乐优量汇广告 SDK 缓存 (tencent_gdtmob)"),
            .init(relativePath: "Library/Caches/default/tencent_gdtimg",
                  label: "QQ音乐优量汇广告图片缓存 (tencent_gdtimg)"),
            .init(relativePath: "tmp/tmeadmedia", label: "QQ音乐 TMEAd 临时广告素材"),
            .init(relativePath: "tmp/tmeadsplash", label: "QQ音乐 TMEAd 临时开屏广告素材"),
            .init(relativePath: "tmp/gdtmedia", label: "QQ音乐优量汇临时广告素材"),
            .init(relativePath: "Documents/GDT", label: "QQ音乐优量汇广告缓存 (GDT)"),
            .init(relativePath: "Documents/FusionSDK", label: "QQ音乐 Fusion 广告素材缓存"),
            .init(relativePath: "Documents/DKDynamicSDK/business/GDTTangramSplash-mosaic",
                  label: "QQ音乐优量汇动态开屏组件 (GDTTangramSplash-mosaic)")
        ],
        "tv.danmaku.bilianime": [
            .init(relativePath: "Library/Caches/SplashAd", label: "B站开屏广告缓存"),
            .init(relativePath: "Library/Caches/BiliSplashAd", label: "B站开屏广告"),
            .init(relativePath: "Documents/SplashAd", label: "B站开屏广告")
        ],
        "com.bilibili.app.in": [
            .init(relativePath: "Library/Caches/SplashAd", label: "B站国际版开屏广告")
        ],
        "com.xingin.discover": [
            .init(relativePath: "Library/Caches/XYAdCache", label: "小红书广告缓存"),
            .init(relativePath: "Library/Caches/XHSSplashAd", label: "小红书开屏广告")
        ],
        "com.taobao.taobao4iphone": [
            .init(relativePath: "Documents/TBDocuments/bootImagebiz", label: "淘宝开屏启动配置 (bootImagebiz)"),
            .init(relativePath: "Documents/TBDocuments/bootImageDoc", label: "淘宝开屏启动缓存 (bootImageDoc)"),
            .init(relativePath: "Documents/TBDocuments/bootImagesDoc", label: "淘宝开屏启动缓存 (bootImagesDoc)"),
            .init(relativePath: "Library/Caches/TanxAd", label: "阿里妈妈 Tanx 广告"),
            .init(relativePath: "Library/Caches/TanxSDK", label: "阿里妈妈 Tanx SDK"),
            .init(relativePath: "Documents/SplashAd", label: "淘宝开屏广告")
        ],
        "com.taobao.fleamarket": [
            .init(relativePath: "Library/Caches/TanxAd", label: "闲鱼 Tanx 广告缓存"),
            .init(relativePath: "Library/Caches/SplashAd", label: "闲鱼开屏广告")
        ],
        "com.360buy.jdmobile": [
            .init(relativePath: "Library/Caches/startADImage", label: "京东开屏广告图片 (startADImage)"),
            .init(relativePath: "Library/Caches/JADYun", label: "京东直投广告 SDK"),
            .init(relativePath: "Library/Caches/JDAdSDK", label: "京东广告 SDK")
        ],
        "com.jingdong.app.mall": [
            .init(relativePath: "Library/Caches/startADImage", label: "京东开屏广告图片 (startADImage)"),
            .init(relativePath: "Library/Caches/JADYun", label: "京东直投广告 SDK"),
            .init(relativePath: "Library/Caches/JDAdSDK", label: "京东广告 SDK")
        ],
        "com.meituan.imeituan": [
            .init(relativePath: "Library/Caches/MTSplashAd", label: "美团开屏广告"),
            .init(relativePath: "Library/Caches/SplashAd", label: "美团开屏广告缓存")
        ],
        "com.dianping.dpscope": [
            .init(relativePath: "Documents/splashes_new", label: "大众点评开屏广告 (splashes_new)"),
            .init(relativePath: "Library/Caches/DPSplashAd", label: "大众点评开屏广告"),
            .init(relativePath: "Library/Caches/SplashAd", label: "大众点评广告缓存")
        ],
        "cn.10086.app": [
            .init(relativePath: "Library/DownloadCenter", label: "中国移动开屏与推广素材 (DownloadCenter)")
        ],
        "com.tencent.live4iphone": [
            .init(relativePath: "Library/Caches/QAD/PreloadImageAdOrderCache", label: "腾讯视频 QAD 预加载广告"),
            .init(relativePath: "Library/Caches/QAD/QADWatchHistoryAdCache", label: "腾讯视频 QAD 历史广告缓存"),
            .init(relativePath: "Library/Caches/QAD/maxViewAdCacheFolderName", label: "腾讯视频 QAD 开屏闪屏广告"),
            .init(relativePath: "Library/Caches/TAD/PushAdPendantCache", label: "腾讯视频 TAD 挂件推送广告"),
            .init(relativePath: "Library/Caches/TADCache", label: "腾讯视频 TAD 广告缓存"),
            .init(relativePath: "Documents/TADCache", label: "腾讯视频 TAD 文档广告缓存")
        ],
        "com.dragon.read": [
            .init(relativePath: "Documents/TTAdSplashSimpleCache", label: "番茄小说开屏广告缓存 (TTAdSplashSimpleCache)")
        ],
        "com.ss.iphone.ugc.aweme": [
            .init(relativePath: "Documents/TTAdSplashSimpleCache",
                  label: "抖音开屏广告缓存 (TTAdSplashSimpleCache)"),
            .init(relativePath: "Library/Caches/com.aweme.ad.twistImage",
                  label: "抖音广告图片缓存 (com.aweme.ad.twistImage)"),
            .init(relativePath: "Library/Caches/com.aweme.commerce",
                  label: "抖音商业化广告缓存 (com.aweme.commerce)"),
            .init(relativePath: "Library/Caches/TTPlayerCache/topview",
                  label: "抖音 TopView 联动开屏视频缓存 (topview)"),
            .init(relativePath: "Library/Application Support/gurd_cache/2373bbcf94c1b893dad48961d0a2d086/aweme_splash_preload_resource",
                  label: "抖音开屏互动动效预加载资源 (aweme_splash_preload_resource)"),
            .init(relativePath: "Documents/mmkv/kTTAdSplashManagerModelsKeyV4",
                  label: "抖音开屏排期模型缓存 (kTTAdSplashManagerModelsKeyV4)"),
            .init(relativePath: "Documents/mmkv/kBDASplashGlobalConfigCacheId",
                  label: "抖音 TopView 开屏预加载配置 (kBDASplashGlobalConfigCacheId)"),
            .init(relativePath: "Documents/mmkv/kBDASplashDouyinPreloadCacheMMKVIdList",
                  label: "抖音开屏预加载 ID 列表 (kBDASplashDouyinPreloadCacheMMKVIdList)"),
            .init(relativePath: "Documents/mmkv/kBDASplashRealtimeCacheMMKVNewIdList",
                  label: "抖音实时开屏 ID 列表 (kBDASplashRealtimeCacheMMKVNewIdList)"),
            .init(relativePath: "Documents/mmkv/kBDASplashMMKVVersionCidList",
                  label: "抖音开屏版本 CID 列表 (kBDASplashMMKVVersionCidList)"),
            .init(relativePath: "Documents/mmkv/com.awesome.splash.live",
                  label: "抖音直播 TopView 开屏缓存 (com.awesome.splash.live)")
        ],
        "ctrip.com": [
            .init(relativePath: "Library/Caches/LoadingImages", label: "携程开屏启动图缓存 (LoadingImages)")
        ],
        "ctrip.wireless": [
            .init(relativePath: "Library/Caches/LoadingImages", label: "携程开屏启动图缓存 (LoadingImages)")
        ],
        "com.autonavi.amap": [
            .init(relativePath: "Library/Caches/AmapSplashAd", label: "高德开屏广告"),
            .init(relativePath: "Library/Caches/SplashAd", label: "高德广告缓存")
        ],
        "com.baidu.BaiduMobile": [
            .init(relativePath: "Library/Caches/BaiduMobAd", label: "百度百青藤广告"),
            .init(relativePath: "Library/Caches/BDAdCache", label: "百度开屏广告缓存")
        ],
        "com.baidu.tieba": [
            .init(relativePath: "Library/Caches/BaiduMobAd", label: "贴吧百青藤广告"),
            .init(relativePath: "Library/Caches/TBAdCache", label: "贴吧广告缓存")
        ],
        "com.baidu.netdisk": [
            .init(relativePath: "Library/Caches/BaiduMobAd", label: "网盘百青藤广告"),
            .init(relativePath: "Library/Caches/BDSplashAd", label: "网盘开屏广告")
        ],
        "com.gemd.iting": [
            .init(relativePath: "Library/Caches/XMLYAdCache", label: "喜马拉雅广告缓存"),
            .init(relativePath: "Documents/XMLYAdCache", label: "喜马拉雅广告缓存")
        ],
        "com.hupu.games": [
            .init(relativePath: "Library/Caches/HupuAdCache", label: "虎扑开屏广告")
        ],
        "com.douban.frodo": [
            .init(relativePath: "Library/Caches/DoubanAdCache", label: "豆瓣开屏广告")
        ],
        "com.cainiao.cnwireless": [
            .init(relativePath: "Library/Caches/com.pinterest.PINDiskCache.CNLaunchSplashFileDiskCache",
                  label: "菜鸟开屏广告缓存 (CNLaunchSplash)"),
            .init(relativePath: "Library/Preferences/CNGLaunchSplashPrefetchAds.plist",
                  label: "菜鸟开屏预加载广告配置 (CNGLaunchSplashPrefetchAds.plist)"),
            .init(relativePath: "Library/Caches/com.pinterest.CNSplashDiskCache.CNGHomeSecondFloorDiskFileCache",
                  label: "菜鸟开屏/首页二楼缓存 (CNSplashDiskCache)"),
            .init(relativePath: "Library/Caches/cn_buadsdk_file_cache",
                  label: "菜鸟穿山甲文件缓存 (cn_buadsdk_file_cache)"),
            .init(relativePath: "Library/Caches/csj_spalshCaches",
                  label: "穿山甲开屏广告缓存 (csj_spalshCaches)"),
            .init(relativePath: "Library/Caches/csj_rewardfullCaches",
                  label: "穿山甲激励/全屏广告缓存 (csj_rewardfullCaches)"),
            .init(relativePath: "Library/Caches/bu_rewardCaches",
                  label: "穿山甲激励广告缓存 (bu_rewardCaches)"),
            .init(relativePath: "Library/Caches/com.BUAdSDK.bumedia",
                  label: "穿山甲媒体缓存 (BUAdSDK)"),
            .init(relativePath: "Library/Caches/com.CSJAdSDK.bumedia",
                  label: "穿山甲媒体缓存 (CSJAdSDK)"),
            .init(relativePath: "Library/Caches/com.pangle.bumedia",
                  label: "穿山甲媒体缓存 (Pangle)"),
            .init(relativePath: "Library/Caches/com.hackemist.CSJSDImageCache",
                  label: "穿山甲图片缓存 (CSJSDImageCache)"),
            .init(relativePath: "Library/Caches/com.bytedance.ADUnion.BU_SDImageCache",
                  label: "穿山甲联盟图片缓存 (BU_SDImageCache)"),
            .init(relativePath: "Documents/CNAdRecommendFlyVideoView",
                  label: "菜鸟飞萤推荐视频广告缓存"),
            .init(relativePath: "Documents/CNAdRecommendVideoView",
                  label: "菜鸟推荐视频广告缓存"),
            .init(relativePath: "Documents/CNAdRecommendVideo",
                  label: "菜鸟推荐视频广告缓存"),
            .init(relativePath: "Library/Caches/adx_prefetch_data",
                  label: "菜鸟 ADX 预加载广告缓存 (adx_prefetch_data)"),
            .init(relativePath: "Documents/adx_prefetch_data",
                  label: "菜鸟 ADX 预加载广告缓存 (adx_prefetch_data)")
        ],
        "com.laiwang.DingTalk": [
            .init(relativePath: "Documents/splash_screen", label: "钉钉开屏广告与启动图缓存 (splash_screen)"),
            .init(relativePath: "Library/Caches/exclusive_operation_screen", label: "专属钉钉运营开屏缓存 (exclusive_operation_screen)")
        ],
        "com.jd.jdlogistic": [
            .init(relativePath: "Library/Caches/startADImage", label: "京东快递开屏广告图片 (startADImage)"),
            .init(relativePath: "Library/Caches/JADYun", label: "京东直投广告 SDK"),
            .init(relativePath: "Library/Caches/JDAdSDK", label: "京东广告 SDK")
        ]
    ]

    // MARK: - Display names (fallback is the identifier itself)

    static let displayNames: [String: String] = [
        "com.sina.weibo": "微博",
        "com.sina.weibolite": "微博轻享版",
        "com.zhihu.ios": "知乎",
        "com.netease.cloudmusic": "网易云音乐",
        "com.tencent.qqmusic": "QQ音乐",
        "tv.danmaku.bilianime": "哔哩哔哩",
        "com.bilibili.app.in": "哔哩哔哩国际版",
        "com.xingin.discover": "小红书",
        "com.taobao.taobao4iphone": "淘宝",
        "com.taobao.fleamarket": "闲鱼",
        "com.360buy.jdmobile": "京东",
        "com.jingdong.app.mall": "京东",
        "com.jd.jdlogistic": "京东快递",
        "com.alcidae.video": "海雀",
        "com.meituan.imeituan": "美团",
        "com.dianping.dpscope": "大众点评",
        "cn.10086.app": "中国移动",
        "com.tencent.live4iphone": "腾讯视频",
        "com.dragon.read": "番茄小说",
        "ctrip.com": "携程",
        "ctrip.wireless": "携程",
        "com.autonavi.amap": "高德地图",
        "com.baidu.baidumobile": "百度",
        "com.baidu.tieba": "百度贴吧",
        "com.baidu.netdisk": "百度网盘",
        "com.gemd.iting": "喜马拉雅",
        "com.hupu.games": "虎扑",
        "com.douban.frodo": "豆瓣",
        "com.cainiao.cnwireless": "菜鸟",
        "com.smzdm.client.ios": "什么值得买",
        "com.tencent.xin": "微信",
        "com.tencent.mqq": "QQ",
        "com.tencent.ww": "企业微信",
        "com.alipay.iphoneclient": "支付宝",
        "com.ss.iphone.ugc.aweme": "抖音",
        "com.ss.iphone.ugc.awemelite": "抖音极速版",
        "com.ss.iphone.article.news": "今日头条",
        "com.jiangjia.gif": "快手",
        "com.xunmeng.pinduoduo": "拼多多",
        "me.ele.ios.eleme": "饿了么",
        "com.xiaojukeji.didi": "滴滴出行",
        "com.laiwang.dingtalk": "钉钉",
        "com.bytedance.ee.lark": "飞书",
        "com.baidu.map": "百度地图",
        "com.tencent.sosomap": "腾讯地图",
        "com.qiyi.iphone": "爱奇艺",
        "com.youku.youku": "优酷",
        "com.hunantv.imgotv": "芒果TV",
        "com.kugou.kugou1002": "酷狗音乐",
        "com.tencent.weread": "微信读书",
        "com.qidian.qdreaderappstore": "起点读书",
        "com.kmxs.reader": "七猫免费小说",
        "com.taobao.tmall": "天猫",
        "com.suning.suningebuy": "苏宁易购",
        "com.58.wuba": "58同城",
        "com.hpbr.bosszhipin": "BOSS直聘",
        "com.12306.rails12306": "铁路12306",
        "com.qunar.iphoneclient8": "去哪儿旅行",
        "com.fliggy.alipass": "飞猪旅行",
        "com.tencent.meeting": "腾讯会议",
        "com.quark.browser": "夸克",
        "com.ucweb.iphone.lowversion": "UC浏览器",
        "com.alibaba.wireless": "阿里巴巴 1688",
        "com.chaoxing.iform": "学习通",
        "com.netease.mailmaster": "网易邮箱大师",
        "com.ss.iphone.lark": "飞书",
        "com.zhiliaoapp.musically": "TikTok",
        "ph.telegra.telegraph": "Telegram",
        "com.atebits.tweetie2": "X (Twitter)",
        "com.google.ios.youtube": "YouTube",
        "com.spotify.client": "Spotify",
        "com.burbn.instagram": "Instagram",
        "net.whatsapp.whatsapp": "WhatsApp",
        "com.nssurge.inc.surge-ios": "Surge"
    ]

    static func displayName(forIdentifier identifier: String, isAppGroup: Bool) -> String {
        if isAppGroup {
            let candidate = identifier.hasPrefix("group.")
                ? String(identifier.dropFirst("group.".count))
                : identifier
            if let name = displayNames[candidate.lowercased()] {
                return "[共享组] \(name) (\(identifier))"
            }
            return "[共享组] \(identifier)"
        }
        if let name = displayNames[identifier.lowercased()] {
            return "\(name) (\(identifier))"
        }
        return identifier
    }

    // MARK: - Classification

    /// Returns a label if a directory name looks like an ad/SDK cache.
    /// Exact table first; otherwise a token-based heuristic requiring an
    /// "ad"/"ads" token plus a splash/launch/cache/sdk-style modifier, so
    /// names merely containing the letters "ad" (e.g. "Downloads") never hit.
    static func classifyDirectory(name: String) -> String? {
        let lower = name.lowercased()
        if neverTouchNames.contains(lower) { return nil }
        if let label = adDirectoryNames[lower] { return label }
        let tokens = boundaryTokens(name)
        guard tokens.contains("ad") || tokens.contains("ads") else { return nil }
        let modifiers: Set<String> = ["sdk", "splash", "launch", "cache", "banner", "interstitial", "mob"]
        if tokens.contains(where: { modifiers.contains($0) }) {
            return "广告缓存目录 (\(name))"
        }
        return nil
    }

    /// Returns a label if a file name looks like a splash/ad config file.
    static func classifyConfigFile(name: String) -> String? {
        let lower = name.lowercased()
        if let label = adConfigFileNames[lower] { return label }
        let ext = (lower as NSString).pathExtension
        guard adConfigPatternExtensions.contains(ext) else { return nil }
        let stem = (lower as NSString).deletingPathExtension
        let tokens = boundaryTokens(stem)
        let hasAd = tokens.contains("ad") || tokens.contains("ads")
        let hasSplash = tokens.contains("splash") || tokens.contains("launch")
        if hasAd && hasSplash {
            return "开屏广告配置 (\(name))"
        }
        return nil
    }

    /// Splits a name on `_`, `-`, `.`, spaces and ASCII camelCase boundaries.
    static func boundaryTokens(_ raw: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        let scalars = Array(raw.unicodeScalars)
        for i in scalars.indices {
            let s = scalars[i]
            if s == "_" || s == "-" || s == "." || s == " " {
                if !current.isEmpty {
                    tokens.append(current.lowercased())
                    current = ""
                }
                continue
            }
            let isUpper = s.value >= 65 && s.value <= 90
            if isUpper, !current.isEmpty {
                let prev = scalars[i - 1]
                let prevIsLower = prev.value >= 97 && prev.value <= 122
                let nextIsLower = i + 1 < scalars.count
                    && scalars[i + 1].value >= 97 && scalars[i + 1].value <= 122
                if prevIsLower || nextIsLower {
                    tokens.append(current.lowercased())
                    current = ""
                }
            }
            current.unicodeScalars.append(s)
        }
        if !current.isEmpty { tokens.append(current.lowercased()) }
        return tokens
    }

    /// Minimal still-valid payload written into a locked single config file,
    /// so parsers see an empty config instead of corrupt data.
    static func minimalPayload(forFileName name: String) -> Data {
        switch (name as NSString).pathExtension.lowercased() {
        case "json":
            return Data("{}".utf8)
        case "plist":
            let empty: [String: Any] = [:]
            if let data = try? PropertyListSerialization.data(
                fromPropertyList: empty, format: .xml, options: 0) {
                return data
            }
            return Data()
        case "xml":
            return Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><root/>".utf8)
        default:
            return Data()
        }
    }

    /// Whether a container identifier must be skipped entirely.
    static func shouldSkipContainer(identifier: String, isAppGroup: Bool, selfBundleID: String) -> Bool {
        let lower = identifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return true }
        if lower == selfBundleID.lowercased() { return true }
        if lower == "group.\(selfBundleID.lowercased())" { return true }
        if protectedIdentifiers.contains(lower) { return true }
        if isAppGroup {
            return ignoredAppGroupPrefixes.contains { lower.hasPrefix($0) }
        }
        return lower.hasPrefix("com.apple.")
    }
}

// MARK: - Path canonicalization & container math (pure string logic)

enum AdPath {

    /// Canonical form used everywhere in AdLock: `/private/var/...`,
    /// standardized, no trailing slash (except root).
    static func canonical(_ raw: String) -> String {
        var p = (raw.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).standardizingPath
        if p == "/var" {
            p = "/private/var"
        } else if p.hasPrefix("/var/") {
            p = "/private" + p
        }
        while p.count > 1 && p.hasSuffix("/") {
            p.removeLast()
        }
        return p
    }

    struct ContainerRef: Sendable, Equatable {
        /// e.g. /private/var/mobile/Containers/Data/Application/<UUID>
        let rootPath: String
        let isAppGroup: Bool
        /// Path relative to the container root; empty for the root itself.
        let relativePath: String
    }

    /// If `path` is a container root or lives inside one, describe it.
    /// Returns nil for anything outside the two container trees.
    static func containerRef(forPath raw: String) -> ContainerRef? {
        let p = canonical(raw)
        for (base, isGroup) in [(AdRules.appContainersRoot, false),
                                (AdRules.appGroupContainersRoot, true)] {
            if p == base { return nil } // the parent of all containers
            guard p.hasPrefix(base + "/") else { continue }
            let rest = String(p.dropFirst(base.count + 1))
            let parts = rest.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
            guard let uuid = parts.first, !uuid.isEmpty else { return nil }
            let root = base + "/" + uuid
            let rel = parts.dropFirst().joined(separator: "/")
            return ContainerRef(rootPath: root, isAppGroup: isGroup, relativePath: rel)
        }
        return nil
    }

    static func lastComponent(_ path: String) -> String {
        (path as NSString).lastPathComponent
    }

    static func parentPath(_ path: String) -> String {
        (path as NSString).deletingLastPathComponent
    }

    static func joining(_ base: String, _ component: String) -> String {
        (base as NSString).appendingPathComponent(component)
    }

    /// Plausible Bundle/AppGroup identifier: dotted, no spaces or slashes.
    static func looksLikeIdentifier(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 3, t.count <= 200, t.contains(".") else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_"))
        return t.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
}
