-keep class io.flutter.** { *; }
-keep class com.frostbyte.wrt.** { *; }
-dontwarn io.flutter.embedding.**
# Flutter engine includes optional Play Store split support; WRT does not use deferred components.
-dontwarn com.google.android.play.core.splitcompat.**
