// Sets how long GitHub requests and downloads may take before they fail.

/// The longest wait for a response, or for more data once a download has started.
const stalledAfter = Duration(seconds: 15);

const int _slowestUploadBytesPerSecond = 100 * 1000;

/// An upload shows no progress, so it gets time for its size on a slow connection.
Duration uploadTimeout(int bytes) => stalledAfter + Duration(seconds: bytes ~/ _slowestUploadBytesPerSecond);
