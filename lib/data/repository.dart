import 'dart:typed_data';

import '../core/engine/nw_history.dart';
import '../core/engine/pay_cycle.dart';
import 'api/api_exception.dart';
import 'digit_suggestion.dart';
import 'insights.dart';
import 'models.dart';
import 'local/splits_store.dart' show GroupAmounts, NewGroupMember;
import 'rules.dart';
import 'statements.dart';

/// Data access contract. [MockPulseRepository] is the demo default;
/// [ApiPulseRepository] talks to the backend. UI only sees this interface.

/// Stands for "cash" wherever a card or account is picked: repositories map
/// it to their cash pot (made on first use).
const cashAccountKey = 'cash';

abstract class PulseRepository {
  // ---- transactions ------------------------------------------------------

  Future<List<Transaction>> transactions();

  /// Cursor-paginated listing, newest first. Pass the previous page's
  /// [TxPage.nextCursor] to continue.
  Future<TxPage> transactionsPage({String? cursor, int limit = 50});

  /// Sets the category of one transaction. [remember] also creates a
  /// merchant rule server-side; the UI asks first and uses [saveRule].
  /// [byYou] says the person chose it (the default): it is then shown as
  /// theirs ("You set this") and later detection keeps it. An automatic
  /// change (on-device review, demo data) or an Undo back to a detected
  /// category passes false.
  Future<Transaction> recategorise(
    String txId,
    SpendCategory category, {
    bool remember = false,
    bool byYou = true,
  });

  /// Marks transactions reviewed (or not). Repositories without a ledger of
  /// their own ignore it.
  Future<void> setReviewed(Iterable<String> txIds, bool reviewed);

  /// Answers "is this money moving between my own accounts?" for a line
  /// flagged as an own-account transfer or card bill payment. Yes keeps it out
  /// of spending; no counts it as the spending it was captured as. Either way
  /// the line and its other leg are reviewed.
  Future<void> resolveTransfer(String txId, {required bool isTransfer});

  Future<Transaction> addManualTransaction({
    required String merchant,
    required double amount,
    required SpendCategory category,
    DateTime? date,
    String? note,

    /// The card or account it was paid with; null (or [cashAccountKey]) is
    /// cash. Optional: nothing asks for it.
    String? accountId,

    /// The currency [amount] was paid in (#633): `AED` or `INR`, picked on
    /// the form or said ("500 rupees"). Null is the home currency. The
    /// payment is kept in it; totals count it at today's rate, and a card
    /// that bills in another currency shows its estimated charge until the
    /// bank's own figure arrives.
    String? currency,
  });

  /// Logs a card bill paid by hand: a payment into card [accountId] of
  /// [amount] on [date] (today when null). A payment of the same amount
  /// already on that card within five days (from a bank text, an email or
  /// an earlier tap) is that payment, so nothing new is added and the
  /// result says so. A text or email that arrives later for a payment
  /// logged here merges into it instead of adding a second one.
  Future<MarkPaidResult> markCardPaid({
    required String accountId,
    required double amount,
    DateTime? date,
  });

  /// Puts payments on the card or account they were paid with (one payment,
  /// many selected, or a whole statement's). Optional and undoable by setting
  /// it again. [accountId] may be [cashAccountKey]. Returns how many moved.
  Future<int> setPaymentsCard(List<String> txIds, String accountId);

  /// Sets the card a statement is for: its payments that Pulse could not
  /// place move onto it. Returns how many moved.
  Future<int> setStatementCard(String statementId, String accountId);

  /// "Start fresh": takes out the payments a statement added (for every
  /// account in its file); the statement stays. Returns how many.
  Future<int> removeStatementPayments(String statementId);

  /// Saves (or clears, when empty) your note on a payment.
  Future<void> setTransactionNote(String txId, String? note);

  /// Removes a payment from every total. Only on-device ledgers delete.
  Future<void> deleteTransaction(String txId);

  /// Brings back a payment removed by [deleteTransaction] (undo).
  Future<void> restoreTransaction(String txId);

  /// Fixes what Pulse captured: the name, the amount and the day. The amount
  /// is in [currency] (#633), the home currency when null. Only what is
  /// given changes. The payment is then marked as edited by you
  /// (and reviewed), so a later alert, email or statement line for the same
  /// purchase keeps your fix instead of writing over it. Returns what puts
  /// it back ([undoTransactionEdit]). Only on-device ledgers edit.
  Future<TxEditUndo> editTransaction(
    String txId, {
    String? merchant,
    double? amount,
    DateTime? date,
    String? currency,
  });

  /// Undo of [editTransaction]: the payment exactly as it was before.
  Future<void> undoTransactionEdit(TxEditUndo undo);

  /// The salary you entered by hand, if any. It feeds cash flow until a
  /// salary credit is detected, which then confirms or updates it.
  Future<ManualSalary?> manualSalary();

  /// Sets (or clears, with null) the manual salary.
  Future<void> setManualSalary(ManualSalary? salary);

  /// The payday the budget runs on, and where it came from. Without one,
  /// budgets run on the calendar month.
  Future<PayCycleInfo> payCycle();

  /// Fixes the payday (1 to 31; 1 is the calendar month on purpose), or
  /// hands it back to Pulse to work out (null).
  Future<void> setPayCycleDay(int? day);

  /// Adds dated payments from an imported sheet. Ones already imported
  /// (same day, amount, name and category) are skipped, so importing the same
  /// file twice changes nothing; so are ones Pulse already has from a bank.
  /// [skip] leaves out rows the person unticked in the preview; [force] adds
  /// rows the preview called duplicates but the person says are new. Both
  /// hold indexes into [txs]. Returns how many were added. Only the
  /// on-device ledger takes them; others add none.
  Future<int> importTransactions(
    List<ImportedTransaction> txs, {
    Set<int> skip = const {},
    Set<int> force = const {},
  }) async => 0;

  /// What [importTransactions] would do with each row, in order, without
  /// writing anything: the preview's "new" and "already in Pulse" marks.
  Future<List<ImportCheck>> checkImport(List<ImportedTransaction> txs) async =>
      [for (final _ in txs) const ImportCheck(ImportVerdict.add)];

  // ---- budget & categories ------------------------------------------------

  Future<BudgetOverview> budgetOverview();

  /// Default and custom categories.
  Future<List<SpendCategory>> categories();
  Future<SpendCategory> createCategory({
    required String name,
    CategoryKind kind = CategoryKind.expense,
    String? iconKey,
  });

  /// Changes the glyph of a custom category. Returns the updated category.
  Future<SpendCategory> setCategoryIcon(SpendCategory category, String iconKey);

  /// Monthly budget for [category] (this month onwards). 0 clears it.
  Future<void> setBudget(SpendCategory category, double monthly);

  /// Renames a custom category. Past payments in it show the new name.
  /// Default categories keep their names.
  Future<SpendCategory> renameCategory(SpendCategory category, String name);

  /// Hides a category from every picker and the budget plan (or shows it
  /// again). Payments already in it keep it.
  Future<void> setCategoryHidden(String categoryId, bool hidden);

  /// The categories [setCategoryHidden] took out of [categories].
  Future<List<SpendCategory>> hiddenCategories();

  // ---- automations --------------------------------------------------------

  Future<List<AutomationRule>> rules();

  /// Creates [rule] (its id is ignored) and applies it to past transactions.
  Future<AutomationRule> saveRule(AutomationRule rule);
  Future<void> deleteRule(String id);

  // ---- cards & wealth -----------------------------------------------------

  Future<List<CreditCard>> myCards();
  Future<List<CreditCard>> cardCatalog();

  /// Creates a card the catalog does not list ("I can't find my card"), on
  /// this device only. Its rewards are not tracked (no earn rates are known).
  Future<CreditCard> addCustomCatalogCard({
    required String issuer,
    required String name,
  });

  /// Adds a card from the catalog to the wallet. On-device only.
  Future<CreditCard> addCard({
    required String catalogId,
    required String last4,
    double? limit,
    int? statementDay,
    int? dueDay,
    double owed = 0,
    int? expiryMonth,
    int? expiryYear,
  });

  /// Removes a card from the wallet (its transactions stay).
  Future<void> removeCard(String id);

  /// Replaces a card's editable details. An empty value clears that detail
  /// (the next statement can fill it again).
  Future<void> updateCardDetails(
    String accountId, {
    String? last4,
    double? limit,
    int? statementDay,
    int? dueDay,
  });

  /// Sets the last four digits of a card and replays alerts that were waiting for it.
  Future<void> setCardLast4(String accountId, String last4);

  /// Alerts waiting on card digits that a digit-less card could own.
  Future<List<DigitSuggestion>> digitSuggestions();

  /// Adds a bank account, wallet or cash pot with an opening balance.
  /// [balance] is in [currency], the account's own currency (AED or INR,
  /// #632); its balance and payments are shown in it.
  Future<BankAccount> addBankAccount({
    required String bank,
    required String name,
    required BankAccountKind kind,
    String? last4,
    double balance = 0,
    String currency = 'AED',
  });

  /// Adds something you own (property, gold, deposits, stocks...).
  /// [value] is in [currency] (AED or INR, #543); a loan or debt is kept in
  /// AED.
  Future<Asset> addAsset({
    required String name,
    required AssetKind kind,
    required double value,
    String currency = 'AED',
  });

  /// Renames an [Asset] with `editable` set and sets its value (for an
  /// account, its balance from now on). [value] is in [currency]; only a
  /// manual holding keeps a currency other than AED.
  Future<void> updateAsset(
    String id, {
    required String name,
    required double value,
    String currency = 'AED',
  });

  /// Removes an [Asset] with `editable` set. An account's transactions stay.
  Future<void> deleteAsset(String id);

  /// How many past transactions [rule] would match, and how many of those
  /// it would change. Null when the repository cannot say.
  Future<RulePreviewSummary?> previewRule(AutomationRule rule);

  /// Bank accounts and wallets (not credit cards).
  Future<List<BankAccount>> bankAccounts();

  /// Cards ranked for a purchase, best first (`/v1/rewards/best-card`).
  Future<List<BestCardPick>> bestCard(SpendCategory category, double amount);

  /// The terms of a loan added with [addAsset] (kind, lender, rate, monthly
  /// payment, dates). Null when [id] is not such a loan or the repository
  /// keeps no terms.
  Future<LoanDetails?> loanDetails(String id);

  /// Saves the terms of loan [id]. An empty field clears that term.
  Future<void> saveLoanDetails(String id, LoanDetails details);

  Future<NetWorth> netWorth();
  Future<List<Asset>> assets();

  /// Brings back a card taken out by [removeCard] (undo).
  Future<void> restoreCard(String id);

  /// Your own name for a card ("Travel card"). Empty or null clears it and
  /// the card goes back to its product name.
  Future<void> setCardNickname(String accountId, String? nickname);

  /// Cards and accounts Pulse made up from alerts or statements ("Card ending
  /// 1234") that are not in your wallet. Removing one (with [deleteAsset] on
  /// `account:<id>`) keeps its payments.
  Future<List<SpottedAccount>> spottedAccounts();

  /// Brings back something [deleteAsset] removed (undo).
  Future<void> restoreAsset(String id);

  /// Changes a bank account's bank, kind and last four digits after it was
  /// added. An empty [last4] clears the digits. [currency], when given, puts
  /// the account in it as a label fix (#632): its balance keeps the same
  /// number.
  Future<void> updateBankAccount(
    String id, {
    required String bank,
    required BankAccountKind kind,
    String? last4,
    String? currency,
  });

  // ---- splits ---------------------------------------------------------------

  Future<List<SplitGroup>> splitGroups();
  Future<SplitExpense> addSplitExpense(String groupId, SplitExpense expense);

  /// Creates a group (you plus [members]). Works with no backend: the group
  /// is kept on the phone. Its amounts are in [currency] (AED or INR, #632);
  /// null means the home currency.
  Future<SplitGroup> createSplitGroup({
    required String name,
    String emoji,
    List<NewGroupMember> members,
    String? currency,
  });
  Future<Member> addMember(
    String groupId, {
    required String name,
    String? phone,
  });

  /// Of [phoneHashes] (SHA-256 of E.164), the ones that belong to Pulse users.
  /// Only hashes leave the device.
  Future<Set<String>> matchContacts(List<String> phoneHashes);

  /// The payer reports a payment made outside the app (Aani).
  Future<SettlementRecord> markSettlementPaid(
    String groupId, {
    required String from,
    required String to,
    required double amount,
  });

  /// The payee confirms the money arrived.
  Future<SettlementRecord> confirmSettlement(
    String groupId,
    String settlementId,
  );

  /// Remove a settlement again (the Undo of an auto-settle).
  Future<void> undoSettlement(String groupId, String settlementId);

  // ---- monthly close ---------------------------------------------------------

  Future<List<Statement>> statements();
  Future<Reconciliation> reconciliation(String statementId);
  Future<UploadResult> uploadStatement({
    required Uint8List bytes,
    required String filename,
    String? institution,
  });
  Future<void> reprocessStatement(String statementId);

  /// "Keep" on a payment the statement does not list: it is real, stop
  /// flagging it.
  Future<void> keepCapturedTransaction(String txId, {bool keep = true});

  /// "Same purchase": the captured payment and the row a statement created
  /// are one purchase. The captured row takes the bank's amount; the other row
  /// is removed.
  Future<void> mergeStatementDuplicate({
    required String capturedId,
    required String statementRowId,
  });

  /// Undo of [mergeStatementDuplicate].
  Future<void> undoStatementMerge({
    required String capturedId,
    required String statementRowId,
    required int previousAmountMinor,
  });

  /// Starts Gmail OAuth. Returns the consent URL to open, or null when the
  /// connection completed without a browser (demo data).
  Future<Uri?> startGmailConnect();
  Future<List<EmailConnection>> emailConnections();

  /// Stops reading this Gmail account. Statements already saved stay.
  Future<void> disconnectEmail(String connectionId);

  /// A short-lived read-only Gmail token for this phone, so it reads its own
  /// bank emails and the server never sees one. Null when there is no
  /// server (sample data). Throws [ApiException] code `gmail_needs_reauth`
  /// when Google ended the connection.
  Future<GmailAccess?> gmailAccess(String connectionId) async => null;

  // ---- insights ----------------------------------------------------------------

  /// Income, spend and savings by month, plus the projected month-end balance.
  Future<Cashflow> cashflow();

  /// Spend per category by month, biggest categories first.
  Future<CategoryTrends> categoryTrends();

  /// Today's allowance after bills, card dues and goals.
  Future<SafeToSpend> safeToSpend();
  Future<HealthScore> healthScore();

  /// Demo only: pretend a wallet / SMS capture just arrived. Returns the
  /// captured transaction; the cards' caps are updated.
  Future<Transaction> simulateCapture();

  // ---- family ------------------------------------------------------------------

  Future<Household> household();
  Future<FamilyMember> inviteFamilyMember({
    required String name,
    required String phone,
    required String relation,
  });

  /// What [memberId] shares. Only the member themself can change it; for
  /// you this is your own privacy setting.
  Future<void> setSharing(String memberId, SharingLevel level);
}

/// Splits on the on-device ledger: take a split back (the Undo after a
/// one-tap split) and keep a payback out of income and spending.
abstract interface class SplitLedger {
  /// Removes the expense [expenseId] from [groupId].
  Future<void> deleteSplitExpense(String groupId, String expenseId);

  /// Fixes a split: [expense] (same id) replaces what [groupId] has for it,
  /// and my share of it in my transactions follows.
  Future<SplitExpense> updateSplitExpense(String groupId, SplitExpense expense);

  /// Marks [txId] as money moving between you and a friend to settle a
  /// split (they paid you back, or you paid them): not income, not spending.
  /// [on] false puts it back as it was.
  Future<void> markSplitPayback(String txId, {bool on = true});

  /// After a shared group changed on another phone: adds my share of what
  /// someone else paid to my transactions (once), and removes the share of
  /// an expense that was deleted ([removedExpenses]).
  Future<void> syncSharedShares(
    String groupId, {
    Set<String> removedExpenses = const {},
  });

  /// Renames [groupId] and sets its emoji.
  Future<void> updateSplitGroup(
    String groupId, {
    required String name,
    required String emoji,
  });

  /// Takes a group off the list (its expenses stay with it, for Undo).
  /// A group shared with friends is not deleted here.
  Future<void> deleteSplitGroup(String groupId);

  /// Undo of [deleteSplitGroup] and [leaveSplitGroup].
  Future<void> restoreSplitGroup(String groupId);

  /// Takes a group shared with friends off this phone. Nothing is sent: the
  /// others keep the group, its expenses and who owes what, as they are.
  /// [restoreSplitGroup] brings it back (sharing stops once the short Undo
  /// window has passed).
  Future<void> leaveSplitGroup(String groupId);

  /// Renames a person in a group (not you).
  Future<void> renameSplitMember(String groupId, String memberId, String name);

  /// Takes a person out of a group. Refused while any expense or payment in
  /// the group names them, or when they joined on their own phone.
  Future<void> removeSplitMember(String groupId, String memberId);
}

/// A split group's currency, changed after it was made (#632): the
/// on-device ledger.
abstract interface class SplitCurrencyLedger {
  /// Puts [groupId] in [currency]. With [convert] every amount is converted
  /// at today's rate (each expense keeps what it was first paid in, shown
  /// beside it); without it only the label changes, for amounts that were
  /// already typed in [currency]. Returns what [restoreSplitGroupAmounts]
  /// needs to undo it.
  Future<GroupAmounts> setSplitGroupCurrency(
    String groupId,
    String currency, {
    bool convert = false,
  });

  /// Undo of [setSplitGroupCurrency].
  Future<void> restoreSplitGroupAmounts(GroupAmounts amounts);
}

/// People you split with, apart from groups (the on-device ledger). One
/// person can be in many groups; splits with people outside any group live
/// in a hidden direct holder per set of people.
abstract interface class SplitPeopleLedger {
  /// Everyone on People, oldest first.
  Future<List<Friend>> splitFriends();

  /// The person with [phone], else called [name], else a new one.
  Future<Friend> addSplitFriend(String name, {String? phone});

  /// Renames a person everywhere (People and every group they are in).
  Future<void> renameSplitFriend(String personId, String name);

  /// Where a split with exactly [personIds] and no group goes (made once).
  Future<SplitGroup> directSplitWith(List<String> personIds);

  /// Adds person [personId] to group [groupId] (a no-op when they are in it).
  Future<Member> addFriendToGroup(String groupId, String personId);
}

/// A repository that can say what net worth was on past days (stored daily
/// snapshots, with the days before the first one rebuilt from transactions).
/// Others fall back to the month-end series of [PulseRepository.netWorth].
abstract interface class NetWorthHistorySource {
  /// Oldest first; the last point is today. Assets and liabilities in minor
  /// units (fils).
  Future<List<NwPoint>> netWorthHistory();
}

/// Defaults for repositories without an on-device ledger (demo data, API).
/// A server that can hand back a statement file exactly as stored (emailed
/// statements are read on the phone from this).
abstract interface class StatementFileSource {
  Future<Uint8List> statementFile(String statementId);
}

/// A card or account Pulse made up from an alert or a statement, waiting for
/// the person to add the real one (or remove it). [payments] counts what is
/// on it.
typedef SpottedAccount = ({
  String id,
  String name,
  String? bank,
  String? last4,
  int payments,
});

/// What [PulseRepository.markCardPaid] did: the payment on the card, and
/// whether it was already there.
typedef MarkPaidResult = ({Transaction transaction, bool alreadyLogged});

mixin LocalOnlyFeatures implements PulseRepository {
  @override
  Future<LoanDetails?> loanDetails(String id) async => null;

  @override
  Future<void> saveLoanDetails(String id, LoanDetails details) =>
      _unsupported('Loan details');

  @override
  Future<MarkPaidResult> markCardPaid({
    required String accountId,
    required double amount,
    DateTime? date,
  }) => _unsupported('Marking a card paid');

  @override
  Future<SplitGroup> createSplitGroup({
    required String name,
    String emoji = '👥',
    List<NewGroupMember> members = const [],
    String? currency,
  }) => _unsupported('Creating groups');

  @override
  Future<SpendCategory> setCategoryIcon(
    SpendCategory category,
    String iconKey,
  ) async => category;

  @override
  Future<void> setReviewed(Iterable<String> txIds, bool reviewed) async {}

  @override
  Future<void> resolveTransfer(String txId, {required bool isTransfer}) async {}

  @override
  Future<void> setTransactionNote(String txId, String? note) =>
      _unsupported('Notes');

  @override
  Future<int> setPaymentsCard(List<String> txIds, String accountId) =>
      _unsupported('Setting the card');

  @override
  Future<int> setStatementCard(String statementId, String accountId) =>
      _unsupported('Setting the card');

  @override
  Future<int> removeStatementPayments(String statementId) =>
      _unsupported('Starting fresh');

  @override
  Future<void> deleteTransaction(String txId) =>
      _unsupported('Deleting payments');

  @override
  Future<void> restoreTransaction(String txId) =>
      _unsupported('Restoring payments');

  @override
  Future<TxEditUndo> editTransaction(
    String txId, {
    String? merchant,
    double? amount,
    DateTime? date,
    String? currency,
  }) => _unsupported('Editing payments');

  @override
  Future<void> undoTransactionEdit(TxEditUndo undo) =>
      _unsupported('Editing payments');

  @override
  Future<void> keepCapturedTransaction(String txId, {bool keep = true}) =>
      _unsupported('Statement fixes');

  @override
  Future<void> undoStatementMerge({
    required String capturedId,
    required String statementRowId,
    required int previousAmountMinor,
  }) => _unsupported('Statement fixes');

  @override
  Future<void> mergeStatementDuplicate({
    required String capturedId,
    required String statementRowId,
  }) => _unsupported('Statement fixes');

  @override
  Future<ManualSalary?> manualSalary() async => null;

  @override
  Future<PayCycleInfo> payCycle() async => PayCycleInfo.calendar;

  @override
  Future<void> setPayCycleDay(int? day) async {}

  @override
  Future<void> setManualSalary(ManualSalary? salary) =>
      _unsupported('Setting a salary');

  @override
  Future<CreditCard> addCard({
    required String catalogId,
    required String last4,
    double? limit,
    int? statementDay,
    int? dueDay,
    double owed = 0,
    int? expiryMonth,
    int? expiryYear,
  }) => _unsupported('Adding cards');

  @override
  Future<void> removeCard(String id) => _unsupported('Removing cards');

  @override
  Future<void> updateCardDetails(
    String accountId, {
    String? last4,
    double? limit,
    int? statementDay,
    int? dueDay,
  }) => _unsupported('Editing cards');

  @override
  Future<void> setCardLast4(String accountId, String last4) =>
      _unsupported('Editing cards');

  @override
  Future<List<DigitSuggestion>> digitSuggestions() async => const [];

  @override
  Future<BankAccount> addBankAccount({
    required String bank,
    required String name,
    required BankAccountKind kind,
    String? last4,
    double balance = 0,
    String currency = 'AED',
  }) => _unsupported('Adding accounts');

  @override
  Future<Asset> addAsset({
    required String name,
    required AssetKind kind,
    required double value,
    String currency = 'AED',
  }) => _unsupported('Adding assets');

  @override
  Future<void> updateAsset(
    String id, {
    required String name,
    required double value,
    String currency = 'AED',
  }) => _unsupported('Editing assets');

  @override
  Future<void> deleteAsset(String id) => _unsupported('Deleting assets');

  @override
  Future<RulePreviewSummary?> previewRule(AutomationRule rule) async => null;

  @override
  Future<void> undoSettlement(String groupId, String settlementId) =>
      _unsupported('Settling up');

  @override
  Future<SpendCategory> renameCategory(SpendCategory category, String name) =>
      _unsupported('Renaming categories');

  @override
  Future<void> setCategoryHidden(String categoryId, bool hidden) =>
      _unsupported('Hiding categories');

  @override
  Future<List<SpendCategory>> hiddenCategories() async => const [];

  @override
  Future<void> restoreCard(String id) => _unsupported('Restoring cards');

  @override
  Future<void> setCardNickname(String accountId, String? nickname) =>
      _unsupported('Editing cards');

  @override
  Future<List<SpottedAccount>> spottedAccounts() async => const [];

  @override
  Future<void> restoreAsset(String id) => _unsupported('Restoring');

  @override
  Future<void> updateBankAccount(
    String id, {
    required String bank,
    required BankAccountKind kind,
    String? last4,
    String? currency,
  }) => _unsupported('Editing accounts');
}

Future<T> _unsupported<T>(String what) => Future.error(
  ApiException(
    message: '$what is not available in this mode.',
    code: 'not_supported',
  ),
);
