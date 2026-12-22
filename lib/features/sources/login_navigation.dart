/// External app handoffs are limited to known schemes and HTTPS origins.
abstract final class LoginNavigation {
  static bool sameSite(Uri? page, Uri base) =>
      page != null &&
      base.scheme == 'https' &&
      base.host.isNotEmpty &&
      page.scheme == 'https' &&
      page.host.isNotEmpty &&
      page.userInfo.isEmpty &&
      base.userInfo.isEmpty &&
      page.origin == base.origin;

  static const qqSchemes = {
    'qq',
    'mqqapi',
    'mqq',
    'mqqopensdkapi',
    'wtloginmqq2',
    'tim'
  };

  static String? partner(String scheme) {
    if (qqSchemes.contains(scheme)) return 'qq';
    return switch (scheme) {
      'weixin' || 'wechat' => 'wechat',
      'sinaweibo' => 'weibo',
      _ => null,
    };
  }

  static const partnerNames = {'qq': 'QQ', 'wechat': '微信', 'weibo': '微博'};

  static List<String> availablePartners(
          List<String> methods, List<String> schemes) =>
      [
        for (final entry in partnerNames.entries)
          if (methods.contains(entry.key) &&
              schemes.any((s) =>
                  s.endsWith('://') &&
                  partner(s.split(':').first) == entry.key))
            entry.value
      ];

  static bool canOpenExternal({
    required Uri? page,
    required Uri target,
    required Uri base,
    required bool mainFrame,
    required List<String> methods,
    required List<String> schemes,
  }) {
    if (!mainFrame ||
        page == null ||
        page.scheme != 'https' ||
        page.port != 443 ||
        page.userInfo.isNotEmpty ||
        target.host.isEmpty ||
        target.userInfo.isNotEmpty ||
        !schemes.contains('${target.scheme}://')) {
      return false;
    }
    final method = partner(target.scheme);
    if (method == null || !methods.contains(method)) return false;
    if (method == 'qq') return canOpenQQ(page, target, base);
    final host = method == 'wechat' ? 'open.weixin.qq.com' : 'api.weibo.com';
    return sameSite(page, base) || page.host == host;
  }

  static bool canOpenQQ(Uri? page, Uri target, Uri base) {
    if (page == null ||
        page.scheme != 'https' ||
        page.port != 443 ||
        page.userInfo.isNotEmpty ||
        !qqSchemes.contains(target.scheme) ||
        target.host.isEmpty ||
        target.userInfo.isNotEmpty) {
      return false;
    }
    return sameSite(page, base) ||
        page.host == 'openmobile.qq.com' ||
        page.host == 'graph.qq.com' ||
        page.host.endsWith('.graph.qq.com') ||
        page.host == 'connect.qq.com' ||
        page.host.endsWith('.connect.qq.com') ||
        page.host == 'ptlogin2.qq.com' ||
        page.host.endsWith('.ptlogin2.qq.com');
  }
}
