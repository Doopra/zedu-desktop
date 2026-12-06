import 'dart:async';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../../../helpers/helpers.dart';

// Fake notifier that avoids GetIt/locator setup while remaining type-compatible
// with authNotifierProvider (which is NotifierProvider<AuthNotifier, AuthState>).
class FakeAuthNotifier extends AuthNotifier {
  FakeAuthNotifier({
    AuthState initial = const AuthState(status: AuthStatus.unauthenticated),
    void Function(String email, String password)? onLogin,
    Future<void>? pendingLogin,
  }) : _initial = initial,
       _onLogin = onLogin,
       _pendingLogin = pendingLogin;

  final AuthState _initial;
  final void Function(String email, String password)? _onLogin;
  final Future<void>? _pendingLogin;
  bool? lastRememberMe;
  bool? lastGoogleRememberMe;

  @override
  Future<void> loginWithGoogle({bool rememberMe = true}) async {
    lastGoogleRememberMe = rememberMe;
  }

  @override
  AuthState build() => _initial;

  @override
  Future<void> login({
    required String email,
    required String password,
    bool rememberMe = true,
  }) async {
    lastRememberMe = rememberMe;
    state = state.copyWith(isLoading: true);
    _onLogin?.call(email, password);
    await _pendingLogin;
    state = state.copyWith(isLoading: false);
  }

  @override
  Future<void> logout() async {
    state = const AuthState(status: AuthStatus.unauthenticated);
  }

  int retryCount = 0;

  @override
  Future<void> retrySessionRestore() async {
    retryCount++;
  }

  @override
  void showLoginForm() {
    state = const AuthState(status: AuthStatus.unauthenticated);
  }
}

Widget buildLoginViewUnderTest({FakeAuthNotifier? notifier}) {
  return ProviderScope(
    overrides: [
      authNotifierProvider.overrideWith(() => notifier ?? FakeAuthNotifier()),
    ],
    child: buildTestMaterialApp(const LoginView()),
  );
}

void main() {
  group('LoginView', () {
    Future<void> pumpDesktopLogin(
      WidgetTester tester,
      FakeAuthNotifier notifier,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(buildLoginViewUnderTest(notifier: notifier));
      await tester.pump();
    }

    for (final invalidEmail in ['', 'invalid-email']) {
      testWidgets('Enter validates email "$invalidEmail" without logging in', (
        tester,
      ) async {
        var loginCalls = 0;
        await pumpDesktopLogin(
          tester,
          FakeAuthNotifier(onLogin: (_, _) => loginCalls++),
        );
        await tester.enterText(find.byType(TextFormField).at(0), invalidEmail);
        await tester.enterText(find.byType(TextFormField).at(1), '');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        expect(
          find.text(
            invalidEmail.isEmpty
                ? 'Email is required'
                : 'Please enter a valid email',
          ),
          findsOneWidget,
        );
        expect(find.text('Password is required'), findsOneWidget);
        expect(loginCalls, 0);
      });
    }

    testWidgets('Enter submits valid credentials once and permits retry', (
      tester,
    ) async {
      final pendingLogin = Completer<void>();
      final attempts = <(String, String)>[];
      await pumpDesktopLogin(
        tester,
        FakeAuthNotifier(
          onLogin: (email, password) => attempts.add((email, password)),
          pendingLogin: pendingLogin.future,
        ),
      );
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'user@example.com',
      );
      final passwordField = find.byType(TextFormField).at(1);
      await tester.enterText(passwordField, 'Secret123');
      await tester.testTextInput.receiveAction(TextInputAction.done);

      // Refocus after each submission: Flutter's done action unfocuses the field.
      // Submit again before pumping to exercise the synchronous loading guard.
      await tester.tap(passwordField);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.tap(passwordField);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(attempts, [('user@example.com', 'Secret123')]);
      expect(
        tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
        isNull,
      );

      pendingLogin.complete();
      await tester.pumpAndSettle();
      await tester.tap(passwordField);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(attempts, [
        ('user@example.com', 'Secret123'),
        ('user@example.com', 'Secret123'),
      ]);
    });

    testWidgets('sends the password exactly as typed', (tester) async {
      final attempts = <(String, String)>[];
      await pumpDesktopLogin(
        tester,
        FakeAuthNotifier(
          onLogin: (email, password) => attempts.add((email, password)),
        ),
      );
      await tester.enterText(
        find.byType(TextFormField).at(0),
        ' user@example.com ',
      );
      await tester.enterText(find.byType(TextFormField).at(1), ' Secret123 ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(attempts, [('user@example.com', ' Secret123 ')]);
    });

    testWidgets(
      'Enter does not submit while authentication is already loading',
      (tester) async {
        var loginCalls = 0;
        await pumpDesktopLogin(
          tester,
          FakeAuthNotifier(
            initial: const AuthState(
              status: AuthStatus.unauthenticated,
              isLoading: true,
            ),
            onLogin: (_, _) => loginCalls++,
          ),
        );
        await tester.enterText(
          find.byType(TextFormField).at(0),
          'user@example.com',
        );
        await tester.enterText(find.byType(TextFormField).at(1), 'Secret123');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();

        expect(loginCalls, 0);
      },
    );

    testWidgets('renders form fields and login button when unauthenticated', (
      tester,
    ) async {
      await tester.pumpWidget(buildLoginViewUnderTest());
      await tester.pump();

      expect(find.text('Login to Zedu'), findsOneWidget);
      expect(find.text('Email address'), findsOneWidget);
      expect(find.text('Password'), findsWidgets);
      expect(find.widgetWithText(ElevatedButton, 'Login'), findsOneWidget);
    });

    testWidgets('shows sign in wording on the Google button', (tester) async {
      await tester.pumpWidget(buildLoginViewUnderTest());
      await tester.pump();

      expect(find.text('Sign in with Google'), findsOneWidget);
      expect(find.text('Sign up with Google'), findsNothing);
    });

    testWidgets('offers no Apple sign-in, since there is no Apple flow', (
      tester,
    ) async {
      await tester.pumpWidget(buildLoginViewUnderTest());
      await tester.pump();

      expect(find.text('Sign in with Apple'), findsNothing);
      expect(find.text('Sign up with Apple'), findsNothing);
      expect(find.text('Apple sign in is not available yet.'), findsNothing);
    });

    testWidgets('header prompts users without an account to sign up', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildLoginViewUnderTest());
      await tester.pump();

      expect(
        find.text("Don't have an account? Sign up", findRichText: true),
        findsOneWidget,
      );
      expect(
        find.text('Already have an account? Sign up', findRichText: true),
        findsNothing,
      );
    });

    testWidgets('shows loading spinner when auth status is unknown', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildLoginViewUnderTest(
          notifier: FakeAuthNotifier(
            initial: const AuthState(status: AuthStatus.unknown),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Login to Zedu'), findsNothing);
    });

    group('when the saved session could not be checked', () {
      const failedRestore = AuthState(
        status: AuthStatus.unauthenticated,
        error: 'No connection',
        sessionRestoreFailed: true,
      );

      testWidgets('shows the retry screen instead of the form', (tester) async {
        await tester.pumpWidget(
          buildLoginViewUnderTest(
            notifier: FakeAuthNotifier(initial: failedRestore),
          ),
        );
        await tester.pump();

        expect(find.text("Can't reach Zedu"), findsOneWidget);
        expect(find.text('No connection'), findsOneWidget);
        expect(find.text('Login to Zedu'), findsNothing);
      });

      testWidgets('Retry tries the saved session again', (tester) async {
        final notifier = FakeAuthNotifier(initial: failedRestore);
        await tester.pumpWidget(buildLoginViewUnderTest(notifier: notifier));
        await tester.pump();

        await tester.tap(find.text('Retry'));
        await tester.pump();

        expect(notifier.retryCount, 1);
      });

      testWidgets('the login form is still available', (tester) async {
        await tester.pumpWidget(
          buildLoginViewUnderTest(
            notifier: FakeAuthNotifier(initial: failedRestore),
          ),
        );
        await tester.pump();

        await tester.tap(find.text('Log in with a password instead'));
        await tester.pump();

        expect(find.text("Can't reach Zedu"), findsNothing);
        expect(find.text('Login to Zedu'), findsOneWidget);
      });
    });

    testWidgets('shows validation errors when submitting empty form', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildLoginViewUnderTest());
      await tester.pump();

      final loginButton = find.widgetWithText(ElevatedButton, 'Login');
      await tester.ensureVisible(loginButton);
      await tester.tap(loginButton);
      await tester.pumpAndSettle();

      expect(find.text('Email is required'), findsOneWidget);
      expect(find.text('Password is required'), findsOneWidget);
    });

    testWidgets('calls login with correct credentials when form is valid', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      String? capturedEmail;
      String? capturedPassword;

      await tester.pumpWidget(
        buildLoginViewUnderTest(
          notifier: FakeAuthNotifier(
            onLogin: (email, password) {
              capturedEmail = email;
              capturedPassword = password;
            },
          ),
        ),
      );
      await tester.pump();

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'user@example.com',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'Secret123');

      final loginButton = find.widgetWithText(ElevatedButton, 'Login');
      await tester.ensureVisible(loginButton);
      await tester.tap(loginButton);
      await tester.pumpAndSettle();

      expect(capturedEmail, 'user@example.com');
      expect(capturedPassword, 'Secret123');
    });

    testWidgets(
      'accepts an email with a trailing space and submits it trimmed',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1440, 1024));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        String? capturedEmail;

        await tester.pumpWidget(
          buildLoginViewUnderTest(
            notifier: FakeAuthNotifier(
              onLogin: (email, password) => capturedEmail = email,
            ),
          ),
        );
        await tester.pump();

        await tester.enterText(
          find.byType(TextFormField).at(0),
          'user@example.com ',
        );
        await tester.enterText(find.byType(TextFormField).at(1), 'Secret123');

        final loginButton = find.widgetWithText(ElevatedButton, 'Login');
        await tester.ensureVisible(loginButton);
        await tester.tap(loginButton);
        await tester.pumpAndSettle();

        expect(find.text('Please enter a valid email'), findsNothing);
        expect(capturedEmail, 'user@example.com');
      },
    );

    Finder socialButton(String label) => find.descendant(
      of: find.byWidgetPredicate(
        (widget) => widget is SocialAuthButton && widget.label == label,
      ),
      matching: find.byType(OutlinedButton),
    );

    testWidgets('google button shows a spinner and is disabled while loading', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildLoginViewUnderTest(
          notifier: FakeAuthNotifier(
            initial: const AuthState(
              status: AuthStatus.unauthenticated,
              isLoading: true,
            ),
          ),
        ),
      );
      await tester.pump();

      final googleButton = socialButton('Sign in with Google');
      expect(tester.widget<OutlinedButton>(googleButton).onPressed, isNull);
      expect(
        find.descendant(
          of: googleButton,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
    });

    testWidgets('loading google button keeps its label for screen readers', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final semantics = tester.ensureSemantics();

      await tester.pumpWidget(
        buildLoginViewUnderTest(
          notifier: FakeAuthNotifier(
            initial: const AuthState(
              status: AuthStatus.unauthenticated,
              isLoading: true,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(
        find.bySemanticsLabel('Sign in with Google, loading'),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('google button is enabled when not loading', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildLoginViewUnderTest());
      await tester.pump();

      final googleButton = socialButton('Sign in with Google');
      expect(tester.widget<OutlinedButton>(googleButton).onPressed, isNotNull);
      expect(
        find.descendant(
          of: googleButton,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsNothing,
      );
    });

    testWidgets('aligns the Remember me checkbox with the form fields', (
      tester,
    ) async {
      await pumpDesktopLogin(tester, FakeAuthNotifier());

      final checkboxRect = tester.getRect(find.byType(Checkbox));
      final fieldRect = tester.getRect(find.byType(TextFormField).first);
      final labelRect = tester.getRect(find.text('Remember me'));

      expect(checkboxRect.left, moreOrLessEquals(fieldRect.left));
      expect(checkboxRect.width, lessThan(40));
      expect(labelRect.left - checkboxRect.right, moreOrLessEquals(8));
    });

    for (final ticked in [false, true]) {
      testWidgets('passes Remember me = $ticked to login', (tester) async {
        final notifier = FakeAuthNotifier();
        await pumpDesktopLogin(tester, notifier);

        await tester.enterText(
          find.byType(TextFormField).at(0),
          'user@example.com',
        );
        await tester.enterText(find.byType(TextFormField).at(1), 'Secret123');
        if (ticked) {
          await tester.ensureVisible(find.byType(Checkbox));
          await tester.tap(find.byType(Checkbox));
          await tester.pump();
        }

        final loginButton = find.widgetWithText(ElevatedButton, 'Login');
        await tester.ensureVisible(loginButton);
        await tester.tap(loginButton);
        await tester.pumpAndSettle();

        expect(notifier.lastRememberMe, ticked);
      });

      testWidgets('passes Remember me =  to loginWithGoogle', (tester) async {
        final notifier = FakeAuthNotifier();
        await pumpDesktopLogin(tester, notifier);

        if (ticked) {
          await tester.ensureVisible(find.byType(Checkbox));
          await tester.tap(find.byType(Checkbox));
          await tester.pump();
        }

        final googleButton = find.widgetWithText(
          SocialAuthButton,
          'Sign in with Google',
        );
        await tester.ensureVisible(googleButton);
        await tester.tap(googleButton);
        await tester.pumpAndSettle();

        expect(notifier.lastGoogleRememberMe, ticked);
      });
    }

    for (final ticked in [false, true]) {
      testWidgets('passes Remember me = $ticked to the magic link page', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(1440, 1024));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        Object? magicLinkExtra;
        final router = GoRouter(
          initialLocation: AppRouter.login,
          routes: [
            GoRoute(
              path: AppRouter.login,
              builder: (context, state) => const LoginView(),
            ),
            GoRoute(
              path: AppRouter.magicLinkRequest,
              builder: (context, state) {
                magicLinkExtra = state.extra;
                return const Scaffold(body: Text('Magic link page'));
              },
            ),
          ],
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authNotifierProvider.overrideWith(FakeAuthNotifier.new),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pump();

        if (ticked) {
          await tester.ensureVisible(find.byType(Checkbox));
          await tester.tap(find.byType(Checkbox));
          await tester.pump();
        }

        final link = find.text('Login with magic link');
        await tester.ensureVisible(link);
        await tester.tap(link);
        await tester.pumpAndSettle();

        expect(find.text('Magic link page'), findsOneWidget);
        expect(magicLinkExtra, ticked);
      });
    }

    testWidgets('centers the login with magic link link beneath the button', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildLoginViewUnderTest());
      await tester.pumpAndSettle();

      final linkText = find.text('Login with magic link');
      expect(linkText, findsOneWidget);

      final align = tester.widget<Align>(
        find.ancestor(of: linkText, matching: find.byType(Align)).first,
      );
      expect(align.alignment, Alignment.center);

      final linkCenter = tester.getCenter(linkText);
      final buttonCenter = tester.getCenter(
        find.widgetWithText(ElevatedButton, 'Login'),
      );
      expect((linkCenter.dx - buttonCenter.dx).abs(), lessThan(1.0));
    });

    testWidgets('Tab moves directly from email to password', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildLoginViewUnderTest());
      await tester.pump();

      await tester.tap(find.byType(TextFormField).at(0));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      final passwordField = tester.widget<EditableText>(
        find.descendant(
          of: find.byType(TextFormField).at(1),
          matching: find.byType(EditableText),
        ),
      );
      expect(passwordField.focusNode.hasFocus, isTrue);
    });

    testWidgets('disposes tap gesture recognizers cleanly on unmount', (
      tester,
    ) async {
      await pumpDesktopLogin(tester, FakeAuthNotifier());
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(find.byType(LoginView), findsNothing);
    });

    testWidgets('OR divider text uses onSurface at 72% opacity', (
      tester,
    ) async {
      await pumpDesktopLogin(tester, FakeAuthNotifier());

      final orText = tester.widget<Text>(find.text('OR'));
      final onSurface = Theme.of(
        tester.element(find.text('OR')),
      ).colorScheme.onSurface;
      expect(orText.style?.color, onSurface.withValues(alpha: 0.72));
    });

    group('keyboard access to the links', () {
      Widget buildLoginViewWithRoutes() {
        final router = GoRouter(
          initialLocation: AppRouter.login,
          routes: [
            GoRoute(
              path: AppRouter.login,
              builder: (_, _) => const LoginView(),
            ),
            GoRoute(
              path: AppRouter.forgotPassword,
              builder: (_, _) => const Scaffold(
                body: Center(child: Text('FORGOT-PASSWORD-STUB')),
              ),
            ),
            GoRoute(
              path: AppRouter.signup,
              builder: (_, _) =>
                  const Scaffold(body: Center(child: Text('SIGN-UP-STUB'))),
            ),
          ],
        );
        return ProviderScope(
          overrides: [
            authNotifierProvider.overrideWith(() => FakeAuthNotifier()),
          ],
          child: MaterialApp.router(routerConfig: router),
        );
      }

      /// Presses Tab until the focused control sits inside [target].
      Future<void> tabUntilFocused(
        WidgetTester tester,
        Finder target, {
        int maxTabs = 12,
      }) async {
        for (var i = 0; i < maxTabs; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          final focused = tester.binding.focusManager.primaryFocus?.context;
          if (focused == null) continue;
          final inside = find.descendant(
            of: target,
            matching: find.byElementPredicate(
              (element) => identical(element, focused),
            ),
          );
          if (inside.evaluate().isNotEmpty) return;
        }
        fail('Tab never reached $target');
      }

      Future<void> pumpWithRoutes(WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1440, 1024));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(buildLoginViewWithRoutes());
        await tester.pumpAndSettle();
      }

      testWidgets('Tab reaches Forgot Password? and Enter opens it', (
        tester,
      ) async {
        await pumpWithRoutes(tester);

        final forgotButton = find.widgetWithText(
          TextButton,
          'Forgot Password?',
        );
        expect(forgotButton, findsOneWidget);

        await tester.tap(find.byType(TextFormField).at(0));
        await tester.pump();
        await tabUntilFocused(tester, forgotButton);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(find.text('FORGOT-PASSWORD-STUB'), findsOneWidget);
      });

      testWidgets('Tab reaches the sign-up link under the form', (
        tester,
      ) async {
        await pumpWithRoutes(tester);

        // The header link is a text span; the one under the form is the
        // keyboard-reachable copy.
        final signUpLink = find.widgetWithText(TextButton, 'Sign up');
        expect(signUpLink, findsOneWidget);

        await tester.tap(find.byType(TextFormField).at(0));
        await tester.pump();
        await tabUntilFocused(tester, signUpLink);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(find.text('SIGN-UP-STUB'), findsOneWidget);
      });
    });
  });
}
