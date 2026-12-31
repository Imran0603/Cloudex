# Keep Google MediaPipe Tasks GenAI JNI & Protobuf classes for On-Device Local AI
-keep class com.google.mediapipe.tasks.genai.** { *; }
-dontwarn com.google.protobuf.Internal$ProtoMethodMayReturnNull
-dontwarn com.google.protobuf.Internal$ProtoNonnullApi
-dontwarn com.google.protobuf.ProtoPresenceBits
-dontwarn com.google.protobuf.**
