import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

/// Full-screen camera barcode scanner tailored to FreshTrack's Fresh &
/// Sustainable design language.
///
/// Automatically detects standard grocery barcodes (EAN-13, EAN-8, UPC-A, UPC-E)
/// and returns the scanned code as a non-empty [String] via [Navigator.pop].
class BarcodeScannerScreen extends StatefulWidget {
  final MobileScannerController? controller;
  final Widget Function(
    BuildContext context,
    MobileScannerController? controller,
    void Function(BarcodeCapture capture)? onDetect,
  )?
  customScannerBuilder;
  final MobileScannerException? initialError;
  final void Function(String barcode)? onBarcodeDetected;

  const BarcodeScannerScreen({
    super.key,
    this.controller,
    this.customScannerBuilder,
    this.initialError,
    this.onBarcodeDetected,
  });

  /// Validates that a raw barcode string is non-empty and contains valid
  /// numeric barcode digits (6 to 18 digits for UPC/EAN standard barcodes).
  static bool isValidBarcode(String? raw) {
    if (raw == null) return false;
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return false;
    return RegExp(r'^\d{6,18}$').hasMatch(cleaned);
  }

  /// Displays the manual barcode entry modal sheet and returns the trimmed
  /// barcode string, or `null` if cancelled.
  static Future<String?> showManualBarcodeDialog(BuildContext context) async {
    final textController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return Padding(
          padding: EdgeInsets.only(
            left: AppSpacing.lg,
            right: AppSpacing.lg,
            top: AppSpacing.lg,
            bottom:
                MediaQuery.of(sheetContext).viewInsets.bottom + AppSpacing.xl,
          ),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Enter Barcode Manually',
                      key: const Key('manual_barcode_title'),
                      style: AppTypography.titleLarge,
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(sheetContext).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Type the numbers beneath the product barcode (e.g. 8 to 13 digits).',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('manual_barcode_input'),
                  controller: textController,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Barcode digits',
                    hintText: 'e.g. 737628064502',
                    prefixIcon: Icon(Icons.qr_code_scanner),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter a barcode';
                    }
                    final trimmed = value.trim();
                    if (!isValidBarcode(trimmed)) {
                      return 'Please enter 6 to 18 digits';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: ElevatedButton(
                        key: const Key('manual_barcode_submit'),
                        onPressed: () {
                          if (formKey.currentState?.validate() ?? false) {
                            Navigator.of(sheetContext)
                                .pop(textController.text.trim());
                          }
                        },
                        child: const Text('Submit'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  State<BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen> {
  late final MobileScannerController? _controller;
  late final bool _ownsController;
  bool _isProcessingBarcode = false;
  MobileScannerException? _activeError;

  @override
  void initState() {
    super.initState();
    _activeError = widget.initialError;

    if (widget.controller != null) {
      _controller = widget.controller;
      _ownsController = false;
    } else if (widget.customScannerBuilder != null) {
      // Mock scanner environment for testing
      _controller = null;
      _ownsController = false;
    } else {
      _controller = MobileScannerController(
        formats: const [
          BarcodeFormat.ean13,
          BarcodeFormat.ean8,
          BarcodeFormat.upcA,
          BarcodeFormat.upcE,
        ],
        detectionSpeed: DetectionSpeed.noDuplicates,
      );
      _ownsController = true;
    }
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller?.dispose();
    }
    super.dispose();
  }

  void _handleBarcodeCapture(BarcodeCapture capture) {
    if (_isProcessingBarcode || !mounted) return;

    for (final barcode in capture.barcodes) {
      final rawValue = barcode.rawValue?.trim();
      if (rawValue != null &&
          rawValue.isNotEmpty &&
          BarcodeScannerScreen.isValidBarcode(rawValue)) {
        _isProcessingBarcode = true;
        _controller?.stop();

        if (widget.onBarcodeDetected != null) {
          widget.onBarcodeDetected!(rawValue);
        } else {
          Navigator.of(context).pop(rawValue);
        }
        return;
      }
    }
  }

  Future<void> _handleManualEntry() async {
    final barcode = await BarcodeScannerScreen.showManualBarcodeDialog(context);
    if (!mounted) return;
    if (barcode != null && barcode.isNotEmpty) {
      _isProcessingBarcode = true;
      _controller?.stop();

      if (widget.onBarcodeDetected != null) {
        widget.onBarcodeDetected!(barcode);
      } else {
        Navigator.of(context).pop(barcode);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_activeError != null) {
      if (_activeError!.errorCode == MobileScannerErrorCode.permissionDenied) {
        return _buildPermissionDeniedView(context);
      }
      return _buildCameraErrorView(context, _activeError!.errorCode.message);
    }

    final controller = _controller;

    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final windowWidth = (constraints.maxWidth * 0.78).clamp(240.0, 340.0);
          final windowHeight = (windowWidth * 0.65).clamp(160.0, 240.0);
          final left = (constraints.maxWidth - windowWidth) / 2;
          final top = (constraints.maxHeight - windowHeight) / 2 - 30;
          final scanWindow = Rect.fromLTWH(
            left,
            top,
            windowWidth,
            windowHeight,
          );

          return Stack(
            fit: StackFit.expand,
            children: [
              // 1. Camera Feed / Mock Scanner
              if (widget.customScannerBuilder != null)
                widget.customScannerBuilder!(
                  context,
                  _controller,
                  _handleBarcodeCapture,
                )
              else if (_controller != null)
                MobileScanner(
                  controller: _controller,
                  fit: BoxFit.cover,
                  onDetect: _handleBarcodeCapture,
                  placeholderBuilder: (ctx) => _buildLoadingView(ctx),
                  errorBuilder: (ctx, error) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) {
                        setState(() {
                          _activeError = error;
                        });
                      }
                    });
                    return const SizedBox.shrink();
                  },
                )
              else
                _buildLoadingView(context),

              // 2. High-Tech Reticle & Dimmed Cutout
              Positioned.fill(
                child: CustomPaint(
                  painter: _ScannerOverlayPainter(scanWindow: scanWindow),
                ),
              ),

              // 3. Instruction Text Below Reticle
              Positioned(
                top: scanWindow.bottom + 20,
                left: AppSpacing.lg,
                right: AppSpacing.lg,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.sm,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.15),
                          width: 1,
                        ),
                      ),
                      child: const Text(
                        'Position the barcode inside the frame',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Supports EAN-13, EAN-8, UPC-A, UPC-E',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),

              // 4. Top App Bar (Back, Title, Flash, Camera Flip)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: Colors.black.withValues(alpha: 0.5),
                          radius: 20,
                          child: IconButton(
                            key: const Key('scanner_back_button'),
                            icon: const Icon(
                              Icons.arrow_back,
                              color: Colors.white,
                              size: 20,
                            ),
                            tooltip: 'Cancel',
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ),
                        const Expanded(
                          child: Text(
                            'Scan Barcode',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (controller != null) ...[
                          CircleAvatar(
                            backgroundColor: Colors.black.withValues(
                              alpha: 0.5,
                            ),
                            radius: 20,
                            child: ValueListenableBuilder<MobileScannerState>(
                              valueListenable: controller,
                              builder: (context, state, child) {
                                final isTorchOn =
                                    state.torchState == TorchState.on;
                                return IconButton(
                                  key: const Key('scanner_torch_button'),
                                  icon: Icon(
                                    isTorchOn
                                        ? Icons.flash_on
                                        : Icons.flash_off,
                                    color: isTorchOn
                                        ? Colors.amber
                                        : Colors.white,
                                    size: 20,
                                  ),
                                  tooltip: 'Toggle Flash',
                                  onPressed: () => controller.toggleTorch(),
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          CircleAvatar(
                            backgroundColor: Colors.black.withValues(
                              alpha: 0.5,
                            ),
                            radius: 20,
                            child: IconButton(
                              key: const Key('scanner_switch_camera_button'),
                              icon: const Icon(
                                Icons.flip_camera_ios_outlined,
                                color: Colors.white,
                                size: 20,
                              ),
                              tooltip: 'Switch Camera',
                              onPressed: () => controller.switchCamera(),
                            ),
                          ),
                        ] else ...[
                          const SizedBox(width: 48),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

              // 5. Manual Barcode Entry Fallback Button
              Positioned(
                bottom: AppSpacing.xl,
                left: AppSpacing.lg,
                right: AppSpacing.lg,
                child: SafeArea(
                  child: OutlinedButton.icon(
                    key: const Key('scanner_manual_entry_button'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.black.withValues(alpha: 0.55),
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.35),
                      ),
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.md,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.keyboard_outlined),
                    label: const Text(
                      'Enter Barcode Manually',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: _handleManualEntry,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildLoadingView(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(AppColors.secondary),
            ),
            const SizedBox(height: AppSpacing.md),
            const Text(
              'Starting camera...',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 14,
                letterSpacing: 0.2,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPermissionDeniedView(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Scan Barcode'),
        leading: IconButton(
          key: const Key('permission_denied_back_button'),
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: AppColors.secondary.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.camera_alt_outlined,
                    size: 40,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Camera Access Required',
                  style: AppTypography.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'FreshTrack needs camera permission to scan grocery product barcodes. You can grant access in device settings or enter the barcode manually.',
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.xl),
                ElevatedButton.icon(
                  key: const Key('permission_denied_manual_button'),
                  icon: const Icon(Icons.keyboard_outlined),
                  label: const Text('Enter Barcode Manually'),
                  onPressed: _handleManualEntry,
                ),
                const SizedBox(height: AppSpacing.sm),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCameraErrorView(BuildContext context, [String? errorMessage]) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Scan Barcode'),
        leading: IconButton(
          key: const Key('camera_error_back_button'),
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.videocam_off_outlined,
                    size: 40,
                    color: Colors.red,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Camera Unavailable',
                  style: AppTypography.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  errorMessage ?? 'Unable to access the camera hardware. You can enter the product barcode manually instead.',
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.xl),
                ElevatedButton.icon(
                  key: const Key('camera_error_manual_button'),
                  icon: const Icon(Icons.keyboard_outlined),
                  label: const Text('Enter Barcode Manually'),
                  onPressed: _handleManualEntry,
                ),
                const SizedBox(height: AppSpacing.sm),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScannerOverlayPainter extends CustomPainter {
  final Rect scanWindow;

  static const double borderRadius = 16.0;
  static const Color overlayColor = Color(0x99000000);
  static const Color borderColor = Color(0x554A7C59);
  static const Color cornerColor = AppColors.secondary;
  static const double cornerLength = 28.0;
  static const double cornerStrokeWidth = 4.0;

  const _ScannerOverlayPainter({required this.scanWindow});

  @override
  void paint(Canvas canvas, Size size) {
    final screenPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height));
    final windowRRect = RRect.fromRectAndRadius(
      scanWindow,
      const Radius.circular(borderRadius),
    );
    final windowPath = Path()..addRRect(windowRRect);

    // 1. Cutout dimmed overlay outside the scanning window
    final cutout = Path.combine(
      PathOperation.difference,
      screenPath,
      windowPath,
    );
    canvas.drawPath(cutout, Paint()..color = overlayColor);

    // 2. Window perimeter border
    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRRect(windowRRect, borderPaint);

    // 3. Modern corner accent brackets
    final cornerPaint = Paint()
      ..color = cornerColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = cornerStrokeWidth
      ..strokeCap = StrokeCap.round;

    final l = scanWindow.left;
    final t = scanWindow.top;
    final r = scanWindow.right;
    final b = scanWindow.bottom;
    const cr = borderRadius;
    const cl = cornerLength;

    // Top-left bracket
    final tlPath = Path()
      ..moveTo(l, t + cl)
      ..lineTo(l, t + cr)
      ..arcToPoint(Offset(l + cr, t), radius: const Radius.circular(cr))
      ..lineTo(l + cl, t);
    canvas.drawPath(tlPath, cornerPaint);

    // Top-right bracket
    final trPath = Path()
      ..moveTo(r - cl, t)
      ..lineTo(r - cr, t)
      ..arcToPoint(Offset(r, t + cr), radius: const Radius.circular(cr))
      ..lineTo(r, t + cl);
    canvas.drawPath(trPath, cornerPaint);

    // Bottom-left bracket
    final blPath = Path()
      ..moveTo(l, b - cl)
      ..lineTo(l, b - cr)
      ..arcToPoint(Offset(l + cr, b), radius: const Radius.circular(cr))
      ..lineTo(l + cl, b);
    canvas.drawPath(blPath, cornerPaint);

    // Bottom-right bracket
    final brPath = Path()
      ..moveTo(r - cl, b)
      ..lineTo(r - cr, b)
      ..arcToPoint(Offset(r, b - cr), radius: const Radius.circular(cr))
      ..lineTo(r, b - cl);
    canvas.drawPath(brPath, cornerPaint);
  }

  @override
  bool shouldRepaint(covariant _ScannerOverlayPainter oldDelegate) {
    return oldDelegate.scanWindow != scanWindow;
  }
}
