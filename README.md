# AppVersionKit

用 Swift 宏为函数和类的构造声明 App 最低版本，也可以在展示入口前用同一规则查询。版本来自主 Bundle 的 `CFBundleShortVersionString`，可选的最低 build 来自 `CFBundleVersion`。

## Swift Package Manager

在 Xcode 的 Package Dependencies 添加 `https://github.com/AmatsuZero/AppVersionKit.git`，选择发布标签，将产品 `AppVersionKit` 加入目标。SwiftPM 会从 [swiftlang/swift-syntax](https://github.com/swiftlang/swift-syntax) 拉取宏依赖。0.9.0 使用 Swift tools 6.4 和 SwiftSyntax 604.0.0，包的最低平台为 iOS / iPadOS 15.1、macOS 12。

```swift
import AppVersionKit

@AppAvailable(min: "1.11.0", minBuild: 1200, onUnavailable: .skip)
func showPayment() {
    print("打开支付页面")
}

@AppAvailableClass(min: "1.11.0", minBuild: 1200)
final class PaymentSession {}

let canPay = AppVersionRuntime.isAvailable(min: "1.11.0", minBuild: 1200)
```

- 营销版本使用三段十进制数字，区间为 `min <= current < max`。上例中，`1.11.0 (1199)` 不满足，`1.11.0 (1200)` 和 `1.11.1 (1)` 均满足。
- 版本边界可直接传入三段式字符串，例如 `AppVersionRuntime.isAvailable(min: "1.11.0", max: "2.0.0")`。字符串版本可与 `minBuild`、`feature` 组合，格式无效时返回 `false`。原有 `AppVersion` 参数仍可用，构建期检查器也能识别字符串字面量写法。
- 函数默认策略 `.assert` 在版本不满足时触发 `preconditionFailure`。`.skip` 只支持 Void 函数，可与系统 `@available` 共用。每个函数限一个函数体宏。
- 类宏在实例存储属性初始化时执行检查，实参和部分初始化代码可能先执行。类体内直接声明的静态方法和类方法也默认执行检查。已有实例的访问不会触发构造检查。`-Ounchecked` 构建不能依赖前置条件检查。
- 测试可以用 `AppVersionRuntime.withProvider(_:operation:)` 在作用域内注入版本。实际签名及同步、异步用例见 [Runtime 测试](Tests/AppVersionRuntimeTests)。

### 限制类的静态方法和类方法

`@AppAvailableClass` 的 `checkStaticMethods` 默认是 `true`。类体内直接声明的 `static func` 和 `class func` 会在进入方法体前按类的版本、build 和 Feature Flag 规则检查。

```swift
@AppAvailableClass(min: "1.15.0")
final class PaymentSession {
    static func start() {}
    class func retry() -> Bool { true }
}

func openPayment() {
    guard PaymentSession.isAppAvailable else { return }
    PaymentSession.start()
}
```

同一静态方法可以额外标记 `@AppAvailable`，运行时先检查类规则，再检查方法自己的规则。实例方法、属性访问器、extension 中新增的方法，以及子类自行实现的 override 需要分别声明限制。构建期 checker 会识别直接静态调用，并提示调用方用 `Type.isAppAvailable` 保护。

从 `0.6.0` 升级时，请检查已有类标注。在 `0.6.0` 中省略 `checkStaticMethods` 等同于 `false`，从 `0.7.0` 起等同于 `true`。需要允许低版本调用静态方法的类，可显式写 `checkStaticMethods: false`，保留仅检查构造的行为。

## 运行时不可用事件

从 `0.5.0` 起，SDK 提供 `AppAvailabilityEvent` 和全局的 `configureAvailabilityEventHandler(_:)`。函数或类宏走到不可用分支时，SDK 才同步调用已安装的 handler。Bool 查询和 `isAppAvailable` 不会产生事件，SDK 默认不安装 handler，也不写日志、计数或发起网络请求。

```swift
AppVersionRuntime.configureAvailabilityEventHandler { event in
    metrics.record(
        declaration: event.declaration,
        sourceFile: event.sourceFile,
        line: event.line,
        feature: event.feature
    )
}
```

事件包含函数或类型、宏声明所在的 `sourceFile`、行列、版本和 build 区间、Feature Flag 以及 `.skip` 或 `.assert` 策略。同名函数或类可用源位置区分。handler 在调用线程上执行，SDK 会在释放内部锁后调用它。每个通过单一 SPM 或 CocoaPods 分发链路链接进进程的 Runtime 共享一个 handler，宿主应在启动期配置一次；传入 `nil` 会停止接收事件。对于 `.assert` 和类构造失败，宏也会把相同的源位置传给 `preconditionFailure`。

## Feature Flag

从 `0.3.0` 起，函数、类构造和 Bool 查询都能指定业务开关。这里的 `feature` 是运行时开关的键名（如 `"NewPayment"`），不是 Xcode Build Settings 里的预处理宏或 `#if` 编译条件——`@AppAvailable` 在编译期生成检查代码，开关值则由宿主在运行时提供的 Provider 决定。

版本号来自打包时写入的 Bundle，运行期固定，控制「哪些 App 版本可以用」；feature 由 Provider 在运行时回答，控制「同一版本内，此刻这个用户能不能用」。两者组合起来可以做灰度发布、A/B 实验或服务端关停，而不必重新发版。

SDK 不负责拉取或存储开关值，也不发网络请求；键名原样传给 Provider，数据来源由你决定：启动时加载的远程配置、按用户或地区计算的分组、UserDefaults 等。宿主在启动时安装自己的 Provider，例如使用已加载到内存中的开关集合：

```swift
struct AppFlags: FeatureFlagProvider {
    let enabled: Set<String>
    func isEnabled(_ feature: String) -> Bool { enabled.contains(feature) }
}

AppVersionRuntime.configureFeatureFlags(AppFlags(enabled: ["NewPayment"]))

@AppAvailable(min: "1.11.0", minBuild: 1200, feature: "NewPayment", onUnavailable: .skip)
func showPayment() {}

@AppAvailableClass(feature: "NewPayment")
final class PaymentCoordinator {}

let canShowPayment = AppVersionRuntime.isAvailable(min: .init(1, 11, 0), minBuild: 1200, feature: "NewPayment")
```

版本和 build 都满足后才同步查询开关。仅指定 `feature` 时可以单独按开关判断。宏要求非空且包含非空白字符的字符串字面量，`nil` 表示没有开关约束。SDK 将键按原样传给 Provider。未配置 Provider 时查询返回 `false`；自定义 Provider 应对未知键返回 `false`。函数沿用 `.assert` 或 `.skip`，类在创建时执行检查。

宿主可以重新安装线程安全的 Provider；进行中的查询可以使用之前的 Provider。测试可用同步或异步的 `AppVersionRuntime.withFeatureFlagProvider(_:operation:)` 临时覆盖开关，退出作用域后恢复；版本 Provider 可独立覆盖。

## 在构建时检查调用点

给类标记 `@AppAvailableClass` 后，调用方可用 `Type.isAppAvailable` 查询同一条规则。属性会查询当前 Provider；在构造失败时，SDK 仍会执行原有的运行时保护。

```swift
@AppAvailableClass(min: "1.15.0")
final class PaymentSession {}

func startPayment() {
    guard PaymentSession.isAppAvailable else { return }
    _ = PaymentSession()
}
```

`app-availability-check` 是在构建机执行的可选工具。将 App target 的 Swift 源文件列表、实际营销版本和 build 传给它。CocoaPods 版随包提供 `Plugins/app-availability-check`。SwiftPM 消费方可在 SDK checkout 中执行同名产品。

```sh
swift run app-availability-check --version 1.11.0 --build 3 --file-list app-sources.txt
```

清单每行一个 Swift 文件路径，也可直接传入源文件。SDK 默认对未保护的调用报 `error`。函数和类都可以在声明处选择 `severity: .warning` 或 `.error`。

```swift
@AppAvailable(min: "1.15.0", onUnavailable: .skip, severity: .warning)
func showPreview() {}

@AppAvailableClass(min: "1.15.0", severity: .error)
final class PaymentSession {}
```

宏上显式指定的级别优先。宿主可通过 `--severity warning` 或 `--severity error` 调整未写 `severity` 的声明。一次扫描会输出全部诊断，只要出现一个 error 就返回 1；仅有 warning 或无诊断时返回 0，输入错误返回 2。`severity` 控制构建提示，运行时仍由函数的 `onUnavailable` 或类的构造检查处理。版本和 build 满足后，纯版本限制的诊断会消失；动态 Feature Flag 仍需运行时检查。

### Xcode App 使用 SwiftPM

在 App target 的 **Build Phases → Run Build Tool Plug-ins** 点击 **+**，选择 `AppVersionKitAvailability`。首次构建按 Xcode 提示信任插件。日常 Build 会读取该 target 当次的 `MARKETING_VERSION`、`CURRENT_PROJECT_VERSION` 和可选的 `APP_AVAILABILITY_SEVERITY`。Demo 已配置这个阶段。

### 纯 SwiftPM 消费包

将以下插件声明加到需要检查的 target，包依赖可锁至 0.9.0。

```swift
.executableTarget(
    name: "MyApp",
    dependencies: [.product(name: "AppVersionKit", package: "AppVersionKit")],
    plugins: [.plugin(name: "AppVersionKitAvailability", package: "AppVersionKit")]
)
```

在消费包的 `Package.swift` 旁创建 `AppVersionKit.json`。营销版本与 build 都是字符串，可选的 `severity` 默认为 `"error"`。修改配置后再次运行 `swift build` 会重新检查。Xcode App target 直接使用自己的 Build Settings，无需这份 JSON。

```json
{"version": "1.15.0", "build": "3", "severity": "warning"}
```

### CocoaPods App

GitHub 提供 SDK 源码及本地打包脚本。已有私有 Specs 源的项目可先按下方示例打包 Pod 并发布到自己的源。调用点插件支持含有 `Plugins/app-availability-check` 的二进制 Pod。

```ruby
# Gemfile
gem 'cocoapods-appversionkit', git: 'https://github.com/AmatsuZero/AppVersionKit.git', tag: '0.9.0'
```

```ruby
# Podfile（保留项目现有的 Specs 源）
plugin 'cocoapods-appversionkit'

target 'MyApp' do
  pod 'AppVersionKit', '0.9.0'
end
```

执行 `bundle install` 和 `bundle exec pod install`。每个依赖该 Pod 的 App target 都会在工程文件中生成 **[CP-User] Check AppVersionKit availability**，它调用 Pods 下的脚本。重复安装会复用同一阶段。迁移时先删除旧的手写检查阶段。移除 Podfile 的插件声明并重新安装 Pods 后，这个阶段会随之移除。CocoaPods 和 SwiftPM 的插件在同一 target 中选一种即可。

检查一次处理一个 target 的 Swift 源文件。它识别直接构造、可按名称和参数标签定位的直接调用，以及调用位置所在分支的简单 `if` 和 `guard`。给包装方法标上覆盖被调用方要求的 `@AppAvailable`，会把提示移到包装方法的未保护调用点。

这项预览只做语法分析。重载、类型别名、工厂、通过变量或协议派发、跨模块调用和复杂条件都可能超出识别范围；条件编译分支也可能出现在扫描结果中，单独包在 `#if` 里的宏标注可能无法识别。编译通过后，实际执行仍遵循宏原有的运行时策略。

## 验证

```sh
swift test
swift test -Xswiftc -DAVK_ALTERNATE --filter ConsumerBehaviorTests
```

在 Xcode 打开 [Demo](Demo/AppVersionDemo.xcodeproj) 可运行 iOS 示例。项目也包含 CocoaPods 的本地打包与模拟器消费测试，可以在 Apple Silicon Mac 上使用已验证的 Xcode 27.2、CocoaPods 1.17.0 运行。GitHub 发布的是源码快照。

```sh
Scripts/package-pod.sh 0.9.0 build/pod
python3 Scripts/check-pod-consumer.py --archive build/pod/AppVersionKit-0.9.0.zip \
  --version 0.9.0 --simulator "$SIMULATOR_UDID" --result PodTests.xcresult
```

## 版权

项目沿用 podspec 中的作者和许可标注：UgreenHome，Proprietary。SwiftSyntax 的许可见其上游仓库，打包脚本随宏插件附上相应声明。
