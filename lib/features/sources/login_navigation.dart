/// Only the official site and the QQ authorization page may request a QQ handoff.
abstract final class LoginNavigation {
  static bool isLrtsPage(Uri? page) =>
      page != null &&
      page.scheme == 'https' &&
      page.host == 'm.lrts.me' &&
      page.port == 443 &&
      page.userInfo.isEmpty;

  static const qqSchemes = {
    'mqqapi',
    'mqq',
    'mqqopensdkapi',
    'wtloginmqq2',
    'tim'
  };

  static bool canOpenQQ(Uri? page, Uri target) {
    if (page == null ||
        page.scheme != 'https' ||
        page.port != 443 ||
        page.userInfo.isNotEmpty ||
        !qqSchemes.contains(target.scheme) ||
        target.host.isEmpty ||
        target.userInfo.isNotEmpty) {
      return false;
    }
    return isLrtsPage(page) ||
        page.host == 'openmobile.qq.com' ||
        page.host == 'graph.qq.com' ||
        page.host.endsWith('.graph.qq.com') ||
        page.host == 'connect.qq.com' ||
        page.host.endsWith('.connect.qq.com') ||
        page.host == 'ptlogin2.qq.com' ||
        page.host.endsWith('.ptlogin2.qq.com');
  }
}
