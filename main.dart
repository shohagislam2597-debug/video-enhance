import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:path_provider/path_provider.dart';
import 'package:gal/gal.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/return_code.dart';
import 'ai.dart';
import 'tools.dart';

const pink = Color(0xFFFF2D6F);
const violet = Color(0xFF7B5CFF);
const panel = Color(0xFF1C1C1E);

void main() => runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
          brightness: Brightness.dark,
          colorSchemeSeed: pink,
          scaffoldBackgroundColor: const Color(0xFF0E0E10)),
      home: const Home(),
    ));

/// Every label fades and slides in.
class A extends StatelessWidget {
  const A(this.text, {super.key, this.size = 14, this.bold = false});
  final String text;
  final double size;
  final bool bold;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        key: ValueKey(text),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeOutCubic,
        builder: (_, v, child) => Opacity(
            opacity: v,
            child: Transform.translate(
                offset: Offset(0, 12 * (1 - v)), child: child)),
        child: Text(text,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: size, fontWeight: bold ? FontWeight.bold : null)),
      );
}

class Home extends StatelessWidget {
  const Home({super.key});

  Future<void> open(BuildContext context, [String tool = 'Light']) async {
    final x = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (x == null || !context.mounted) return;
    Navigator.push(
        context,
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 500),
          pageBuilder: (_, a, __) => FadeTransition(
              opacity: a, child: Editor(path: x.path, tool: tool)),
        ));
  }

  Widget card(BuildContext context, IconData icon, String name, String tool,
          int order) =>
      TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 400 + order * 120),
        curve: Curves.easeOutBack,
        builder: (_, v, child) => Transform.scale(scale: v, child: child),
        child: Material(
          color: panel,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => open(context, tool),
            child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: pink, size: 30),
                  const SizedBox(height: 8),
                  A(name, size: 12),
                ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(18), children: [
            const Align(
                alignment: Alignment.centerLeft,
                child: A('Video Enhancer', size: 28, bold: true)),
            const SizedBox(height: 20),
            GestureDetector(
              onTap: () => open(context),
              child: Container(
                height: 170,
                decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [violet, pink]),
                    borderRadius: BorderRadius.circular(28)),
                child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_circle, size: 54),
                      SizedBox(height: 8),
                      A('New Project', size: 20, bold: true),
                    ]),
              ),
            ),
            const SizedBox(height: 24),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              children: [
                card(context, Icons.auto_awesome, 'Auto Enhance', 'Auto', 1),
                card(context, Icons.psychology, 'AI Enhance', 'AI', 2),
                card(context, Icons.wb_sunny, 'Light', 'Light', 3),
                card(context, Icons.palette, 'Color', 'Color', 4),
                card(context, Icons.details, 'Sharpen', 'Sharpen', 5),
                card(context, Icons.blur_off, 'Denoise', 'Denoise', 6),
              ],
            ),
          ]),
        ),
      );
}

class Editor extends StatefulWidget {
  const Editor({super.key, required this.path, required this.tool});
  final String path, tool;
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final VideoPlayerController player =
      VideoPlayerController.file(File(widget.path));
  late String tool = widget.tool;
  double light = 0, contrast = 1, color = 1, sharp = 0, noise = 0, progress = 0;
  int quality = 1080;
  bool busy = false, original = false;

  static const tools = {
    'Auto': Icons.auto_awesome,
    'AI': Icons.psychology,
    'Light': Icons.wb_sunny,
    'Contrast': Icons.contrast,
    'Color': Icons.palette,
    'Sharpen': Icons.details,
    'Denoise': Icons.blur_off,
  };

  @override
  void initState() {
    super.initState();
    if (tool == 'Auto') auto();
    player.initialize().then((_) {
      if (!mounted) return;
      player.setLooping(true);
      player.play();
      setState(() {});
    }).catchError((Object e) {
      say('Cannot open this video');
    });
  }

  @override
  void dispose() {
    FFmpegKit.cancel();
    player.dispose();
    super.dispose();
  }

  void say(String t) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
    }
  }

  void auto() {
    contrast = 1.08;
    color = 1.18;
    sharp = 0.9;
    noise = 3;
  }

  Future<void> export() async {
    setState(() {
      busy = true;
      progress = 0;
    });
    final dir = await getTemporaryDirectory();
    final out = '${dir.path}/v_${DateTime.now().millisecondsSinceEpoch}.mp4';
    final total = player.value.duration.inMilliseconds;
    final filters = [
      if (noise > 0) 'hqdn3d=$noise:${noise * 0.7}:${noise * 1.3}:$noise',
      if (quality > 0)
        "scale='if(gt(iw,ih),-2,$quality)':'if(gt(iw,ih),$quality,-2)':flags=lanczos",
      'eq=brightness=$light:contrast=$contrast:saturation=$color',
      'unsharp=5:5:$sharp:5:5:0',
      'crop=trunc(iw/2)*2:trunc(ih/2)*2',
    ].join(',');
    await FFmpegKit.executeWithArgumentsAsync(
      [
        '-y', '-i', widget.path, '-vf', filters,
        '-c:v', 'libx264', '-crf', '18', '-preset', 'superfast',
        '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '192k', out,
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
        final f = File(out);
        if (await f.exists()) await f.delete();
        if (!mounted) return;
        setState(() => busy = false);
        say(ok ? 'Saved to Gallery' : 'Export failed. Try again');
      },
      null,
      (s) {
        if (mounted && total > 0) {
          setState(() => progress = (s.getTime() / total).clamp(0.0, 1.0));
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

  Widget slider(double v, double min, double max, ValueChanged<double> set) =>
      Slider(value: v, min: min, max: max, onChanged: (x) => setState(() => set(x)));

  Widget controls() => switch (tool) {
        'Light' => slider(light, -0.3, 0.3, (v) => light = v),
        'Contrast' => slider(contrast, 0.5, 1.5, (v) => contrast = v),
        'Color' => slider(color, 0, 2, (v) => color = v),
        'Sharpen' => slider(sharp, 0, 1.5, (v) => sharp = v),
        'Denoise' => slider(noise, 0, 8, (v) => noise = v),
        'AI' => FilledButton(
            onPressed: () {
              player.pause();
              Navigator.push(context,
                  MaterialPageRoute(builder: (_) => AiPage(path: widget.path)));
            },
            child: const A('Start AI (first 5 sec)')),
        _ => const A('Auto applied. Tap Export'),
      };

  String clock(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(actions: [
          TextButton(
              onPressed: busy
                  ? null
                  : () {
                      player.pause();
                      Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => ToolsPage(path: widget.path)));
                    },
              child: const A('More')),
          DropdownButton<int>(
            value: quality,
            underline: const SizedBox(),
            items: const [
              DropdownMenuItem(value: 0, child: Text('Original')),
              DropdownMenuItem(value: 720, child: Text('720P')),
              DropdownMenuItem(value: 1080, child: Text('1080P')),
            ],
            onChanged: busy ? null : (v) => setState(() => quality = v!),
          ),
          const SizedBox(width: 12),
          FilledButton(
              onPressed: busy || !player.value.isInitialized ? null : export,
              child: const A('Export', bold: true)),
          const SizedBox(width: 12),
        ]),
        body: SafeArea(
          child: !player.value.isInitialized
              ? const Center(child: CircularProgressIndicator())
              : Column(children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => player.value.isPlaying
                          ? player.pause()
                          : player.play()),
                      onLongPressStart: (_) => setState(() => original = true),
                      onLongPressEnd: (_) => setState(() => original = false),
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: player.value.aspectRatio,
                          child: ColorFiltered(
                              colorFilter: preview(),
                              child: VideoPlayer(player)),
                        ),
                      ),
                    ),
                  ),
                  ValueListenableBuilder(
                    valueListenable: player,
                    builder: (_, v, __) =>
                        Text('${clock(v.position)} / ${clock(v.duration)}'),
                  ),
                  const A('Tap: play or pause. Hold: see original', size: 11),
                  SizedBox(
                    height: 90,
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 350),
                        child: KeyedSubtree(
                          key: ValueKey(busy ? 'busy' : tool),
                          child: busy
                              ? Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                      LinearProgressIndicator(value: progress),
                                      const SizedBox(height: 8),
                                      Text(
                                          'Exporting ${(progress * 100).round()}%'),
                                    ])
                              : controls(),
                        ),
                      ),
                    ),
                  ),
                  Container(
                    height: 86,
                    color: panel,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final t in tools.entries)
                          InkWell(
                            onTap: busy
                                ? null
                                : () => setState(() {
                                      tool = t.key;
                                      if (tool == 'Auto') auto();
                                    }),
                            child: SizedBox(
                              width: 76,
                              child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    AnimatedScale(
                                      scale: tool == t.key ? 1.35 : 1,
                                      duration:
                                          const Duration(milliseconds: 250),
                                      child: Icon(t.value,
                                          color: tool == t.key ? pink : null),
                                    ),
                                    const SizedBox(height: 8),
                                    A(t.key, size: 11),
                                  ]),
                            ),
                          ),
                      ],
                    ),
                  ),
                ]),
        ),
      );
}
