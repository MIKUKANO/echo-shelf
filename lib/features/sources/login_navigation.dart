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
    if (qqSchemes.contains(target.scheme)) {
      return methods.contains('qq') && canOpenQQ(page, target, base);
    }
    final (method, host) = switch (target.scheme) {
      'weixin' || 'wechat' => ('wechat', 'open.weixin.qq.com'),
      'sinaweibo' => ('weibo', 'api.weibo.com'),
      _ => ('', ''),
    };
    return method.isNotEmpty &&
        methods.contains(method) &&
        (sameSite(page, base) || page.host == host);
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
