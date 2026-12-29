class Album {
  final String id;
  final String name;
  final List<String> fileIds;
  final String? coverUrl;
  final DateTime createdAt;

  Album({
    required this.id,
    required this.name,
    required this.fileIds,
    this.coverUrl,
    required this.createdAt,
  });
}
