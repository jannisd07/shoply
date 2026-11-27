class AppConfig {
  /// Host of the share and universal links the app builds (own domain).
  static const String webHost = 'joinavo.app';

  /// The one list of hosts the app accepts for incoming links: the current
  /// domain plus the old one, so links shared earlier keep working.
  static const List<String> acceptedHosts = [
    'joinavo.app',
    'www.joinavo.app',
    'shoplyai.app',
    'www.shoplyai.app',
  ];

  // Share link configuration
  static const String shareDomain = 'https://$webHost';
  static const String sharePathPrefix = '/join';

  /// Whether [host] is one of the domains the app accepts for incoming links.
  static bool isAppHost(String host) =>
      acceptedHosts.contains(host.toLowerCase());

  /// Generate a share link for a list
  static String generateShareLink(String shareCode) {
    return '$shareDomain$sharePathPrefix/$shareCode';
  }

  /// Extract share code from a share link
  static String? extractShareCodeFromLink(String link) {
    final uri = Uri.tryParse(link);
    if (uri == null) return null;

    // Check if it's a valid share link
    if (!isAppHost(uri.host)) return null;

    // Extract code from path
    final segments = uri.pathSegments;
    if (segments.length >= 2 && segments[0] == 'join') {
      return segments[1].toUpperCase();
    }

    return null;
  }
}
