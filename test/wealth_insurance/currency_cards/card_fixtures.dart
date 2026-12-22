import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:pulse/data/local/database.dart';

/// Synthetic cards for the billing-currency tests (#581). Nothing here is a
/// real product: the issuers and terms are made up.

/// An Indian cashback card: 5% on groceries up to ₹1,000 cashback a calendar
/// month, 1% on the rest, a ₹500 annual fee waived at ₹2,00,000 spend a
/// year. [currencyInCatalog] puts INR in the catalog entry (the card is then
/// INR whatever its account says).
Future<void> insertInrCatalogCard(
  PulseDatabase db, {
  String id = 'test-in-cashback',
  bool currencyInCatalog = true,
  double groceriesRate = 0.05,
}) => db
    .into(db.catalogCards)
    .insert(
      CatalogCardsCompanion.insert(
        id: id,
        issuer: 'Sample Bank India',
        name: 'Rupee Cashback',
        network: const Value('visa'),
        annualFeeMinor: const Value(50000),
        rewardStructure: Value(
          jsonEncode({
            'unit': 'cashback',
            'currency': ?(currencyInCatalog ? 'INR' : null),
            'point_value_aed': 1,
            'base_rate': 0.01,
            'cap_cycle': 'calendar',
            'rules': [
              {
                'name': 'Groceries',
                'categories': ['groceries'],
                'rate': groceriesRate,
                'monthly_cap_units': 1000,
              },
            ],
            'excluded_categories': ['fees', 'cc_payment', 'transfer'],
          }),
        ),
        perks: Value(
          jsonEncode({
            'fee_waiver': {
              'spend_minor': 20000000,
              'period': 'year',
              'text': 'Spend 2 lakh rupees a year to waive it',
            },
          }),
        ),
      ),
    );

/// A UAE cashback card: 4% on groceries up to AED 300 a calendar month, an
/// AED 300 annual fee waived at AED 50,000 spend a year.
Future<void> insertAedCatalogCard(
  PulseDatabase db, {
  String id = 'test-ae-cashback',
}) => db
    .into(db.catalogCards)
    .insert(
      CatalogCardsCompanion.insert(
        id: id,
        issuer: 'Sample Bank UAE',
        name: 'Dirham Cashback',
        network: const Value('visa'),
        annualFeeMinor: const Value(30000),
        rewardStructure: Value(
          jsonEncode({
            'unit': 'cashback',
            'point_value_aed': 1,
            'base_rate': 0.01,
            'cap_cycle': 'calendar',
            'rules': [
              {
                'name': 'Groceries',
                'categories': ['groceries'],
                'rate': 0.04,
                'monthly_cap_units': 300,
              },
            ],
            'excluded_categories': ['fees', 'cc_payment', 'transfer'],
          }),
        ),
        perks: Value(
          jsonEncode({
            'fee_waiver': {
              'spend_minor': 5000000,
              'period': 'year',
              'text': 'Spend AED 50,000 a year to waive it',
            },
          }),
        ),
      ),
    );

/// A wallet card on [catalogId] with its own account [accountId], billed in
/// [currency] as the account says.
Future<void> insertOwnedCard(
  PulseDatabase db, {
  required String accountId,
  required String catalogId,
  required String last4,
  String currency = 'AED',
}) async {
  await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          id: accountId,
          type: 'credit_card',
          name: 'Card $last4',
          institution: const Value('Sample Bank'),
          last4: Value(last4),
          currency: Value(currency),
          creditLimitMinor: const Value(5000000),
        ),
      );
  await db
      .into(db.userCards)
      .insert(
        UserCardsCompanion.insert(
          id: 'uc-$accountId',
          catalogCardId: catalogId,
          accountId: Value(accountId),
        ),
      );
}

var _n = 0;

/// A card payment of [minor] in [currency] on [accountId].
Future<void> insertSpend(
  PulseDatabase db, {
  required String accountId,
  required int minor,
  required String currency,
  required DateTime at,
  String category = 'groceries',
  String merchant = 'SAMPLE MART',
  List<String> tags = const [],
}) => db
    .into(db.transactions)
    .insert(
      TransactionsCompanion.insert(
        id: 'tx-${_n++}',
        accountId: accountId,
        amountMinor: minor,
        currency: Value(currency),
        direction: 'debit',
        postedAt: at,
        source: 'manual',
        categoryId: Value(category),
        merchantRaw: Value(merchant),
        merchantNormalized: Value(merchant),
        tags: Value(jsonEncode(tags)),
      ),
    );
