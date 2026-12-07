# Keep Planora native Activity, MethodChannel, and Flutter engine classes.
-keep class com.zhangchengze.planora.** { *; }
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keepclassmembers class * {
    @androidx.annotation.Keep *;
}
-dontwarn java.lang.invoke.**
