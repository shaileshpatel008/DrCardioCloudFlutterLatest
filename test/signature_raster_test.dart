import 'package:drcardio_flutter/core/widgets/signature_pad_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:signature/signature.dart';

void main() {
  test('signature strokes rasterise to a white PNG with dark ink where drawn', () {
    final strokes = [
      [
        Point(const Offset(10, 10), PointType.tap, 1),
        Point(const Offset(60, 30), PointType.move, 1),
        Point(const Offset(110, 10), PointType.move, 1),
      ],
      [Point(const Offset(40, 50), PointType.tap, 1)],
    ];
    final png = SignatureRaster.toPng(strokes, strokeWidth: 2.4)!;
    final image = im.decodePng(png)!;
    // 100 x 40 drawing + 2 x 4.8 padding, at 3x.
    expect(image.width, ((100 + 9.6) * 6).ceil() ~/ 2);
    expect(image.height, ((40 + 9.6) * 6).ceil() ~/ 2);
    // Corner is paper, the stroke midpoint is ink.
    final corner = image.getPixel(0, 0);
    expect([corner.r, corner.g, corner.b, corner.a], [255, 255, 255, 255]);
    final ink = image.getPixel(((60 - 10 + 4.8) * 3).round(), ((30 - 10 + 4.8) * 3).round());
    expect(ink.r, lessThan(80));
  });

  test('an empty pad gives no image', () {
    expect(SignatureRaster.toPng(const [], strokeWidth: 2.4), isNull);
  });
}
