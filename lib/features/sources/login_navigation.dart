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
    'mqqapi',
    'mqq',
    'mqqopensdkapi',
    'wtloginmqq2',
    'tim'
  };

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
