# AppVersionKit

用 Swift 宏为函数和类的构造声明 App 最低版本，也可以在展示入口前用同一规则查询。版本来自主 Bundle 的 `CFBundleShortVersionString`，可选的最低 build 来自 `CFBundleVersion`。

## Swift Package Manager

在 Xcode 的 Package Dependencies 添加 `https://github.com/AmatsuZero/AppVersionKit.git`，选择发布标签，将产品 `AppVersionKit` 加入目标。SwiftPM 会从 [swiftlang/swift-syntax](https://github.com/swiftlang/swift-syntax) 拉取宏依赖。0.2.0 使用 Swift tools 6.4 和 SwiftSyntax 604.0.0，包的最低平台为 iOS / iPadOS 15.1、macOS 12。

```swift
import AppVersionKit

@AppAvailable(min: "1.11.0", minBuild: 1200, onUnavailable: .skip)
func showPayment() {
    print("打开支付页面")
}

@AppAvailableClass(min: "1.11.0", minBuild: 1200)
final class PaymentSession {}

let canPay = AppVersionRuntime.isAvailable(min: .init(1, 11, 0), minBuild: 1200)
```

- 营销版本使用三段十进制数字，区间为 `min <= current < max`。上例中，`1.11.0 (1199)` 不满足，`1.11.0 (1200)` 和 `1.11.1 (1)` 均满足。
- 函数默认策略 `.assert` 在版本不满足时触发 `preconditionFailure`。`.skip` 只支持 Void 函数，可与系统 `@available` 共用。每个函数限一个函数体宏。
- 类宏在实例存储属性初始化时执行检查，实参和部分初始化代码可能先执行。静态成员调用和已有实例的访问不会触发构造检查。`-Ounchecked` 构建不能依赖前置条件检查。
- 测试可以用 `AppVersionRuntime.withProvider(_:operation:)` 在作用域内注入版本。实际签名及同步、异步用例见 [Runtime 测试](Tests/AppVersionRuntimeTests)。

## 验证

```sh
swift test
swift test -Xswiftc -DAVK_ALTERNATE --filter ConsumerBehaviorTests
```

在 Xcode 打开 [Demo](Demo/AppVersionDemo.xcodeproj) 可运行 iOS 示例。项目也包含 CocoaPods 的本地打包与模拟器消费测试，可以在 Apple Silicon Mac 上使用已验证的 Xcode 27.2、CocoaPods 1.17.0 运行。GitHub 发布的是源码快照。

```sh
Scripts/package-pod.sh 0.2.0 build/pod
python3 Scripts/check-pod-consumer.py --archive build/pod/AppVersionKit-0.2.0.zip \
  --version 0.2.0 --simulator "$SIMULATOR_UDID" --result PodTests.xcresult
```

## 版权

项目沿用 podspec 中的作者和许可标注：UgreenHome，Proprietary。SwiftSyntax 的许可见其上游仓库，打包脚本随宏插件附上相应声明。
