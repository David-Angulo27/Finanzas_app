import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../data/io/attachment_picker.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/accounts/debit_card.dart';
import '../../../domain/achievements/achievement.dart';
import '../../../domain/attachments/attachment.dart';
import '../../../domain/capture/capture_text.dart';
import '../../../domain/capture/merchant_catalog.dart';
import '../../../domain/cards/card_cycle.dart';
import '../../../domain/cards/installment_schedule.dart';
import '../../../domain/cards/installment_terms.dart';
import '../../../domain/categories/category.dart';
import '../../../domain/errors.dart';
import '../../../domain/invoices/dian_invoice.dart';
import '../../../domain/invoices/invoice_repository.dart';
import '../../../domain/invoices/receipt_reader.dart';
import '../../../domain/ledger/gmf.dart';
import '../../../domain/ledger/ledger_rules.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/rates/conversion.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../achievements/achievement_providers.dart';
import '../../attachments/presentation/attachments_section.dart';
import '../../cards/presentation/cash_advance_sheet.dart';
import '../../categories/presentation/categories_page.dart';
import '../../debts/presentation/debt_sheets.dart';
import '../../debts/presentation/shared_expense_sheet.dart';
import '../../invoices/presentation/invoice_scanner_page.dart';
import '../../loans/presentation/loan_payment_sheet.dart';
import '../../rates/presentation/currency_fields.dart';
import '../../rates/presentation/terms_fields.dart';
import '../../reconciliation/presentation/adjustment_sheet.dart';
import 'gmf_section.dart';
import 'refund_sheet.dart';
import 'transaction_actions.dart';

/// Valores iniciales de un registro nuevo (p. ej. un movimiento detectado).
/// Lo que sea nulo toma el valor de siempre.
final class TransactionSeed {
  const TransactionSeed({
    this.amount,
    this.date,
    this.description,
    this.accountId,
    this.toAccountId,
    this.debitCardId,
    this.categoryId,
  });

  final Money? amount;
  final LocalDate? date;
  final String? description;
  final String? accountId;
  final String? toAccountId;
  final String? debitCardId;
  final String? categoryId;
}

/// Guarda el movimiento en lugar del registro normal y devuelve su id.
typedef RecordTransaction = Future<String> Function(TransactionDraft draft);

/// Abre el registro rápido. Con [existing], edita ese movimiento (las
/// devoluciones, ajustes y movimientos de deudas y préstamos tienen su
/// propio panel).
Future<void> showTransactionEditor(
  BuildContext context, {
  TransactionView? existing,
  TransactionType initialType = TransactionType.expense,
  String? initialAccountId,
  TransactionSeed? seed,
  RecordTransaction? onRecord,
  List<AttachmentFile> files = const [],
  bool scan = false,
}) async {
  if (existing != null && !existing.type.usesGeneralEditor) {
    return showSpecialTransactionEditor(context, existing);
  }
  // Un aviso anterior ("Gasto registrado…") taparía el botón Guardar.
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  final result = await showSoftSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => TransactionEditor(
      existing: existing,
      initialType: initialType,
      initialAccountId: initialAccountId,
      seed: seed,
      onRecord: onRecord,
      files: files,
      scan: scan,
    ),
  );
  if (result != null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(result), duration: const Duration(seconds: 2)),
      );
  }
}

/// Panel propio de los tipos que no usan el editor general.
Future<void> showSpecialTransactionEditor(
  BuildContext context,
  TransactionView tx,
) => switch (tx.type) {
  TransactionType.refund => showRefundSheet(context, existing: tx),
  TransactionType.adjustment => showAdjustmentSheet(context, tx),
  TransactionType.loan ||
  TransactionType.debtPayment => showDebtMovementSheet(context, existing: tx),
  TransactionType.bankLoan ||
  TransactionType.bankLoanPayment => showLoanMovement(context, tx),
  TransactionType.sharedExpense => showSharedExpenseSheet(
    context,
    existing: tx,
  ),
  TransactionType.cashAdvance => showCashAdvanceSheet(context, existing: tx),
  _ => Future<void>.value(),
};

class TransactionEditor extends ConsumerStatefulWidget {
  const TransactionEditor({
    this.existing,
    this.initialType = TransactionType.expense,
    this.initialAccountId,
    this.seed,
    this.onRecord,
    this.files = const [],
    this.scan = false,
    super.key,
  });

  final TransactionView? existing;
  final TransactionType initialType;

  /// Cuenta preseleccionada al crear (si es válida para el tipo).
  final String? initialAccountId;
  final TransactionSeed? seed;
  final RecordTransaction? onRecord;

  /// Comprobantes con los que empieza (una foto recuperada, D84).
  final List<AttachmentFile> files;

  /// Abre de una vez el lector de facturas y recibos ("Probar" de Sin
  /// teclear, D111). Pide la cámara como siempre, con su explicación.
  final bool scan;

  @override
  ConsumerState<TransactionEditor> createState() => _TransactionEditorState();
}

class _TransactionEditorState extends ConsumerState<TransactionEditor> {
  final _amount = TextEditingController();
  final _description = TextEditingController();
  final _installments = TextEditingController(text: '1');
  final _exchange = ExchangeForm();
  final _terms = TermsForm();

  /// El cuatro por mil (D106): apagado salvo que el movimiento ya lo tenga.
  final _gmf = GmfForm();
  late final _files = AttachmentDrafts(widget.files);
  late TransactionType _type;
  late LocalDate _date;
  String? _categoryId;
  String? _accountId; // gasto: paga · ingreso: recibe · transferencia: origen
  String? _toAccountId; // transferencia: destino · pago de tarjeta: tarjeta
  String? _debitCardId; // tarjeta débito de la cuenta que paga (opcional)
  String? _error;
  bool _saving = false;

  /// La factura electrónica leída con el escáner (D102).
  DianInvoice? _invoice;

  /// Lo leído de un recibo o un pantallazo sin QR (D103).
  ReceiptRead? _receipt;

  TransactionDraft? get _original => widget.existing?.toDraft();
  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final original = _original;
    if (original == null) {
      _type = widget.initialType;
      _date = ref.today;
      _applyDefaults();
      final initial = widget.initialAccountId;
      if (_accountOptions(forDestination: false).any((a) => a.id == initial)) {
        _selectAccount(initial);
      }
      if (widget.seed case final seed?) _applySeed(seed);
      if (widget.scan) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_scanInvoice());
        });
      }
      return;
    }
    _type = original.type;
    _date = original.date;
    _debitCardId = original.debitCardId;
    _description.text = original.description ?? '';
    switch (original) {
      case IncomeDraft(:final accountId, :final categoryId):
        _accountId = accountId;
        _categoryId = categoryId;
      case ExpenseDraft(
        :final accountId,
        :final categoryId,
        :final installments,
        :final terms,
      ):
        _accountId = accountId;
        _categoryId = categoryId;
        _installments.text = '$installments';
        _terms.load(terms ?? InstallmentTerms.zero);
      case TransferDraft(:final fromAccountId, :final toAccountId):
        _accountId = fromAccountId;
        _toAccountId = toAccountId;
      case CardPaymentDraft(:final fromAccountId, :final cardId):
        _accountId = fromAccountId;
        _toAccountId = cardId;
      case CardFeeDraft(:final cardId, :final categoryId):
        _accountId = cardId;
        _categoryId = categoryId;
      // Tienen su propio panel (ver showTransactionEditor).
      case RefundDraft() ||
          AdjustmentDraft() ||
          LoanDraft() ||
          DebtPaymentDraft() ||
          BankLoanDraft() ||
          LoanPaymentDraft() ||
          CashAdvanceDraft() ||
          SharedExpenseDraft():
        break;
    }
    _exchange.show(
      _amount,
      original.amount,
      original.exchange,
      second: _accountById(_toAccountId)?.currencyCode,
    );
    _gmf.load(original.gmf);
  }

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    _installments.dispose();
    _exchange.dispose();
    _terms.dispose();
    _gmf.dispose();
    _files.dispose();
    super.dispose();
  }

  /// Valores predeterminados inteligentes: la última cuenta y categoría
  /// usadas en este tipo de movimiento (siempre se pueden cambiar).
  void _applyDefaults() {
    final txs = ref.read(transactionsProvider).value ?? const [];
    final last = txs.where((t) => t.type == _type).firstOrNull;
    final sources = _accountOptions(forDestination: false);
    final destinations = _accountOptions(forDestination: true);
    final categories = _categoryOptions();

    String? pick(String? preferred, List<Account> options) =>
        options.any((a) => a.id == preferred)
        ? preferred
        : options.firstOrNull?.id;

    switch (_type) {
      case TransactionType.expense:
        _accountId = pick(last?.source?.accountId ?? _accountId, sources);
      case TransactionType.income:
        _accountId = pick(
          last?.destination?.accountId ?? _accountId,
          destinations,
        );
      case TransactionType.transfer:
        _accountId = pick(last?.source?.accountId ?? _accountId, sources);
        _toAccountId = pick(
          last?.destination?.accountId,
          destinations.where((a) => a.id != _accountId).toList(),
        );
      case _:
        // Solo se editan (se crean desde su propia pantalla).
        break;
    }
    _debitCardId = _defaultCardFor(_accountId);
    _categoryId = categories.any((c) => c.id == last?.categoryId)
        ? last?.categoryId
        : null;
  }

  void _applySeed(TransactionSeed seed) {
    bool valid(String? id, {required bool forDestination}) =>
        _accountOptions(forDestination: forDestination).any((a) => a.id == id);

    final income = _type == TransactionType.income;
    if (valid(seed.accountId, forDestination: income)) {
      _accountId = seed.accountId;
      _debitCardId = seed.debitCardId;
    } else {
      _accountId ??= _accountOptions(forDestination: income).firstOrNull?.id;
    }
    if (valid(seed.toAccountId, forDestination: true)) {
      _toAccountId = seed.toAccountId;
    }
    // Un retiro pasa a efectivo, no a la misma cuenta.
    if (_type == TransactionType.transfer &&
        (_toAccountId == null || _toAccountId == _accountId)) {
      _toAccountId = _accountOptions(forDestination: true)
          .where((a) => a.id != _accountId)
          .firstOrNull
          ?.id;
    }
    _date = seed.date ?? _date;
    _description.text = seed.description ?? '';
    _categoryId = seed.categoryId ?? _categoryId;
    if (seed.amount case final amount?) {
      _exchange.currency = amount.currencyCode;
      // Si la moneda no sirve para estas cuentas, el número diría otra cosa:
      // mejor que lo escriba.
      if (_conversion.currency == amount.currencyCode) {
        _amount.text = MoneyFormatter.format(amount, withSymbol: false);
      }
    }
  }

  /// Llena el gasto con el QR de una factura electrónica (D102) o con lo
  /// leído de un recibo o un pantallazo (D103). Nada se guarda hasta que la
  /// persona revise y toque Guardar.
  Future<void> _scanInvoice() async {
    final scan = await scanInvoice(context);
    if (scan == null || !mounted) return;
    if (scan.receipt case final receipt?) return _applyReceipt(receipt, scan);
    final invoice = scan.invoice!;
    try {
      if (invoice.cufe case final cufe?) {
        final match = await ref
            .read(invoiceRepositoryProvider)
            .findByCufe(cufe);
        if (!mounted) return;
        if (match != null &&
            !await confirmAction(
              context,
              title: 'Esta factura ya está registrada',
              message:
                  'Ya tienes un gasto con esta factura, del '
                  '${DateLabels.full(match.date)}. ¿Quieres registrarla otra '
                  'vez?',
              confirmLabel: 'Registrar otra vez',
            )) {
          if (scan.file case final file?) discardFile(file);
          return;
        }
      }
      final rule = await _nitRule(invoice.nit);
      if (!mounted) return;
      await _keepFile(scan.file);
      if (!mounted) return;
      setState(() {
        _invoice = invoice;
        _receipt = null;
        _error = null;
        _applySeed(
          TransactionSeed(
            amount: invoice.hasAmount ? invoice.total : null,
            date: invoice.date,
            description: InvoiceRules.descriptionFor(
              invoice,
              rememberedName: rule?.name,
            ),
            accountId: rule?.accountId ?? _accountId,
            debitCardId: _debitCardId,
            categoryId: rule?.categoryId,
          ),
        );
      });
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  /// Llena el movimiento con un recibo o un pantallazo (D103). "Recibiste…"
  /// lo vuelve un ingreso, y un retiro en cajero, una transferencia a efectivo.
  Future<void> _applyReceipt(ReceiptRead receipt, InvoiceScan scan) async {
    try {
      final rule = await _nitRule(receipt.nit);
      if (!mounted) return;
      await _keepFile(scan.file);
      if (!mounted) return;
      setState(() {
        _invoice = null;
        _receipt = receipt;
        _error = null;
        final type = receipt.isWithdrawal
            ? TransactionType.transfer
            : receipt.isIncome
            ? TransactionType.income
            : TransactionType.expense;
        if (_type != type) {
          _type = type;
          _invoice = null;
          _applyDefaults();
        }
        final source =
            _walletAccount(receipt.wallet, forDestination: receipt.isIncome) ??
            rule?.accountId ??
            _accountId;
        _applySeed(
          TransactionSeed(
            amount: receipt.amount,
            date: receipt.date,
            description: rule?.name ?? receipt.merchant,
            accountId: source,
            toAccountId: receipt.isWithdrawal ? _cashFor(source) : null,
            debitCardId: _debitCardId,
            categoryId: type == TransactionType.expense
                ? rule?.categoryId
                : null,
          ),
        );
      });
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  /// La cuenta que se llama como la billetera del comprobante ("Nequi").
  String? _walletAccount(String? wallet, {required bool forDestination}) {
    if (wallet == null) return null;
    final name = CaptureText.fold(wallet);
    return _accountOptions(forDestination: forDestination)
        .where((a) => CaptureText.fold(a.name).contains(name))
        .firstOrNull
        ?.id;
  }

  /// La cuenta de efectivo a la que pasa un retiro, si hay una sola posible.
  String? _cashFor(String? source) {
    final currency = _accountById(source)?.currencyCode;
    final cash = _accountOptions(forDestination: true)
        .where(
          (a) =>
              a.kind == AccountKind.cash &&
              a.id != source &&
              (currency == null || a.currencyCode == currency),
        )
        .toList();
    return cash.length == 1 ? cash.single.id : null;
  }

  /// Lo que se recuerda del comercio de ese NIT, si se conoce.
  Future<MerchantRule?> _nitRule(String? nit) async {
    if (nit == null) return null;
    final key = InvoiceRules.ruleKey(nit);
    return (await ref
            .read(captureSettingsRepositoryProvider)
            .watchMerchantRules()
            .first)
        .where((r) => r.merchantKey == key)
        .firstOrNull;
  }

  /// La foto o el archivo leído queda como comprobante; se puede quitar.
  Future<void> _keepFile(AttachmentFile? file) async {
    if (file == null) return;
    try {
      await _files.add(file);
    } on DomainException {
      // Ya estaba, o no caben más: se lee igual.
    }
  }

  /// Recuerda el nombre y la categoría del comercio por su NIT (D102, D103).
  Future<void> _rememberNit(String? nit, String? name) async {
    if (nit == null || name == null) return;
    final settings = ref.read(captureSettingsRepositoryProvider);
    final key = InvoiceRules.ruleKey(nit);
    try {
      final old = (await settings.watchMerchantRules().first)
          .where((r) => r.merchantKey == key)
          .firstOrNull;
      await settings.saveMerchantRule(
        MerchantRule(
          merchantKey: key,
          name: name,
          categoryId: _categoryId,
          accountId: old?.accountId,
        ),
      );
    } on Object {
      // Recordarlo es una ayuda: el gasto ya quedó guardado.
    }
  }

  /// Cuentas válidas para el rol indicado. Incluye la cuenta original aunque
  /// esté archivada, para poder editar movimientos antiguos.
  List<Account> _accountOptions({required bool forDestination}) {
    final all = ref.read(accountBalancesProvider).value ?? const [];
    bool allowed(Account a) {
      final isCard = a.kind == AccountKind.creditCard;
      final isAvailable = a.group == AccountGroup.available;
      final ok = switch (_type) {
        TransactionType.expense => isAvailable || isCard,
        TransactionType.income || TransactionType.transfer => isAvailable,
        TransactionType.cardPayment => forDestination ? isCard : isAvailable,
        TransactionType.cardFee => isCard,
        _ => false,
      };
      final keep = a.id == _accountId || a.id == _toAccountId;
      return ok && (!a.isArchived || (_isEditing && keep));
    }

    return [
      for (final b in all)
        if (allowed(b.account)) b.account,
    ];
  }

  /// ¿Este tipo de movimiento se puede pagar con tarjeta débito?
  bool get _typeUsesDebitCard => switch (_type) {
    TransactionType.expense ||
    TransactionType.transfer ||
    TransactionType.cardPayment => true,
    _ => false,
  };

  /// Tarjetas débito de la cuenta que paga. Incluye la original aunque esté
  /// archivada, para poder editar pagos antiguos.
  List<DebitCard> _cardOptions() {
    if (!_typeUsesDebitCard || _accountId == null) return const [];
    final original = _original?.debitCardId;
    return [
      for (final c in ref.read(debitCardsProvider).value ?? const <DebitCard>[])
        if (c.accountId == _accountId &&
            (!c.isArchived || (_isEditing && c.id == original)))
          c,
    ];
  }

  /// Valor predeterminado: la tarjeta que se usó la última vez que se pagó
  /// desde esa cuenta (o ninguna, si esa vez no se usó tarjeta).
  String? _defaultCardFor(String? accountId) {
    if (!_typeUsesDebitCard || accountId == null) return null;
    final txs = ref.read(transactionsProvider).value ?? const [];
    final last = txs
        .where((t) => t.source?.accountId == accountId)
        .firstOrNull
        ?.debitCardId;
    final active = (ref.read(debitCardsProvider).value ?? const <DebitCard>[])
        .where((c) => c.accountId == accountId && !c.isArchived);
    return active.any((c) => c.id == last) ? last : null;
  }

  void _selectAccount(String? id) {
    _accountId = id;
    _debitCardId = _defaultCardFor(id);
  }

  /// Tarjeta a guardar: solo si sigue siendo de la cuenta elegida.
  String? get _validDebitCardId =>
      _cardOptions().any((c) => c.id == _debitCardId) ? _debitCardId : null;

  /// Crea una categoría del tipo del movimiento y la deja elegida.
  Future<void> _newCategory() async {
    final id = await showCategoryEditor(
      context,
      kind: _type == TransactionType.income
          ? CategoryKind.income
          : CategoryKind.expense,
      lockKind: true,
    );
    if (id != null && mounted) setState(() => _categoryId = id);
  }

  List<Category> _categoryOptions() {
    final kind = switch (_type) {
      TransactionType.income => CategoryKind.income,
      _ => CategoryKind.expense,
    };
    final all = ref.read(categoriesProvider).value ?? const [];
    return [
      for (final c in all)
        if (c.kind == kind && (!c.isArchived || c.id == _categoryId)) c,
    ];
  }

  /// Moneda de la cuenta que paga o recibe.
  String get _accountCurrency =>
      _accountById(_accountId)?.currencyCode ??
      ref.read(profileProvider).value?.mainCurrencyCode ??
      Currencies.cop.code;

  bool get _hasSecondAccount =>
      _type == TransactionType.transfer || _type == TransactionType.cardPayment;

  Conversion get _conversion => Conversion(
    main: _accountCurrency,
    other: _hasSecondAccount ? _accountById(_toAccountId)?.currencyCode : null,
    chosen: _exchange.currency,
  );

  /// Moneda en la que se escribe el importe.
  Currency get _currency => Currencies.byCode(_conversion.currency);

  Money? get _typed => MoneyFormatter.tryParse(_amount.text, _currency);

  /// El importe en la moneda de la cuenta, si ya se puede saber.
  Money? get _accountAmount =>
      _exchange.tryResolve(_conversion, _typed)?.amount;

  /// El cuatro por mil se puede aplicar (D106): gasto, ingreso o
  /// transferencia en pesos, sin otra moneda (en una transferencia, las dos
  /// cuentas en pesos).
  bool get _gmfAllowed {
    final basic = switch (_type) {
      TransactionType.income ||
      TransactionType.expense ||
      TransactionType.transfer => true,
      _ => false,
    };
    if (!basic || !Gmf.appliesTo(_accountCurrency)) return false;
    if (_conversion.currency != _accountCurrency) return false;
    if (_type != TransactionType.transfer) return true;
    final to = _accountById(_toAccountId)?.currencyCode;
    return to == null || to == _accountCurrency;
  }

  /// Cuotas que tendría la compra, con su capital si ya se sabe el importe.
  List<TermsInstallment> _schedule() {
    final count = _installmentCount;
    final cycle = _cardCycle;
    if (cycle == null ||
        count < 2 ||
        count > InstallmentSchedule.maxInstallments) {
      return const [];
    }
    final first = cycle.firstDueFor(_date);
    final total = _accountAmount;
    List<ScheduledInstallment>? built;
    if (total != null) {
      try {
        built = InstallmentSchedule.build(
          total: total,
          count: count,
          firstDue: first,
          cycle: cycle,
        );
      } on DomainException {
        // Importe demasiado pequeño para tantas cuotas: se avisa al guardar.
      }
    }
    return [
      for (var i = 0; i < count; i++)
        (
          number: i + 1,
          dueDate: cycle.addMonths(first, i),
          principal: built?[i].principal,
        ),
    ];
  }

  CardCycle? get _cardCycle => (ref.read(cardsProvider).value ?? const [])
      .where((c) => c.account.id == _accountId)
      .firstOrNull
      ?.details
      .cycle;

  Account? _accountById(String? id) =>
      (ref.read(accountBalancesProvider).value ?? const [])
          .map((b) => b.account)
          .where((a) => a.id == id)
          .firstOrNull;

  /// ¿Se está registrando un gasto con tarjeta? (permite diferir a cuotas).
  bool get _isCardExpense =>
      _type == TransactionType.expense &&
      _accountById(_accountId)?.kind == AccountKind.creditCard;

  int get _installmentCount =>
      _isCardExpense ? int.tryParse(_installments.text) ?? 0 : 1;

  /// Texto de ayuda: cuándo vence la primera cuota y cuánto es cada una.
  String? _installmentHint(List<TermsInstallment> schedule) {
    if (schedule.isEmpty) return null;
    final first = schedule.first;
    return [
      'Primera cuota: ${DateLabels.numeric(first.dueDate)}',
      if (first.principal case final principal?)
        '${MoneyFormatter.format(principal)} por cuota, '
            '${_terms.hasInterest ? 'más intereses' : 'sin intereses'}',
    ].join(' · ');
  }

  /// Pasa lo escrito al panel de gasto compartido.
  void _split() {
    final seed = (
      amount: _typed,
      rateText: _exchange.rate.text,
      description: _description.text,
      categoryId: _categoryId,
      accountId: _accountId,
      files: _files.release(),
    );
    Navigator.of(context).pop();
    unawaited(showSharedExpenseSheet(context, seed: seed));
  }

  Future<void> _save() async {
    final typed = _typed;
    if (typed == null || !typed.isPositive) {
      setState(() => _error = 'Escribe un importe válido.');
      return;
    }
    final TransactionDraft? draft;
    try {
      final (:amount, :exchange) = _exchange.resolve(_conversion, typed);
      draft = _buildDraft(amount, exchange);
    } on DomainException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    if (draft == null) return;

    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = ref.read(ledgerRepositoryProvider);
    try {
      if (_isEditing) {
        await repo.update(widget.existing!.id, draft);
      } else {
        final record = widget.onRecord ?? repo.record;
        final invoice = InvoiceRules.accepts(draft) ? _invoice : null;
        Future<String> save() => record(draft!);
        await _files.record(
          ref,
          invoice == null
              ? save
              : () => ref
                    .read(invoiceRepositoryProvider)
                    .recordWith(invoice, save),
        );
        if (_invoice != null || _receipt != null) {
          ref.read(unlockAchievementProvider)(Achievement.scanned);
        }
        if (invoice != null) {
          await _rememberNit(
            invoice.nit,
            InvoiceRules.nameToRemember(invoice, _description.text),
          );
        } else if (InvoiceRules.accepts(draft)) {
          await _rememberNit(
            _receipt?.nit,
            InvoiceRules.receiptNameToRemember(_description.text),
          );
        }
      }
      if (!mounted) return;
      Navigator.of(context).pop(
        _isEditing
            ? 'Movimiento actualizado'
            : '${_type.label} registrado: ${MoneyFormatter.format(typed)}',
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = errorMessage(e);
      });
    }
  }

  TransactionDraft? _buildDraft(Money amount, CurrencyExchange? exchange) {
    final description = _description.text;
    String? missing;
    final needsCategory = switch (_type) {
      TransactionType.income ||
      TransactionType.expense ||
      TransactionType.cardFee => true,
      _ => false,
    };
    if (_accountId == null) missing = 'Selecciona una cuenta.';
    if (needsCategory && _categoryId == null) {
      missing = 'Selecciona una categoría.';
    }
    if (_type == TransactionType.transfer && _toAccountId == null) {
      missing = 'Selecciona la cuenta de destino.';
    }
    if (_type == TransactionType.cardPayment && _toAccountId == null) {
      missing = 'Selecciona la tarjeta.';
    }
    final installments = _installmentCount;
    if (installments < 1 ||
        installments > InstallmentSchedule.maxInstallments) {
      missing =
          'Escribe un número de cuotas entre 1 y '
          '${InstallmentSchedule.maxInstallments}.';
    }
    // El cuatro por mil solo cuenta si se puede aplicar aquí (D106).
    final gmf = _gmfAllowed ? _gmf.value(amount.currencyCode) : null;
    if (_gmfAllowed && _gmf.isOn && gmf == null) {
      missing = 'Escribe el valor del ${Gmf.label} o desactívalo.';
    }
    if (missing != null) {
      setState(() => _error = missing);
      return null;
    }
    return switch (_type) {
      TransactionType.expense => ExpenseDraft(
        date: _date,
        amount: amount,
        accountId: _accountId!,
        categoryId: _categoryId!,
        description: description,
        debitCardId: _validDebitCardId,
        installments: installments,
        exchange: exchange,
        gmf: gmf,
        terms: installments > 1 ? _terms.build() : null,
      ),
      TransactionType.income => IncomeDraft(
        date: _date,
        amount: amount,
        accountId: _accountId!,
        categoryId: _categoryId!,
        description: description,
        exchange: exchange,
        gmf: gmf,
      ),
      TransactionType.transfer => TransferDraft(
        date: _date,
        amount: amount,
        fromAccountId: _accountId!,
        toAccountId: _toAccountId!,
        description: description,
        debitCardId: _validDebitCardId,
        exchange: exchange,
        gmf: gmf,
      ),
      TransactionType.cardPayment => CardPaymentDraft(
        date: _date,
        amount: amount,
        fromAccountId: _accountId!,
        cardId: _toAccountId!,
        description: description,
        debitCardId: _validDebitCardId,
        exchange: exchange,
      ),
      TransactionType.cardFee => CardFeeDraft(
        date: _date,
        amount: amount,
        cardId: _accountId!,
        categoryId: _categoryId!,
        description: description,
        exchange: exchange,
      ),
      _ => throw StateError('${_type.label} tiene su propio panel.'),
    };
  }

  Future<void> _delete() async {
    final navigator = Navigator.of(context);
    try {
      final deleted = await confirmAndDeleteTransaction(
        context,
        ref,
        widget.existing!,
      );
      if (deleted && mounted) navigator.pop();
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  Future<void> _pickDate() async {
    final today = ref.today;
    final picked = await showSoftDatePicker(
      context: context,
      initialDate: _date.toDateTime(),
      firstDate: DateTime(2000),
      lastDate: today.addDays(366).toDateTime(),
    );
    if (picked != null) setState(() => _date = LocalDate.fromDateTime(picked));
  }

  @override
  Widget build(BuildContext context) {
    // Mantiene las listas al día si cambian mientras el panel está abierto.
    ref
      ..watch(accountBalancesProvider)
      ..watch(categoriesProvider)
      ..watch(debitCardsProvider);
    final theme = Theme.of(context);
    final sources = _accountOptions(forDestination: false);
    final destinations = _accountOptions(forDestination: true);
    ref.watch(cardsProvider);
    final categories = _categoryOptions();
    final conversion = _conversion;
    final isBasicType = switch (_type) {
      TransactionType.income ||
      TransactionType.expense ||
      TransactionType.transfer => true,
      _ => false,
    };
    final showCategory =
        _type != TransactionType.transfer &&
        _type != TransactionType.cardPayment;
    final showSecondAccount = _hasSecondAccount;
    final schedule = _isCardExpense ? _schedule() : const <TermsInstallment>[];
    final installmentHint = _installmentHint(schedule);
    final debitCards = _cardOptions();

    // Campos desplazables arriba y acciones FIJAS abajo: el botón Guardar
    // siempre queda visible sobre el teclado (pocos pasos para modificar).
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!isBasicType)
                    Text(_type.label, style: theme.textTheme.titleLarge)
                  else
                    SegmentedButton<TransactionType>(
                      segments: const [
                        ButtonSegment(
                          value: TransactionType.expense,
                          label: Text('Gasto'),
                        ),
                        ButtonSegment(
                          value: TransactionType.income,
                          label: Text('Ingreso'),
                        ),
                        ButtonSegment(
                          value: TransactionType.transfer,
                          label: Text('Transferir'),
                        ),
                      ],
                      selected: {_type},
                      showSelectedIcon: false,
                      onSelectionChanged: (s) => setState(() {
                        _type = s.first;
                        _error = null;
                        if (_type != TransactionType.expense) _invoice = null;
                        _applyDefaults();
                      }),
                    ),
                  if (_invoice case final invoice?
                      when _type == TransactionType.expense) ...[
                    const SizedBox(height: 12),
                    _ScanBanner(
                      key: const Key('invoice-banner'),
                      title: 'Factura electrónica',
                      detail: [
                        if (invoice.number case final n?) 'N.° $n',
                        if (invoice.nit case final nit?) 'NIT $nit',
                      ].join(' · '),
                      warning: invoice.hasAmount
                          ? null
                          : 'El código no trae el valor: escríbelo.',
                      warningKey: const Key('invoice-no-amount'),
                      removeKey: const Key('invoice-remove'),
                      removeTooltip: 'Quitar factura',
                      onRemove: () => setState(() => _invoice = null),
                    ),
                  ],
                  if (_receipt case final receipt?) ...[
                    const SizedBox(height: 12),
                    _ScanBanner(
                      key: const Key('receipt-banner'),
                      title: receipt.kind == ReceiptKind.receipt
                          ? 'Leído del recibo'
                          : receipt.isWithdrawal
                          ? 'Retiro leído del comprobante'
                          : 'Leído del comprobante',
                      detail: [
                        if (receipt.nit case final nit?) 'NIT $nit',
                        'Revisa los datos antes de guardar.',
                      ].join(' · '),
                      warning: receipt.amount == null
                          ? 'No encontramos el total: escríbelo.'
                          : null,
                      warningKey: const Key('receipt-no-amount'),
                      removeKey: const Key('receipt-remove'),
                      removeTooltip: 'Quitar aviso',
                      onRemove: () => setState(() => _receipt = null),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: CurrencyAmountField(
                          key: const Key('amount'),
                          controller: _amount,
                          autofocus: !_isEditing && _amount.text.isEmpty,
                          conversion: conversion,
                          onCurrency: (code) =>
                              setState(() => _exchange.currency = code),
                          onChanged: (_) {
                            if (_gmf.isOn) {
                              setState(() => _gmf.baseChanged(_typed));
                            } else if (_isCardExpense) {
                              setState(() {});
                            }
                          },
                          onSubmitted: (_) => unawaited(_save()),
                        ),
                      ),
                      // Al lado del importe, sin ocupar altura (D102).
                      if (!_isEditing &&
                          _type == TransactionType.expense &&
                          _invoice == null &&
                          _receipt == null) ...[
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          key: const Key('scan-invoice'),
                          tooltip: 'Escanear factura o recibo',
                          onPressed: _saving
                              ? null
                              : () => unawaited(_scanInvoice()),
                          icon: const Icon(Icons.qr_code_scanner),
                        ),
                      ],
                    ],
                  ),
                  ExchangeSection(
                    form: _exchange,
                    conversion: conversion,
                    amount: _amount,
                    onChanged: () => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('description'),
                    controller: _description,
                    maxLength: 200,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Descripción (opcional)',
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 12),
                  AttachmentsSection(
                    transactionId: widget.existing?.id,
                    drafts: _files,
                  ),
                  if (showCategory) ...[
                    const SizedBox(height: 16),
                    Text('Categoría', style: theme.textTheme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final c in categories)
                          ChoiceChip(
                            label: EmojiText('${c.emoji} ${c.name}'),
                            selected: c.id == _categoryId,
                            onSelected: (_) =>
                                setState(() => _categoryId = c.id),
                          ),
                        // Si no está la que busca, la crea aquí mismo y
                        // queda elegida, sin salir del registro.
                        ActionChip(
                          key: const Key('new-category'),
                          avatar: const Icon(Icons.add, size: 18),
                          label: const Text('Nueva'),
                          onPressed: () => unawaited(_newCategory()),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  AccountDropdown(
                    label: switch (_type) {
                      TransactionType.expense => 'Pagado con',
                      TransactionType.income => 'Recibido en',
                      TransactionType.transfer => 'Desde',
                      TransactionType.cardPayment => 'Pagado desde',
                      TransactionType.cardFee => 'Tarjeta',
                      _ => 'Cuenta',
                    },
                    value: _accountId,
                    options: _type == TransactionType.income
                        ? destinations
                        : sources,
                    onChanged: (id) => setState(() => _selectAccount(id)),
                  ),
                  if (debitCards.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text('Medio de pago', style: theme.textTheme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        ChoiceChip(
                          label: Text(
                            _type == TransactionType.transfer
                                ? 'Transferencia'
                                : 'Sin tarjeta',
                          ),
                          selected: _validDebitCardId == null,
                          onSelected: (_) =>
                              setState(() => _debitCardId = null),
                        ),
                        for (final c in debitCards)
                          ChoiceChip(
                            // El ícono ya está: el chulo se dibujaría
                            // encima. Elegida se nota por el color.
                            showCheckmark: false,
                            avatar: const Icon(
                              Icons.payment_outlined,
                              size: 18,
                            ),
                            label: Text(
                              c.isArchived ? '${c.label} (archivada)' : c.label,
                            ),
                            selected: c.id == _validDebitCardId,
                            onSelected: (_) =>
                                setState(() => _debitCardId = c.id),
                          ),
                      ],
                    ),
                  ],
                  if (_isCardExpense) ...[
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('installments'),
                      controller: _installments,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(2),
                      ],
                      decoration: InputDecoration(
                        labelText: 'Número de cuotas',
                        helperText:
                            installmentHint ??
                            '1 = se paga completo en el próximo pago',
                        helperMaxLines: 2,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    if (schedule.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      InstallmentTermsFields(
                        form: _terms,
                        installments: schedule,
                        onChanged: () => setState(() {}),
                      ),
                    ],
                  ],
                  if (showSecondAccount) ...[
                    const SizedBox(height: 12),
                    AccountDropdown(
                      label: _type == TransactionType.cardPayment
                          ? 'Tarjeta'
                          : 'Hacia',
                      value: _toAccountId,
                      options: destinations
                          .where((a) => a.id != _accountId)
                          .toList(),
                      onChanged: (id) => setState(() => _toAccountId = id),
                    ),
                  ],
                  // Junto a la cuenta, de la que depende (solo en pesos, D106).
                  if (_gmfAllowed)
                    GmfSection(
                      form: _gmf,
                      base: () => _typed,
                      isIncome: _type == TransactionType.income,
                      onChanged: () => setState(() {}),
                    ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ActionChip(
                      avatar: const Icon(
                        Icons.calendar_today_outlined,
                        size: 18,
                      ),
                      label: Text(DateLabels.short(_date, today: ref.today)),
                      onPressed: () => unawaited(_pickDate()),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                Row(
                  children: [
                    if (_isEditing) ...[
                      IconButton.outlined(
                        tooltip: 'Eliminar movimiento',
                        onPressed: _saving ? null : () => unawaited(_delete()),
                        icon: const Icon(Icons.delete_outline),
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(width: 12),
                    ],
                    if (_isEditing &&
                        LedgerRules.refundableTypes.contains(
                          widget.existing!.type,
                        )) ...[
                      IconButton.outlined(
                        key: const Key('refund-button'),
                        tooltip: 'Registrar devolución',
                        onPressed: _saving
                            ? null
                            : () {
                                final original = widget.existing!;
                                Navigator.of(context).pop();
                                unawaited(
                                  showRefundSheet(context, original: original),
                                );
                              },
                        icon: const Icon(Icons.assignment_return_outlined),
                      ),
                      const SizedBox(width: 12),
                    ],
                    if (!_isEditing &&
                        widget.onRecord == null &&
                        _type == TransactionType.expense) ...[
                      IconButton.outlined(
                        key: const Key('split-button'),
                        tooltip: 'Dividir con otras personas',
                        onPressed: _saving ? null : _split,
                        icon: const Icon(Icons.call_split),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: FilledButton(
                        onPressed: _saving ? null : () => unawaited(_save()),
                        child: Text(
                          _isEditing
                              ? 'Guardar cambios'
                              : widget.onRecord != null
                              ? 'Confirmar'
                              : 'Guardar',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// La factura que se guardará con el gasto (D102).
/// Aviso de lo que se leyó de una factura (D102) o un recibo (D103).
class _ScanBanner extends StatelessWidget {
  const _ScanBanner({
    super.key,
    required this.title,
    required this.detail,
    required this.warning,
    required this.warningKey,
    required this.removeKey,
    required this.removeTooltip,
    required this.onRemove,
  });

  final String title;
  final String detail;
  final String? warning;
  final Key warningKey;
  final Key removeKey;
  final String removeTooltip;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        child: Row(
          children: [
            Icon(Icons.receipt_long_outlined, color: scheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  if (detail.isNotEmpty)
                    Text(
                      detail,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  if (warning case final warning?)
                    Text(
                      warning,
                      key: warningKey,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.primary,
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              key: removeKey,
              tooltip: removeTooltip,
              icon: const Icon(Icons.close),
              onPressed: onRemove,
            ),
          ],
        ),
      ),
    );
  }
}
