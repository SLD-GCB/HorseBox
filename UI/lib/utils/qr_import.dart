import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:horsebox_backend/horsebox_backend.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// 扫码入口：Android 支持相机和图片，Windows 只支持图片。
Future<String?> scanImportSource(BuildContext context) async {
  if (Platform.isAndroid) {
    final mode = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.qr_code_scanner),
              title: const Text('相机扫码'),
              onTap: () => Navigator.pop(context, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const Text('导入二维码图片'),
              onTap: () => Navigator.pop(context, 'image'),
            ),
          ],
        ),
      ),
    );
    if (mode == 'camera') return _scanCamera(context);
    if (mode == 'image') return _pickImage();
    return null;
  }
  return _pickImage();
}

Future<String?> _pickImage() async {
  final files = await FilePicker.pickFiles(type: FileType.image);
  if (files.isEmpty) return null;
  final path = files.first.path;
  if (path == null || path.isEmpty) return null;
  return decodeQrImage(path);
}

Future<String?> _scanCamera(BuildContext context) async {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(builder: (_) => const _QrScannerPage()),
  );
}

class _QrScannerPage extends StatefulWidget {
  const _QrScannerPage();

  @override
  State<_QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<_QrScannerPage> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    String? value;
    for (final item in capture.barcodes) {
      final raw = item.rawValue;
      if (raw != null && raw.isNotEmpty) {
        value = raw;
        break;
      }
    }
    if (value == null) return;
    _done = true;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('扫描二维码')),
      body: MobileScanner(controller: _controller, onDetect: _onDetect),
    );
  }
}
