// Loads bounded oEmbed metadata for recognized media links.
// Used by retained media resources; generic hosts never trigger preview requests.

import 'dart:async';
import 'dart:convert';

import 'package:elseplane/canvas/document/media_link.dart';
import 'package:http/http.dart' as http;

const Duration mediaLinkRequestTimeout = Duration(seconds: 5);
const int mediaLinkMaximumResponseBytes = 64 * 1024;

class MediaLinkMetadata {
  const MediaLinkMetadata({
    required this.title,
    required this.providerName,
    this.authorName,
    this.thumbnailUri,
  });

  final String title;
  final String? authorName;
  final String providerName;
  final Uri? thumbnailUri;
}

Uri? allowedMediaThumbnail(Uri? source, MediaLinkProvider provider) {
  if (source == null || !isEligiblePreviewUrl(source)) return null;
  final host = source.host;
  final allowed = switch (provider) {
    MediaLinkProvider.youtube => host == 'i.ytimg.com',
    MediaLinkProvider.vimeo => host == 'i.vimeocdn.com',
    MediaLinkProvider.spotify => host.endsWith('.spotifycdn.com'),
    MediaLinkProvider.soundCloud => host == 'sndcdn.com' || host.endsWith('.sndcdn.com'),
  };
  return allowed ? source : null;
}

MediaLinkMetadata? parseMediaLinkMetadata(String body, MediaLinkProvider provider) {
  if (utf8.encode(body).length > mediaLinkMaximumResponseBytes) return null;
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on FormatException {
    return null;
  }
  if (decoded is! Map<String, dynamic>) return null;
  final title = _boundedString(decoded['title'], 512);
  final providerName = _boundedString(decoded['provider_name'], 128);
  final authorValue = decoded['author_name'];
  final authorName = authorValue == null ? null : _boundedString(authorValue, 256);
  if (title == null || providerName == null || (authorValue != null && authorName == null)) return null;
  final thumbnailValue = decoded['thumbnail_url'];
  final thumbnailUri = thumbnailValue is String ? allowedMediaThumbnail(Uri.tryParse(thumbnailValue), provider) : null;
  return MediaLinkMetadata(
    title: title,
    providerName: providerName,
    authorName: authorName,
    thumbnailUri: thumbnailUri,
  );
}

class MediaLinkPreviewLoader {
  const MediaLinkPreviewLoader(this.client);

  final http.Client client;

  Future<MediaLinkMetadata?> load(MediaLinkTarget target) async {
    final abort = Completer<void>();
    try {
      return await _load(target, abort.future).timeout(
        mediaLinkRequestTimeout,
        onTimeout: () {
          abort.complete();
          throw TimeoutException('Future not completed', mediaLinkRequestTimeout);
        },
      );
    } finally {
      if (!abort.isCompleted) abort.complete();
    }
  }

  Future<MediaLinkMetadata?> _load(MediaLinkTarget target, Future<void> abort) async {
    final request = http.AbortableRequest('GET', mediaLinkEndpoint(target), abortTrigger: abort);
    final response = await client.send(request);
    if (response.statusCode != 200) return null;
    final body = <int>[];
    await for (final chunk in response.stream) {
      if (body.length + chunk.length > mediaLinkMaximumResponseBytes) return null;
      body.addAll(chunk);
    }
    return parseMediaLinkMetadata(utf8.decode(body), target.provider);
  }
}

String? _boundedString(Object? value, int maximumLength) {
  if (value is! String || value.trim().isEmpty || value.length > maximumLength) return null;
  return value.trim();
}

Uri mediaLinkEndpoint(MediaLinkTarget target) {
  final host = target.provider.canonicalHost;
  final url = target.canonicalUrl.toString();
  return switch (target.provider) {
    MediaLinkProvider.youtube ||
    MediaLinkProvider.soundCloud => Uri.https(host, '/oembed', {'url': url, 'format': 'json'}),
    MediaLinkProvider.vimeo => Uri.https(host, '/api/oembed.json', {'url': url}),
    MediaLinkProvider.spotify => Uri.https(host, '/oembed', {'url': url}),
  };
}
