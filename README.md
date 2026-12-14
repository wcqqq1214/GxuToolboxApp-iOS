<p align="center">
  <img src="docs/assets/readme-icon.png" width="96" height="96" alt="西大工具箱图标">
</p>

<h1 align="center">西大工具箱 · iOS</h1>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-18%2B-1D4ED8?style=flat-square&amp;logo=apple&amp;logoColor=white" alt="iOS 18 及以上">
  <img src="https://img.shields.io/badge/Version-2.2.0-2F6FED?style=flat-square" alt="版本 2.2.0">
  <img src="https://img.shields.io/badge/Swift-6-DB3D2A?style=flat-square&amp;logo=swift&amp;logoColor=white" alt="Swift 6">
</p>

广西大学校园工具箱的原生 iPhone 客户端，基于 SwiftUI 和 WidgetKit 开发，支持 iOS 18 及以上系统。

## 本地运行

本地构建需要 macOS、带 Swift 6 和 iOS 26 SDK 的 Xcode，以及 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。

```sh
bash scripts/build.sh
bash scripts/test.sh
```

支持 `-GxuDemo` 启动参数预览内置示例数据，支持 `SIM_ID` 指定模拟器。真机安装与签名见 [真机验证清单](docs/ios-migration/device-checklist.md)。

## 目录结构

- `App/`：应用入口、依赖装配与页面壳层
- `Packages/`：核心库 `GxuCore`、设计系统 `GxuDesign` 与各业务 Swift Packages
- `Widget/`：WidgetKit 小组件与实时活动扩展
- `Fixtures/`：脱敏测试样本
- `scripts/`：构建、测试、检查与打包脚本

## 项目来源

源自 [GxuTool/GxuToolboxApp](https://github.com/GxuTool/GxuToolboxApp)，功能和接口参考 React Native v2.2。
