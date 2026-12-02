import re
m = 'android/app/src/main/AndroidManifest.xml'
s = open(m, encoding='utf-8').read()
perms = ('\n<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>'
         '\n<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>'
         '\n<uses-permission android:name="android.permission.VIBRATE"/>\n')
i = s.index('>', s.index('<manifest')) + 1
s = s[:i] + perms + s[i:]
s = s.replace('<application', '<queries><intent><action android:name="android.intent.action.TTS_SERVICE"/></intent></queries>\n<application', 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="مشكاة"', s, count=1)
rec = ('<receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"/>\n'
       '<receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">'
       '<intent-filter><action android:name="android.intent.action.BOOT_COMPLETED"/>'
       '<action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>'
       '<action android:name="android.intent.action.QUICKBOOT_POWERON"/>'
       '<action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/></intent-filter></receiver>\n')
s = s.replace('</application>', rec + '</application>', 1)
open(m, 'w', encoding='utf-8').write(s)
g = 'android/app/build.gradle'
b = open(g, encoding='utf-8').read()
b = re.sub(r'compileOptions\s*\{', 'compileOptions {\n        coreLibraryDesugaringEnabled true', b, count=1)
b += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.0.4'\n}\n"
open(g, 'w', encoding='utf-8').write(b)
