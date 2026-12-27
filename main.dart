import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:path_provider/path_provider.dart';
import 'package:gal/gal.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/return_code.dart';
import 'ai.dart';

void main() => runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF00C2A8),
        scaffoldBackgroundColor: const Color(0xFF101820),
      ),
      home: const Home(),
    ));

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  File? file;
  VideoPlayerController? player;
  double light = 0, contrast = 1, color = 1, sharp = 0, progress = 0;
  bool busy = false, done = false, original = false;

  void say(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  Future<void> pick() async {
    final x = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (x == null) return;
    final p = VideoPlayerController.file(File(x.path));
    try {
      await p.initialize();
    } catch (_) {
      await p.dispose();
      say('এই ভিডিওটি খোলা যাচ্ছে না');
      return;
    }
    await p.setLooping(true);
    await p.play();
    await player?.dispose();
    setState(() {
      file = File(x.path);
      player = p;
      done = false;
      reset();
    });
  }

  void reset() {
    light = 0;
    contrast = 1;
    color = 1;
    sharp = 0;
  }

  Future<void> save({bool auto = false}) async {
    setState(() {
      busy = true;
      done = false;
      progress = 0;
    });
    await player!.pause();
    final dir = await getTemporaryDirectory();
    final out = '${dir.path}/enhanced_${DateTime.now().millisecondsSinceEpoch}.mp4';
    final total = player!.value.duration.inMilliseconds;
    var filter = 'eq=brightness=$light:contrast=$contrast:saturation=$color,'
        'unsharp=5:5:$sharp:5:5:0,'
        'crop=trunc(iw/2)*2:trunc(ih/2)*2';
    if (auto) {
      final short = player!.value.size.shortestSide;
      var f = short > 0 ? 1080 / short : 1.0;
      f = f.clamp(1.0, 2.0);
      // দানা কমানো, বড় করা, ধার ও রং বাড়ানো
      filter = 'hqdn3d=3:2:4:3,'
          'scale=trunc(iw*$f/2)*2:trunc(ih*$f/2)*2:flags=lanczos,'
          'unsharp=5:5:0.9:5:5:0,'
          'eq=contrast=1.08:saturation=1.18';
    }

    await FFmpegKit.executeWithArgumentsAsync(
      [
        '-y', '-i', file!.path,
        '-vf', filter,
        '-c:v', 'libx264', '-crf', '17', '-preset', 'veryfast',
        '-pix_fmt', 'yuv420p',
        '-c:a', 'aac', '-b:a', '192k',
        out,
      ],
      (session) async {
        var ok = ReturnCode.isSuccess(await session.getReturnCode());
        if (ok) {
          try {
            if (!await Gal.hasPermission()) await Gal.requestPermission();
            await Gal.putVideo(out);
          } catch (_) {
            ok = false;
          }
        }
        final temp = File(out);
        if (await temp.exists()) await temp.delete();
        if (!mounted) return;
        setState(() {
          busy = false;
          done = ok;
        });
        if (!ok) say('Save হয়নি। আবার চেষ্টা করুন');
        player?.play();
      },
      null,
      (stats) {
        if (mounted && total > 0) {
          setState(() => progress = (stats.getTime() / total).clamp(0.0, 1.0));
        }
      },
    );
  }

  ColorFilter preview() {
    if (original) {
      return const ColorFilter.mode(Colors.transparent, BlendMode.dst);
    }
    final s = color, c = contrast;
    final r = 0.2126 * (1 - s), g = 0.7152 * (1 - s), b = 0.0722 * (1 - s);
    final o = (0.5 * (1 - c) + light) * 255;
    return ColorFilter.matrix([
      (r + s) * c, g * c, b * c, 0, o,
      r * c, (g + s) * c, b * c, 0, o,
      r * c, g * c, (b + s) * c, 0, o,
      0, 0, 0, 1, 0,
    ]);
  }

  Widget slider(String name, double value, double min, double max,
      ValueChanged<double> change) {
    return Row(children: [
      SizedBox(width: 70, child: Text(name)),
      Expanded(
        child: Slider(
          value: value,
          min: min,
          max: max,
          onChanged: busy
              ? null
              : (v) => setState(() {
                    change(v);
                    done = false;
                  }),
        ),
      ),
    ]);
  }

  Widget start() {
    return Center(
      key: const ValueKey('start'),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutBack,
        builder: (_, v, child) => Transform.scale(scale: v, child: child),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.auto_awesome, size: 90, color: Color(0xFF00C2A8)),
          const SizedBox(height: 20),
          const Text('ভিডিও সুন্দর করুন', style: TextStyle(fontSize: 26)),
          const SizedBox(height: 30),
          Press(label: 'ভিডিও বাছাই করুন', onTap: pick),
        ]),
      ),
    );
  }

  Widget editor() {
    return ListView(
      key: const ValueKey('editor'),
      padding: const EdgeInsets.all(16),
      children: [
        GestureDetector(
          onLongPressStart: (_) => setState(() => original = true),
          onLongPressEnd: (_) => setState(() => original = false),
          child: SizedBox(
            height: 320,
            child: Center(
              child: AspectRatio(
                aspectRatio: player!.value.aspectRatio,
                child: ColorFiltered(
                  colorFilter: preview(),
                  child: VideoPlayer(player!),
                ),
              ),
            ),
          ),
        ),
        const Text('আসল ভিডিও দেখতে চেপে ধরে রাখুন',
            textAlign: TextAlign.center),
        slider('আলো', light, -0.3, 0.3, (v) => light = v),
        slider('Contrast', contrast, 0.5, 1.5, (v) => contrast = v),
        slider('রং', color, 0, 2, (v) => color = v),
        slider('পরিষ্কার', sharp, 0, 1.5, (v) => sharp = v),
        const Text('"পরিষ্কার" এর ফল Save করা ভিডিওতে দেখা যাবে',
            textAlign: TextAlign.center),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 500),
          transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
          child: busy
              ? Column(key: const ValueKey('busy'), children: [
                  CircularProgressIndicator(
                      value: progress == 0 ? null : progress),
                  const SizedBox(height: 8),
                  Text('${(progress * 100).round()}% হচ্ছে, অ্যাপ বন্ধ করবেন না'),
                ])
              : Column(key: ValueKey(done), children: [
                  if (done)
                    const Icon(Icons.check_circle,
                        size: 60, color: Colors.greenAccent),
                  if (done) const Text('Gallery-তে Save হয়েছে'),
                  const SizedBox(height: 8),
                  Press(
                      label: '🤖 AI Enhance (৫ সেকেন্ড)',
                      onTap: () {
                        player!.pause();
                        Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => AiPage(path: file!.path)));
                      }),
                  const SizedBox(height: 12),
                  Press(label: '✨ এক চাপে Enhance', onTap: () => save(auto: true)),
                  const SizedBox(height: 12),
                  Press(label: 'নিজের মতো করে Save', onTap: () => save()),
                  TextButton(
                      onPressed: () => setState(reset),
                      child: const Text('আগের মতো করুন')),
                  TextButton(
                      onPressed: pick, child: const Text('অন্য ভিডিও')),
                ]),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Video Enhance')),
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 600),
          child: player == null ? start() : editor(),
        ),
      ),
    );
  }

  @override
  void dispose() {
    player?.dispose();
    super.dispose();
  }
}

class Press extends StatefulWidget {
  const Press({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => down = true),
      onTapCancel: () => setState(() => down = false),
      onTapUp: (_) {
        setState(() => down = false);
        widget.onTap();
      },
      child: AnimatedScale(
        scale: down ? 0.92 : 1,
        duration: const Duration(milliseconds: 120),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
          decoration: BoxDecoration(
            color: const Color(0xFF00C2A8),
            borderRadius: BorderRadius.circular(30),
          ),
          child: Text(widget.label,
              style: const TextStyle(
                  color: Colors.black, fontWeight: FontWeight.bold)),
        ),
      ),
    );
  }
}
