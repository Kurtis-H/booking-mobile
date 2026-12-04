import 'package:booking_mobile/app.dart';
import 'package:booking_mobile/session.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_backend.dart';
import 'support/harness.dart';

Finder seatButton(String label) => find.byKey(ValueKey('seat-$label'));

void main() {
  group('events list', () {
    testWidgets('shows a page of events and pages through them', (tester) async {
      await pumpApp(tester);
      expect(find.text('Event 1'), findsOneWidget);
      expect(find.text('24 seats left'), findsWidgets);
      expect(find.text('Page 1 of 3'), findsOneWidget);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Event 13'), findsOneWidget);
      expect(find.text('Page 2 of 3'), findsOneWidget);

      await tester.tap(find.text('Previous'));
      await tester.pumpAndSettle();
      expect(find.text('Page 1 of 3'), findsOneWidget);
    });

    testWidgets('marks sold-out events', (tester) async {
      final backend = FakeBackend();
      for (final s in backend.seats.where((s) => s['event'] == 1)) {
        s['status'] = 'sold';
      }
      await pumpApp(tester, backend: backend);
      expect(find.text('Sold out'), findsOneWidget);
    });

    testWidgets('explains when it is offline and retries', (tester) async {
      final backend = FakeBackend()..offline = true;
      await pumpApp(tester, backend: backend);
      expect(find.textContaining("You're offline"), findsOneWidget);
      backend.offline = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Event 1'), findsOneWidget);
    });
  });

  group('buying', () {
    testWidgets('adds up the seats you pick', (tester) async {
      await pumpApp(tester, signedInAs: 'key-user-1', home: eventHome(1));
      await tester.tap(seatButton('R1-1'));
      await tester.tap(seatButton('R2-1'));
      await tester.pump();
      expect(find.text(r'Total: $55.00'), findsOneWidget);
      expect(find.text('Buy 2 seats'), findsOneWidget);
    });

    testWidgets('stops at 10 seats and says why', (tester) async {
      await pumpApp(tester, signedInAs: 'key-user-1', home: eventHome(1));
      for (var n = 1; n <= 11; n++) {
        await tester.tap(seatButton('R1-$n'));
      }
      await tester.pump();
      expect(find.text('You can buy up to 10 seats in one order.'), findsOneWidget);
      expect(find.text('Buy 10 seats'), findsOneWidget);
    });

    testWidgets('buys seats and shows the confirmation', (tester) async {
      final app = await pumpApp(tester, signedInAs: 'key-user-1', home: eventHome(2));
      await tester.tap(seatButton('R1-3'));
      await tester.pump();
      await tester.tap(find.text('Buy 1 seat'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('order-confirmation')), findsOneWidget);
      expect(find.text('Order #1'), findsOneWidget);
      expect(find.text('Seat R1-3'), findsOneWidget);
      expect(find.text(r'$25.00'), findsWidgets);
      expect(app.backend.orders, hasLength(1));
    });

    testWidgets('recovers when someone else takes the seat first', (tester) async {
      final app = await pumpApp(tester, signedInAs: 'key-user-1', home: eventHome(1));
      await tester.tap(seatButton('R1-1'));
      await tester.pump();
      app.backend.sellBehindTheScenes(1);

      await tester.tap(find.text('Buy 1 seat'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Someone just took one of those seats'), findsOneWidget);
      expect(seatButton('R1-1'), findsNothing);
      expect(find.text(r'Total: $0.00'), findsOneWidget);
      expect(app.backend.orders, isEmpty);
    });

    testWidgets(
        'the seat heading is its own accessibility node, as UI tests and screen readers need',
        (tester) async {
      await pumpApp(tester, home: eventHome(1));
      expect(find.bySemanticsLabel('Choose your seats'), findsOneWidget);
    });

    testWidgets('shows sold seats greyed out in place, and they cannot be picked', (tester) async {
      final backend = FakeBackend()..sellBehindTheScenes(2);
      await pumpApp(tester, backend: backend, signedInAs: 'key-user-1', home: eventHome(1));
      final sold = find.byKey(const ValueKey('sold-seat-R1-2'));
      expect(sold, findsOneWidget);
      expect(find.bySemanticsLabel('Seat R1-2, sold'), findsOneWidget);
      expect(seatButton('R1-2'), findsNothing);
      // In place: between seats 1 and 3 of the same row.
      double x(Finder f) => tester.getCenter(f).dx;
      expect(x(seatButton('R1-1')), lessThan(x(sold)));
      expect(x(sold), lessThan(x(seatButton('R1-3'))));

      await tester.tap(sold);
      await tester.pump();
      expect(find.text(r'Total: $0.00'), findsOneWidget);
    });

    testWidgets('keeps the selection when rate limited', (tester) async {
      final backend = FakeBackend()
        ..failNextOrderWith = 429
        ..retryAfter = '3';
      await pumpApp(tester, backend: backend, signedInAs: 'key-user-1', home: eventHome(1));
      await tester.tap(seatButton('R1-1'));
      await tester.pump();
      await tester.tap(find.text('Buy 1 seat'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Please wait 3 seconds'), findsOneWidget);
      expect(find.text(r'Total: $25.00'), findsOneWidget);
    });

    testWidgets('signs you in first, then buys', (tester) async {
      final app = await pumpApp(tester, home: eventHome(1));
      await tester.tap(seatButton('R1-1'));
      await tester.pump();
      await tester.tap(find.text('Sign in to buy 1 seat'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Use the demo account'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('order-confirmation')), findsOneWidget);
      expect(app.session.usesSession, isTrue);
    });

    testWidgets('loads more seats on request', (tester) async {
      await pumpApp(tester,
          backend: FakeBackend(events: 1, seatsPerEvent: 130), home: eventHome(1));
      await tester.scrollUntilVisible(find.text('Show more seats'), 300);
      await tester.tap(find.text('Show more seats'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(seatButton('R11-10'), 300);
      expect(seatButton('R11-10'), findsOneWidget);
      expect(find.text('Show more seats'), findsNothing);
    });

    testWidgets("an event that doesn't exist", (tester) async {
      await pumpApp(tester, home: eventHome(999));
      expect(find.text("We couldn't find that."), findsOneWidget);
    });
  });

  group('sign in and orders', () {
    Future<void> openSignIn(WidgetTester tester) async {
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
    }

    Future<void> signIn(WidgetTester tester, String email, String password) async {
      await tester.enterText(find.byKey(const ValueKey('email-field')), email);
      await tester.enterText(find.byKey(const ValueKey('password-field')), password);
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
    }

    testWidgets('asks for both fields before calling the API', (tester) async {
      final app = await pumpApp(tester);
      await openSignIn(tester);
      await signIn(tester, 'user1@example.test', '');
      expect(find.text('Enter your email and password.'), findsOneWidget);
      expect(app.backend.requests.where((r) => r.contains('/auth/')), isEmpty);
    });

    testWidgets('a wrong password and an unknown email get the same message', (tester) async {
      await pumpApp(tester);
      await openSignIn(tester);
      await signIn(tester, 'user1@example.test', 'not the right password');
      expect(find.text(FakeBackend.loginFailed), findsOneWidget);
      await signIn(tester, 'nobody@example.test', FakeBackend.demoPassword);
      expect(find.text(FakeBackend.loginFailed), findsOneWidget);
    });

    testWidgets('says when to try again after too many wrong passwords', (tester) async {
      await pumpApp(tester);
      await openSignIn(tester);
      for (var n = 0; n < 5; n++) {
        await signIn(tester, 'user1@example.test', 'wrong guess $n');
      }
      await signIn(tester, 'user1@example.test', FakeBackend.demoPassword);
      expect(find.text('Too many attempts. Please try again in 15 minutes.'), findsOneWidget);
    });

    testWidgets('signs in, lists your orders, opens one, signs out', (tester) async {
      final backend = FakeBackend();
      final api = backend.api();
      await api.createOrder([1], 'key-user-1');
      await api.createOrder([2, 3], 'key-user-1');
      await api.createOrder([4], 'key-user-2');

      final app = await pumpApp(tester, backend: backend);
      await openSignIn(tester);
      // Email case and surrounding spaces don't matter.
      await signIn(tester, ' User1@Example.TEST ', FakeBackend.demoPassword);
      expect(app.session.usesSession, isTrue);

      await tester.tap(find.byTooltip('My orders'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('order-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('order-3')), findsNothing); // someone else's

      await tester.tap(find.text('Order #1'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('order-detail-total')), findsOneWidget);
      expect(find.byKey(const ValueKey('order-confirmation')), findsNothing);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in'), findsOneWidget);
      // Ended on the server too, so a copy of the token no longer works.
      expect(backend.sessions.values.single.revoked, isTrue);
    });

    testWidgets('creates an account and signs you in', (tester) async {
      final app = await pumpApp(tester);
      await openSignIn(tester);
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      expect(
          find.text('At least 12 characters. A short phrase is easy to remember.'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('name-field')), 'Ada');
      await tester.enterText(find.byKey(const ValueKey('email-field')), 'ada@example.test');
      await tester.enterText(find.byKey(const ValueKey('new-password-field')), 'too short');
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();
      expect(find.text('Use at least 12 characters'), findsOneWidget);

      await tester.enterText(
          find.byKey(const ValueKey('new-password-field')), 'correct horse battery staple');
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();
      expect(find.text('Check your email'), findsOneWidget);
      expect(app.backend.accounts.containsKey('ada@example.test'), isFalse,
          reason: 'no account until the emailed code is used');

      final sent = app.backend.mail.last;
      expect(sent.to, 'ada@example.test');
      expect(sent.subject, 'Confirm your email to finish signing up');
      await tester.enterText(find.byKey(const ValueKey('code-field')), sent.token!);
      await tester.tap(find.widgetWithText(FilledButton, 'Finish signing up'));
      await tester.pumpAndSettle();
      expect(find.text('Sign out'), findsOneWidget);
      expect(app.backend.accounts['ada@example.test']?.name, 'Ada');
    });

    testWidgets('a taken email gets the same screen, and only the email says why',
        (tester) async {
      // Pentest BP-13: the app mustn't tell anyone which emails have accounts.
      final app = await pumpApp(tester);
      await openSignIn(tester);
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('name-field')), 'Ada');
      await tester.enterText(find.byKey(const ValueKey('email-field')), 'user1@example.test');
      await tester.enterText(
          find.byKey(const ValueKey('new-password-field')), 'correct horse battery staple');
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();
      expect(find.text('Check your email'), findsOneWidget);
      expect(app.backend.mail.last.subject, 'You already have an account');
      expect(app.backend.mail.last.token, isNull);
    });

    testWidgets('a wrong or used code says so', (tester) async {
      await pumpApp(tester);
      await openSignIn(tester);
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('name-field')), 'Ada');
      await tester.enterText(find.byKey(const ValueKey('email-field')), 'ada2@example.test');
      await tester.enterText(
          find.byKey(const ValueKey('new-password-field')), 'correct horse battery staple');
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('code-field')), 'short');
      await tester.tap(find.widgetWithText(FilledButton, 'Finish signing up'));
      await tester.pumpAndSettle();
      expect(find.text("That code isn't right. Copy it from the email again."), findsOneWidget);

      await tester.enterText(
          find.byKey(const ValueKey('code-field')), 'never-issued-but-well-formed-code');
      await tester.tap(find.widgetWithText(FilledButton, 'Finish signing up'));
      await tester.pumpAndSettle();
      expect(find.text(FakeBackend.badLink), findsOneWidget);
      expect(find.text('Sign out'), findsNothing);
    });

    testWidgets('a session ended elsewhere signs you out and says why', (tester) async {
      final app = await pumpApp(tester);
      await openSignIn(tester);
      await signIn(tester, 'user1@example.test', FakeBackend.demoPassword);
      app.backend.endAllSessions(); // as a password change would
      await tester.tap(find.byTooltip('My orders'));
      await tester.pumpAndSettle();
      expect(app.session.isSignedIn, isFalse);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await openSignIn(tester);
      expect(find.byKey(const ValueKey('session-notice')), findsOneWidget);
      expect(find.text(Session.sessionEnded), findsOneWidget);
    });

    testWidgets('testers can still sign in with an API key', (tester) async {
      final app = await pumpApp(tester);
      await openSignIn(tester);
      await tester.ensureVisible(find.text('Use an API key instead (for testers)'));
      await tester.pumpAndSettle(); // let the scroll land before tapping
      await tester.tap(find.text('Use an API key instead (for testers)'));
      await tester.pumpAndSettle();
      // Below the fold: in the list's cache extent, so "offstage" to finders by default.
      final withKey = find.text('Sign in with the key', skipOffstage: false);
      await tester.ensureVisible(withKey);
      await tester.pumpAndSettle();

      await tester.tap(withKey);
      await tester.pumpAndSettle();
      expect(find.text('Enter an API key.'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('api-key-field')), 'key-nobody');
      await tester.tap(withKey);
      await tester.pumpAndSettle();
      expect(find.text("That API key wasn't recognized."), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('api-key-field')), 'key-user-1');
      await tester.tap(withKey);
      await tester.pumpAndSettle();
      expect(app.session.apiKey, 'key-user-1');
      expect(find.text('Sign out'), findsOneWidget);
    });

    testWidgets('empty order history', (tester) async {
      await pumpApp(tester, signedInAs: 'key-user-2');
      await tester.tap(find.byTooltip('My orders'));
      await tester.pumpAndSettle();
      expect(find.text("You haven't bought anything yet."), findsOneWidget);
    });
  });

  testWidgets('seats are announced to screen readers', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester, signedInAs: 'key-user-1', home: eventHome(1));
    expect(find.bySemanticsLabel(r'Seat R1-1, $25.00'), findsOneWidget);
    await tester.tap(seatButton('R1-1'));
    await tester.pump();
    expect(
      tester.getSemantics(find.bySemanticsLabel(r'Seat R1-1, $25.00')),
      matchesSemantics(
          label: r'Seat R1-1, $25.00',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          hasTapAction: true),
    );
    // Let the button finish animating to its enabled colours: check what users see.
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });
}
