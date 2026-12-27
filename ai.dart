import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:gal/gal.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/return_code.dart';

class AiPage extends StatefulWidget {
  const AiPage({super.key, required this.path});
  final String path;
  @override
  State<AiPage> createState() => _AiPageState();
}

class _AiPageState extends State<AiPage> {
  String text = 'Starting AI...';
  double progress = 0;
  bool finished = false, cancelled = false;
  Uint8List? shown;

  @override
  void initState() {
    super.initState();
    run();
  }

  @override
  void dispose() {
    cancelled = true;
    super.dispose();
  }

  void show(String t, [double? p]) {
    if (mounted) {
      setState(() {
        text = t;
        progress = p ?? progress;
      });
    }
  }

  Future<void> ffmpeg(List<String> args) async {
    final s = await FFmpegKit.executeWithArguments(args);
    if (!ReturnCode.isSuccess(await s.getReturnCode())) {
      throw Exception('Could not process video');
    }
  }

  Future<void> run() async {
    Directory? dir;
    OrtSession? session;
    try {
      await WakelockPlus.enable();
      final temp = await getTemporaryDirectory();
      dir = await temp.createTemp('ai');
      show('Reading video...');
      // First 5 seconds, long side up to 320 for speed
      await ffmpeg([
        '-y', '-t', '5', '-i', widget.path,
        '-vf',
        "fps=15,scale='if(gt(iw,ih),min(320,iw),-2)':'if(gt(iw,ih),-2,min(320,ih))'",
        '-q:v', '2', '${dir.path}/f_%05d.jpg',
      ]);
      session = await OnnxRuntime().createSessionFromAsset('assets/model.onnx');
      final count = dir
          .listSync()
          .where((f) => f.path.endsWith('.jpg'))
          .length;
      if (count == 0) throw Exception('No frames found');
      final watch = Stopwatch()..start();

      for (var i = 1; i <= count; i++) {
        if (cancelled) return;
        final n = i.toString().padLeft(5, '0');
        final frame = File('${dir.path}/f_$n.jpg');
        final png = await enhance(session, await frame.readAsBytes());
        await File('${dir.path}/o_$n.png').writeAsBytes(png);
        await frame.delete();
        shown = png;
        final left = (watch.elapsed.inSeconds / i * (count - i) / 60).ceil();
        show('Enhancing $i / $count\nAbout $left min left', i / count);
      }
      if (cancelled) return;

      show('Creating video...');
      final out = '${dir.path}/ai_video.mp4';
      await ffmpeg([
        '-y', '-framerate', '15', '-i', '${dir.path}/o_%05d.png',
        '-i', widget.path,
        '-map', '0:v', '-map', '1:a?',
        '-c:v', 'libx264', '-crf', '17', '-preset', 'veryfast',
        '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '192k',
        '-shortest', out,
      ]);
      if (!await Gal.hasPermission()) await Gal.requestPermission();
      await Gal.putVideo(out);
      finished = true;
      show('Saved to Gallery', 1);
    } catch (e) {
      show('Something went wrong:\n$e');
    } finally {
      await session?.close();
      await dir?.delete(recursive: true);
      await WakelockPlus.disable();
    }
  }

  // Upscale one frame 4x, tile by tile
  Future<Uint8List> enhance(OrtSession session, Uint8List jpg) async {
    final codec = await ui.instantiateImageCodec(jpg);
    final image = (await codec.getNextFrame()).image;
    final w = image.width, h = image.height;
    final src = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
        .buffer
        .asUint8List();
    image.dispose();
    codec.dispose();

    final result = Uint8List(w * 4 * h * 4 * 4);
    const size = 112, pad = 8;

    for (var y = 0; y < h; y += size) {
      for (var x = 0; x < w; x += size) {
        final left = max(0, x - pad), top = max(0, y - pad);
        final tw = min(w, x + size + pad) - left;
        final th = min(h, y + size + pad) - top;
        final data = Float32List(3 * tw * th);
        for (var j = 0; j < th; j++) {
          for (var i = 0; i < tw; i++) {
            final s = ((top + j) * w + left + i) * 4;
            for (var c = 0; c < 3; c++) {
              data[c * tw * th + j * tw + i] = src[s + c] / 255;
            }
          }
        }
        final input = await OrtValue.fromList(data, [1, 3, th, tw]);
        final outputs = await session.run({session.inputNames.first: input});
        final out = await outputs[session.outputNames.first]!.asFlattenedList();
        final ow = tw * 4, oh = th * 4;
        for (var j = y * 4; j < min(h, y + size) * 4; j++) {
          for (var i = x * 4; i < min(w, x + size) * 4; i++) {
            final s = (j - top * 4) * ow + (i - left * 4);
            final d = (j * w * 4 + i) * 4;
            for (var c = 0; c < 3; c++) {
              final v = (out[c * ow * oh + s] as num) * 255;
              result[d + c] = v.round().clamp(0, 255);
            }
            result[d + 3] = 255;
          }
        }
        await input.dispose();
        for (final o in outputs.values) {
          await o.dispose();
        }
      }
    }

    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
        result, w * 4, h * 4, ui.PixelFormat.rgba8888, done.complete);
    final big = await done.future;
    final png = await big.toByteData(format: ui.ImageByteFormat.png);
    big.dispose();
    return png!.buffer.asUint8List();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AI Enhance')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (shown != null)
              Flexible(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Image.memory(shown!, gaplessPlayback: true),
                ),
              ),
            const SizedBox(height: 24),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 500),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: finished
                  ? const Icon(Icons.check_circle,
                      key: ValueKey('ok'),
                      size: 100,
                      color: Colors.greenAccent)
                  : SizedBox(
                      key: const ValueKey('wait'),
                      width: 100,
                      height: 100,
                      child: CircularProgressIndicator(
                          strokeWidth: 8,
                          value: progress == 0 ? null : progress),
                    ),
            ),
            const SizedBox(height: 24),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: Text(text,
                  key: ValueKey(text), textAlign: TextAlign.center),
            ),
          ]),
        ),
      ),
    );
  }
}
