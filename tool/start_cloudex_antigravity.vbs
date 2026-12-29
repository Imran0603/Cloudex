Set WshShell = CreateObject("WScript.Shell")

' 1. Buka Antigravity IDE secara automatik (minimized) dengan workspace CloudeX
WshShell.Run """C:\Users\imran\AppData\Local\Programs\Antigravity IDE\Antigravity IDE.exe"" ""D:\vscode\CloudeX""", 7, False

' 2. Jalankan pemantau telefon (Bridge Daemon) di latar belakang secara senyap tanpa tetingkap hitam
WshShell.Run "cmd /c ""D:\flutter\bin\cache\dart-sdk\bin\dart.exe"" run ""D:\vscode\CloudeX\tool\agent_bridge_daemon.dart"" --watch", 0, False
