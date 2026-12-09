import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/statements/statement_actions.dart';
import 'package:pulse/features/statements/statements_screen.dart';
import 'package:pulse/features/tour/tour_progress.dart';
import 'package:pulse/features/transactions/tx_tile.dart';

/// Statement upload and the optional card, in the real app screens on an
/// iPhone simulator, slow enough to watch on the recording made by
/// .github/workflows/ios-statement-journey.yml. The only stand-in is the
/// Files picker: the synthetic two-account Mashreq NEO PDF (made-up names
/// and numbers, test/fixtures/statements/mashreq_neo_synthetic.pdf) is handed
/// to the same import the picker feeds.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Draw every frame, as the real app does: without this the simulator
  // keeps the launch screen up and the recording shows nothing.
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('statement upload, then set the card: per payment, in bulk, '
      'for a statement', (tester) async {
    PulseTheme.useGoogleFonts = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await CatalogService(
      db: db,
      bundled: () => rootBundle.loadString('assets/catalog/cards.json'),
    ).loadBundled();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tourKvProvider.overrideWithValue(MemoryKvStore()),
          analyticsProvider.overrideWithValue(NoopAnalytics()),
          sessionProvider.overrideWith((ref) {
            final s = SessionController(
              onboarded: true,
              connected: true,
              requireSignIn: false,
            );
            ref.onDispose(s.dispose);
            return s;
          }),
          databaseHolderProvider.overrideWith(() => DatabaseHolder(db, db)),
        ],
        child: const PulseApp(initialLocation: '/statements'),
      ),
    );

    Future<void> wait([int ms = 1200]) async {
      for (var t = 0; t < ms; t += 100) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> tap(Finder f, {int ms = 1200}) async {
      await tester.ensureVisible(f.first);
      await wait(300);
      await tester.tap(f.first);
      await wait(ms);
    }

    /// Scrolls the list until [f] is built (lists build lazily).
    Future<void> find_(Finder f) async {
      // Down the list first, then back up for a row already scrolled past.
      for (final dy in [-300.0, 300.0]) {
        for (var i = 0; i < 30 && f.evaluate().isEmpty; i++) {
          final list = find.byType(Scrollable);
          if (list.evaluate().isEmpty) break;
          await tester.drag(list.last, Offset(0, dy));
          await wait(300);
        }
      }
      expect(f, findsWidgets, reason: 'not on screen: $f');
    }

    ProviderContainer c() =>
        ProviderScope.containerOf(tester.element(find.byType(PulseApp)));

    await wait(3000);
    final repo = c().read(repositoryProvider);
    final card = await repo.addCard(
      catalogId: 'adcb-365-cashback',
      last4: '4321',
    );
    c().invalidate(myCardsProvider);
    await wait(800);

    // 1. Upload: the same import the Files picker feeds.
    final screen = tester.element(find.byType(StatementsScreen));
    final ok = await importStatementBytes(
      screen,
      screen as WidgetRef,
      bytes: base64Decode(_neoPdf),
      filename: 'Mashreq NEO statement.pdf',
    );
    expect(ok, isTrue);
    await wait(2500);
    final result = find.byKey(const Key('statement_result'));
    expect(
      find.descendant(of: result, matching: find.textContaining('Added 13')),
      findsOneWidget,
    );
    final sts = await repo.statements();
    expect(sts, hasLength(2), reason: 'one statement per account');
    expect(sts.every((s) => s.cardNotSet), isTrue);
    // A first statement fills the past: nothing is called missing.
    expect(find.text('Filled in'), findsWidgets);
    expect(find.text('No match yet'), findsNothing);
    await wait(2500);

    // 2. A whole statement: Set card on its row.
    final first = sts.firstWhere((s) => s.accountLabel.endsWith('1111'));
    await tap(find.byKey(Key('statement_set_card_${first.id}')));
    await tap(find.byKey(Key('paid_with_${card.id}')), ms: 2500);
    expect(find.byKey(Key('statement_set_card_${first.id}')), findsNothing);

    // 2b. Home asks about the other account it found, once; "Not now"
    // keeps a row there instead.
    GoRouter.of(tester.element(find.byType(Navigator).first)).go('/home');
    await wait(3000);
    expect(find.textContaining('Add this '), findsWidgets);
    await wait(2000);
    await tap(find.byKey(const Key('found_card_later')), ms: 1500);
    expect(find.byKey(const Key('found_cards_card')), findsOneWidget);
    await find_(find.byKey(const Key('found_cards_card')));
    await wait(2000);

    // 3. One payment: open it, Paid with, pick the card.
    GoRouter.of(tester.element(find.byType(Navigator).first)).go('/activity');
    await wait(2000);
    // The list shows the cleaned name, so look it up rather than guess it.
    final salaryTx = (await repo.transactions()).firstWhere(
      (t) => t.description.contains('Salary') || t.merchant.contains('Salary'),
    );
    // The payment's row, not the "Salary" filter chip above the list.
    Finder row(String m) =>
        find.descendant(of: find.byType(TxTile), matching: find.text(m));
    await find_(row(salaryTx.merchant));
    await tap(row(salaryTx.merchant), ms: 1500);
    await tap(find.byKey(const Key('tx_paid_with')));
    await tap(find.byKey(Key('paid_with_${card.id}')), ms: 2000);
    final salary = (await repo.transactions()).firstWhere(
      (t) => t.id == salaryTx.id,
    );
    expect(salary.cardId, card.id);
    Navigator.of(tester.element(find.byKey(const Key('tx_paid_with')))).pop();
    await wait(1500);

    // 4. Many payments: Select, pick three, Set card.
    await tap(find.byKey(const Key('activity_pick_toggle')));
    final all = await repo.transactions();
    // Three payments not yet on the card, picked by their own tick (names
    // can repeat across the two accounts).
    final rows = all.where((t) => t.cardId != card.id).take(3).toList();
    expect(rows, hasLength(3));
    for (final t in rows) {
      final tick = find.byKey(Key('tx_select_${t.id}'));
      await find_(tick);
      await tap(tick, ms: 600);
    }
    expect(find.text('Set card for 3'), findsOneWidget);
    await tap(find.byKey(const Key('activity_set_card')));
    await tap(find.byKey(Key('paid_with_${card.id}')), ms: 3000);
    final after = await repo.transactions();
    for (final t in rows) {
      expect(after.firstWhere((x) => x.id == t.id).cardId, card.id);
    }
    await wait(2000);
  });
}

/// test/fixtures/statements/mashreq_neo_synthetic.pdf
const _neoPdf =
    'JVBERi0xLjMKJZOMi54gUmVwb3J0TGFiIEdlbmVyYXRlZCBQREYgZG9jdW1lbnQgKG9wZW5zb3VyY2UpCjEgMCBvYmoKPDwKL0YxIDIgMCBSIC9GMiAzIDAgUgo+PgplbmRvYmoKMiAwIG9iago8PAovQmFzZUZvbnQgL0hlbHZldGljYSAvRW5jb2RpbmcgL1dpbkFuc2lFbmNvZGluZyAvTmFtZSAvRjEgL1N1YnR5cGUgL1R5cGUxIC9UeXBlIC9Gb250Cj4+CmVuZG9iagozIDAgb2JqCjw8Ci9CYXNlRm9udCAvWmFwZkRpbmdiYXRzIC9OYW1lIC9GMiAvU3VidHlwZSAvVHlwZTEgL1R5cGUgL0ZvbnQKPj4KZW5kb2JqCjQgMCBvYmoKPDwKL0NvbnRlbnRzIDEwIDAgUiAvTWVkaWFCb3ggWyAwIDAgNTk1LjI3NTYgODQxLjg4OTggXSAvUGFyZW50IDkgMCBSIC9SZXNvdXJjZXMgPDwKL0ZvbnQgMSAwIFIgL1Byb2NTZXQgWyAvUERGIC9UZXh0IC9JbWFnZUIgL0ltYWdlQyAvSW1hZ2VJIF0KPj4gL1JvdGF0ZSAwIC9UcmFucyA8PAoKPj4gCiAgL1R5cGUgL1BhZ2UKPj4KZW5kb2JqCjUgMCBvYmoKPDwKL0NvbnRlbnRzIDExIDAgUiAvTWVkaWFCb3ggWyAwIDAgNTk1LjI3NTYgODQxLjg4OTggXSAvUGFyZW50IDkgMCBSIC9SZXNvdXJjZXMgPDwKL0ZvbnQgMSAwIFIgL1Byb2NTZXQgWyAvUERGIC9UZXh0IC9JbWFnZUIgL0ltYWdlQyAvSW1hZ2VJIF0KPj4gL1JvdGF0ZSAwIC9UcmFucyA8PAoKPj4gCiAgL1R5cGUgL1BhZ2UKPj4KZW5kb2JqCjYgMCBvYmoKPDwKL0NvbnRlbnRzIDEyIDAgUiAvTWVkaWFCb3ggWyAwIDAgNTk1LjI3NTYgODQxLjg4OTggXSAvUGFyZW50IDkgMCBSIC9SZXNvdXJjZXMgPDwKL0ZvbnQgMSAwIFIgL1Byb2NTZXQgWyAvUERGIC9UZXh0IC9JbWFnZUIgL0ltYWdlQyAvSW1hZ2VJIF0KPj4gL1JvdGF0ZSAwIC9UcmFucyA8PAoKPj4gCiAgL1R5cGUgL1BhZ2UKPj4KZW5kb2JqCjcgMCBvYmoKPDwKL1BhZ2VNb2RlIC9Vc2VOb25lIC9QYWdlcyA5IDAgUiAvVHlwZSAvQ2F0YWxvZwo+PgplbmRvYmoKOCAwIG9iago8PAovQXV0aG9yIChhbm9ueW1vdXMpIC9DcmVhdGlvbkRhdGUgKEQ6MjAyNjEyMDgyMDEzNTErMDAnMDAnKSAvQ3JlYXRvciAoYW5vbnltb3VzKSAvS2V5d29yZHMgKCkgL01vZERhdGUgKEQ6MjAyNjEyMDgyMDEzNTErMDAnMDAnKSAvUHJvZHVjZXIgKFJlcG9ydExhYiBQREYgTGlicmFyeSAtIFwob3BlbnNvdXJjZVwpKSAKICAvU3ViamVjdCAodW5zcGVjaWZpZWQpIC9UaXRsZSAodW50aXRsZWQpIC9UcmFwcGVkIC9GYWxzZQo+PgplbmRvYmoKOSAwIG9iago8PAovQ291bnQgMyAvS2lkcyBbIDQgMCBSIDUgMCBSIDYgMCBSIF0gL1R5cGUgL1BhZ2VzCj4+CmVuZG9iagoxMCAwIG9iago8PAovRmlsdGVyIFsgL0FTQ0lJODVEZWNvZGUgL0ZsYXRlRGVjb2RlIF0gL0xlbmd0aCAxNTI2Cj4+CnN0cmVhbQpHYiIvJ2dKWyckJjpOSD5rYS9DcVdRIShVW3NhSG8rZigoYT9wVWVqXUVpaWEtKzpgYTEwTz46ZSJjR3UiX3E4TVdNRCI/PVJyK0sxWGVDNVZSbmlCcjhtVjdCRjwrSGlUUHBzKEQsSSo9Ik9TcShIVilBcTcsJHNiV2deMC4lXlQ0IyFRWjI6Wjo2YFloK0c3R1d0PjdJWS4+akxrI0QkIj46JHFLWy8xW3FDcDsuKFdlWV1tXCY8b1coPVgwLFBDKSgzWXQvYFowMFpXSzMjYjtjRy42ZEFOTiRPNmo3U2QpUGY5Z2csX3VHKXBRTVRUQlpLKFpnIUglVyRrOWctdGQqT2RyOmdWUkwxMEslRFdoQFMtcEw9cC1NbC5JYDIuL18xWUdiaTgiL1BjY1VXdU5jPkc6XEJwRzg4b2BvVUk9UGFbQG9KcHUmR05BXmJISFZQSicrYDwzXVtpbHBdb0siR11WUkArP2ItKVEyImlTVEIoIUYyP0tnMD9vRnJhKV1lLGRjLFg0XmxJQVhgLkwzTl43YDlNISlmZE5EOyhYcE1AVXFSUDdiO29gaEE/InJvSyVDazk2YSFiJE0lRGcmKVNZYz9TRTxkTz9oUlU8cWYwcypcNm09Q2Y5bF9qcDs4TTctS2dZUkZuRjk5NiJkLGlqOHBUMS5yJ3E9PG9pUFJBTC1fO2opQCZEITJLbEtrck5vTjxjQllBRj1pMi5tcTg0LkFoZHM5Lk4lQSVcWy1IUUtnZ1xrT01bZ0xATzU5UGdBaFtTNSNuUW5hdFA0aGhdblVKI09jUkxNNWAtNCgyW2JFaVo7TWhvJjskSEtjaSk+XylNKWtRdCNUNkRvJVxFZSQxZVpTTDwyLTpwLDRCZmE7PVwzSjxHbEAvOixpTS8jZzQ2ZC40IkRlMU5PIXMkNFxaTU5vOj1CUXFaOllxRVVfOmM9WEpmRk9jVEs3VVdZUmNGa3AzZy1PUjQnLEk3STdQPD1ANmhCaCksM1FOTCxiXWdrSmBKSHQoZy1NPExeOzFvaD0oR0hbJztvYVtMQ1smcT1XMTUqN2I0ZyFBJWs5PidMIl8+aWBXS2glMFp0KU9KP11sPSI3Q1FSOTc3YTFtb0gmJmYsZ1M7SjZTLiFDUFRVTDMkVDU1YidGQTAvInBFLS5uW18/Jl8kSUU0NW1uLzBCUjE/VzcxSlBqU2Zxa1dXTjA7cVBucU8tW2YhNFlec0k2O2VWaF9iNDVNYFZaMjApLkhOLmhCZVlzP0pDMDBgNGlIWykiUTpRPVopJERxOSZoTWJMJUZFLmdDaGUlLlNsa1ArWTZNUycsRUFZJ2lTNUoqRkswMiNqMUkmM18rMXRBVElwXloocEg3JHEwXkxLXzUqNmJtRVg+YG0iaFMiQyNPNjtZZVk9Zz1zOW1FRmdZc048QFopMEo9cSxQRUcpS15rS01RN10mJVIzPzc/KGJWUSJcTzdDWExCcDZDSHJcazcmO0c+XC9vW1pWL1xlJiI1MSVuJkJRSClBZVdmXl43Jl1DTGUpWCMmPlBGLyo2LF9MJGJcJllWWG9FVXJEPW1tJ1lANW1PQSpFWitGIkRhQjg4UzF0WE0nXHU3MzxXNixSOUxNSyt0IURGMSg5b3BcKlY7IkxFVVgxL0V1MWg9IUBeSD83LVFmRXNTUD5KKF1hUlFbZGpPJUg5UGRlWG9wOi8mOUQncDNGTUk/RkZMczosayc4JEtlY2NdPWlIPVgwWU1Xb3EwRmFvTyM6OV0pUGIhV3JNP0NaRjBfLigjInExcmgwOyRMaCUzTm84SjAqO3RnVDorOCJVXVQnPTtYTlZJQ0BwbU8wIUZVOFQuOTIwa0tnMjBAKUdlKlRhR1hjYW1aYnQ7OV5Jb1RITGI8JUhMLSYhOVxSV01pTyFTP21DTkg/Zm1yPjonbFVgXnVwPVp1aWVuPS9uMDdBJC8uW1c8JDVTOEMhSUouJ04rOnE2UyFlOHNOXnRWakxpLDJDJDMnL01tZUI+NiJJLyFyQ2RmMG1+PmVuZHN0cmVhbQplbmRvYmoKMTEgMCBvYmoKPDwKL0ZpbHRlciBbIC9BU0NJSTg1RGVjb2RlIC9GbGF0ZURlY29kZSBdIC9MZW5ndGggMTcyNgo+PgpzdHJlYW0KR2IiLydnTVliOCY6TWwrJSsoP0pPSlRYUjwqb3VxVShYOlhWMjA1VygnWSs8VTI7ZSRrdShJbmtOYjRRVi9CJEtBOCpEVkpaXSQyVkRNcS9MWmNuKi9kNmlWWyhcMEQhKyQpSStVLSIyXiZmZHEhb2JwO25bJUFnaDNJOGBybyM7QyEmdCI3JnI+MC80Rz5URDwoV0BYZSVHTWhpa0hXOGwiYCQ/SV9XbVlHNG9sVFBWPmhUWEI1T3Q0XyIuJkAyO2ZHbkdSajY0cmdLbzBnSE5kUVYibl8oMCtEcjBNQVV0MTxnVWFqOTV0P0d1ZksnVkckalZQI1srWzljX28xbUhGM2haWnA/QSltVS1Aa0JaW28nXj5FPihbVCplJ0NsMSlMV2wtaWQkRnBZXjpcIT5JS0FLZCtsSVBBPjpXJnRZaTFlPiN1Oi5lIlhjZCsiQUZmU09oaUVvW3RnL0dEZjdCP19HVSgwNEVwLkhJSzYwOiNcZ0hLSzMqMi5NQ2lEIToiWiZibVVCJTBPbWdCWGgvMUQyVWEtTXM/LlktV2A9QCprbGdERUxTVTckM0ItS2AsUE1wPXUlXiw3cjAjQUlCaWIoVVQ2aywiVWllXSo2aztETjorUkJYV05mdFRvUlBuWDEkZkdcWkttO2E3ZDRnczxjOGEzJTp1VDtGI0JmZXFIN205ZWgiOS0zKWEiaVMyJS84ISdiUXVsTzY6QmRANiRBWSpqPTMqPDFHT185K0hUa1I0NVNIMU0tKCw0ZUlgOkUlaC02MV5QQkRPKnNebV1pZCZVUjZrKDwtYl8hZGpUW0VKN3FxY18+R041LU1YQygyQU5pVmBBSyhUSmVzUEFsUGIkaTI2c0pVLTMwbE50Sk9RP10iKygxQDQ6Z0taR0BYNFBpZjshY248aHVlMzVSLkRoSS46KlV0UFdlV0hlO1ApR1FYPUxvI3MwW0VdOGZcKGM0QXIxOCsyITZRQS0+WENZYlksRlNBZXRXc2tBUj90UTxLYTdBTVhJTT4rdDhqdFModVBCS2VdZ2ZEZzgvU1YwSm00VjBKbTRWMEY+K1ssQEBaUzVaJDxnU1FsQC49TnBDOzo0ckc5NTM6XWcqQyQ6KG5ibFI4Ni5HImswJjFYa3MtOSMtcz5IMTNpN3BqZXRVcGpGaWxwRDUuSj1YNTh0VHBtJHQ1PUdPMExSaicmQUsoZ2A2QkdrS2tdZisuVERDXUlFLnBbXENOY1hZLlhBPW5fT1g2TVBwZVJPdCVmX25sQ2dGZWZfMDoocThcL0xdTDhfQVtXXG8lS2gpYURhJTtKMTByRjxfYldsZHNtLW5TWFlxOzlfVj1OUmkkQWtGNycsPjEyRT82dSlSOidgQ3NUUD5zUT1UTWl1L2hUIlExb0BNc2I4Lk1NcTY7KltXQ0RfPUFgQFJwWTBDOkdHXSgzV2ZkTGhkRSVuby0qWGtkVGlVUVQyVkAxZ0JUZipAUiJnQjA3NjpPZyFVTURfQ1lnb2ZnNCxXMyZtWUdRUEQxakVUMicpPjpOOzlMUGgrQUsmbmkuVCdgWDZLbGs2VV1kTEMqUj03MW9DY1JKVVpuaT1BcWFcJE9ELjhwQlwxPzFZXkhKRFdSWzduXTE4YDMmcnFPaVlrNS9lZXQ0aj8uMm5LU0pJMU9LTkEodFpGTUY1XkVGIjRPRFY1XC1uP15LVFFyWHFub2xkSUhxOyVPXCgrMk5XTG9JP29sYyN0P0djVU0rL1tzQFB0UzQoVlIsMyhVTE9Fc1tnTUNFY1AzVGYtP0JJRD1jJSNTYGlFVDE1Pjc6LCdZJElmYy9HMlg3LkE+LiIsUTRfS2RkKU5kTFNQLG9TYmVSUkg8JTg0KD0jYXFIRU5UcGdsLjs5VDoncG1xSSFvb25uZWFcRkE6OUJzNUhrWG0iS2tlQ0pzRDhLLz8jcmhQUERtclshdGZgKj05czRya3M3U2Q2TEgpWmkrKm8yLHJVLDEpR15nR2QnO3MnIlMhI2kmNSpPY25dS0QqJy1gbiU7LFZwPDFtQ2hjVz5rYmFwKVhFRjBGbiplUm1wNGpCZ0Q+WXNdJUYtQiQsaUE8U1AmZCslclVELlpuLFUiQTlVUEZJPnJBSlBQQlBLQD1BUl5QcFo1PTRlVys9citralMvSzRxTVcjOjgpRzpmP1c7QWFyJjhZWTo2bDA/XkUnXUloUz5tWVlpZkZhKEI3JCU9VmMkNjsoMHFiSGV1RjlARkZZRUNIPz5LYSdWWzQ0QT0tN209cD9gdCxDaGlAakFjaSpzdTFsJFl+PmVuZHN0cmVhbQplbmRvYmoKMTIgMCBvYmoKPDwKL0ZpbHRlciBbIC9BU0NJSTg1RGVjb2RlIC9GbGF0ZURlY29kZSBdIC9MZW5ndGggNTI2Cj4+CnN0cmVhbQpHYXRuIWJBUSZnJjRRP2hNUyFcVl9EX0A5UVssXE8sWEFjWkVbIj9yPkRZMS1XZTE0Nl9tKCspI19HSDEsc2BaLl9gTld0N1VhPD9QKDI8Z1FQbFswJD5QVSZLTl8tOmFGPCtxM3VkMUthWFYvbzovTmtTLzghUDcpNnNKKElSVC4qZDVLdU1IZkt1KmE9N2s9P2BaKFZqJE50JiFdQk1CaSo8Y2lbTFNJXGRXb3IiYVhdYlQyR2JIU1pOOSxFNktMNjlAb040YVpKV19VNSJpQjxtPVsraVVSTnMnJVUnLXVsQGZQIlJYLzg4JEozblldPVs7UDU3KzleMyNQcT5dOVMhQiNBb0lWai0iL19cVU5vTTI2TE1jSElubDhXUVJwRmImYEQ8UGNRN0cyY2A8TlZkOnUxR1cpIi1aT3NYSGc0YlU/aEk0amZfPmNzMT80NSImXT4sRylsTjJRPVc5Y3QvWV1jK1pHcmVpWEAxNkJaIihqXV1COl1vM2NNLjFuSHM2NFw5PS5rLyZQa2c/LlU6TUNnJCJJUCtUIU9zZFdsTGlIKEFAUFJ1UzY1TFVYLlYhVypBSTYvTlAkXD9xX2UpcS8sK2xDLUhoUlcjX040cG4hI0dbP2VzN0pRO1FrQDE0Yj9TIlY0SmJDIl9GRmoqZUwmKFlCWWw5Zjs7RnQ6VkpbOSIzYChnXn4+ZW5kc3RyZWFtCmVuZG9iagp4cmVmCjAgMTMKMDAwMDAwMDAwMCA2NTUzNSBmIAowMDAwMDAwMDYxIDAwMDAwIG4gCjAwMDAwMDAxMDIgMDAwMDAgbiAKMDAwMDAwMDIwOSAwMDAwMCBuIAowMDAwMDAwMjkyIDAwMDAwIG4gCjAwMDAwMDA0OTYgMDAwMDAgbiAKMDAwMDAwMDcwMCAwMDAwMCBuIAowMDAwMDAwOTA0IDAwMDAwIG4gCjAwMDAwMDA5NzIgMDAwMDAgbiAKMDAwMDAwMTIzMyAwMDAwMCBuIAowMDAwMDAxMzA0IDAwMDAwIG4gCjAwMDAwMDI5MjIgMDAwMDAgbiAKMDAwMDAwNDc0MCAwMDAwMCBuIAp0cmFpbGVyCjw8Ci9JRCAKWzxkZjliMmZkM2Q5NzQzZjljNzAwYzNkZDU2MjM2ZTQxOT48ZGY5YjJmZDNkOTc0M2Y5YzcwMGMzZGQ1NjIzNmU0MTk+XQolIFJlcG9ydExhYiBnZW5lcmF0ZWQgUERGIGRvY3VtZW50IC0tIGRpZ2VzdCAob3BlbnNvdXJjZSkKCi9JbmZvIDggMCBSCi9Sb290IDcgMCBSCi9TaXplIDEzCj4+CnN0YXJ0eHJlZgo1MzU3CiUlRU9GCg==';
