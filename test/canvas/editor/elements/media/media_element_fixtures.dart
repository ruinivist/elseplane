import 'dart:convert';
import 'dart:typed_data';

import 'package:elseplane/canvas/document/canvas_document.dart';

const unusableMediaSource = 'https:///missing-host';

CanvasDocument mediaDocument([MediaElementData? media]) => CanvasDocument(
  background: CanvasBackgroundKind.plain,
  elements: [?media],
);

Uint8List samplePdf() {
  final pdf = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (final object in [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Count 2 /Kids [3 0 R 4 0 R] >>',
    for (final height in [600, 800])
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 $height] /Resources << >> /Contents 5 0 R >>',
    '<< /Length 17 >>\nstream\n0 0 100 100 re f\nendstream',
  ]) {
    offsets.add(pdf.length);
    pdf.writeln('${offsets.length} 0 obj\n$object\nendobj');
  }
  final start = pdf.length;
  pdf.write('xref\n0 6\n0000000000 65535 f \n');
  for (final offset in offsets) {
    pdf.writeln('${offset.toString().padLeft(10, '0')} 00000 n ');
  }
  pdf.writeln('trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n$start\n%%EOF');
  return ascii.encode(pdf.toString());
}
