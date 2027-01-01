// Recognizes supported public media links.
// Used for the size of a link card and for loading its preview.

import 'package:elseplane/canvas/document/media_source.dart';

const int _maximumPreviewUrlLength = 2048;

enum MediaLinkProvider {
  youtube('www.youtube.com', {'youtube.com', 'www.youtube.com', 'youtu.be'}),
  vimeo('vimeo.com', {'vimeo.com', 'www.vimeo.com'}),
  spotify('open.spotify.com', {'open.spotify.com'}),
  soundCloud('soundcloud.com', {'soundcloud.com', 'www.soundcloud.com'});

  MediaLinkProvider(this.canonicalHost, this.hosts);

  final String canonicalHost;
  final Set<String> hosts;
}

class MediaLinkTarget {
  const MediaLinkTarget({required this.provider, required this.canonicalUrl});

  final MediaLinkProvider provider;
  final Uri canonicalUrl;
}

MediaLinkTarget? recognizeMediaLink(String source) {
  final uri = resolveMediaUri(source);
  if (uri == null || !isEligiblePreviewUrl(uri) || uri.path.contains('%')) return null;
  final provider = MediaLinkProvider.values.where((value) => value.hosts.contains(uri.host)).firstOrNull;
  if (provider == null) return null;
  final parts = uri.pathSegments;
  final canonicalUrl = switch (provider) {
    MediaLinkProvider.youtube => switch (_youtubeVideo(uri)) {
      final id? => Uri.https(provider.canonicalHost, '/watch', {'v': id}),
      null => null,
    },
    MediaLinkProvider.vimeo when parts.length == 1 && _vimeoId.hasMatch(parts.single) => Uri.https(
      provider.canonicalHost,
      '/${parts.single}',
    ),
    MediaLinkProvider.spotify
        when parts.length == 2 && _spotifyTypes.contains(parts.first) && _spotifyId.hasMatch(parts.last) =>
      Uri.https(provider.canonicalHost, '/${parts.join('/')}'),
    MediaLinkProvider.soundCloud
        when (parts.length == 2 || parts.length == 3 && parts[1] == 'sets') && parts.every(_soundCloudSlug.hasMatch) =>
      Uri.https(provider.canonicalHost, '/${parts.join('/')}'),
    _ => null,
  };
  return canonicalUrl == null ? null : MediaLinkTarget(provider: provider, canonicalUrl: canonicalUrl);
}

/// Whether a preview may contact [uri]. Its host still needs checking against a provider.
bool isEligiblePreviewUrl(Uri uri) {
  try {
    return uri.toString().length <= _maximumPreviewUrlLength &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        (!uri.hasPort || uri.port == 443);
  } on FormatException {
    return false;
  }
}

String? _youtubeVideo(Uri uri) {
  final parts = uri.pathSegments;
  final id = switch (parts) {
    ['watch'] => uri.queryParametersAll['v']?.singleOrNull,
    ['shorts', final id] => id,
    [final id] when uri.host == 'youtu.be' => id,
    _ => null,
  };
  return id != null && _youtubeId.hasMatch(id) ? id : null;
}

final _youtubeId = RegExp(r'^[A-Za-z0-9_-]{11}$');
final _vimeoId = RegExp(r'^[0-9]{1,20}$');
final _spotifyId = RegExp(r'^[A-Za-z0-9]{22}$');
final _soundCloudSlug = RegExp(r'^[A-Za-z0-9_-]+$');
const Set<String> _spotifyTypes = {'track', 'album', 'playlist', 'artist', 'episode', 'show'};
