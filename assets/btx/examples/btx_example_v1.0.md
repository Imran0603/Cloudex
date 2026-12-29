# BTX v1.0 Example Package Structure

```text
engineering_science.btx
├── manifest.json
├── course.json
├── lessons/
│   └── lesson_001.json
├── quizzes/
│   └── quiz_001.json
├── exercises/
│   └── exercises.json
├── media/
│   ├── images/
│   │   └── circuit_01.png
│   ├── videos/
│   │   └── experiment_01.mp4
│   ├── audio/
│   │   └── explanation_01.mp3
│   └── documents/
│       └── reference_sheet.pdf
├── resources/
│   └── references.json
└── schemas/
    └── btx_schema_version.json
```

## Sample `manifest.json`
```json
{
  "format": "BTX",
  "formatVersion": "1.0",
  "packageId": "btx-engineering-science-001",
  "packageType": "course",
  "title": "Engineering Science",
  "description": "Interactive learning package",
  "language": "en",
  "createdAt": "2026-11-13T10:00:00Z",
  "generator": {
    "name": "External AI",
    "version": "1.0"
  },
  "contentVersion": "1.0.0",
  "files": [
    {
      "path": "course.json",
      "size": 2048,
      "sha256": "<sha256-hex>"
    }
  ],
  "checksumAlgorithm": "SHA-256"
}
```

