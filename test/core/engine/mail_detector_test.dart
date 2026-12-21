// Transaction-mail detector (#511). Every email here is SYNTHETIC: made-up
// senders' mail shapes, amounts, order and invoice numbers.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/mail_detector.dart';

final _at = DateTime(2026, 12, 10, 9);

MailDetection _d(String from, String subject, String body, {DateTime? at}) =>
    detectMail(from: from, subject: subject, body: body, receivedAt: at ?? _at);

void main() {
  group('kinds', () {
    final cases = <(String, String, String, MailKind, String, int?, String?)>[
      (
        'Anthropic, PBC <invoice+statements@stripe.com>',
        'Your receipt from Anthropic, PBC #2000-1111',
        'Receipt from Anthropic, PBC\nAmount paid \$20.00\nDate paid December 10, 2026\n'
            'Claude Pro  \$20.00\nSubtotal \$20.00\nTotal \$20.00\nVisa - 4242',
        MailKind.receipt,
        'Anthropic',
        2000,
        'USD',
      ),
      (
        'Tesla <no-reply@tesla.com>',
        'Your Premium Connectivity subscription has been renewed',
        'Hi,\nYour Premium Connectivity subscription has been renewed.\n'
            'Amount charged: AED 39.00\nNext billing date: 10 January 2027',
        MailKind.subscriptionRenewal,
        'Tesla',
        3900,
        'AED',
      ),
      (
        'Netflix <info@account.netflix.com>',
        'Your membership will renew on 15 December',
        'Just a reminder: your Standard plan will renew on 15 December 2026.\n'
            'You will be charged AED 45.00 to your card ending 1111.',
        MailKind.renewalReminder,
        'Netflix',
        4500,
        'AED',
      ),
      (
        'Amazon.ae <order-update@amazon.ae>',
        'Your Amazon.ae order #403-1234567-7654321',
        'Thanks for your order!\nOrder #403-1234567-7654321\n'
            'Item subtotal: AED 120.00\nShipping: AED 0.00\nVAT: AED 6.00\nOrder total: AED 126.00',
        MailKind.order,
        'Amazon',
        12600,
        'AED',
      ),
      (
        'du <billing@du.ae>',
        'Your du bill is ready',
        'Your bill for November is ready.\nAmount due: AED 312.45\nDue date: 20/12/2026',
        MailKind.invoice,
        'du',
        31245,
        'AED',
      ),
      (
        'Careem <no-reply@careem.com>',
        'Your refund has been processed',
        'We have processed a refund of AED 18.50 to your card.\nOrder ref 99881',
        MailKind.refund,
        'Careem',
        1850,
        'AED',
      ),
      (
        'Acme Store <orders@acme-shop.example>',
        'Thank you for your purchase',
        '<html><body><table><tr><td>Subtotal</td><td>\$40.00</td></tr>'
            '<tr><td>Tax</td><td>\$3.20</td></tr><tr><td><b>Total</b></td>'
            '<td>\$43.20</td></tr></table></body></html>',
        MailKind.receipt,
        'Acme Store',
        4320,
        'USD',
      ),
      (
        'Spotify <no-reply@spotify.com>',
        'Your free trial ends in 3 days',
        'Your Premium trial ends on 13 December. After that you will be charged AED 21.99/month.',
        MailKind.renewalReminder,
        'Spotify',
        2199,
        'AED',
      ),
      (
        'PayPal <service@paypal.com>',
        'Receipt for your payment to Example Games Ltd',
        'You sent a payment of \$15.00 USD to Example Games Ltd.\nTransaction ID: 1AB23456CD',
        MailKind.receipt,
        'Example Games',
        1500,
        'USD',
      ),
      (
        'طلبات <no-reply@talabat.com>',
        'تم تأكيد طلبك',
        'شكرا لطلبك\nالمجموع: 54.00 درهم',
        MailKind.order,
        'Talabat',
        5400,
        'AED',
      ),
    ];
    for (final (from, subj, body, kind, merchant, amount, cur) in cases) {
      test('$subj -> ${kind.wire}', () {
        final d = _d(from, subj, body);
        expect(d.kind, kind, reason: d.reason);
        expect(d.merchant, merchant);
        expect(d.amountMinor, amount);
        expect(d.currency, cur);
      });
    }
  });

  group('not transactions', () {
    final cases = <(String, String, String)>[
      (
        'Shop <news@shop.example>',
        '50% off everything this weekend only',
        'Shop now! Total savings up to AED 200.',
      ),
      (
        'Google <no-reply@accounts.google.com>',
        'Your verification code',
        'Your verification code is 123456.',
      ),
      (
        'Amazon.ae <shipment-tracking@amazon.ae>',
        'Your package has shipped',
        'Your order #403-1 is on its way. Track your package.',
      ),
      (
        'Medium Daily Digest <noreply@medium.com>',
        'Stories for you',
        'Read more. Manage your subscription. Unsubscribe.',
      ),
      (
        'Netflix <info@account.netflix.com>',
        'Your payment was declined',
        'We could not process your payment of AED 45.00. Update your payment method.',
      ),
    ];
    for (final (from, subj, body) in cases) {
      test(subj, () {
        final d = _d(from, subj, body);
        expect(d.kind, MailKind.notTransaction, reason: d.reason);
      });
    }
  });

  test('bank mail is a bank alert or a statement', () {
    final a = _d(
      'Emirates NBD <alerts@emiratesnbd.com>',
      'Credit Card Transaction Alert',
      'Your credit card ending 1234 was used for AED 73.50 at CLAUDE.AI SUBSCRIPTION on 10/12/2026.',
    );
    expect(a.kind, MailKind.bankAlert);
    final s = _d(
      'Some Bank <estatements@somebank.example>',
      'Your credit card statement is ready',
      'Your statement for November is attached.\nStatement balance: AED 1,250.00\n'
          'Minimum due: AED 62.50\nPayment due date: 20/12/2026',
    );
    expect(s.kind, MailKind.statement);
    expect(s.amountMinor, 125000);
    expect(s.dueDate, DateTime(2026, 12, 20));
    // No amount, no transaction: "your statement is ready" alone.
    final bare = _d(
      'Some Bank <estatements@somebank.example>',
      'Your e-statement is ready',
      'Log in to view your statement.',
    );
    expect(bare.kind, MailKind.notTransaction);
  });

  group('more phrasings', () {
    final cases = <(String, String, String, MailKind, int?)>[
      (
        'Uber Eats <uber.eats@uber.com>',
        'Your order from Example Burgers',
        'Thanks for ordering, Sam\nOrder total AED 64.00\nPaid with Visa ••••1234',
        MailKind.order,
        6400,
      ),
      (
        'شاهد <billing@shahid.example>',
        'تم تجديد اشتراكك',
        'تم تجديد اشتراكك الشهري بنجاح\nالمبلغ: 35.00 درهم',
        MailKind.subscriptionRenewal,
        3500,
      ),
      (
        'Example Store <news@examplestore.example>',
        'Order now and get 20% off',
        'Shop now. Sale ends Sunday. Prices from AED 20.',
        MailKind.notTransaction,
        null,
      ),
      (
        'Example Gym <billing@examplegym.example>',
        'Your membership will be renewed on 1 January',
        'Your annual membership will be renewed on 1 January 2027 for AED 2,400.00.',
        MailKind.renewalReminder,
        240000,
      ),
      (
        'Example Airline <noreply@exampleair.example>',
        'Your e-ticket receipt',
        'Booking reference ABC123\nFare AED 800.00\nTaxes AED 120.00\nTotal charged AED 920.00',
        MailKind.receipt,
        92000,
      ),
    ];
    for (final (from, subj, body, kind, amount) in cases) {
      test(subj, () {
        final d = _d(from, subj, body);
        expect(d.kind, kind, reason: d.reason);
        if (amount != null) expect(d.amountMinor, amount);
      });
    }
  });

  test('a renewal reminder carries its due date', () {
    final d = _d(
      'Netflix <info@account.netflix.com>',
      'Your membership will renew on 15 December',
      'Your plan will renew on 15 December. You will be charged AED 45.00.',
    );
    expect(d.dueDate, DateTime(2026, 12, 15));
  });

  test('merchant names are cleaned', () {
    expect(
      mailMerchant('"Acme Inc. via Stripe" <receipts@stripe.com>', '', ''),
      'Acme',
    );
    expect(
      mailMerchant(
        'Paddle <help@paddle.com>',
        'Your receipt from Notion Labs',
        '',
      ),
      'Notion Labs',
    );
    expect(
      mailMerchant('noreply <noreply@mail.example-shop.com>', '', ''),
      'Example-shop',
    );
    expect(
      mailMerchant('The Spotify Team <no-reply@spotify.com>', '', ''),
      'Spotify',
    );
    expect(mailMerchant('Billing <billing@openai.com>', '', ''), 'OpenAI');
  });

  test('bank descriptors for a shop', () {
    expect(descriptorAliasesFor('Anthropic'), contains('claude ai'));
    expect(descriptorAliasesFor('Tesla'), contains('tesla'));
    expect(descriptorAliasesFor('Some Café'), isEmpty);
  });

  group('is money moving (#511 held-out causes)', () {
    MailKind kind(String from, String subject, String body) =>
        _d(from, subject, body).kind;

    test('a price shown but nothing charged is not a transaction', () {
      expect(
        kind(
          'Stayfinder <noreply@stayfinder.example>',
          'Reservation confirmation #77120',
          'Total for stay AED 1,450.00\nPayment will be collected at the hotel.',
        ),
        MailKind.notTransaction,
      );
      expect(
        kind(
          'Streamly <no-reply@streamly.example>',
          'Your price is changing',
          'Your plan price will change to AED 26.99/month from your next billing date.',
        ),
        MailKind.notTransaction,
      );
      expect(
        kind(
          'Streamly <no-reply@streamly.example>',
          'Your free trial is ending',
          'Choose a plan from AED 24.99/month. You won\'t be charged unless you choose a plan.',
        ),
        MailKind.notTransaction,
      );
      expect(
        kind(
          'Rides <noreply@rides.example>',
          'Your trip to the airport is coming up',
          'Estimated fare AED 95.00. You will be charged after the ride.',
        ),
        MailKind.notTransaction,
      );
      expect(
        kind(
          'Sam Lee <sam.lee.example@gmail.com>',
          'Fwd: Your ride receipt',
          'Total AED 41.50\nPaid by card',
        ),
        MailKind.notTransaction,
      );
    });

    test('paid, or charged on a set date, still is', () {
      expect(
        kind(
          'Stayfinder <noreply@stayfinder.example>',
          'Reservation confirmation #77121',
          'Prepaid rate. Total paid AED 1,450.00\nCity tax payable at the hotel: AED 30.',
        ),
        MailKind.receipt,
      );
      expect(
        kind(
          'Calmly <hello@calmly.example>',
          'Your trial is almost over',
          'Your plan starts automatically at 39.00 AED/month after your trial ends on 5 Jan 2027.',
        ),
        MailKind.renewalReminder,
      );
    });

    test('the total paid, not a subtotal, line or rate', () {
      int? amount(String body, {String subject = 'Your receipt'}) =>
          _d('Shop <orders@shop.example>', subject, body).amountMinor;
      expect(
        amount('Order total £38.47\nCollect fee £3.00\nTotal paid £41.47'),
        4147,
      );
      expect(
        amount(
          'Total Price ₹2,398\nCoupon −₹100\nFee ₹89\nAmount Payable ₹2,387',
        ),
        238700,
      );
      expect(amount('Amount: 25.00 AED + VAT 1.25 AED = 26.25 AED'), 2625);
      expect(
        amount(
          'Super 98 47.24 L AED 3.08/L 145.50\nNet amount incl. VAT 145.31',
        ),
        14531,
      );
      expect(
        amount(
          '<table><tr><td>Shirt</td><td><del>AED 950.00</del> AED 570.00</td></tr>'
          '<tr><td>You saved</td><td>AED 380.00</td></tr>'
          '<tr><td>Total</td><td>AED 570.00</td></tr></table>',
        ),
        57000,
      );
      expect(amount('Total / الإجمالي (AED) 1,270.75'), 127075);
    });

    test('bank alerts from banks outside the list name the shop', () {
      final d = _d(
        'Example Bank <alerts@examplebank.com>',
        'Transaction alert',
        'Your card ending 5512 was used for QAR 245.00 at LULU HYPERMARKET on 03 Dec 2026.',
      );
      expect(d.kind, MailKind.bankAlert);
      expect(d.merchant, 'LULU HYPERMARKET');
      expect(d.amountMinor, 24500);
    });

    test('due date is the labelled one, in any common format', () {
      DateTime? due(String body) =>
          _d('Telco <ebill@telco.example>', 'Your bill is ready', body).dueDate;
      expect(
        due(
          'For the period 21 Sep 2026 to 20 Oct 2026\nAmount due: AED 99.00\nPayment due date: 10 Nov 2026',
        ),
        DateTime(2026, 11, 10),
      );
      expect(
        due('Amount due: Rs. 1179.82\nDue date: 13-Nov-2026'),
        DateTime(2026, 11, 13),
      );
      expect(
        due('Total amount payable ₹1,178.82\nPay by 15-11-2026'),
        DateTime(2026, 11, 15),
      );
    });
  });

  test('never throws', () {
    final d = _d('', '', '');
    expect(d.kind, MailKind.notTransaction);
  });
}
