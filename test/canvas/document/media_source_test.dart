import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/document/media_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const youtube = 'https://www.youtube.com/watch?v=M7lc1UVf-VE';

  test('use-time resolution trims and defaults bare addresses without accepting other schemes', () {
    expect(resolveMediaUri('  example.com/articles/design  ').toString(), 'https://example.com/articles/design');
    expect(resolveMediaUri('example.com:8080/path')!.port, 8080);
    expect(resolveMediaUri('localhost:8080')!.host, 'localhost');
    expect(resolveMediaUri('127.0.0.1:8080')!.host, '127.0.0.1');
    expect(resolveMediaUri('[::1]:8080')!.port, 8080);
    expect(resolveMediaUri('http://example.com/path')!.scheme, 'http');
    expect(resolveMediaUri('javascript:alert(1)'), isNull);
    expect(resolveMediaUri('javascript:8080'), isNull);
    expect(resolveMediaUri('https://example.com:999999999999999999999/path'), isNull);
  });

  test('infers display from attachments and resolved URL path suffixes', () {
    expect(isImageMediaSource('attachments/11111111-1111-4111-8111-111111111111.png'), isTrue);
    expect(isLinkMediaSource('attachments/11111111-1111-4111-8111-111111111111.png'), isFalse);
    expect(isImageMediaSource('https://example.com/IMAGE.JPEG?download=1'), isTrue);
    expect(isImageMediaSource('example.com/IMAGE.JPEG?download=1'), isTrue);
    expect(isLinkMediaSource('https://example.com/IMAGE.JPEG?download=1'), isFalse);
    expect(isImageMediaSource('https://example.com/articles/one?source=share'), isFalse);
    expect(isLinkMediaSource('https://example.com/articles/one?source=share'), isTrue);
    expect(isLinkMediaSource('https://example.com/report.pdf'), isTrue);
    expect(isImageMediaSource(youtube), isFalse);
    expect(isLinkMediaSource(youtube), isTrue);
    expect(isImageMediaSource('http://example.com/image.png'), isFalse);
    expect(isLinkMediaSource('http://example.com/image.png'), isTrue);

    final unusable = MediaElementData.fromJson({
      'id': 'invalid',
      'type': 'media',
      'position': {'x': 0.0, 'y': 0.0},
      'width': 480.0,
      'url': 'javascript:alert(1)',
    });
    expect(unusable.url, 'javascript:alert(1)');
    expect(isImageMediaSource(unusable.url), isFalse);
    expect(isLinkMediaSource(unusable.url), isFalse);
  });
}
