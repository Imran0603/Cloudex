# Keep Google MediaPipe Tasks GenAI, LiteRT-LM & ML Kit OCR classes for On-Device Local AI
-keep class com.google.mediapipe.tasks.genai.** { *; }
-keep class com.google.ai.edge.litertlm.** { *; }
-keep class com.google.ai.edge.litert.** { *; }
-keep class com.google.mlkit.** { *; }

# Suppress R8 missing-class warnings for optional MediaPipe, LiteRT & ML Kit annotations
-dontwarn com.google.protobuf.**
-dontwarn com.google.mediapipe.framework.image.**
-dontwarn com.google.mediapipe.tasks.core.**
-dontwarn com.google.mediapipe.**
-dontwarn com.google.ai.edge.litertlm.**
-dontwarn com.google.ai.edge.litert.**
-dontwarn com.google.mlkit.**
