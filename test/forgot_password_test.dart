import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freshtrack/screens/forgot_password_screen.dart';
import 'package:freshtrack/screens/login_screen.dart';

class MockFirebaseAuth extends Fake implements FirebaseAuth {
  String? resetEmailSent;
  Exception? errorToThrow;

  @override
  Future<void> sendPasswordResetEmail({
    required String email,
    ActionCodeSettings? actionCodeSettings,
  }) async {
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    resetEmailSent = email;
  }
}

void main() {
  group('ForgotPasswordScreen Unit & Widget Tests', () {
    testWidgets('Renders all initial UI components properly', (tester) async {
      final mockAuth = MockFirebaseAuth();
      await tester.pumpWidget(
        MaterialApp(home: ForgotPasswordScreen(auth: mockAuth)),
      );

      expect(find.text('Reset Password'), findsOneWidget);
      expect(find.text('Forgot Password?'), findsOneWidget);
      expect(find.byType(TextFormField), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Send Reset Link'),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextButton, 'Back to Login'), findsOneWidget);
    });

    testWidgets('Pre-populates email from initialEmail parameter', (
      tester,
    ) async {
      final mockAuth = MockFirebaseAuth();
      await tester.pumpWidget(
        MaterialApp(
          home: ForgotPasswordScreen(
            initialEmail: 'user@example.com',
            auth: mockAuth,
          ),
        ),
      );

      expect(find.text('user@example.com'), findsOneWidget);
    });

    testWidgets(
      'Validates empty and malformed email inputs without calling auth',
      (tester) async {
        final mockAuth = MockFirebaseAuth();
        await tester.pumpWidget(
          MaterialApp(home: ForgotPasswordScreen(auth: mockAuth)),
        );

        // Attempt submit with empty field
        await tester.tap(find.widgetWithText(FilledButton, 'Send Reset Link'));
        await tester.pumpAndSettle();
        expect(find.text('Please enter your email address'), findsOneWidget);
        expect(mockAuth.resetEmailSent, isNull);

        // Attempt submit with invalid email
        await tester.enterText(find.byType(TextFormField), 'notanemail');
        await tester.tap(find.widgetWithText(FilledButton, 'Send Reset Link'));
        await tester.pumpAndSettle();
        expect(find.text('Please enter a valid email address'), findsOneWidget);
        expect(mockAuth.resetEmailSent, isNull);
      },
    );

    testWidgets(
      'Successful reset email triggers success view with Back to Login',
      (tester) async {
        final mockAuth = MockFirebaseAuth();
        await tester.pumpWidget(
          MaterialApp(home: ForgotPasswordScreen(auth: mockAuth)),
        );

        await tester.enterText(
          find.byType(TextFormField),
          'valid.user@domain.com',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Send Reset Link'));
        await tester.pumpAndSettle();

        expect(mockAuth.resetEmailSent, 'valid.user@domain.com');
        expect(find.text('Reset Link Sent!'), findsOneWidget);
        expect(find.text('valid.user@domain.com'), findsOneWidget);
        expect(
          find.widgetWithText(FilledButton, 'Back to Login'),
          findsOneWidget,
        );
        expect(find.text('Did not receive email? Try again'), findsOneWidget);
      },
    );

    testWidgets('Handles user-not-found FirebaseAuthException cleanly', (
      tester,
    ) async {
      final mockAuth = MockFirebaseAuth()
        ..errorToThrow = FirebaseAuthException(
          code: 'user-not-found',
          message: 'No user found.',
        );

      await tester.pumpWidget(
        MaterialApp(home: ForgotPasswordScreen(auth: mockAuth)),
      );

      await tester.enterText(find.byType(TextFormField), 'missing@domain.com');
      await tester.tap(find.widgetWithText(FilledButton, 'Send Reset Link'));
      await tester.pumpAndSettle();

      expect(
        find.text('No FreshTrack account found with this email address.'),
        findsOneWidget,
      );
      expect(find.text('Reset Link Sent!'), findsNothing);
    });

    testWidgets(
      'Handles network-request-failed FirebaseAuthException cleanly',
      (tester) async {
        final mockAuth = MockFirebaseAuth()
          ..errorToThrow = FirebaseAuthException(
            code: 'network-request-failed',
            message: 'Network error.',
          );

        await tester.pumpWidget(
          MaterialApp(home: ForgotPasswordScreen(auth: mockAuth)),
        );

        await tester.enterText(find.byType(TextFormField), 'user@domain.com');
        await tester.tap(find.widgetWithText(FilledButton, 'Send Reset Link'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Network connection failed. Please check your internet connection and try again.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('Handles too-many-requests rate limiting exception cleanly', (
      tester,
    ) async {
      final mockAuth = MockFirebaseAuth()
        ..errorToThrow = FirebaseAuthException(
          code: 'too-many-requests',
          message: 'Too many requests.',
        );

      await tester.pumpWidget(
        MaterialApp(home: ForgotPasswordScreen(auth: mockAuth)),
      );

      await tester.enterText(find.byType(TextFormField), 'user@domain.com');
      await tester.tap(find.widgetWithText(FilledButton, 'Send Reset Link'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Too many password reset attempts. Please wait a few minutes before trying again.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('LoginScreen displays Forgot Password button in login mode', (
      tester,
    ) async {
      await tester.pumpWidget(const MaterialApp(home: LoginScreen()));

      // Toggle to Login mode (default initial state in LoginScreen is signup)
      await tester.tap(find.text('Already have an account? Login'));
      await tester.pumpAndSettle();

      expect(find.text('Forgot Password?'), findsOneWidget);
    });
  });
}
