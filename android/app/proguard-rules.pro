# newProcess is reached through reflection.
-keep class rikka.shizuku.Shizuku { *; }
# Built-in ADB client: loaded partly by reflection and from native code.
-keep class io.github.muntashirakon.** { *; }
-keep class android.sun.** { *; }
-keep class org.conscrypt.** { *; }
-dontwarn android.sun.**
-dontwarn org.conscrypt.**
# Called from native code.
-keep class net.sf.sevenzipjbinding.** { *; }
