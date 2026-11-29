#!/usr/bin/env python3
"""补齐 flutter create 生成的 Android 壳，并统一插件的 compileSdk。

必须在 `flutter pub get` **之后**运行：插件的 build.gradle 是 pub get 时才从
pub.dev 解压进 pub-cache 的，跑在前面等于没打补丁。

用法：
  python3 scripts/prepare_android.py            # 打补丁
  python3 scripts/prepare_android.py --verify   # 只检查并打印，不写文件
"""
from pathlib import Path
import os
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent / "client"
APP = ROOT / "android/app"
ANDROID = ROOT / "android"
MANIFEST = APP / "src/main/AndroidManifest.xml"

VERIFY = "--verify" in sys.argv

INTERNET = '    <uses-permission android:name="android.permission.INTERNET"/>\n'

# 选图 / 选文件 / 录音所需权限（maxSdk 写法避免新版 Play 审核告警）
PERMISSIONS = (
    '    <uses-permission android:name="android.permission.RECORD_AUDIO"/>\n'
    '    <uses-permission android:name="android.permission.READ_MEDIA_IMAGES"/>\n'
    '    <uses-permission android:name="android.permission.READ_MEDIA_AUDIO"/>\n'
    '    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE"'
    ' android:maxSdkVersion="32"/>\n'
    '    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE"'
    ' android:maxSdkVersion="29"/>\n'
    # 定位（位置共享）
    '    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>\n'
    '    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>\n'
    # 通知（Android 13+）
    '    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>\n'
    # 头像拍照
    '    <uses-permission android:name="android.permission.CAMERA"/>\n'
    # 语音通话/音频
    '    <uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS"/>\n'
    '    <uses-permission android:name="android.permission.BLUETOOTH_CONNECT"/>\n'
    # 通知震动
    '    <uses-permission android:name="android.permission.VIBRATE"/>\n'
    # 前台服务（后台保活收消息）
    '    <uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>\n'
)

# 匹配 compileSdk / compileSdkVersion 后面的数字或 flutter.compileSdkVersion
COMPILE_SDK_RE = re.compile(
    r"(?<![\w.])compileSdk(?:Version)?\s*(?:=\s*)?"
    r"(\d+|flutter\.compileSdkVersion)\b"
)


def _write(path: Path, text: str) -> None:
    if not VERIFY:
        path.write_text(text, encoding="utf-8")



def add_desugaring(text: str, kts: bool) -> str:
    """flutter_local_notifications 17.x 要求开启 core library desugaring。"""
    if "coreLibraryDesugaringEnabled" not in text:
        line = ("        isCoreLibraryDesugaringEnabled = true\n" if kts
                else "        coreLibraryDesugaringEnabled true\n")
        if re.search(r"compileOptions\s*\{", text):
            text = re.sub(r"(compileOptions\s*\{\s*\n)", r"\1" + line, text, count=1)
        else:
            block = ("    compileOptions {\n" + line +
                     "        sourceCompatibility JavaVersion.VERSION_1_8\n"
                     "        targetCompatibility JavaVersion.VERSION_1_8\n    }\n")
            if kts:
                block = ("    compileOptions {\n" + line +
                         "        sourceCompatibility = JavaVersion.VERSION_1_8\n"
                         "        targetCompatibility = JavaVersion.VERSION_1_8\n    }\n")
            text = re.sub(r"(android\s*\{\s*\n)", r"\1" + block, text, count=1)
    if "desugar_jdk_libs" not in text:
        dep = ('coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")' if kts
               else "coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.0.4'")
        text = text.rstrip() + "\n\ndependencies {\n    " + dep + "\n}\n"
    return text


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
    _write(MANIFEST, text)
    print("✓ AndroidManifest.xml: INTERNET 权限 / cleartext / 应用名 流星")


def patch_gradle() -> None:
    found = False
    for name in ("build.gradle.kts", "build.gradle"):
        g = APP / name
        if not g.exists():
            continue
        found = True
        text = g.read_text(encoding="utf-8")

        # compileSdk 36：flutter_plugin_android_lifecycle 的新版 AAR 要求 36+
        text = re.sub(r"compileSdk\s*=\s*flutter\.compileSdkVersion",
                      "compileSdk = 36", text)
        text = re.sub(r"compileSdk\s*=\s*\d+", "compileSdk = 36", text)
        text = re.sub(r"compileSdkVersion\s+\d+",
                      "compileSdkVersion 36", text)

        # minSdk 23：图片 / 音频插件的 Android 端要求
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

        text = add_desugaring(text, name.endswith('.kts'))
        _write(g, text)
        print(f"✓ {name}: compileSdk 36 / minSdk 23 / desugaring / debug 签名")

    if not found:
        sys.exit(f"找不到 {APP}/build.gradle(.kts)，请先生成 Android 平台壳")


def pub_cache_roots() -> list[Path]:
    """收集所有可能的 pub-cache 根目录，去重后返回存在的那些。"""
    seen: list[Path] = []

    def add(p: str | Path) -> None:
        try:
            q = Path(str(p).strip().splitlines()[-1]).expanduser()
            if q not in seen:
                seen.append(q)
        except Exception:
            pass

    env = os.environ.get("PUB_CACHE", "")
    if env:
        for part in env.split(os.pathsep):
            add(part)
    try:
        out = subprocess.check_output(
            ["flutter", "pub", "cache", "dir"], text=True,
            stderr=subprocess.DEVNULL, timeout=25)
        add(out.strip().splitlines()[-1])
    except Exception:
        pass
    add(Path.home() / ".pub-cache")
    flutter_root = os.environ.get("FLUTTER_ROOT", "")
    if flutter_root:
        add(Path(flutter_root) / ".pub-cache")
    return seen


def plugin_gradle_files() -> list[Path]:
    out: list[Path] = []
    for base in pub_cache_roots():
        hosted = base / "hosted"
        if not hosted.exists():
            continue
        for pattern in ("*/android/build.gradle", "*/android/build.gradle.kts"):
            out.extend(hosted.glob(pattern))
        # hosted/pub.dev 是常见布局，也兼容 hosted/<host>/<pkg>
        for pattern in ("*/*/android/build.gradle", "*/*/android/build.gradle.kts"):
            out.extend(hosted.glob(pattern))
    # 去重并保持顺序
    uniq: list[Path] = []
    for p in out:
        if p not in uniq:
            uniq.append(p)
    return uniq


def patch_pub_cache() -> None:
    """把 pub-cache 里插件写死的 compileSdk 统一提到 36。

    flutter_plugin_android_lifecycle 的新版 AAR 要求依赖方编译到 36，
    而 file_picker 等插件自身写死 34，Gradle 的 checkReleaseAarMetadata
    会直接拒编。只在 CI 构建期改缓存，不写回仓库，也不影响本地开发。
    """
    files = plugin_gradle_files()
    print(f"pub-cache 根目录: {[str(p) for p in pub_cache_roots()]}")
    print(f"找到插件 build.gradle 共 {len(files)} 个")
    if not files:
        print("⚠ 没找到任何插件 build.gradle，compileSdk 补丁未生效！")
        return

    changed = 0
    for g in files:
        try:
            t = g.read_text(encoding="utf-8")
            hits = list(COMPILE_SDK_RE.finditer(t))
            if not hits:
                continue
            def repl(m: re.Match) -> str:
                start = m.start(1) - m.start(0)
                return m.group(0)[:start] + "36"
            t2 = COMPILE_SDK_RE.sub(repl, t)
            old = ", ".join(m.group(1) for m in hits)
            if t2 != t:
                _write(g, t2)
                changed += 1
                print(f"  ✓ {g.parent.parent.name}: {old} -> 36")
            else:
                print(f"  - {g.parent.parent.name}: 已是 36 ({old})")
        except Exception as e:
            print(f"  ⚠ {g}: {e}")
    print(f"✓ pub-cache: {changed} 个插件的 compileSdk 处理完毕")


def verify() -> None:
    files = plugin_gradle_files()
    print("=== 插件 compileSdk 现状 ===")
    low = []
    for g in files:
        try:
            t = g.read_text(encoding="utf-8")
            vals = [m.group(1) for m in COMPILE_SDK_RE.finditer(t)]
            if vals:
                print(f"  {g.parent.parent.name}: {', '.join(vals)}")
                for v in vals:
                    if v.isdigit() and int(v) < 36:
                        low.append((g.parent.parent.name, v))
        except Exception:
            pass
    if low:
        print(f"⚠ 仍低于 36 的插件: {low}")
    else:
        print("✓ 所有插件 compileSdk >= 36")

    app_gradle = None
    for n in ("build.gradle.kts", "build.gradle"):
        if (APP / n).exists():
            app_gradle = APP / n
            break
    if app_gradle:
        t = app_gradle.read_text(encoding="utf-8")
        print("=== app compileSdk ===")
        for line in t.splitlines():
            if "compileSdk" in line or "minSdk" in line:
                print("  " + line.strip())


WIDGET_LAYOUT = """<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:id="@+id/widget_root"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:orientation="vertical"
    android:padding="14dp"
    android:background="@drawable/starven_widget_bg"
    android:gravity="center_vertical">
    <TextView
        android:id="@+id/widget_title"
        android:layout_width="wrap_content"
        android:layout_height="wrap_content"
        android:text="流星"
        android:textColor="#E8B25C"
        android:textSize="20sp"
        android:textStyle="bold"
        android:letterSpacing="0.18" />
    <TextView
        android:id="@+id/widget_line"
        android:layout_width="wrap_content"
        android:layout_height="wrap_content"
        android:layout_marginTop="6dp"
        android:text="点开来签到 · 答今日一问"
        android:textColor="#F5EFE3"
        android:textSize="11sp" />
</LinearLayout>
"""

WIDGET_BG = """<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android"
    android:shape="rectangle">
    <solid android:color="#FF171A20" />
    <corners android:radius="18dp" />
    <stroke android:width="1dp" android:color="#33E8B25C" />
</shape>
"""

WIDGET_INFO = """<?xml version="1.0" encoding="utf-8"?>
<appwidget-provider xmlns:android="http://schemas.android.com/apk/res/android"
    android:minWidth="180dp"
    android:minHeight="70dp"
    android:updatePeriodMillis="0"
    android:initialLayout="@layout/starven_widget"
    android:resizeMode="horizontal|vertical"
    android:widgetCategory="home_screen" />
"""

WIDGET_KOTLIN = """package cn.starven

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews

/** 桌面小组件：纯 Android SDK，不引任何 Flutter 插件，点击直达 App。
 *  资源 id 用 getIdentifier 动态取，避免 Kotlin package 与
 *  Android namespace / R 类包名不一致导致的 Unresolved reference R。 */
class StarvenWidget : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        manager: AppWidgetManager,
        ids: IntArray
    ) {
        val pkg = context.packageName
        val layoutId = context.resources.getIdentifier("starven_widget", "layout", pkg)
        if (layoutId == 0) return
        val titleId = context.resources.getIdentifier("widget_title", "id", pkg)
        val lineId = context.resources.getIdentifier("widget_line", "id", pkg)
        val rootId = context.resources.getIdentifier("widget_root", "id", pkg)
        for (id in ids) {
            val views = RemoteViews(pkg, layoutId)
            if (titleId != 0) views.setTextViewText(titleId, "流星")
            if (lineId != 0) views.setTextViewText(lineId, "点开来签到 · 答今日一问")
            val launch = context.packageManager.getLaunchIntentForPackage(pkg)
            if (launch != null && rootId != 0) {
                val flags = if (android.os.Build.VERSION.SDK_INT >= 23) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val pi = PendingIntent.getActivity(context, 0, launch, flags)
                views.setOnClickPendingIntent(rootId, pi)
            }
            manager.updateAppWidget(id, views)
        }
    }
}
"""

def patch_widget() -> None:
    """桌面小组件：纯 Android SDK AppWidget，不引任何 Flutter 插件。

    flutter create 生成的是 Kotlin 模板，这里补 layout / drawable / xml /
    provider 与 Manifest receiver。点小组件直接拉起 App，避免引入
    home_widget 这类会在 CI 上再次触发 AAR metadata 冲突的插件。
    """
    main = APP / "src/main"
    kotlin_root = main / "kotlin"
    kt_files = list(kotlin_root.rglob("MainActivity.kt")) if kotlin_root.exists() else []
    kt = kt_files[0].parent if kt_files else main / "kotlin/cn/starven"
    kt.mkdir(parents=True, exist_ok=True)
    # Kotlin package 必须与 MainActivity 一致（Flutter 模板常是 cn.starven.starven）
    pkg = "cn.starven.starven"
    if kt_files:
        found = re.search(r"^package\s+([\w.]+)", kt_files[0].read_text(encoding="utf-8"), re.M)
        if found:
            pkg = found.group(1)
    kotlin_src = WIDGET_KOTLIN.replace("package cn.starven\n", "package " + pkg + "\n", 1)

    layout = main / "res/layout"
    drawable = main / "res/drawable"
    xml_dir = main / "res/xml"
    for d in (layout, drawable, xml_dir):
        d.mkdir(parents=True, exist_ok=True)

    if not VERIFY:
        (layout / "starven_widget.xml").write_text(WIDGET_LAYOUT, encoding="utf-8")
        (drawable / "starven_widget_bg.xml").write_text(WIDGET_BG, encoding="utf-8")
        (xml_dir / "starven_widget_info.xml").write_text(WIDGET_INFO, encoding="utf-8")
        (kt / "StarvenWidget.kt").write_text(kotlin_src, encoding="utf-8")

    m = MANIFEST.read_text(encoding="utf-8")
    if "StarvenWidget" not in m:
        receiver = (
            '        <receiver\n'
            '            android:name="' + pkg + '.StarvenWidget"\n'
            '            android:exported="true">\n'
            '            <intent-filter>\n'
            '                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />\n'
            '            </intent-filter>\n'
            '            <meta-data\n'
            '                android:name="android.appwidget.provider"\n'
            '                android:resource="@xml/starven_widget_info" />\n'
            '        </receiver>\n'
        )
        m = m.replace("</application>", receiver + "    </application>", 1)
        if not VERIFY:
            MANIFEST.write_text(m, encoding="utf-8")
    print("✓ 桌面小组件: layout / drawable / xml / Kotlin / Manifest receiver")

if __name__ == "__main__":
    if VERIFY:
        verify()
    else:
        patch_manifest()
        patch_gradle()
        patch_pub_cache()
        patch_widget()
