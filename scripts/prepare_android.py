#!/usr/bin/env python3
"""补齐 flutter create 生成的 Android 壳：网络权限 + release 可直接安装签名。

用法： python3 scripts/prepare_android.py
同时兼容新版 Flutter 的 build.gradle.kts 与旧版 build.gradle。
"""
from pathlib import Path
import os
import re
import subprocess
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

        # compileSdk 36：新版 flutter_plugin_android_lifecycle 的 AAR 要求
        # （file_picker 等插件自身写死 34 会触发 checkReleaseAarMetadata 失败）
        text = re.sub(r"compileSdk\s*=\s*flutter\.compileSdkVersion",
                      "compileSdk = 36", text)
        text = re.sub(r"compileSdk\s*=\s*\d+", "compileSdk = 36", text)
        text = re.sub(r"compileSdkVersion\s+\d+",
                      "compileSdkVersion 36", text)

        # minSdk 23：audioplayers / 图片插件的 Android 端要求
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
        print(f"✓ {name}: compileSdk 36 / minSdk 23 / release 使用 debug 签名")

    if not found:
        sys.exit(f"找不到 {APP}/build.gradle(.kts)，请先生成 Android 平台壳")


def patch_root_gradle() -> None:
    """把所有插件的 compileSdk 统一到 36。

    flutter_plugin_android_lifecycle 的新版 AAR 要求依赖方编译到 36，
    而 file_picker 等插件自身写死 34，Gradle 的 AAR metadata 检查会直接失败。
    在根 build.gradle 里用 subprojects.afterEvaluate 统一覆盖是 Flutter 项目的标准解法。
    """
    android_root = ROOT / "android"
    for name in ("build.gradle", "build.gradle.kts"):
        g = android_root / name
        if not g.exists():
            continue
        text = g.read_text(encoding="utf-8")
        if "流星 compileSdk 统一" in text:
            print(f"✓ {name}: 已统一过 compileSdk，跳过")
            return
        if name.endswith(".kts"):
            block = '''
// 流星 compileSdk 统一
subprojects {
    afterEvaluate {
        val ext = extensions.findByName("android")
        if (ext != null) {
            try {
                val m = ext.javaClass.getMethod("compileSdkVersion", Int::class.javaPrimitiveType)
                m.invoke(ext, 36)
            } catch (_: Exception) { }
        }
    }
}
'''
        else:
            block = '''
// 流星 compileSdk 统一
subprojects {
    afterEvaluate { p ->
        if (p.hasProperty('android')) {
            try { p.android.compileSdkVersion 36 } catch (Exception ignored) { }
        }
    }
}
'''
        g.write_text(text.rstrip() + "\n" + block, encoding="utf-8")
        print(f"✓ {name}: 所有插件 compileSdk 统一为 36")
        return
    print("⚠ 没找到根 build.gradle，跳过插件 compileSdk 统一")


def patch_pub_cache() -> None:
    """把 pub-cache 里插件写死的 compileSdk 34 提到 36。

    file_picker 等插件自身声明 compileSdk 34，而新版
    flutter_plugin_android_lifecycle 的 AAR 要求 36+，
    Gradle 的 checkReleaseAarMetadata 会直接拒编。
    只在 CI 构建期改缓存，不写回仓库，也不影响本地开发。
    """
    cache = os.environ.get("PUB_CACHE", "")
    if not cache:
        try:
            cache = subprocess.check_output(
                ["flutter", "pub", "cache", "dir"], text=True,
                stderr=subprocess.DEVNULL).strip().splitlines()[-1]
        except Exception:
            cache = str(Path.home() / ".pub-cache")
    base = Path(cache) / "hosted" / "pub.dev"
    if not base.exists():
        print(f"⚠ pub-cache 不在 {base}，跳过插件 compileSdk 补丁")
        return
    changed = 0
    for g in list(base.glob("*/android/build.gradle")) + \
             list(base.glob("*/android/build.gradle.kts")):
        try:
            t = g.read_text(encoding="utf-8")
            t2 = re.sub(
                r"(compileSdk(?:Version)?\s*(?:=|\s)\s*)\d+",
                lambda m: m.group(1) + "36", t)
            if t2 != t:
                g.write_text(t2, encoding="utf-8")
                changed += 1
        except Exception:
            pass
    print(f"✓ pub-cache: {changed} 个插件的 compileSdk 提到 36")


if __name__ == "__main__":
    patch_manifest()
    patch_gradle()
    patch_root_gradle()
    patch_pub_cache()
