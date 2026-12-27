import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:path_provider/path_provider.dart';
import 'package:gal/gal.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/return_code.dart';

class ToolsPage extends StatefulWidget {
  const ToolsPage({super.key, required this.path});
  final String path;
  @override
  State<ToolsPage> createState() => _ToolsPageState();
}

class _ToolsPageState extends State<ToolsPage> {
  late final VideoPlayerController player =
      VideoPlayerController.file(File(widget.path));
  String tool = 'Trim', ratio = 'Original', look = 'None';
  RangeValues trim = const RangeValues(0, 1);
  double speed = 1, volume = 1;
  int turn = 0;
  bool mirror = false, reverse = false, stable = false, clean = false;
  bool busy = false;

  static const icons = {
    'Trim': Icons.content_cut,
    'Speed': Icons.speed,
    'Volume': Icons.volume_up,
    'Crop': Icons.crop,
    'Rotate': Icons.rotate_right,
    'Mirror': Icons.flip,
    'Filter': Icons.filter,
    'Reverse': Icons.replay,
    'Stabilize': Icons.video_stable,
    'Denoise Audio': Icons.graphic_eq,
  };
  static const ratios = {
    'Original': 0.0,
    '9:16': 9 / 16,
    '1:1': 1.0,
    '4:5': 4 / 5,
    '16:9': 16 / 9,
  };
  static const looks = {
    'None': '',
    'B&W': 'hue=s=0',
    'Warm': 'colorbalance=rs=0.15:bs=-0.15',
    'Cool': 'colorbalance=rs=-0.15:bs=0.15',
    'Vivid': 'eq=saturation=1.5:contrast=1.1',
    'Vintage': 'curves=preset=vintage',
  };

  @override
  void initState() {
    super.initState();
    player.initialize().then((_) {
      if (!mounted) return;
      player.setLooping(true);
      player.play();
      setState(() {});
    });
  }

  @override
  void dispose() {
    FFmpegKit.cancel();
    player.dispose();
    super.dispose();
  }

  Future<void> export() async {
    final total = player.value.duration.inMilliseconds / 1000;
    final start = trim.start * total;
    final length = (trim.end - trim.start) * total;
    String message = 'Saved to Gallery';
    if (reverse && length > 10) {
      message = 'Reverse works up to 10 seconds. Trim first';
    } else {
      setState(() => busy = true);
      player.pause();
      final dir = await getTemporaryDirectory();
      final out = '${dir.path}/t_${DateTime.now().millisecondsSinceEpoch}.mp4';
      final r = ratios[ratio]!;
      final video = [
        if (stable) 'deshake',
        if (r > 0) "crop='min(iw,ih*$r)':'min(ih,iw/$r)'",
        if (turn == 1) 'transpose=1',
        if (turn == 2) 'hflip,vflip',
        if (turn == 3) 'transpose=2',
        if (mirror) 'hflip',
        if (look != 'None') looks[look]!,
        if (reverse) 'reverse',
        'setpts=PTS/$speed',
        'crop=trunc(iw/2)*2:trunc(ih/2)*2',
      ].join(',');
      final audio = [
        if (clean) 'afftdn',
        if (reverse) 'areverse',
        'atempo=$speed',
        'volume=$volume',
      ].join(',');
      final session = await FFmpegKit.executeWithArguments([
        '-y', '-ss', '$start', '-t', '$length', '-i', widget.path,
        '-vf', video, '-af', audio,
        '-c:v', 'libx264', '-crf', '18', '-preset', 'superfast',
        '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '192k', out,
      ]);
      try {
        if (!ReturnCode.isSuccess(await session.getReturnCode())) {
          throw Exception();
        }
        if (!await Gal.hasPermission()) await Gal.requestPermission();
        await Gal.putVideo(out);
      } catch (_) {
        message = 'Export failed. Try again';
      }
      final f = File(out);
      if (await f.exists()) await f.delete();
    }
    if (!mounted) return;
    setState(() => busy = false);
    player.play();
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Widget chips<T>(Map<String, T> items, String now, ValueChanged<String> pick) =>
      ListView(scrollDirection: Axis.horizontal, children: [
        for (final k in items.keys)
          Padding(
            padding: const EdgeInsets.all(6),
            child: ChoiceChip(
                label: Text(k),
                selected: now == k,
                onSelected: (_) => setState(() => pick(k))),
          ),
      ]);

  Widget toggle(String name, bool v, ValueChanged<bool> set) => SwitchListTile(
      title: Text(name), value: v, onChanged: (x) => setState(() => set(x)));

  Widget controls() => switch (tool) {
        'Trim' => RangeSlider(
            values: trim,
            onChanged: (v) {
              if (v.end - v.start < 0.05) return;
              setState(() => trim = v);
              player.seekTo(player.value.duration * v.start);
            }),
        'Speed' => chips({'0.5x': 0.5, '0.75x': 0.75, '1.0x': 1.0, '1.5x': 1.5, '2.0x': 2.0},
              '${speed}x', (k) {
            speed = double.parse(k.replaceAll('x', ''));
            player.setPlaybackSpeed(speed);
          }),
        'Volume' => Slider(
            value: volume,
            max: 2,
            onChanged: (v) {
              setState(() => volume = v);
              player.setVolume(v.clamp(0.0, 1.0));
            }),
        'Crop' => chips(ratios, ratio, (k) => ratio = k),
        'Rotate' => FilledButton(
            onPressed: () => setState(() => turn = (turn + 1) % 4),
            child: Text('Rotate ${turn * 90}°')),
        'Mirror' => toggle('Mirror', mirror, (v) => mirror = v),
        'Filter' => chips(looks, look, (k) => look = k),
        'Reverse' => toggle('Reverse (max 10s)', reverse, (v) => reverse = v),
        'Stabilize' => toggle('Stabilize', stable, (v) => stable = v),
        _ => toggle('Denoise Audio', clean, (v) => clean = v),
      };

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('More Tools'), actions: [
          FilledButton(
              onPressed: busy || !player.value.isInitialized ? null : export,
              child: const Text('Export')),
          const SizedBox(width: 12),
        ]),
        body: SafeArea(
          child: !player.value.isInitialized
              ? const Center(child: CircularProgressIndicator())
              : Column(children: [
                  Expanded(
                    child: Center(
                      child: RotatedBox(
                        quarterTurns: turn,
                        child: AspectRatio(
                          aspectRatio: player.value.aspectRatio,
                          child: Transform.flip(
                              flipX: mirror, child: VideoPlayer(player)),
                        ),
                      ),
                    ),
                  ),
                  if (busy) const LinearProgressIndicator(),
                  const Text('Crop, filter and reverse show after export',
                      style: TextStyle(fontSize: 11)),
                  SizedBox(
                    height: 70,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: KeyedSubtree(
                          key: ValueKey(tool), child: controls()),
                    ),
                  ),
                  SizedBox(
                    height: 86,
                    child: ListView(scrollDirection: Axis.horizontal, children: [
                      for (final t in icons.entries)
                        InkWell(
                          onTap: () => setState(() => tool = t.key),
                          child: SizedBox(
                            width: 84,
                            child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  AnimatedScale(
                                    scale: tool == t.key ? 1.35 : 1,
                                    duration: const Duration(milliseconds: 250),
                                    child: Icon(t.value),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(t.key,
                                      style: const TextStyle(fontSize: 11)),
                                ]),
                          ),
                        ),
                    ]),
                  ),
                ]),
        ),
      );
}
