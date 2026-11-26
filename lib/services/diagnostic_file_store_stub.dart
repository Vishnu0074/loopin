class DiagnosticFileStore {
  Future<void> initialize(String fileName) async {}
  Future<void> append(String line) async {}
  Future<void> flush() async {}
  String? get filePath => null;
}
