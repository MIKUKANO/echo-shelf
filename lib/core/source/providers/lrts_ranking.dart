import '../../models/source_manifest.dart';

enum LrtsRanking {
  hot('热播榜', 'latest'),
  newest('新书榜', 'rankNew'),
  searched('热搜榜', 'rankHotSearch'),
  fresh('新书热播', 'rankFresh');

  const LrtsRanking(this.title, this.endpoint);
  final String title;
  final String endpoint;

  static const periods = {1: '周榜', 2: '月榜', 3: '总榜'};

  static bool supports(SourceManifest? source) =>
      source?.id == 'lrts' &&
      source?.rules?.latest != null &&
      source!.endpoints.containsKey('rankNew') &&
      source.endpoints.containsKey('rankHotSearch');

  String path(SourceManifest source, int period) {
    if (!periods.containsKey(period)) throw ArgumentError.value(period);
    // Older installed manifests only declare the three base rankings.
    final base = source.endpoints[endpoint] ??
        (this == fresh ? source.endpoints['latest'] : null);
    final uri = Uri.tryParse(base ?? '');
    if (uri == null ||
        uri.hasScheme ||
        uri.hasAuthority ||
        uri.path != '/getBookRank') {
      throw StateError('榜单地址无效');
    }
    return uri.replace(queryParameters: {
      ...uri.queryParameters,
      'rangeType': this == newest ? '3' : '$period',
      if (this == fresh) 'filterType': '1',
    }).toString();
  }
}
