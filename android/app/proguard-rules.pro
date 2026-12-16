# The local novel voice calls ONNX Runtime through native/JNI code. Keep its
# Java bindings and native methods in the minified release build.
-keep class ai.onnxruntime.** { *; }
-keep class com.masicai.flutteronnxruntime.** { *; }
-keepclasseswithmembernames class * {
    native <methods>;
}
