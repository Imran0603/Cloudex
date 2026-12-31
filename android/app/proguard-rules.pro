# Keep Google MediaPipe Tasks GenAI JNI & Protobuf classes for On-Device Local AI
-keep class com.google.mediapipe.tasks.genai.** { *; }

# Suppress R8 missing-class warnings for optional MediaPipe vision/image & protobuf annotations
-dontwarn com.google.protobuf.**
-dontwarn com.google.mediapipe.framework.image.**
-dontwarn com.google.mediapipe.tasks.core.**
-dontwarn com.google.mediapipe.**
