import 'dart:io';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/submission_models.dart';
import '../../domain/duplicates.dart';
import '../../state/assignment_session.dart';
import '../widgets/announce.dart';
import '../widgets/dialogs.dart';
import 'open_assignment.dart';
import 'review_screen.dart';

/// In-app camera for photographing pages (spec §3.3).
class CaptureScreen extends StatefulWidget {
  const CaptureScreen({super.key, this.replacing, this.fromReview = false});

  /// When set, the next photo replaces this page and the screen closes.
  final SubmissionPage? replacing;

  /// Opened from the review screen, so "Review" goes back instead of
  /// opening another review screen.
  final bool fromReview;

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends State<CaptureScreen>
    with WidgetsBindingObserver {
  CameraController? _camera;
  String? _cameraError;
  bool _taking = false;

  /// The new photo may repeat an earlier page; answered with two buttons.
  RepeatWarning? _repeat;
  List<String> _warnings = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Release the camera while the app is in the background.
    final camera = _camera;
    if (state == AppLifecycleState.inactive && camera != null) {
      _camera = null;
      camera.dispose();
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed && _camera == null) {
      _startCamera();
    }
  }

  Future<void> _startCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        setState(() => _cameraError = 'No camera was found on this device.');
        return;
      }
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        back,
        ResolutionPreset.veryHigh,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _camera = controller;
        _cameraError = null;
      });
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _cameraError =
            e.code.contains('AccessDenied') ||
                e.code.contains('PermanentlyDenied')
            ? 'HomeworkMailer needs permission to use the camera. Allow it '
                  'in the phone’s Settings → Apps → HomeworkMailer → '
                  'Permissions.'
            : 'The camera couldn’t start. Close the app and try again.';
      });
    }
  }

  Future<void> _takePhoto() async {
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized || _taking) return;
    final session = context.read<AssignmentSession>();
    final expected = session.expectedPages;
    if (widget.replacing == null && session.pages.length >= expected) {
      // Extra photos are allowed (e.g. the page count was wrong), but ask so
      // a student doesn't take them by accident.
      final ok = await confirmAction(
        context,
        title: 'Take an extra photo?',
        message:
            'You said this assignment has $expected '
            '${expected == 1 ? 'page' : 'pages'}, and you’ve photographed '
            'all of them. If it really has more pages, you can change the '
            'number on the review screen.',
        confirmLabel: 'Take extra photo',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _taking = true);
    try {
      final photo = await camera.takePicture();
      final result = widget.replacing == null
          ? await session.addCapture(photo.path)
          : await session.replacePage(widget.replacing!, photo.path);
      if (!mounted) return;
      _showWarnings(result);
      if (widget.replacing != null) {
        Navigator.pop(context);
      } else if (_warnings.isEmpty &&
          _repeat == null &&
          session.pages.length == expected) {
        final done =
            'All $expected ${expected == 1 ? 'page' : 'pages'} photographed.';
        announce(context, done);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(done)));
        _goToReview();
      }
    } on CameraException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn’t take the photo. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _taking = false);
    }
  }

  void _showWarnings(CaptureResult result) {
    final page = result.page;
    final own = result.newRepeats.where((w) => w.pageId == page.id);
    final repeat = own.isEmpty ? null : own.first;
    final warnings = [
      // A retake can make a later page look like a repeat of this one.
      for (final w in result.newRepeats)
        if (w != repeat) w.message,
      for (final issue in page.issues)
        if (issue.isFail) issue.message(page.pageNumber),
    ];
    setState(() {
      _repeat = repeat;
      _warnings = warnings;
    });
    final first = repeat?.message ?? warnings.firstOrNull;
    if (first != null) announce(context, first);
  }

  /// "Take page N again": removes the photo that looks like a repeat.
  Future<void> _takeRepeatAgain(RepeatWarning repeat) async {
    final session = context.read<AssignmentSession>();
    final page = session.pages.where((p) => p.id == repeat.pageId).firstOrNull;
    if (page != null) await session.deletePage(page);
    if (mounted) {
      setState(() {
        _repeat = null;
        _warnings = const [];
      });
    }
  }

  /// "Keep page N – not a repeat".
  Future<void> _keepRepeat(RepeatWarning repeat) async {
    final session = context.read<AssignmentSession>();
    await session.keepPage(repeat);
    if (!mounted) return;
    setState(() => _repeat = null);
    final expected = session.expectedPages;
    if (_warnings.isEmpty && session.pages.length == expected) {
      final done =
          'All $expected ${expected == 1 ? 'page' : 'pages'} photographed.';
      announce(context, done);
      _goToReview();
    }
  }

  Future<void> _undoLast() async {
    final session = context.read<AssignmentSession>();
    final last = session.pages.last;
    final ok = await confirmAction(
      context,
      title: 'Remove page ${last.pageNumber}?',
      message: 'The last photo will be deleted so you can take it again.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!ok) return;
    await session.deletePage(last);
    if (mounted) {
      setState(() {
        _repeat = null;
        _warnings = const [];
      });
    }
  }

  void _goToReview() {
    if (widget.fromReview) {
      Navigator.pop(context);
      return;
    }
    Navigator.push(
      context,
      assignmentRoute(context.read<AssignmentSession>(), const ReviewScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<AssignmentSession>();
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final captured = session.pages.length;
    final expected = session.expectedPages;
    final replacing = widget.replacing;
    final busy = _taking || session.isProcessing;

    final title = replacing != null
        ? 'Retake page ${replacing.pageNumber}'
        : captured >= expected
        ? 'All pages photographed'
        : 'Page ${captured + 1} of $expected';

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(title),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Persistent page count (spec §5.1).
            Container(
              color: captured == expected
                  ? colors.primaryContainer
                  : colors.secondaryContainer,
              padding: const EdgeInsets.all(12),
              child: Text(
                '$captured of $expected pages photographed',
                textAlign: TextAlign.center,
                style: textTheme.titleMedium,
              ),
            ),
            if (_repeat case final repeat?)
              Container(
                color: colors.errorContainer,
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.warning_amber,
                          color: colors.onErrorContainer,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            repeat.message,
                            style: TextStyle(color: colors.onErrorContainer),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: busy ? null : () => _takeRepeatAgain(repeat),
                      icon: const Icon(Icons.replay),
                      label: Text('Take page ${repeat.pageNumber} again'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => _keepRepeat(repeat),
                      icon: const Icon(Icons.done),
                      label: Text(
                        'Keep page ${repeat.pageNumber} – not a repeat',
                      ),
                    ),
                  ],
                ),
              ),
            for (final warning in _warnings)
              Container(
                color: colors.errorContainer,
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber, color: colors.onErrorContainer),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        warning,
                        style: TextStyle(color: colors.onErrorContainer),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  _buildPreview(),
                  if (captured == 0 && !busy)
                    Positioned(
                      left: 12,
                      right: 12,
                      top: 12,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.all(10),
                        child: const Text(
                          'Tip: put the page on a dark table in good light, '
                          'and fit the whole page on the screen.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                    ),
                  if (busy)
                    Container(
                      color: Colors.black54,
                      padding: const EdgeInsets.all(24),
                      child: const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text(
                            'Checking photo…',
                            style: TextStyle(color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (replacing == null && captured > 0)
              SizedBox(
                height: 76,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  children: [
                    for (final page in session.pages)
                      _Thumbnail(
                        key: ValueKey(page.id),
                        path: session.imagePath(page),
                        label: '${page.pageNumber}',
                        flagged: page.hasFailedQuality,
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: replacing == null && captured > 0
                        ? TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                            ),
                            onPressed: busy ? null : _undoLast,
                            icon: const Icon(Icons.undo),
                            label: const Text('Undo last'),
                          )
                        : const SizedBox.shrink(),
                  ),
                  IconButton.filled(
                    iconSize: 44,
                    padding: const EdgeInsets.all(18),
                    tooltip: 'Take photo',
                    onPressed: (_camera == null || busy) ? null : _takePhoto,
                    icon: const Icon(Icons.photo_camera),
                  ),
                  Expanded(
                    child: replacing == null
                        ? TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                            ),
                            onPressed: (captured == 0 || busy)
                                ? null
                                : _goToReview,
                            icon: const Icon(Icons.checklist),
                            label: const Text('Review'),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreview() {
    if (_cameraError != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          _cameraError!,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 18),
        ),
      );
    }
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized) {
      return const CircularProgressIndicator();
    }
    return CameraPreview(camera);
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({
    super.key,
    required this.path,
    required this.label,
    required this.flagged,
  });

  final String path;
  final String label;
  final bool flagged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(4),
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.file(
              File(path),
              width: 52,
              height: 68,
              cacheWidth: 120,
              fit: BoxFit.cover,
            ),
          ),
          Positioned(
            left: 2,
            top: 2,
            child: CircleAvatar(
              radius: 11,
              backgroundColor: flagged ? colors.error : colors.primary,
              child: Text(
                label,
                style: TextStyle(fontSize: 12, color: colors.onPrimary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
