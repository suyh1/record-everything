import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';

import 'book_lookup.dart';

Future<Uint8List?> chooseBookCover() async {
  final files = await FilePicker.pickFiles(type: FileType.image);
  if (files.isEmpty) return null;
  final file = files.single;
  const limit = 16 * 1024 * 1024;
  if ((await file.length() ?? 0) > limit) {
    throw const FormatException('请选择 16 MB 以内的封面图片。');
  }
  return resizeBookCover(
    await readLimitedBytes(file.readAsByteStream(), limit),
  );
}

bool _isCompactEncodedImage(Uint8List bytes) {
  if (bytes.length < 12 || bytes.length > 512 * 1024) return false;
  final isJpeg = bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff;
  final isWebp =
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50;
  return isJpeg || isWebp;
}

Future<Uint8List> resizeBookCover(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final image = await ui.ImageDescriptor.encoded(buffer);
    try {
      final scale = math.min(1.0, 900 / math.max(image.width, image.height));
      if (scale >= 1.0 && _isCompactEncodedImage(bytes)) {
        final codec = await image.instantiateCodec();
        try {
          final frame = await codec.getNextFrame();
          frame.image.dispose();
        } finally {
          codec.dispose();
        }
        return bytes;
      }
      final codec = await image.instantiateCodec(
        targetWidth: math.max(1, (image.width * scale).round()),
        targetHeight: math.max(1, (image.height * scale).round()),
      );
      try {
        final frame = await codec.getNextFrame();
        try {
          final data = await frame.image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (data == null) throw const FormatException('无法读取封面。');
          return data.buffer.asUint8List(
            data.offsetInBytes,
            data.lengthInBytes,
          );
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      image.dispose();
    }
  } finally {
    buffer.dispose();
  }
}
