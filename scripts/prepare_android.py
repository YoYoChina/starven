#!/usr/bin/env python3
"""补齐 flutter create 生成的 Android 壳：网络权限 + release 可直接安装签名。

用法： python3 scripts/prepare_android.py
同时兼容新版 Flutter 的 build.gradle.kts 与旧版 build.gradle。
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent.parent / "client"
APP = ROOT / "android/app"
MANIFEST = APP / "src/main/AndroidManifest.xml"

INTERNET = '    <uses-permission android:name="android.permission.INTERNET"/>\n'

# P2：录音 / 选图 / 选文件所需权限（maxSdk 写法避免新版 Play 审核告警）
PERMISSIONS = (
    '    <uses-permission android:name="android.permission.RECORD_AUDIO"/>\n'
    '    <uses-permission android:name="android.permission.READ_MEDIA_IMAGES"/>\n'
    '    <uses-permission android:name="android.permission.READ_MEDIA_AUDIO"/>\n'
    '    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE"'
    ' android:maxSdkVersion="32"/>\n'
)


def patch_manifest() -> None:
    if not MANIFEST.exists():
        sys.exit(f"找不到 {MANIFEST}，请先运行 flutter create --platforms=android .")
    text = MANIFEST.read_text(encoding="utf-8")
    if "android.permission.INTERNET" not in text:
        text = re.sub(
            r"(<manifest[^>]*>\s*\n)", r"\1" + INTERNET, text, count=1)
    if "android.permission.RECORD_AUDIO" not in text:
        text = re.sub(
            r"(<manifest[^>]*>\s*\n)", r"\1" + PERMISSIONS, text, count=1)
    if "usesCleartextTraffic" not in text:
        text = re.sub(
            r"<application\s",
            '<application android:usesCleartextTraffic="true" ',
            text, count=1)
    # 桌面/启动器显示名改为「流星」。包名 cn.starven 不动，保证覆盖升级。
    if 'android:label="' in text:
        text = re.sub(r'android:label="[^"]*"', 'android:label="流星"', text, count=1)
    else:
        text = re.sub(r"<application\s", '<application android:label="流星" ',
                      text, count=1)
    MANIFEST.write_text(text, encoding="utf-8")
    print("✓ AndroidManifest.xml: INTERNET 权限 / cleartext / 应用名 流星")


def patch_gradle() -> None:
    found = False
    for name in ("build.gradle.kts", "build.gradle"):
        g = APP / name
        if not g.exists():
            continue
        found = True
        text = g.read_text(encoding="utf-8")

        # minSdk 23：record / audioplayers 的 Android 端要求，覆盖 99% 在用设备
        text = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 23", text)
        text = re.sub(r"minSdk\s*=\s*\d+", "minSdk = 23", text)
        text = re.sub(r"minSdkVersion\s+\d+", "minSdkVersion 23", text)
        if "minSdk" not in text:
            text = text.replace(
                "defaultConfig {", "defaultConfig {\n        minSdkVersion 23", 1)

        # 没有正式 keystore 时，release 复用 debug 签名，产出可直接安装的 APK
        if name.endswith(".kts"):
            if 'signingConfigs.getByName("debug")' not in text:
                text = re.sub(
                    r"(buildTypes\s*\{\s*\n\s*release\s*\{)",
                    r'\1\n            signingConfig = signingConfigs.getByName("debug")',
                    text, count=1)
        else:
            if "signingConfig signingConfigs.debug" not in text:
                text = re.sub(
                    r"(buildTypes\s*\{\s*\n\s*release\s*\{)",
                    r"\1\n            signingConfig signingConfigs.debug",
                    text, count=1)

        g.write_text(text, encoding="utf-8")
        print(f"✓ {name}: minSdk 21 / release 使用 debug 签名")

    if not found:
        sys.exit(f"找不到 {APP}/build.gradle(.kts)，请先生成 Android 平台壳")


if __name__ == "__main__":
    patch_manifest()
    patch_gradle()
