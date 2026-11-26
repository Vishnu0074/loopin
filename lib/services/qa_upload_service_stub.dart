class QaUploadResult {
  final String reportId;
  final int screenshotCount;
  final bool diagnosticLogUploaded;

  const QaUploadResult({
    required this.reportId,
    required this.screenshotCount,
    required this.diagnosticLogUploaded,
  });
}

class QaUploadService {
  bool get isSupported => false;
  Future<bool> canUpload() async => false;
  Future<QaUploadResult> upload({
    required bool fullDeviceImages,
    required int imageLimit,
    required bool includeLogs,
    void Function(int completed, int total)? onProgress,
  }) async =>
      throw UnsupportedError('QA uploads are available on Android only.');
}
