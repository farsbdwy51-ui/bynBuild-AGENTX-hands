from pathlib import Path

manifest = Path("android/app/src/main/AndroidManifest.xml")
text = manifest.read_text()

marker = '<manifest xmlns:android="http://schemas.android.com/apk/res/android">'
permissions = [
    '    <uses-permission android:name="android.permission.INTERNET"/>',
    '    <uses-permission android:name="android.permission.QUERY_ALL_PACKAGES"/>',
]
missing = [p for p in permissions if p.split('"')[1] not in text]
if marker in text and missing:
    text = text.replace(marker, marker + "\n" + "\n".join(missing), 1)

service = '''    <service
        android:name=".AgentAccessibilityService"
        android:exported="true"
        android:label="AGENTX Hands"
        android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE">
        <intent-filter>
            <action android:name="android.accessibilityservice.AccessibilityService" />
        </intent-filter>
        <meta-data android:name="android.accessibilityservice" android:resource="@xml/accessibility_service_config" />
    </service>
'''
if "AgentAccessibilityService" not in text and "</application>" in text:
    text = text.replace("</application>", service + "</application>", 1)

text = text.replace('android:label="agentx_hands"', 'android:label="AGENTX Hands"')
manifest.write_text(text)

for name in ("android/app/build.gradle.kts", "android/app/build.gradle"):
    gradle = Path(name)
    if not gradle.exists():
        continue
    g = gradle.read_text()
    g = g.replace("minSdk = flutter.minSdkVersion", "minSdk = 26")
    g = g.replace("minSdkVersion flutter.minSdkVersion", "minSdkVersion 26")
    g = g.replace("compileSdk = flutter.compileSdkVersion", "compileSdk = 36")
    g = g.replace("compileSdkVersion flutter.compileSdkVersion", "compileSdkVersion 36")
    gradle.write_text(g)

print(manifest.read_text())
