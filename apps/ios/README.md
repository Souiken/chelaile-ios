# 公交 · iPhone

SwiftUI，iOS 17 起，默认显示天津合成线路。样例中的车次、站序和车辆位置不能用于出行。首次打开即可体验附近、搜索、收藏和设置。点线路进入详情，点站名改变候车站，星标随方向及选站保存。

## Linux 上构建

在自己的 GitHub 仓库启用 Actions 并提交本目录和根目录的 .github/workflows/ios.yml。修改上述路径会自动运行 iOS 工作流。也可在默认分支的 Actions → iOS → Run workflow 手动运行。默认保留 online 关闭。工作流包含以下产物。

| 名称 | 内容 |
|---|---|
| Transit-unsigned | 无签名的 iphoneos IPA，不能直接安装。真机需要为应用配置自己的标识、证书及描述文件并签名 |
| iPhone-screenshots | 模拟器测试导出的截图，可在 Linux 查看。只有执行到截图步骤才有对应图片 |
| Simulator-results | Xcode 测试结果包，包含失败细节和附件 |

Linux 有 Swift 5.9 或更新工具链时，在本目录运行 swift test 可测数据解析、预计到站、站序和搜索。Package.swift 只包含纯逻辑，不生成 iOS 程序。完整应用由 project.yml 生成。macOS 侧安装 Xcode 16 或更高版本与 XcodeGen，在本目录运行 xcodegen generate，再打开 Transit.xcodeproj。默认 bundle ID 为 moe.souiken.transit，可在 project.yml 修改。工程未配置上架图标和签名。

## 接入在线服务

仅在已取得服务方允许并有兼容参数时启用。选择在线模式会向 web.chelaile.net.cn 和 api.chelaile.net.cn 请求数据。应用使用真实 iOS 客户端标识，未验证这些主机是否接受该渠道、无坐标线路请求及当前版本。未接入加密端点。静态和动态数据分别来自 lineRoute 和 timeTable，首站班次来自 depTimeTable。

手动在 GitHub 仓库 Settings → Secrets and variables → Actions → Variables 中设置 TRANSIT_CHANNELS，随后手动运行工作流并勾选 online。本地构建可在生成工程前将同样的 JSON 放入 App/Channels.json。此配置会打包进应用，不能包含秘密、令牌或私钥。以下只展示结构，须替换各字段；不要求的 vc 填空字符串。

~~~json
{
  "directory": {"s":"端类型","v":"版本","vc":"版本码","src":"城市目录渠道"},
  "city": {"s":"端类型","v":"版本","vc":"","src":"反查与旧城市表渠道"},
  "app": {"s":"端类型","v":"版本","vc":"版本码","src":"线路与车辆渠道"},
  "web": {"s":"端类型","v":"版本","vc":"版本码","src":"发车表渠道"}
}
~~~

未打包配置时不访问网络、不申请定位。在线构建也使用独立的离线模拟器测试，截图不能证明线上可用。联调前核对规格书第 8 节。应用内切换城市不会沿用此前的定位。线路查询默认不携带坐标。若服务要求坐标，可能无法使用线路搜索或详情。

## 已知边界

- 本版聚焦规格书第一阶段。地点推荐、物理站详情、提醒和历史统计尚未实现。
- 时刻表保留服务返回的时间文本，不自动推断跨日下一班。详情以车辆下一站估算剩余站数。
- 编写者在拟定规格前已看过部分 Android 实现，开发阶段依据规格独立编写 Swift，未进行严格人员隔离。
