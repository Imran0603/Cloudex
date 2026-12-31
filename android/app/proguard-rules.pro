# Keep Google MediaPipe Tasks GenAI & LiteRT-LM JNI/Kotlin classes for On-Device Local AI
-keep class com.google.mediapipe.tasks.genai.** { *; }
-keep class com.google.ai.edge.litertlm.** { *; }
-keep class com.google.ai.edge.litert.** { *; }

# Suppress R8 missing-class warnings for optional MediaPipe & LiteRT annotations
-dontwarn com.google.protobuf.**
-dontwarn com.google.mediapipe.framework.image.**
-dontwarn com.google.mediapipe.tasks.core.**
-dontwarn com.google.mediapipe.**
-dontwarn com.google.ai.edge.litertlm.**
-dontwarn com.google.ai.edge.litert.**
