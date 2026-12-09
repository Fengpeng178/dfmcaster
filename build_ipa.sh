#!/bin/bash
# ============================================================
#  DfmCaster 一键打包（必须在 macOS 上运行）
#  产物：build/DfmCaster.ipa
#
#  用法：
#     chmod +x build_ipa.sh
#     ./build_ipa.sh <TEAM_ID>
#
#  TEAM_ID 查看位置：Xcode → Preferences → Accounts → 选中账号
#  免费个人账号的 Team ID 也能用（7 天有效期）
# ============================================================
set -e

TEAM_ID="${1:-}"
if [ -z "$TEAM_ID" ]; then
  echo "用法: ./build_ipa.sh <TEAM_ID>"
  echo "TEAM_ID 在 Xcode → Settings → Accounts 里能看到（10 位字母数字）"
  exit 1
fi

cd "$(dirname "$0")"

# ---------- 0) 依赖 ----------
need() { command -v "$1" >/dev/null 2>&1 || { echo "缺少 $1：$2"; exit 1; }; }
need xcodebuild "请安装 Xcode（App Store）"
need xcodegen  "执行：brew install xcodegen"

echo "==> 生成 Xcode 工程"
xcodegen generate

# ---------- 1) 写 Team ID ----------
/usr/libexec/PlistBuddy -c "Set :targets:DfmCaster:settings:base:DEVELOPMENT_TEAM $TEAM_ID" project.yml 2>/dev/null || \
  sed -i '' "s/DEVELOPMENT_TEAM: \"\"/DEVELOPMENT_TEAM: \"$TEAM_ID\"/" project.yml
xcodegen generate

# ---------- 2) 清空旧产物 ----------
rm -rf build
mkdir -p build

# ---------- 3) 归档 ----------
echo "==> Archiving（首次会等签名准备，约 1~3 分钟）"
xcodebuild -project DfmCaster.xcodeproj \
  -scheme DfmCaster \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -archivePath build/DfmCaster.xcarchive \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  CODE_SIGN_STYLE=Automatic \
  -allowProvisioningUpdates \
  archive

# ---------- 4) 导出 ipa ----------
echo "==> Exporting ipa"
xcodebuild -exportArchive \
  -archivePath build/DfmCaster.xcarchive \
  -exportPath build/ipa \
  -exportOptionsPlist ExportOptions.plist \
  -allowProvisioningUpdates

IPA=$(find build/ipa -name '*.ipa' | head -n 1)
if [ -z "$IPA" ]; then
  echo "导出失败，检查 build/ 下的日志"
  exit 1
fi

cp "$IPA" build/DfmCaster.ipa
echo ""
echo "打包完成: $(pwd)/build/DfmCaster.ipa"
ls -lh build/DfmCaster.ipa
echo ""
echo "下一步：用 Sideloadly / AltStore 把这个 ipa 装到 iPhone。"
echo "注意：Sideloadly 里务必勾选自动签名扩展，否则广播扩展不会被签进去。"
