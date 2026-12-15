# 清课上架 App Store 清单

## 1. 付费开发者账号（必须，Cook 本人办）
- Apple Developer Program 个人注册：¥688/年（中国大陆），Apple Developer App 内填法定姓名+身份证+自拍验证，双重认证开启。
- 商店页开发商名显示本人姓名（个人账号）。
- 好处顺带：TestFlight 90 天分发、签名 1 年、App Group/小组件 entitlement 完整。

## 2. 中国大陆区：ICP App 备案（最耗时，先启动）
- 联网 App 上国区需工信部 App 备案号，App Store Connect 填号核验，无号则国区不可用（其他地区不受影响）。
- 路径：域名 + 境内服务器 → 网站 ICP 备案（7–20 工作日）→ App 备案（7–20 工作日），合计约 3–8 周。
- 备案主体/App 名/Bundle ID 须与商店信息一致；改名要报备变更。
- 另有国区合规声明（AI 生成内容/安全评估等）需在 App Store Connect 完成。

## 3. 工程侧（Muse 负责）
- Bundle ID 定版（现 com.cook.qingke，上架前可改，改后备案同步）。
- AppIcon 1024×1024、PrivacyInfo.xcprivacy、隐私政策网页（可托管 GitHub Pages，非国区备案用途）。
- 签名与上传：GitHub Actions 云端 Mac + App Store Connect API Key 自动 Archive 上传 TestFlight，无需本地 Mac。
- 商店素材：6.9 英寸等尺寸截图、描述、关键词、年龄分级、App 隐私标签（清课数据全本地，标签好填）。

## 4. 审核风险（清课特有）
- 内置 WebView 登录学校教务并抓取课表：审核员无中飞院账号，需提供演示模式/示例数据 + 审核备注说明用途；强调凭据只经学校页面、数据只存本地。
- 不得使用学校名称/校徽做品牌暗示；「清课」通用名+通用描述更安全，教务导入写成「支持正方教务系统」。
- 功能完整性（4.2）：手动添加/ICS/CSV 导入保证无教务账号也能完整使用。
- 若被拒：按拒审条款改后重提，或先上非国区+TestFlight 校内分发。

## 顺序建议
先侧载自用验证 → 决定是否公开 → 注册开发者账号（TestFlight 校内分发）→ 同步启动 ICP 备案 → 备素材提审。
