# 极客签 Jikeqian

dev.diannaozy.top（极客签，iOS 证书/签名分销平台）的非官方第三方 iOS 客户端
（SwiftUI，iOS 16.2+，包名 com.kun5201.jikeqian）。

功能与站内 1:1：登录/注册（邮箱验证码）、工作台（余额/价格表/公告/充值/
购买设备数/邀请积分/微信服务号绑定）、设备管理（列表/搜索筛选/添加/上传
自有证书/删除/备注/补签/检测/下载/权限检测/描述文件切换/导出 UDID/证书
批量导入）、应用管理（列表/上传 IPA/签名安装/改名/权重/删除/签名记录）、
钱包账变、独立账号池、卡密、简易代销、贴牌管理、工单、个人资料
（Token/通知开关/改密码）。

已知缺口如实处理：贴牌配置无代理站点时提示先建代销站点；分站管理站内
未上线；忘记密码站内未实现；充值走站内下单后打开支付页。

## 版本

v1.0.0。App 内不写构建日期、构建号与 commit。

## 构建

GitHub Actions（`.github/workflows/build-unsigned-ipa.yml`，macos-26-intel，
XcodeGen + xcodebuild archive，未签名 IPA，供全能签等侧载安装）。
