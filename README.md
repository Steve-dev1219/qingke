# 清课 QingKe

原生无广告 iOS 课程表（Swift 6 / Xcode 27.1 / iOS 26.0+），内置可清空的民航示例课表。基于 SwiftUI Scene、SwiftData、WidgetKit、App Intents、ActivityKit（灵动岛 Live Activity），Liquid Glass 仅用于浮动功能层。

## 工程结构
- `QingKe.xcodeproj` & `project.yml`（XcodeGen 兜底）：`QingKe` + 嵌入 `QingKeWidget`，共享 `Shared/` 与 `NextCourseIntent.swift`。
- `Shared/`：`CourseModels.swift`、`SharedStore.swift`（App Group `snapshot.json` / `UserDefaults`）。
- `QingKe/`：`QingKeApp.swift`、`Models/CourseRecord.swift`、`Import/`（WebView 整页抓取/识别/四类解析+正方JSON+ICS+CSV+PDF）、`Services/`（通知/Keychain/Live Activity）、`Views/`（今日/课表/编辑/导入/设置）、`Assets.xcassets`（AppIcon 需补 1024×1024 PNG）、`Info.plist`、`QingKe.entitlements`。
- `QingKeWidget/`：`QingKeWidgetBundle.swift`、`QingKeWidget.swift`（小/中/大+锁屏三态）、`NextCourseLiveActivity.swift`（灵动岛/锁屏实时活动）、`NextCourseIntent.swift`、`Info.plist`、`QingKeWidget.entitlements`。
- `Fixtures/`：正方/强智/通用脱敏 HTML；`prototype/index.html`：单文件无外链原型。

## Mac 打开与真机安装
1. Xcode 27.1 打开 `QingKe.xcodeproj`（或 `xcodegen generate`），在 `AppIcon.appiconset` 补 1024×1024 PNG。
2. 两 target 在 Signing & Capabilities 选个人 Team，改 Bundle ID（`com.<you>.qingke` / `.widget`），同步改两份 entitlements 与 `Shared/SharedStore.swift` 的 `appGroupID` 为 `group.com.<you>.qingke`。
3. iPhone（iOS 26.0+）开 **隐私与安全性 › 开发者模式**，`⌘R` 安装后到 **VPN 与设备管理** 信任证书。**免费 Apple ID 签名有效期 7 天**（重装保数据，上限 3 个 App）；付费开发者（$99/年）为 1 年。

## 教务导入与 Fixtures 验证
- 「导入」已预置中飞院教务入口（正方，经 WebVPN：`jwpt-cafuc-edu-cn-s.vpn.cafuc.edu.cn:8118/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151`；校内网可换原站 `jwpt.cafuc.edu.cn`）。登录进个人课表查询页、选好学年学期后点 **「抓取课表」**，识别整个页面：优先同源请求正方 JSON 接口（`xskbcx_cxXsKb.html` 的 `kbList`）拿全量课程，失败自动降级抓整个 DOM 表格（含跨行课程格；红色斜体待筛选课程单独标记、默认不导入），再不行可用页面「输出PDF」后文件导入 PDF。预览确认后写入。凭据仅走 WebView Cookie，不落盘，可随时「清会话」。
- 今日页可点「在灵动岛显示下一节课」启动 Live Activity（需在系统设置允许实时活动）。
- 将 `Fixtures/sample-{zhengfang,qiangzhi,generic}.html` 通过「文件导入」或复制源码「粘贴导入」验证识别与解析。

## 已知边界与上架注意
- **边界**：于 Linux 生成未实机编译，请在 Mac Xcode 27.1 `⌘B` 核验；教务改版需调 `ScheduleParsers.swift`（失败显示原始文本兜底）；本地通知仅排未来 14 天内最多 60 条。
- **上架**：补 `PrivacyInfo.xcprivacy`（声明 `UserDefaults` `CA92.1`）；无云端账号（设置页支持二次确认清空，若后续加同步账号须提供应用内账号删除）；网页抓取审核敏感，须保持用户自主登录的可见 WebView、不绕过验证码或上传密码，提审以 ICS/CSV/手动录入为主路径说明。

## 没有 Mac 怎么办（云端编译 + 侧载）
1. 把本工程推到 GitHub 仓库（公开仓库 macOS 构建分钟免费；私有仓库有免费额度、超出收费），`.github/workflows/ios-build.yml` 会在 GitHub 的 `xcode-27` 云端 Mac（默认 Xcode 27.1）上自动编译验证，并产出未签名 `QingKe-unsigned.ipa` 构建产物供下载。
2. 在 Windows/Mac 电脑装 AltServer、iPhone 装 AltStore（或 SideStore），用自己的免费 Apple ID 把 IPA 重签名侧载到 iPhone；免费签名 7 天有效、最多 3 个自签 App，AltStore 可在同一 Wi-Fi 下自动续签。
3. 注意：App Group / 小组件等 entitlement 在免费重签名下可能受限，若小组件读不到数据，优先检查 App Group 是否被重签名保留；付费开发者账号（$99/年）可走 TestFlight 90 天分发、无此限制。
