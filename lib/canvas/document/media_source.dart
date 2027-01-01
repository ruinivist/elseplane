// Resolves external sources for use and classifies media presentation.
// Saved media values remain unchanged; normalization is runtime-only.

import 'package:elseplane/attachments/attachment_reference.dart';

// ---------- External sources ----------

final _barePort = RegExp(
  r'^(?:localhost|[A-Za-z0-9.-]*\.[A-Za-z0-9.-]+|\[[0-9A-Fa-f:.]+\]):[0-9]+(?:[/?#]|$)',
  caseSensitive: false,
);
final _scheme = RegExp('^[A-Za-z][A-Za-z0-9+.-]*:');
final _imageExtension = RegExp(r'\.(png|jpe?g|gif|webp)$', caseSensitive: false);

Uri? resolveMediaUri(String source) {
  final value = source.trim();
  if (value.isEmpty) return null;

  final address = value.startsWith('//')
      ? 'https:$value'
      : _barePort.hasMatch(value)
      ? 'https://$value'
      : _scheme.hasMatch(value)
      ? value
      : 'https://$value';

  try {
    final uri = Uri.tryParse(address);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        (uri.hasPort && (uri.port < 0 || uri.port > 65535))) {
      return null;
    }
    return uri;
  } on FormatException {
    return null;
  }
}

bool isCanvasLinkPasteCandidate(String source) {
  final value = source.trim();
  if (value.isEmpty || value.contains(RegExp(r'[\r\n]'))) return false;

  final explicit = RegExp('^(?:https?://|//)', caseSensitive: false).firstMatch(value);
  if (explicit != null) {
    final authority = RegExp('^(?:https?:)?//([^/?#]*)', caseSensitive: false).firstMatch(value)?.group(1);
    return authority != null && authority.isNotEmpty && !authority.contains(RegExp(r'\s'));
  }
  return RegExp(
    r'^(?:localhost|(?:[A-Za-z0-9-]+\.)+[A-Za-z0-9-]+|\[[0-9A-Fa-f:.]+\])(?::[0-9]+)?(?:[/?#].*)?$',
    caseSensitive: false,
  ).hasMatch(value);
}

bool isImageMediaSource(String source) {
  if (isCanvasAttachmentReference(source)) return isImageReference(source);
  final uri = resolveMediaUri(source);
  return uri != null && uri.scheme == 'https' && _imageExtension.hasMatch(uri.path);
}

bool isLinkMediaSource(String source) =>
    !attachmentPathPattern.hasMatch(source) && resolveMediaUri(source) != null && !isImageMediaSource(source);
