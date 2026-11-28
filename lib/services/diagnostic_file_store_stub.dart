class DiagnosticFileStore {
  Future<void> initialize(String fileName) async {}
  Future<void> append(String line) async {}
  Future<void> flush() async {}\n  Future<String> readAll() async => '';
  String? get filePath => null;
}
