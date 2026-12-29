# 公交 · iPhone

SwiftUI，iOS 17 起，默认使用在线数据。首次打开可定位查询附近站台，或手动选城后搜索。仅在用户主动定位后发送坐标。点线路进入详情，点站名改变候车站，星标随方向及选站保存。

## Linux 上构建

在自己的 GitHub 仓库启用 Actions 并提交本目录和根目录的 .github/workflows/ios.yml。修改上述路径会自动运行 iOS 工作流。也可在默认分支的 Actions → iOS → Run workflow 手动运行。推送构建默认联网。手动取消 online 可制作天津演示包，样例不可用于出行。工作流包含以下产物。

| 名称 | 内容 |
|---|---|
| Transit-unsigned | 无签名的 iphoneos IPA，不能直接安装。真机需要为应用配置自己的标识、证书及描述文件并签名 |
| iPhone-screenshots | 模拟器测试导出的截图，可在 Linux 查看。只有执行到截图步骤才有对应图片 |
| Simulator-results | Xcode 测试结果包，包含失败细节和附件 |

Linux 有 Swift 5.9 或更新工具链时，在本目录运行 swift test 可测数据解析、预计到站、站序和搜索。Package.swift 只包含纯逻辑，不生成 iOS 程序。完整应用由 project.yml 生成。macOS 侧安装 Xcode 26 或更高版本与 XcodeGen，在本目录运行 xcodegen generate，再打开 Transit.xcodeproj。默认 bundle ID 为 moe.souiken.transit，可在 project.yml 修改。工程未配置上架图标和签名。

## 接入在线服务

仅在已取得服务方允许并有兼容参数时启用。选择在线模式会向 web.chelaile.net.cn 和 api.chelaile.net.cn 请求数据。应用使用真实 iOS 客户端标识，未验证这些主机是否接受该渠道、无坐标线路请求及当前版本。未接入加密端点。静态和动态数据分别来自 lineRoute 和 timeTable，首站班次来自 depTimeTable。

内置参考规格的四组渠道参数，无需配置变量。若要覆盖参数，可在 GitHub 仓库 Settings → Secrets and variables → Actions → Variables 中设置 TRANSIT_CHANNELS，随后手动运行工作流并勾选 online。本地构建可在生成工程前将同样的 JSON 放入 App/Channels.json。此配置会打包进应用，不能包含秘密、令牌或私钥。以下只展示结构，须替换各字段；不要求的 vc 填空字符串。

~~~json
{
  "directory": {"s":"端类型","v":"版本","vc":"版本码","src":"城市目录渠道"},
  "city": {"s":"端类型","v":"版本","vc":"","src":"反查与旧城市表渠道"},
  "app": {"s":"端类型","v":"版本","vc":"版本码","src":"线路与车辆渠道"},
  "web": {"s":"端类型","v":"版本","vc":"版本码","src":"发车表渠道"}
}
~~~

模拟器 UI 测试使用 -TransitDemo 启动，固定使用合成数据。推送和在线手动构建会额外运行 Check Tianjin service separately，检查城市、线路、站序和车辆接口，未返回车辆时会提示。该步骤不阻止打包，境外 runner 的接口可用性可能与手机不同。网络失败不会用演示班次替代。联调前核对规格书第 8 节。应用内切换城市不会沿用此前的定位。线路查询默认不携带坐标。若服务要求坐标，可能无法使用线路搜索或详情。

## 已知边界

- 本版聚焦规格书第一阶段。地点推荐、物理站详情、提醒和历史统计尚未实现。
- 时刻表保留服务返回的时间文本，不自动推断跨日下一班。详情以车辆下一站估算剩余站数。
- 编写者在拟定规格前已看过部分 Android 实现，开发阶段依据规格独立编写 Swift，未进行严格人员隔离。
