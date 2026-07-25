import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

// [기본 양식화] .txt로 옮기며 사라진 줄바꿈/띄어쓰기를 보정하기 위해 추가.
import '../../../core/utils/text_normalizer.dart';
import '../../../core/utils/utf8_decoder.dart';
import '../domain/txt_file_info.dart';
import '../domain/txt_reader_config.dart';

class TxtPageReader {
  // 캐시 키는 "$pageIndex-$formatEnabled" 형태로, 서술/대사 분리 여부에 따라
  // 같은 페이지라도 다른 결과를 캐시할 수 있도록 한다.
  final LinkedHashMap<String, List<String>> _pageCache = LinkedHashMap();

  Future<List<String>> readPage({
    required TxtFileInfo fileInfo,
    required int pageIndex,
    bool formatEnabled = true,
  }) async {
    final cacheKey = _cacheKey(pageIndex, formatEnabled);
    final cached = _pageCache.remove(cacheKey);

    if (cached != null) {
      _pageCache[cacheKey] = cached;
      return cached;
    }

    final start = pageIndex * TxtReaderConfig.pageSizeBytes;

    if (start >= fileInfo.length) {
      return const [];
    }

    final desiredLength = math.min(
      TxtReaderConfig.pageSizeBytes,
      fileInfo.length - start,
    );

    final readLength = math.min(
      TxtReaderConfig.pageSizeBytes + 3,
      fileInfo.length - start,
    );

    final raf = await File(fileInfo.path).open(mode: FileMode.read);

    try {
      await raf.setPosition(start);
      final bytes = await raf.read(readLength);

      final text = await compute(decodeUtf8Safely, {
        'bytes': bytes,
        'desiredLength': desiredLength,
      });

      final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

      // [기본 양식화] 서술/대사 분리가 켜져 있을 때만 페이지 텍스트를 줄로 나누기 전에 적용한다.
      final formatted =
          formatEnabled ? TextNormalizer.normalize(normalized) : normalized;

      final lines = formatted.split('\n');

      _putCache(cacheKey, lines);

      return lines;
    } finally {
      await raf.close();
    }
  }

  void prefetchAround({
    required TxtFileInfo fileInfo,
    required int pageIndex,
    bool formatEnabled = true,
  }) {
    for (final page in <int>[pageIndex + 1, pageIndex - 1]) {
      if (page < 0 || page >= fileInfo.pageCount) continue;
      if (_pageCache.containsKey(_cacheKey(page, formatEnabled))) continue;

      Future<void>(() async {
        try {
          await readPage(
            fileInfo: fileInfo,
            pageIndex: page,
            formatEnabled: formatEnabled,
          );
        } catch (_) {
          // 미리 읽기는 실패해도 현재 화면에 영향을 주지 않는다.
        }
      });
    }
  }

  void clearCache() {
    _pageCache.clear();
  }

  String _cacheKey(int index, bool formatEnabled) => '$index-$formatEnabled';

  void _putCache(String key, List<String> lines) {
    _pageCache.remove(key);
    _pageCache[key] = lines;

    while (_pageCache.length > TxtReaderConfig.maxCachedPages) {
      _pageCache.remove(_pageCache.keys.first);
    }
  }
}