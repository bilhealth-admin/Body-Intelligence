part of 'wellness_content_pack_manager.dart';

void _requireHttpsRedirects(HttpClientResponse response) {
  for (final redirect in response.redirects) {
    if (redirect.location.scheme != 'https') {
      throw const FormatException(
        'Wellness content redirect must preserve HTTPS.',
      );
    }
  }
}

Future<void> _writeExactResponse(
  HttpClientResponse response,
  File target,
  int expectedBytes,
) async {
  final sink = target.openWrite(mode: FileMode.writeOnly);
  var received = 0;
  try {
    await for (final chunk in response) {
      received += chunk.length;
      if (received > expectedBytes) {
        throw const FormatException('Wellness pack exceeds declared size.');
      }
      sink.add(chunk);
    }
    await sink.flush();
  } finally {
    await sink.close();
  }
  if (received != expectedBytes) {
    if (await target.exists()) await target.delete();
    throw const FormatException('Wellness pack size does not match catalog.');
  }
}
