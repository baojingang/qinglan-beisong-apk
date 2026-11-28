from pathlib import Path

ROOT = Path.cwd()
MANIFEST = ROOT / "android/app/src/main/AndroidManifest.xml"
MAIN_ACTIVITY = ROOT / "android/app/src/main/kotlin/com/qinglan/beisong_app/MainActivity.kt"
OVERRIDE = ROOT / "overrides/MainActivity.kt"


def main() -> None:
    if not OVERRIDE.exists():
        raise SystemExit("missing overrides/MainActivity.kt")
    MAIN_ACTIVITY.parent.mkdir(parents=True, exist_ok=True)
    MAIN_ACTIVITY.write_text(OVERRIDE.read_text(encoding="utf-8"), encoding="utf-8")

    if not MANIFEST.exists():
        raise SystemExit("missing AndroidManifest.xml")
    text = MANIFEST.read_text(encoding="utf-8")

    # 单实例：从微信返回时复用同一个 Activity，避免重复启动。
    if "android:launchMode=\"singleTop\"" not in text:
        text = text.replace(
            'android:name=".MainActivity"',
            'android:name=".MainActivity"\n            android:launchMode="singleTop"',
            1,
        )

    # 接收微信 / QQ / 文件管理器分享与“用其他应用打开”。
    if "android.intent.action.SEND" not in text:
        filters = '''
            <!-- 微信 / QQ / 文件管理器：分享单个文件或文本 -->
            <intent-filter>
                <action android:name="android.intent.action.SEND" />
                <category android:name="android.intent.category.DEFAULT" />
                <data android:mimeType="text/plain" />
                <data android:mimeType="text/*" />
                <data android:mimeType="application/pdf" />
                <data android:mimeType="application/msword" />
                <data android:mimeType="application/vnd.openxmlformats-officedocument.wordprocessingml.document" />
                <data android:mimeType="application/octet-stream" />
            </intent-filter>

            <!-- 批量分享多个文件 -->
            <intent-filter>
                <action android:name="android.intent.action.SEND_MULTIPLE" />
                <category android:name="android.intent.category.DEFAULT" />
                <data android:mimeType="text/*" />
                <data android:mimeType="application/pdf" />
                <data android:mimeType="application/msword" />
                <data android:mimeType="application/vnd.openxmlformats-officedocument.wordprocessingml.document" />
                <data android:mimeType="application/octet-stream" />
            </intent-filter>

            <!-- 在微信 / QQ 里点“用其他应用打开” -->
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="content" />
                <data android:mimeType="application/pdf" />
                <data android:mimeType="application/msword" />
                <data android:mimeType="application/vnd.openxmlformats-officedocument.wordprocessingml.document" />
                <data android:mimeType="text/plain" />
            </intent-filter>
'''
        text = text.replace("</activity>", filters + "\n    </activity>", 1)

    MANIFEST.write_text(text, encoding="utf-8")
    print("share intent patched:", MANIFEST)
    print("main activity patched:", MAIN_ACTIVITY)


if __name__ == "__main__":
    main()
