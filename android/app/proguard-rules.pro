# Add project specific ProGuard rules here.
# You can control the set of configuration files using the
# proguardFiles setting in build.gradle.
#
# For more details, see
#   http://developer.android.com/guides/proguard/proguard-rules.html

# ---------------------------------------------------------------------------
# Folia Android（Capacitor 9）
#
# Capacitor 运行时与 Cordova 运行时的规则由各自的 consumerProguardFiles 自带
# （@CapacitorPlugin / @PluginMethod / @ActivityCallback / @PermissionCallback 按名字反射，
#   org.apache.cordova.* 子类按 android-package 字符串反射加载），这里只补本工程自己的入口。
# ---------------------------------------------------------------------------

# Vulkan 原生舞台：libfolia_vulkan 按「Java_包名_类名_方法名」查找这 13 个方法，
# 名字或所在类被混淆/改写就会在加载时抛 UnsatisfiedLinkError。
-keep class top.izuna.foliamajor.FoliaVulkanStageView { *; }

# 注入隐藏 WebView 的 JS 桥：页面侧按方法名调用（window.FoliaLxPageBridge.xxx / FoliaAppleMusicBridge.xxx）。
# @JavascriptInterface 成员默认会被保留，这里连同所在内部类一起钉住，避免类名被改写后 addJavascriptInterface 的对象失效。
-keepclassmembers class top.izuna.foliamajor.FoliaLxSandboxPlugin$* {
    @android.webkit.JavascriptInterface <methods>;
}
-keepclassmembers class top.izuna.foliamajor.FoliaAppleMusicPlugin$* {
    @android.webkit.JavascriptInterface <methods>;
}

# 反射访问的平台成员（SystemProperties.get、WindowManager.LayoutParams 的隐藏字段、
# ActivityManager.getHistoricalProcessExitInfos 等）都在框架里，不受本工程混淆影响；
# CrashDiagnostics 里那段通用反射只针对框架类，不需要 keep。

# 崩溃报告要能读出真实行号：CrashDiagnostics 把堆栈写进诊断文件，混淆后没有行号就没法定位。
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile

# OkHttp 用 OptionalConcaveLookup / Conscrypt 等可选依赖，缺类是预期内的。
-dontwarn okhttp3.internal.platform.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**
