import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';

import 'pinned_http.dart';

/// 面板生成的一次性导入内容。二维码本身不带订阅链接或养护令牌。
class ImportPayload {
  const ImportPayload({
    required this.kind,
    required this.name,
    required this.panel,
    required this.pin,
    required this.code,
  });

  final String kind;
  final String name;
  final String panel;
  final String pin;
  final String code;
}

/// 解析 horsebox://import/<base64url(JSON)>。
ImportPayload parseImportUri(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme != 'horsebox' || uri.host != 'import') {
    throw const FormatException('二维码不是 HorseBox 导入码');
  }
  final encoded = uri.pathSegments.isEmpty ? '' : uri.pathSegments.join('/');
  if (encoded.isEmpty) throw const FormatException('二维码内容为空');
  final data = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(encoded))));
  if (data is! Map) throw const FormatException('二维码内容格式错误');
  final version = data['v'];
  if (version != 1) throw const FormatException('二维码版本不支持');
  final kind = '${data['kind'] ?? ''}'.trim();
  if (kind != 'sub' && kind != 'ipcare') {
    throw const FormatException('二维码类型无效');
  }
  final panel = '${data['panel'] ?? ''}'.trim();
  final panelUri = Uri.tryParse(panel);
  if (panelUri == null || !panelUri.isScheme('https') || panelUri.host.isEmpty) {
    throw const FormatException('面板地址必须是 HTTPS');
  }
  final pin = normalizePin('${data['pin'] ?? ''}');
  if (pin.length != 64) throw const FormatException('面板指纹无效');
  final code = '${data['code'] ?? ''}'.trim();
  if (code.isEmpty) throw const FormatException('导入码为空');
  final name = '${data['name'] ?? ''}'.trim();
  return ImportPayload(
    kind: kind,
    name: name.isEmpty ? (kind == 'sub' ? '订阅' : 'IP 养护') : name,
    panel: panel.replaceAll(RegExp(r'/+$'), ''),
    pin: pin,
    code: code,
  );
}

/// 用一次性 code 兑换订阅地址或 IP 养护令牌。
Future<Map<String, dynamic>> redeemImport(ImportPayload payload) async {
  final panelUri = Uri.parse(payload.panel);
  final endpoint = panelUri.replace(
    path: '${panelUri.path.replaceAll(RegExp(r'/+$'), '')}/api/import/redeem',
    query: '',
    fragment: '',
  );
  final client = createPinnedHttpClient(payload.pin);
  try {
    final request = await client.postUrl(endpoint).timeout(const Duration(seconds: 15));
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({'code': payload.code, 'kind': payload.kind}));
    final response = await request.close().timeout(const Duration(seconds: 15));
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != HttpStatus.ok) {
      throw FormatException('兑换失败（HTTP ${response.statusCode}）');
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map) throw const FormatException('兑换响应格式错误');
    final bodyData = decoded['data'];
    final data = bodyData is Map
        ? Map<String, dynamic>.from(bodyData)
        : Map<String, dynamic>.from(decoded);
    return data;
  } finally {
    client.close(force: true);
  }
}

/// 从本地图片解码二维码。Windows 和 Android 图片扫描共用。
String decodeQrImage(String path) {
  final bytes = File(path).readAsBytesSync();
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('无法读取图片');
  final luminances = <int>[];
  for (final pixel in decoded) {
    final value = (pixel.r * 0.299 + pixel.g * 0.587 + pixel.b * 0.114).round();
    luminances.add(value);
  }
  final source = RGBLuminanceSource(decoded.width, decoded.height, Int32List.fromList(luminances));
  final bitmap = BinaryBitmap(HybridBinarizer(source));
  final result = QRCodeReader().decode(bitmap);
  return result.text;
}
