import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:crop_your_image/crop_your_image.dart';
import '../config/app_config.dart';
import '../models/project_model.dart';
import '../services/database_service.dart';
import '../services/overlay_service.dart';
import '../theme/ladybug_button.dart';
import '../theme/ladybug_colors.dart';
import '../theme/ladybug_icon.dart';
import '../theme/ladybug_snackbar.dart';
import '../theme/ladybug_typography.dart';

/// Available markup tools for editor annotations
enum MarkupTool { pen, arrow, rectangle, text, crop }

/// Base abstract class for vector markup items using normalized coordinates (0.0 to 1.0)
abstract class MarkupItem {}

/// Pen stroke containing a list of normalized points
class PenStroke extends MarkupItem {
  final List<Offset> points;
  final Color color;
  final double thickness;

  PenStroke(this.points, this.color, this.thickness);
}

/// Arrow shape with normalized start and end points
class ArrowShape extends MarkupItem {
  final Offset start;
  final Offset end;
  final Color color;
  final double thickness;

  ArrowShape(this.start, this.end, this.color, this.thickness);
}

/// Rectangle shape with normalized start and end points
class RectangleShape extends MarkupItem {
  final Offset start;
  final Offset end;
  final Color color;
  final double thickness;

  RectangleShape(this.start, this.end, this.color, this.thickness);
}

/// Text shape with normalized position
class TextShape extends MarkupItem {
  final Offset position;
  final String text;
  final Color color;
  final double fontSize;

  TextShape(this.position, this.text, this.color, this.fontSize);
}

/// Helper function to calculate rendered image rect inside container for BoxFit.contain
Rect calculateRenderedImageRect(Size containerSize, Size imageSize) {
  if (containerSize.width <= 0 ||
      containerSize.height <= 0 ||
      imageSize.width <= 0 ||
      imageSize.height <= 0) {
    return Rect.zero;
  }
  final double imageAspect = imageSize.width / imageSize.height;
  final double containerAspect = containerSize.width / containerSize.height;
  double renderedW;
  double renderedH;
  double offsetX;
  double offsetY;

  if (imageAspect > containerAspect) {
    renderedW = containerSize.width;
    renderedH = containerSize.width / imageAspect;
    offsetX = 0.0;
    offsetY = (containerSize.height - renderedH) / 2;
  } else {
    renderedH = containerSize.height;
    renderedW = containerSize.height * imageAspect;
    offsetX = (containerSize.width - renderedW) / 2;
    offsetY = 0.0;
  }
  return Rect.fromLTWH(offsetX, offsetY, renderedW, renderedH);
}

/// Payload for offloading JPEG encoding and disk writing to a background isolate
class _SaveAndEncodePayload {
  final Uint8List pngBytes;
  final String filePath;

  _SaveAndEncodePayload({
    required this.pngBytes,
    required this.filePath,
  });
}

/// Background isolate function to encode PNG bytes to 80% JPEG and write directly to disk
Future<bool> _saveAndEncodeIsolate(_SaveAndEncodePayload payload) async {
  final img.Image? decoded = img.decodeImage(payload.pngBytes);
  if (decoded == null) {
    throw Exception('Failed to decode flattened PNG image in isolate');
  }
  final Uint8List jpegBytes = Uint8List.fromList(img.encodeJpg(decoded, quality: 80));
  final File file = File(payload.filePath);
  await file.writeAsBytes(jpegBytes);
  return true;
}

/// Utility function to count valid word tokens in a string, ignoring punctuation-only tokens
int countWords(String text) {
  final String trimmed = text.trim();
  if (trimmed.isEmpty) return 0;
  final List<String> tokens = trimmed.split(RegExp(r'\s+'));
  final RegExp validWordPattern = RegExp(r'[\p{L}\p{N}]', unicode: true);
  return tokens.where((token) => validWordPattern.hasMatch(token)).length;
}

/// Validates and clamps a crop rectangle to ensure it is always strictly within the image boundary,
/// resetting invalid or empty rectangles (or Rects with NaN/Infinity) to a safe 90% centered crop rect.
Rect clampAndValidateCropRect(Rect? cropRect, Rect imageRect) {
  if (imageRect.width <= 0 || imageRect.height <= 0 || imageRect.left.isNaN || imageRect.top.isNaN) {
    return Rect.zero;
  }

  final double insetX = imageRect.width * 0.05;
  final double insetY = imageRect.height * 0.05;
  final Rect defaultRect = Rect.fromLTRB(
    imageRect.left + insetX,
    imageRect.top + insetY,
    imageRect.right - insetX,
    imageRect.bottom - insetY,
  );

  if (cropRect == null ||
      cropRect.width <= 0 ||
      cropRect.height <= 0 ||
      cropRect.left.isNaN ||
      cropRect.top.isNaN ||
      cropRect.right.isNaN ||
      cropRect.bottom.isNaN ||
      cropRect.left.isInfinite ||
      cropRect.top.isInfinite) {
    return defaultRect;
  }

  final double clampedLeft = cropRect.left.clamp(imageRect.left, imageRect.right - 10.0);
  final double clampedTop = cropRect.top.clamp(imageRect.top, imageRect.bottom - 10.0);
  final double clampedRight = cropRect.right.clamp(clampedLeft + 10.0, imageRect.right);
  final double clampedBottom = cropRect.bottom.clamp(clampedTop + 10.0, imageRect.bottom);

  final Rect clamped = Rect.fromLTRB(clampedLeft, clampedTop, clampedRight, clampedBottom);
  if (clamped.width <= 0 || clamped.height <= 0) {
    return defaultRect;
  }

  return clamped;
}

/// Screen for cropping, annotating (vector markup), and saving bug reports in Ladybug Theme
class EditorScreen extends StatefulWidget {
  final String imagePath;
  final ProjectModel project;

  const EditorScreen({
    super.key,
    required this.imagePath,
    required this.project,
  });

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final DatabaseService _dbService = DatabaseService();
  final TextEditingController _descriptionController = TextEditingController();
  final CropController _cropController = CropController();

  File? _currentImageFile;
  Uint8List? _rawImageBytes;
  ui.Image? _decodedUiImage;
  bool _isImageLoaded = false;
  int _sequenceNumber = 1;

  MarkupTool _selectedTool = MarkupTool.pen;
  Color _selectedColor = LadybugColors.btnGradientMid1; // Default Ladybug Red
  double _thickness = 4.0; // 2.0 to 12.0 px

  final List<MarkupItem> _markupItems = [];
  Offset? _currentStartPointNorm;
  Offset? _currentEndPointNorm;
  List<Offset> _currentPenPointsNorm = [];

  bool _isCroppingMode = false;
  CropStatus _cropStatus = CropStatus.nothing;
  bool _isSaving = false;
  int _wordCount = 0;

  final List<Color> _colors = const [
    LadybugColors.btnGradientMid1, // Red
    Color(0xFFFBC02D), // Yellow
    Color(0xFF3D6B35), // Green
    Color(0xFF2196F3), // Blue
    Colors.white,
    Colors.black,
  ];

  @override
  void initState() {
    super.initState();
    _currentImageFile = File(widget.imagePath);
    _loadUiImage();
    _loadSequenceNumber();

    _descriptionController.addListener(() {
      final int words = countWords(_descriptionController.text);
      setState(() {
        _wordCount = words;
      });
    });
  }

  Future<void> _loadSequenceNumber() async {
    try {
      final int nextSeq = await _dbService.getNextSequenceNumber(widget.project.id);
      if (!mounted) return;
      setState(() {
        _sequenceNumber = nextSeq;
      });
    } catch (e) {
      debugPrint('[BugsDayCapture] Error loading sequence number: $e');
    }
  }

  Future<void> _loadUiImage() async {
    try {
      final Stopwatch loadStopwatch = Stopwatch()..start();
      if (_currentImageFile == null || !await _currentImageFile!.exists()) return;
      if (!mounted) return;
      final MediaQueryData mediaQuery = MediaQuery.of(context);
      final Uint8List bytes = await _currentImageFile!.readAsBytes();

      // Instantiate codec on main isolate (delegates asynchronously to C++ engine decoder)
      // Downscale preview ONLY for display rendering to save GPU/RAM memory without freezing UI
      final double devicePixelRatio = mediaQuery.devicePixelRatio;
      final int targetPreviewWidth = (mediaQuery.size.width * devicePixelRatio).clamp(360.0, 1080.0).round();
      final ui.Codec codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: targetPreviewWidth,
      );
      final ui.FrameInfo frame = await codec.getNextFrame();

      loadStopwatch.stop();
      debugPrint('[PERF] Main isolate image decode took ${loadStopwatch.elapsedMilliseconds} ms (targetWidth: $targetPreviewWidth)');

      if (!mounted) return;
      setState(() {
        _rawImageBytes = bytes;
        _decodedUiImage = frame.image;
        _isImageLoaded = true;
      });
      debugPrint('[BugsDayCapture] Image loaded & decoded cleanly: ${bytes.length} bytes');
    } catch (e, stack) {
      debugPrint('[BugsDayCapture] Error loading UI image: $e\n$stack');
    }
  }

  void _onCropImage(Uint8List croppedBytes) async {
    debugPrint('[BugsDayCapture] _onCropImage callback received: ${croppedBytes.length} bytes');
    if (croppedBytes.isEmpty) {
      if (!mounted) return;
      LadybugSnackBar.show(
        context,
        message: 'Crop area is not valid. Please adjust crop box and try again.',
        type: SnackBarType.error,
      );
      return;
    }

    try {
      final Directory tempDir = await getTemporaryDirectory();
      final File croppedFile = File('${tempDir.path}/cropped_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await croppedFile.writeAsBytes(croppedBytes);

      final ui.Codec codec = await ui.instantiateImageCodec(croppedBytes);
      final ui.FrameInfo frame = await codec.getNextFrame();

      if (!mounted) return;
      setState(() {
        _currentImageFile = croppedFile;
        _rawImageBytes = croppedBytes;
        _decodedUiImage = frame.image;
        _isImageLoaded = true;
        _isCroppingMode = false;
        _markupItems.clear(); // Reset markup items to new cropped base resolution
      });
      debugPrint('[BugsDayCapture] Crop updated successfully! File: ${croppedFile.path}');
    } catch (e, stack) {
      debugPrint('[BugsDayCapture] Exception in _onCropImage: $e\n$stack');
      if (!mounted) return;
      LadybugSnackBar.show(
        context,
        message: 'Could not crop image. Please try again.',
        type: SnackBarType.error,
      );
    }
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }

  Offset? _toNormalizedOffset(Offset localPos, Rect renderedRect) {
    if (renderedRect.width <= 0 || renderedRect.height <= 0) return null;
    final double clampedX = localPos.dx.clamp(renderedRect.left, renderedRect.right);
    final double clampedY = localPos.dy.clamp(renderedRect.top, renderedRect.bottom);
    final double nx = (clampedX - renderedRect.left) / renderedRect.width;
    final double ny = (clampedY - renderedRect.top) / renderedRect.height;
    return Offset(nx.clamp(0.0, 1.0), ny.clamp(0.0, 1.0));
  }

  void _onPanStart(DragDownDetails details, Rect renderedRect) {
    if (_isCroppingMode || _decodedUiImage == null) return;
    final Offset? normPos = _toNormalizedOffset(details.localPosition, renderedRect);
    if (normPos == null) return;

    setState(() {
      _currentStartPointNorm = normPos;
      _currentEndPointNorm = normPos;
      if (_selectedTool == MarkupTool.pen) {
        _currentPenPointsNorm = [normPos];
      }
    });
  }

  void _onPanUpdate(DragUpdateDetails details, Rect renderedRect) {
    if (_isCroppingMode || _decodedUiImage == null) return;
    final Offset? normPos = _toNormalizedOffset(details.localPosition, renderedRect);
    if (normPos == null) return;

    setState(() {
      _currentEndPointNorm = normPos;
      if (_selectedTool == MarkupTool.pen) {
        _currentPenPointsNorm.add(normPos);
      }
    });
  }

  void _onPanEnd(DragEndDetails details, Rect renderedRect) {
    if (_isCroppingMode || _decodedUiImage == null) return;

    setState(() {
      if (_selectedTool == MarkupTool.pen && _currentPenPointsNorm.isNotEmpty) {
        _markupItems.add(PenStroke(
          List.from(_currentPenPointsNorm),
          _selectedColor,
          _thickness,
        ));
        _currentPenPointsNorm = [];
      } else if (_selectedTool == MarkupTool.arrow &&
          _currentStartPointNorm != null &&
          _currentEndPointNorm != null) {
        _markupItems.add(ArrowShape(
          _currentStartPointNorm!,
          _currentEndPointNorm!,
          _selectedColor,
          _thickness,
        ));
      } else if (_selectedTool == MarkupTool.rectangle &&
          _currentStartPointNorm != null &&
          _currentEndPointNorm != null) {
        _markupItems.add(RectangleShape(
          _currentStartPointNorm!,
          _currentEndPointNorm!,
          _selectedColor,
          _thickness,
        ));
      }

      _currentStartPointNorm = null;
      _currentEndPointNorm = null;
    });
  }

  void _addTextPrompt(Offset positionNorm) {
    final TextEditingController textController = TextEditingController();
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: LadybugColors.cardBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: LadybugColors.cardBorder),
        ),
        title: Text('Add Text Annotation', style: LadybugTypography.bodyBold.copyWith(fontSize: 18)),
        content: TextField(
          controller: textController,
          autofocus: true,
          style: const TextStyle(color: Colors.white, fontSize: 14),
          decoration: const InputDecoration(hintText: 'Enter text here...'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel', style: TextStyle(color: LadybugColors.textCaption)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: LadybugColors.btnGradientMid1,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () {
              final String text = textController.text.trim();
              if (text.isNotEmpty) {
                setState(() {
                  _markupItems.add(TextShape(
                    positionNorm,
                    text,
                    _selectedColor,
                    _thickness * 3.5 + 10,
                  ));
                });
              }
              Navigator.pop(dialogContext);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

  void _undo() {
    if (_markupItems.isNotEmpty) {
      setState(() {
        _markupItems.removeLast();
      });
    }
  }

  void _clearAll() {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: LadybugColors.cardBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: LadybugColors.cardBorder),
        ),
        title: Text('Clear All Markup?', style: LadybugTypography.bodyBold.copyWith(fontSize: 18)),
        content: Text('This will remove all annotations on the image.', style: LadybugTypography.caption.copyWith(fontSize: 14)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel', style: TextStyle(color: LadybugColors.textCaption)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: LadybugColors.textError,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () {
              setState(() {
                _markupItems.clear();
              });
              Navigator.pop(dialogContext);
            },
            child: const Text('Clear All'),
          ),
        ],
      ),
    );
  }

  Future<void> _saveBug() async {
    final Stopwatch saveStopwatch = Stopwatch()..start();
    final String desc = _descriptionController.text.trim();
    if (desc.isEmpty) {
      LadybugSnackBar.show(
        context,
        message: 'Please describe the issue before saving.',
        type: SnackBarType.info,
      );
      return;
    }

    if (_wordCount > AppConfig.maxDescriptionWords) {
      LadybugSnackBar.show(
        context,
        message: 'Description cannot exceed 1000 words.',
        type: SnackBarType.error,
      );
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      final ui.Image? baseImg = _decodedUiImage;
      if (baseImg == null) return;

      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final Canvas canvas = Canvas(recorder);
      final Size nativeSize = Size(baseImg.width.toDouble(), baseImg.height.toDouble());
      final Rect fullNativeRect = Rect.fromLTWH(0, 0, nativeSize.width, nativeSize.height);

      // 1. Draw base image at full original resolution
      canvas.drawImage(baseImg, Offset.zero, Paint());

      // 2. Draw Vector Markup converted from normalized coordinates to native image pixels
      final VectorMarkupPainter painter = VectorMarkupPainter(
        markupItems: _markupItems,
        currentPenPointsNorm: [],
        currentStartPointNorm: null,
        currentEndPointNorm: null,
        selectedTool: _selectedTool,
        selectedColor: _selectedColor,
        thickness: _thickness,
        renderedRect: fullNativeRect,
        isNativeResolution: true,
      );
      painter.paint(canvas, nativeSize);

      final ui.Picture picture = recorder.endRecording();
      final ui.Image finalImage = await picture.toImage(baseImg.width, baseImg.height);
      final ByteData? byteData = await finalImage.toByteData(format: ui.ImageByteFormat.png);
      final Uint8List pngBytes = byteData!.buffer.asUint8List();

      // 3. Offload JPEG 80% encoding and disk writing to background isolate
      final Directory appDocDir = await getApplicationDocumentsDirectory();
      final Directory bugsDir = Directory('${appDocDir.path}/bugs')..createSync(recursive: true);
      final String savedImagePath = '${bugsDir.path}/bug_${DateTime.now().millisecondsSinceEpoch}.jpg';

      await compute(
        _saveAndEncodeIsolate,
        _SaveAndEncodePayload(pngBytes: pngBytes, filePath: savedImagePath),
      );

      // Save bug record in SQLite
      await _dbService.saveBug(widget.project, {
        'description': desc,
        'localImagePath': savedImagePath,
      });

      // Update badge count in floating overlay
      await NativeOverlayService.updateBadgeCount(widget.project.bugCount + 1);

      saveStopwatch.stop();
      debugPrint('[PERF] Save tap to pop took ${saveStopwatch.elapsedMilliseconds} ms');
      debugPrint('[BugsDayCapture] Bug #${_sequenceNumber.toString().padLeft(2, '0')} saved successfully.');

      if (!mounted) return;
      LadybugSnackBar.show(
        context,
        message: 'Bug #${_sequenceNumber.toString().padLeft(2, '0')} saved to project!',
        type: SnackBarType.success,
        duration: const Duration(seconds: 2),
      );

      Navigator.pop(context, true);
    } catch (e, stack) {
      debugPrint('[BugsDayCapture] Failed to save bug: $e\n$stack');
      if (!mounted) return;
      LadybugSnackBar.show(
        context,
        message: 'Could not save bug report. Please try again.',
        type: SnackBarType.error,
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  void _discard() {
    if (_markupItems.isNotEmpty || _descriptionController.text.trim().isNotEmpty) {
      showDialog(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: LadybugColors.cardBackground,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: LadybugColors.cardBorder),
          ),
          title: Text('Discard Bug Note?', style: LadybugTypography.bodyBold.copyWith(fontSize: 18)),
          content: Text('Are you sure you want to discard your changes?', style: LadybugTypography.caption.copyWith(fontSize: 14)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Keep Editing', style: TextStyle(color: LadybugColors.textCaption)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: LadybugColors.textError,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () {
                debugPrint('[BugsDayCapture] User confirmed Discard bug note.');
                Navigator.pop(dialogContext); // Close dialog
                Navigator.pop(context, false); // Pop editor returning false
              },
              child: const Text('Discard'),
            ),
          ],
        ),
      );
    } else {
      debugPrint('[BugsDayCapture] User clicked Discard (no edits). Closing editor.');
      Navigator.pop(context, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isCounterRed = _wordCount > AppConfig.maxDescriptionWords;
    final double keyboardHeight = MediaQuery.of(context).viewInsets.bottom;
    final bool isKeyboardOpen = keyboardHeight > 0;
    final double availableHeight = MediaQuery.of(context).size.height;
    final double imagePreviewHeight = isKeyboardOpen
        ? 150.0
        : (availableHeight * 0.38).clamp(200.0, 340.0);

    final Size imageSize = _decodedUiImage != null
        ? Size(_decodedUiImage!.width.toDouble(), _decodedUiImage!.height.toDouble())
        : const Size(1, 1);

    return Scaffold(
      backgroundColor: LadybugColors.bgGradientStart,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: LadybugColors.bgGradientStart,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Row(
          children: [
            const LadybugIconWidget(size: 26.0, showGlow: false),
            const SizedBox(width: 8),
            Text(
              'Capture Bug #${_sequenceNumber.toString().padLeft(2, '0')}',
              style: LadybugTypography.titleMedium.copyWith(fontSize: 18),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.close, color: Colors.white),
            onPressed: _discard,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Responsive Image Preview Area
            Container(
              height: imagePreviewHeight,
              width: double.infinity,
              color: const Color(0xFF121216),
              child: !_isImageLoaded || _rawImageBytes == null || _decodedUiImage == null
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: LadybugColors.btnGradientMid1,
                      ),
                    )
                  : _isCroppingMode
                      ? Crop(
                          image: _rawImageBytes!,
                          controller: _cropController,
                          onCropped: _onCropImage,
                          interactive: false,
                          maskColor: Colors.black.withValues(alpha: 0.7),
                          baseColor: const Color(0xFF121216),
                          onStatusChanged: (status) {
                            debugPrint('[BugsDayCapture] CropStatus changed: $status');
                            if (mounted) {
                              setState(() {
                                _cropStatus = status;
                              });
                            }
                          },
                          initialRectBuilder: (viewportRect, imageRect) {
                            debugPrint('[BugsDayCapture] Crop initialRectBuilder viewport: ${viewportRect.width}x${viewportRect.height}, imageRect: ${imageRect.width}x${imageRect.height}');
                            final Rect initialRect = clampAndValidateCropRect(null, imageRect);
                            debugPrint('[BugsDayCapture] Calculated 90% Crop Rect: $initialRect');
                            return initialRect;
                          },
                        )
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            final Size containerSize = Size(constraints.maxWidth, constraints.maxHeight);
                            final Rect renderedRect = calculateRenderedImageRect(containerSize, imageSize);

                            return GestureDetector(
                              onPanDown: (d) => _onPanStart(d, renderedRect),
                              onPanUpdate: (d) => _onPanUpdate(d, renderedRect),
                              onPanEnd: (d) => _onPanEnd(d, renderedRect),
                              onTapUp: (details) {
                                if (_selectedTool == MarkupTool.text) {
                                  final Offset? normPos = _toNormalizedOffset(details.localPosition, renderedRect);
                                  if (normPos != null) {
                                    _addTextPrompt(normPos);
                                  }
                                }
                              },
                              child: Stack(
                                children: [
                                  if (_currentImageFile != null)
                                    Positioned.fill(
                                      child: Image.file(
                                        _currentImageFile!,
                                        fit: BoxFit.contain,
                                      ),
                                    ),
                                  Positioned.fill(
                                    child: CustomPaint(
                                      painter: VectorMarkupPainter(
                                        markupItems: _markupItems,
                                        currentPenPointsNorm: _currentPenPointsNorm,
                                        currentStartPointNorm: _currentStartPointNorm,
                                        currentEndPointNorm: _currentEndPointNorm,
                                        selectedTool: _selectedTool,
                                        selectedColor: _selectedColor,
                                        thickness: _thickness,
                                        renderedRect: renderedRect,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),

            // Markup Toolbar & Controls
            if (_isCroppingMode)
              Container(
                color: LadybugColors.cardBackground,
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Flexible(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          setState(() {
                            _isCroppingMode = false;
                          });
                        },
                        icon: const Icon(Icons.cancel, size: 18),
                        label: const Text('Cancel', style: TextStyle(fontSize: 12)),
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.grey.shade800),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          debugPrint('[BugsDayCapture] Apply Crop clicked. Current CropStatus: $_cropStatus');
                          try {
                            _cropController.crop();
                          } catch (e, stack) {
                            debugPrint('[BugsDayCapture] InvalidRectError in _cropController.crop(): $e\n$stack');
                            if (mounted) {
                              LadybugSnackBar.show(
                                context,
                                message: 'Crop area is not valid. Please adjust crop box and try again.',
                                type: SnackBarType.error,
                              );
                            }
                          }
                        },
                        icon: const Icon(Icons.check, size: 18),
                        label: const Text('Apply Crop', style: TextStyle(fontSize: 12)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: LadybugColors.btnGradientMid1,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else if (!isKeyboardOpen) ...[
              // Markup Toolbar
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  color: LadybugColors.cardBackground,
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: LadybugColors.cardBorder),
                  boxShadow: const [
                    BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2)),
                  ],
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildToolIconButton(Icons.edit, MarkupTool.pen, 'Pen'),
                      _buildToolIconButton(Icons.trending_flat, MarkupTool.arrow, 'Arrow'),
                      _buildToolIconButton(Icons.crop_square, MarkupTool.rectangle, 'Rectangle'),
                      _buildToolIconButton(Icons.text_fields, MarkupTool.text, 'Text'),
                      IconButton(
                        tooltip: 'Crop',
                        icon: const Icon(Icons.crop, color: Colors.white),
                        onPressed: !_isImageLoaded
                            ? null
                            : () {
                                final Stopwatch cropStopwatch = Stopwatch()..start();
                                debugPrint('[BugsDayCapture] Entering Crop Mode with raw bytes: ${_rawImageBytes?.length}');
                                setState(() {
                                  _isCroppingMode = true;
                                });
                                cropStopwatch.stop();
                                debugPrint('[PERF] Crop enter took ${cropStopwatch.elapsedMilliseconds} ms');
                              },
                      ),
                      IconButton(
                        tooltip: 'Undo',
                        icon: const Icon(Icons.undo, color: Colors.white),
                        onPressed: _undo,
                      ),
                      IconButton(
                        tooltip: 'Clear All',
                        icon: const Icon(Icons.delete_outline, color: LadybugColors.textError),
                        onPressed: _clearAll,
                      ),
                    ],
                  ),
                ),
              ),

              // Color Selection Row
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 2),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: _colors.map((color) {
                      final bool isSelected = _selectedColor == color;
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedColor = color;
                          });
                        },
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isSelected ? Colors.white : Colors.grey.shade700,
                              width: isSelected ? 3 : 1.5,
                            ),
                          ),
                          child: isSelected
                              ? Icon(
                                  Icons.check,
                                  size: 16,
                                  color: color == Colors.white ? Colors.black : Colors.white,
                                )
                              : null,
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),

              // Thickness Slider Row
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 2),
                child: Row(
                  children: [
                    Text(
                      'Thickness',
                      style: LadybugTypography.caption.copyWith(fontWeight: FontWeight.bold),
                    ),
                    Expanded(
                      child: Slider(
                        value: _thickness,
                        min: 2.0,
                        max: 12.0,
                        divisions: 10,
                        activeColor: LadybugColors.btnGradientMid1,
                        inactiveColor: Colors.grey.shade800,
                        onChanged: (val) {
                          setState(() {
                            _thickness = val;
                          });
                        },
                      ),
                    ),
                    Text(
                      '${_thickness.toInt()} px',
                      style: LadybugTypography.caption,
                    ),
                  ],
                ),
              ),
            ],

            // Description Box & Save Action Area
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Describe the Issue (Hinglish / English)',
                      style: LadybugTypography.bodyBold.copyWith(color: LadybugColors.textWarmCream),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _descriptionController,
                      maxLines: 4,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      decoration: const InputDecoration(
                        hintText: 'Describe bugs in your words...',
                      ),
                    ),
                    const SizedBox(height: 6),

                    // Word Counter
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        '$_wordCount / ${AppConfig.maxDescriptionWords} words',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: isCounterRed ? LadybugColors.textError : LadybugColors.textCaption,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Save Button
                    LadybugButton(
                      text: 'Save to Project: ${widget.project.name}',
                      isLoading: _isSaving,
                      onPressed: _isSaving ? null : _saveBug,
                    ),
                    const SizedBox(height: 12),

                    // Discard Link
                    Center(
                      child: GestureDetector(
                        onTap: _discard,
                        child: Text(
                          'Cancel / Discard',
                          style: LadybugTypography.caption.copyWith(
                            color: LadybugColors.textCaption,
                            decoration: TextDecoration.underline,
                            decorationColor: LadybugColors.textCaption,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolIconButton(IconData icon, MarkupTool tool, String label) {
    final bool isSelected = _selectedTool == tool;
    return IconButton(
      tooltip: label,
      icon: Icon(
        icon,
        color: isSelected ? LadybugColors.textError : Colors.white,
      ),
      onPressed: () {
        setState(() {
          _selectedTool = tool;
        });
      },
    );
  }
}

/// Custom Painter for Rendering Vector Markup Shapes over Image using Normalized Coordinates
class VectorMarkupPainter extends CustomPainter {
  final List<MarkupItem> markupItems;
  final List<Offset> currentPenPointsNorm;
  final Offset? currentStartPointNorm;
  final Offset? currentEndPointNorm;
  final MarkupTool selectedTool;
  final Color selectedColor;
  final double thickness;
  final Rect renderedRect;
  final bool isNativeResolution;

  VectorMarkupPainter({
    required this.markupItems,
    required this.currentPenPointsNorm,
    required this.currentStartPointNorm,
    required this.currentEndPointNorm,
    required this.selectedTool,
    required this.selectedColor,
    required this.thickness,
    required this.renderedRect,
    this.isNativeResolution = false,
  });

  /// Converts normalized point (0.0 to 1.0) to screen or native pixel offset
  Offset _toPoint(Offset norm) {
    if (isNativeResolution) {
      return Offset(norm.dx * renderedRect.width, norm.dy * renderedRect.height);
    }
    return Offset(
      renderedRect.left + (norm.dx * renderedRect.width),
      renderedRect.top + (norm.dy * renderedRect.height),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (renderedRect.width <= 0 || renderedRect.height <= 0) return;

    final double scaleFactor = isNativeResolution ? (renderedRect.width / 360.0).clamp(1.0, 10.0) : 1.0;

    for (final MarkupItem item in markupItems) {
      _drawItem(canvas, item, scaleFactor);
    }

    // Draw active stroke currently being drawn
    if (selectedTool == MarkupTool.pen && currentPenPointsNorm.length > 1) {
      _drawItem(canvas, PenStroke(currentPenPointsNorm, selectedColor, thickness), scaleFactor);
    } else if (selectedTool == MarkupTool.arrow &&
        currentStartPointNorm != null &&
        currentEndPointNorm != null) {
      _drawItem(
        canvas,
        ArrowShape(currentStartPointNorm!, currentEndPointNorm!, selectedColor, thickness),
        scaleFactor,
      );
    } else if (selectedTool == MarkupTool.rectangle &&
        currentStartPointNorm != null &&
        currentEndPointNorm != null) {
      _drawItem(
        canvas,
        RectangleShape(currentStartPointNorm!, currentEndPointNorm!, selectedColor, thickness),
        scaleFactor,
      );
    }
  }

  void _drawItem(Canvas canvas, MarkupItem item, double scaleFactor) {
    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (item is PenStroke) {
      paint.color = item.color;
      paint.strokeWidth = item.thickness * scaleFactor;
      final List<Offset> screenPoints = item.points.map(_toPoint).toList();
      for (int i = 0; i < screenPoints.length - 1; i++) {
        canvas.drawLine(screenPoints[i], screenPoints[i + 1], paint);
      }
    } else if (item is ArrowShape) {
      paint.color = item.color;
      paint.strokeWidth = item.thickness * scaleFactor;
      final Offset start = _toPoint(item.start);
      final Offset end = _toPoint(item.end);
      canvas.drawLine(start, end, paint);
      _drawArrowhead(canvas, start, end, paint);
    } else if (item is RectangleShape) {
      paint.color = item.color;
      paint.strokeWidth = item.thickness * scaleFactor;
      final Offset start = _toPoint(item.start);
      final Offset end = _toPoint(item.end);
      final Rect rect = Rect.fromPoints(start, end);
      canvas.drawRect(rect, paint);
    } else if (item is TextShape) {
      final Offset pos = _toPoint(item.position);
      final TextPainter textPainter = TextPainter(
        text: TextSpan(
          text: item.text,
          style: TextStyle(
            color: item.color,
            fontSize: item.fontSize * scaleFactor,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      textPainter.paint(canvas, pos);
    }
  }

  void _drawArrowhead(Canvas canvas, Offset start, Offset end, Paint paint) {
    final double arrowSize = paint.strokeWidth * 3.5 + 6.0;
    final double angle = math.atan2(end.dy - start.dy, end.dx - start.dx);
    final Offset p1 = end - Offset(arrowSize * math.cos(angle - math.pi / 6), arrowSize * math.sin(angle - math.pi / 6));
    final Offset p2 = end - Offset(arrowSize * math.cos(angle + math.pi / 6), arrowSize * math.sin(angle + math.pi / 6));

    final Path path = Path()
      ..moveTo(end.dx, end.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..close();

    final Paint fillPaint = Paint()
      ..color = paint.color
      ..style = PaintingStyle.fill;

    canvas.drawPath(path, fillPaint);
  }

  @override
  bool shouldRepaint(covariant VectorMarkupPainter oldDelegate) {
    return oldDelegate.markupItems != markupItems ||
        oldDelegate.currentPenPointsNorm != currentPenPointsNorm ||
        oldDelegate.currentStartPointNorm != currentStartPointNorm ||
        oldDelegate.currentEndPointNorm != currentEndPointNorm ||
        oldDelegate.renderedRect != renderedRect ||
        oldDelegate.selectedColor != selectedColor ||
        oldDelegate.thickness != thickness;
  }
}
