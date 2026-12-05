import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:freshtrack/screens/barcode_scanner_screen.dart';

void main() {
  group('BarcodeScannerScreen - Validation', () {
    test(
      'isValidBarcode correctly validates standard grocery barcode lengths',
      () {
        // Standard EAN-8 (8 digits)
        expect(BarcodeScannerScreen.isValidBarcode('12345670'), isTrue);

        // Standard UPC-E (6 to 8 digits)
        expect(BarcodeScannerScreen.isValidBarcode('012345'), isTrue);

        // Standard UPC-A (12 digits)
        expect(BarcodeScannerScreen.isValidBarcode('012345678905'), isTrue);

        // Standard EAN-13 (13 digits)
        expect(BarcodeScannerScreen.isValidBarcode('7376280645025'), isTrue);

        // Trims whitespace
        expect(BarcodeScannerScreen.isValidBarcode('  737628064502  '), isTrue);

        // Invalid: null, empty, whitespace
        expect(BarcodeScannerScreen.isValidBarcode(null), isFalse);
        expect(BarcodeScannerScreen.isValidBarcode(''), isFalse);
        expect(BarcodeScannerScreen.isValidBarcode('   '), isFalse);

        // Invalid: contains letters or special characters
        expect(BarcodeScannerScreen.isValidBarcode('ABC12345'), isFalse);
        expect(BarcodeScannerScreen.isValidBarcode('123-456-789'), isFalse);
        expect(BarcodeScannerScreen.isValidBarcode('1234567@'), isFalse);

        // Invalid: too short (< 6 digits)
        expect(BarcodeScannerScreen.isValidBarcode('12345'), isFalse);

        // Invalid: too long (> 18 digits)
        expect(
          BarcodeScannerScreen.isValidBarcode('1234567890123456789'),
          isFalse,
        );
      },
    );
  });

  group('BarcodeScannerScreen - UI & Navigation Widget Tests', () {
    Widget buildTestWidget({
      Widget Function(
        BuildContext,
        MobileScannerController?,
        void Function(BarcodeCapture)?,
      )?
      customScannerBuilder,
      MobileScannerException? initialError,
      void Function(String)? onBarcodeDetected,
    }) {
      return MaterialApp(
        home: BarcodeScannerScreen(
          customScannerBuilder:
              customScannerBuilder ??
              (context, controller, onDetect) => Container(
                key: const Key('mock_camera_preview'),
                color: Colors.black,
              ),
          initialError: initialError,
          onBarcodeDetected: onBarcodeDetected,
        ),
      );
    }

    testWidgets('renders reticle, instructions, and top navigation bar', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('mock_camera_preview')), findsOneWidget);
      expect(find.text('Scan Barcode'), findsOneWidget);
      expect(
        find.text('Position the barcode inside the frame'),
        findsOneWidget,
      );
      expect(find.text('Supports EAN-13, EAN-8, UPC-A, UPC-E'), findsOneWidget);
      expect(find.byKey(const Key('scanner_back_button')), findsOneWidget);
      expect(
        find.byKey(const Key('scanner_manual_entry_button')),
        findsOneWidget,
      );
    });

    testWidgets('cancel button pops navigator with null', (tester) async {
      dynamic poppedResult = 'initial';

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                poppedResult = await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => BarcodeScannerScreen(
                      customScannerBuilder: (ctx, ctrl, onDetect) =>
                          const SizedBox(),
                    ),
                  ),
                );
              },
              child: const Text('Open Scanner'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Scanner'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('scanner_back_button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('scanner_back_button')));
      await tester.pumpAndSettle();

      expect(poppedResult, isNull);
    });

    testWidgets('manual barcode entry dialog validates and submits barcode', (
      tester,
    ) async {
      String? detectedBarcode;

      await tester.pumpWidget(
        buildTestWidget(
          onBarcodeDetected: (barcode) {
            detectedBarcode = barcode;
          },
        ),
      );
      await tester.pumpAndSettle();

      // Tap "Enter Barcode Manually"
      await tester.tap(find.byKey(const Key('scanner_manual_entry_button')));
      await tester.pumpAndSettle();

      // Dialog opens
      expect(find.byKey(const Key('manual_barcode_title')), findsOneWidget);
      expect(find.byKey(const Key('manual_barcode_input')), findsOneWidget);

      // Attempt to submit empty field
      await tester.tap(find.byKey(const Key('manual_barcode_submit')));
      await tester.pumpAndSettle();

      expect(find.text('Please enter a barcode'), findsOneWidget);
      expect(detectedBarcode, isNull);

      // Attempt to enter invalid characters
      await tester.enterText(
        find.byKey(const Key('manual_barcode_input')),
        'invalid',
      );
      await tester.tap(find.byKey(const Key('manual_barcode_submit')));
      await tester.pumpAndSettle();

      expect(find.text('Please enter 6 to 18 digits'), findsOneWidget);
      expect(detectedBarcode, isNull);

      // Enter valid EAN-13 barcode
      await tester.enterText(
        find.byKey(const Key('manual_barcode_input')),
        '737628064502',
      );
      await tester.tap(find.byKey(const Key('manual_barcode_submit')));
      await tester.pumpAndSettle();

      // Dialog closed and barcode dispatched
      expect(find.byKey(const Key('manual_barcode_title')), findsNothing);
      expect(detectedBarcode, '737628064502');
    });

    testWidgets('manual barcode entry can be cancelled without result', (
      tester,
    ) async {
      String? detectedBarcode;

      await tester.pumpWidget(
        buildTestWidget(
          onBarcodeDetected: (barcode) {
            detectedBarcode = barcode;
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('scanner_manual_entry_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('manual_barcode_title')), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('manual_barcode_title')), findsNothing);
      expect(detectedBarcode, isNull);
    });

    testWidgets('automatic detection prevents duplicate scan callbacks', (
      tester,
    ) async {
      final detectedCodes = <String>[];
      void Function(BarcodeCapture)? triggerScan;

      await tester.pumpWidget(
        buildTestWidget(
          customScannerBuilder: (ctx, ctrl, onDetect) {
            triggerScan = onDetect;
            return const SizedBox();
          },
          onBarcodeDetected: (code) {
            detectedCodes.add(code);
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(triggerScan, isNotNull);

      // Trigger first scan with valid barcode
      triggerScan!(
        const BarcodeCapture(
          barcodes: [
            Barcode(rawValue: '737628064502', format: BarcodeFormat.ean13),
          ],
        ),
      );
      await tester.pump();

      // Trigger duplicate scan immediately afterwards
      triggerScan!(
        const BarcodeCapture(
          barcodes: [
            Barcode(rawValue: '737628064502', format: BarcodeFormat.ean13),
          ],
        ),
      );
      await tester.pump();

      // Trigger different scan
      triggerScan!(
        const BarcodeCapture(
          barcodes: [
            Barcode(rawValue: '012345678905', format: BarcodeFormat.upcA),
          ],
        ),
      );
      await tester.pump();

      // Only the first detection is processed
      expect(detectedCodes, equals(['737628064502']));
    });

    testWidgets('ignores invalid or empty barcodes in capture events', (
      tester,
    ) async {
      final detectedCodes = <String>[];
      void Function(BarcodeCapture)? triggerScan;

      await tester.pumpWidget(
        buildTestWidget(
          customScannerBuilder: (ctx, ctrl, onDetect) {
            triggerScan = onDetect;
            return const SizedBox();
          },
          onBarcodeDetected: (code) {
            detectedCodes.add(code);
          },
        ),
      );
      await tester.pumpAndSettle();

      // Send empty/invalid barcodes
      triggerScan!(const BarcodeCapture(barcodes: [Barcode(rawValue: '')]));
      triggerScan!(const BarcodeCapture(barcodes: [Barcode(rawValue: '   ')]));
      triggerScan!(
        const BarcodeCapture(barcodes: [Barcode(rawValue: 'non-numeric')]),
      );
      await tester.pump();

      expect(detectedCodes, isEmpty);

      // Now send valid barcode
      triggerScan!(
        const BarcodeCapture(barcodes: [Barcode(rawValue: '012345678905')]),
      );
      await tester.pump();

      expect(detectedCodes, equals(['012345678905']));
    });

    testWidgets(
      'renders friendly permission-denied state when camera permission is denied',
      (tester) async {
        await tester.pumpWidget(
          buildTestWidget(
            initialError: const MobileScannerException(
              errorCode: MobileScannerErrorCode.permissionDenied,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Camera Access Required'), findsOneWidget);
        expect(
          find.textContaining(
            'FreshTrack needs camera permission to scan grocery product barcodes',
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('permission_denied_manual_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('permission_denied_back_button')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'renders camera error view when camera hardware is unavailable',
      (tester) async {
        await tester.pumpWidget(
          buildTestWidget(
            initialError: const MobileScannerException(
              errorCode: MobileScannerErrorCode.unsupported,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Camera Unavailable'), findsOneWidget);
        expect(
          find.textContaining('Scanning is not supported on this device.'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('camera_error_manual_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('camera_error_back_button')),
          findsOneWidget,
        );
      },
    );
  });
}
