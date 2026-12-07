# Keep Planora native Activity, MethodChannel, and Flutter engine classes.
-keep class com.zhangchengze.planora.** { *; }
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class !io.flutter.embedding.engine.deferredcomponents.PlayStoreDeferredComponentManager**, !io.flutter.embedding.android.FlutterPlayStoreSplitApplication,io.flutter.embedding.** { *; }
# Standalone APKs do not install deferred components from Google Play.
-dontwarn com.google.android.play.core.splitcompat.SplitCompatApplication
-dontwarn com.google.android.play.core.splitinstall.**
-dontwarn com.google.android.play.core.tasks.**
-keepclassmembers class * {
    @androidx.annotation.Keep *;
}
-dontwarn java.lang.invoke.**
