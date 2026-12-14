/// Resolve PigGo download links only after confirmation. Other sites retain
/// their existing pre-dialog checks (e.g. a purchase-required response).
Future<({String url, Map<String, dynamic> options})?> confirmSingleDownload({
  required bool deferUrl,
  required Future<String> Function() resolveUrl,
  required Future<Map<String, dynamic>?> Function(String? previewUrl) confirm,
}) async {
  final previewUrl = deferUrl ? null : await resolveUrl();
  final options = await confirm(previewUrl);
  if (options == null) return null;
  return (url: previewUrl ?? await resolveUrl(), options: options);
}

/// Local options deliberately omit remote credentials.
Future<void> dispatchSingleDownload({
  required ({String url, Map<String, dynamic> options})? confirmed,
  required Future<void> Function(String url) saveLocal,
  required Future<void> Function(String url, Map<String, dynamic> options)
  enqueueRemote,
}) async {
  if (confirmed == null) return;
  if (confirmed.options['downloadToLocal'] == true) {
    await saveLocal(confirmed.url);
  } else {
    await enqueueRemote(confirmed.url, confirmed.options);
  }
}
