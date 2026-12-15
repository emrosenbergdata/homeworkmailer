import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../imaging/page_analyzer.dart';
import '../theme.dart';

/// Lets the student drag the four corners of the page on the photo as
/// taken. Returns the new [PageCorners], or null if cancelled.
class CropScreen extends StatefulWidget {
  const CropScreen({
    super.key,
    required this.imagePath,
    required this.pageNumber,
    this.initial,
  });

  final String imagePath;
  final int pageNumber;

  /// Where the corners start; a little inside the photo's edges if null.
  final PageCorners? initial;

  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen> {
  static const _names = [
    'Top-left corner',
    'Top-right corner',
    'Bottom-right corner',
    'Bottom-left corner',
  ];
  static final _inset = PageCorners(const [
    (0.05, 0.05),
    (0.95, 0.05),
    (0.95, 0.95),
    (0.05, 0.95),
  ]);

  late List<Offset> _corners = _toOffsets(widget.initial ?? _inset);
  late final FileImage _image = FileImage(File(widget.imagePath));
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(
    (info, _) {
      if (mounted) {
        setState(() {
          _imageSize = Size(
            info.image.width.toDouble(),
            info.image.height.toDouble(),
          );
        });
      }
    },
    onError: (_, _) {
      if (mounted) setState(() => _failed = true);
    },
  );
  Size? _imageSize;
  bool _failed = false;

  /// The corner being dragged and where the finger is (screen position
  /// within the photo area), for the magnifier.
  int? _dragging;
  Offset? _finger;

  static List<Offset> _toOffsets(PageCorners c) => [
    for (final p in c.points) Offset(p.$1, p.$2),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stream?.removeListener(_listener);
    _stream = _image.resolve(createLocalImageConfiguration(context))
      ..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  /// The corners make a proper four-sided shape: not crossed, not tiny.
  bool get _isValid {
    var sign = 0;
    for (var i = 0; i < 4; i++) {
      final a = _corners[i];
      final b = _corners[(i + 1) % 4];
      final c = _corners[(i + 2) % 4];
      final cross =
          (b.dx - a.dx) * (c.dy - b.dy) - (b.dy - a.dy) * (c.dx - b.dx);
      if (cross.abs() < 1e-6) return false;
      final s = cross > 0 ? 1 : -1;
      if (sign != 0 && s != sign) return false;
      sign = s;
    }
    var area = 0.0;
    for (var i = 0; i < 4; i++) {
      final a = _corners[i];
      final b = _corners[(i + 1) % 4];
      area += a.dx * b.dy - b.dx * a.dy;
    }
    return area.abs() / 2 > 0.05;
  }

  void _done() {
    if (!_isValid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Move the four corners onto the corners of the page.'),
        ),
      );
      return;
    }
    Navigator.pop(
      context,
      PageCorners([
        for (final c in _corners) (c.dx.clamp(0.0, 1.0), c.dy.clamp(0.0, 1.0)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text('Crop page ${widget.pageNumber}'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(kGap),
              child: Text(
                'Drag the circles onto the corners of the page.',
                style: TextStyle(color: Colors.white),
              ),
            ),
            Expanded(child: _buildEditor()),
            Padding(
              padding: const EdgeInsets.all(kGap),
              // The app's buttons are full width, so each gets half.
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => setState(
                        () => _corners = _toOffsets(PageCorners.full),
                      ),
                      child: const Text('Whole photo'),
                    ),
                  ),
                  const SizedBox(width: kGap),
                  Expanded(
                    child: FilledButton(
                      onPressed: _imageSize == null ? null : _done,
                      child: const Text('Done'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEditor() {
    if (_failed) {
      return const Center(
        child: Text(
          'This photo can’t be opened.',
          style: TextStyle(color: Colors.white),
        ),
      );
    }
    final imageSize = _imageSize;
    if (imageSize == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        // Leave room around the photo so corner handles stay grabbable.
        const margin = 24.0;
        final available = Size(
          constraints.maxWidth - 2 * margin,
          constraints.maxHeight - 2 * margin,
        );
        final fitted = applyBoxFit(
          BoxFit.contain,
          imageSize,
          available,
        ).destination;
        final photo = Rect.fromLTWH(
          (constraints.maxWidth - fitted.width) / 2,
          (constraints.maxHeight - fitted.height) / 2,
          fitted.width,
          fitted.height,
        );
        Offset toScreen(Offset n) =>
            photo.topLeft + Offset(n.dx * photo.width, n.dy * photo.height);
        final screenCorners = [for (final c in _corners) toScreen(c)];
        const magnifierSize = 110.0;
        const magnifierLift = 120.0;

        return Stack(
          children: [
            Positioned.fromRect(
              rect: photo,
              child: Image(
                image: _image,
                fit: BoxFit.fill,
                semanticLabel: 'Photo of page ${widget.pageNumber}',
              ),
            ),
            Positioned.fill(
              child: CustomPaint(
                painter: _OutlinePainter(screenCorners, photo),
              ),
            ),
            for (var i = 0; i < 4; i++)
              Positioned(
                left: screenCorners[i].dx - 24,
                top: screenCorners[i].dy - 24,
                width: 48,
                height: 48,
                child: Semantics(
                  label: _names[i],
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (d) => setState(() {
                      _dragging = i;
                      _finger = screenCorners[i];
                    }),
                    onPanUpdate: (d) => setState(() {
                      final moved =
                          _corners[i] +
                          Offset(
                            d.delta.dx / photo.width,
                            d.delta.dy / photo.height,
                          );
                      _corners = [..._corners]
                        ..[i] = Offset(
                          moved.dx.clamp(0.0, 1.0),
                          moved.dy.clamp(0.0, 1.0),
                        );
                      _finger = toScreen(_corners[i]);
                    }),
                    onPanEnd: (_) => setState(() {
                      _dragging = null;
                      _finger = null;
                    }),
                    child: const _Handle(),
                  ),
                ),
              ),
            if (_dragging != null && _finger != null)
              Positioned(
                left: _finger!.dx - magnifierSize / 2,
                top: _finger!.dy - magnifierSize / 2 - magnifierLift,
                child: const RawMagnifier(
                  size: Size(magnifierSize, magnifierSize),
                  magnificationScale: 2,
                  focalPointOffset: Offset(0, magnifierLift),
                  decoration: MagnifierDecoration(
                    shape: CircleBorder(
                      side: BorderSide(color: Colors.white, width: 2),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Handle extends StatelessWidget {
  const _Handle();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          color: Colors.lightBlueAccent.withValues(alpha: 0.35),
        ),
      ),
    );
  }
}

/// Dims everything outside the page outline and draws the outline.
class _OutlinePainter extends CustomPainter {
  _OutlinePainter(this.corners, this.photo);

  final List<Offset> corners;
  final Rect photo;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Path()..addPolygon(corners, true);
    // Photo minus page, drawn with the even-odd rule (no path boolean
    // operations, which some phone graphics engines don't draw).
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(photo)
      ..addPolygon(corners, true);
    canvas.drawPath(outside, Paint()..color = Colors.black54);
    canvas.drawPath(
      outline,
      Paint()
        ..color = Colors.lightBlueAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_OutlinePainter old) =>
      old.corners != corners || old.photo != photo;
}
