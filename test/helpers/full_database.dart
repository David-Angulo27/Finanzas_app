import 'dart:convert';

import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/capture/parser_template.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/cards/installment_terms.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/loans/loan.dart';
import 'package:finanzas_app/domain/profile/user_profile.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';

/// Todas las filas de cada tabla, en un orden fijo para poder compararlas.
/// Las tablas salen de la propia base de datos: una nueva aparece sola.
Future<Map<String, List<String>>> dumpDatabase(AppDatabase db) async {
  final tables = await db
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%' ORDER BY name",
      )
      .get();
  return {
    for (final name in tables.map((t) => t.read<String>('name')))
      name: [
        for (final row in await db.customSelect('SELECT * FROM "$name"').get())
          jsonEncode(row.data),
      ]..sort(),
  };
}

/// Tablas vacías y columnas (`tabla.columna`) sin ningún valor: lo que
/// [fillEveryTable] dejó sin datos de prueba.
Future<List<String>> emptySpots(AppDatabase db) async => [
  for (final MapEntry(key: table, value: rows) in (await dumpDatabase(
    db,
  )).entries)
    if (rows.isEmpty)
      table
    else
      for (final column in (jsonDecode(rows.first) as Map).keys)
        if (rows.every((r) => (jsonDecode(r) as Map)[column] == null))
          '$table.$column',
];

/// Pone datos inventados en todas las tablas y columnas. No pasa por los
/// repositorios: solo importa que cada dato viaje en la copia, no que las
/// cuentas cuadren.
///
/// **Al agregar una tabla o una columna, agregar aquí su dato.**
Future<void> fillEveryTable(
  AppDatabase db, {
  required String photo,
  required String pdf,
}) async {
  const when = '2026-11-30T15:20:05.000Z';
  const day = '2026-11-30';

  Future<void> insert(String table, Map<String, Object?> values) =>
      db.customStatement(
        'INSERT INTO $table (${values.keys.join(', ')}) '
        'VALUES (${values.keys.map((_) => '?').join(', ')})',
        values.values.toList(),
      );
  Future<void> update(String table, Map<String, Object?> values) =>
      db.customStatement(
        'UPDATE $table SET ${values.keys.map((c) => '$c = ?').join(', ')} '
        'WHERE id = 1',
        values.values.toList(),
      );

  // Las monedas, las categorías y "Efectivo" ya vienen con la base.
  await update('user_profile', {
    'display_name': 'Persona de prueba',
    'avatar_key': 'avatar-de-prueba',
    'theme_preference': ThemePreference.dark.name,
    'onboarding_completed': 1,
    'notifications_enabled': 0,
    'auto_exchange_rates': 0,
    'celebrate_achievements': 0,
  });
  await update('capture_preferences', {
    'is_enabled': 1,
    'sms_enabled': 1,
    'bank_apps': 'com.ejemplo.banco',
    'sms_invite_pending': 1,
    'tolerance_percent': 7,
    'window_days': 3,
    'inbox_first_seen_at': when,
    'inbox_opened_at': when,
    'intro_seen_at': when,
    'home_intro_shows': 2,
  });
  await update('notification_preferences', {
    'wallet': 0,
    'backup_weekday': 3,
    'backup_minute': 600,
  });

  // Una cuenta de cada tipo.
  for (final kind in AccountKind.values) {
    await insert('accounts', {
      'id': 'cuenta-${kind.name}',
      'name': 'Prueba ${kind.name}',
      'kind': kind.name,
      'currency_code': 'COP',
      'opening_balance': 12345600 + kind.index,
      'opening_date': day,
      'institution': 'Entidad de prueba',
      'last_digits': '1234',
      // Llave Bre-B (v16, D96): un celular de ejemplo, no real.
      'payment_key_type': 'phone',
      'payment_key': '3000000000',
      'institution_id': 'entidad',
      'initials': 'EP',
      'color_token': 'color',
      'network_id': 'red',
      'institution_manual': 1,
      'color_manual': 1,
      'archived_at': when,
      'sort_order': kind.index + 1,
    });
  }
  const bank = 'cuenta-bank';
  const card = 'cuenta-creditCard';
  const loan = 'cuenta-bankLoan';
  const debt = 'cuenta-personReceivable';

  await insert('categories', {
    'id': 'categoria',
    'name': 'Categoría de prueba',
    'kind': 'expense',
    'emoji': '🧪',
    'archived_at': when,
    'sort_order': 99,
  });
  await insert('debit_cards', {
    'id': 'debito',
    'account_id': bank,
    'name': 'Débito de prueba',
    'last_digits': '4321',
    'archived_at': when,
    'separate_since': when,
  });
  await insert('card_pocket_moves', {
    'id': 'bolsillo',
    'debit_card_id': 'debito',
    'amount': 2000000,
    'currency_code': 'COP',
  });
  await insert('import_batches', {
    'id': 'lote',
    'file_name': 'prueba.csv',
    'row_count': 2,
    'undone_at': when,
  });
  await insert('recurring_rules', {
    'id': 'recurrente',
    'type': TransactionType.transfer.name,
    'amount': 5000000,
    'currency_code': 'COP',
    'account_id': bank,
    'to_account_id': 'cuenta-wallet',
    'category_id': 'categoria',
    'description': 'Recurrente de prueba',
    'frequency': RecurrenceFrequency.monthly.name,
    'start_date': day,
    'end_date': '2027-11-30',
    'next_date': '2026-12-30',
    'is_automatic': 1,
    'paused_at': when,
    'priority': RecurringPriority.flexible.name,
    'original_amount': 1250,
    'original_currency': 'USD',
    'exchange_rate': 40000000,
    'is_savings': 1,
    'debit_card_id': 'debito',
  });

  // Una operación de cada tipo, y una devolución eliminada con todo lleno.
  for (final type in TransactionType.values) {
    await insert('transactions', {
      'id': 'mov-${type.name}',
      'type': type.name,
      'date': day,
      'description': 'Prueba ${type.name}: ñ, á, "comillas" y 🧾',
    });
  }
  await insert('transactions', {
    'id': 'mov-completo',
    'type': TransactionType.refund.name,
    'date': day,
    'description': 'Con todos los datos',
    'category_id': 'categoria',
    'debit_card_id': 'debito',
    'import_batch_id': 'lote',
    'recurring_rule_id': 'recurrente',
    'refund_of_id': 'mov-expense',
    'fee_of_id': 'mov-cashAdvance',
    'original_amount': 1250,
    'original_currency': 'USD',
    'exchange_rate': 40000000,
    'gmf_amount': 3200,
    'deleted_at': when,
  });
  await insert('entries', {
    'id': 'partida',
    'transaction_id': 'mov-expense',
    'account_id': bank,
    'amount': -800000,
    'currency_code': 'COP',
  });
  for (final (name, mime) in [
    (photo, 'image/jpeg'),
    (pdf, 'application/pdf'),
  ]) {
    await insert('attachments', {
      'id': 'adjunto-$name',
      'transaction_id': 'mov-expense',
      'file_name': name,
      'original_name': 'original-$name',
      'mime_type': mime,
      'size_bytes': 3000,
    });
  }
  await insert('invoices', {
    'transaction_id': 'mov-expense',
    'cufe': 'ab' * 48,
    'nit': '900123456',
    'number': 'FE-PRUEBA-1',
  });
  await insert('reconciliations', {
    'id': 'conciliacion',
    'account_id': bank,
    'date': day,
    'app_balance': 100,
    'real_balance': 200,
    'currency_code': 'COP',
    'adjustment_id': 'mov-adjustment',
  });

  await insert('card_details', {
    'account_id': card,
    'credit_limit': 500000000,
    'statement_day': 15,
    'due_day': 30,
    'fee_amount': 2500000,
    'fee_frequency': FeeFrequency.quarterly.name,
    'fee_next_date': '2027-01-15',
  });
  await insert('installment_plans', {
    'id': 'plan',
    'transaction_id': 'mov-expense',
    'card_id': card,
    'description': 'Compra de prueba',
    'purchase_date': day,
    'prior_paid_count': 2,
    'interest_rate': 21000,
    'interest_basis': InterestBasis.monthly.name,
    'interest_from': 3,
    'note': 'Nota de prueba',
    'priority': RecurringPriority.flexible.name,
  });
  await insert('installments', {
    'id': 'cuota',
    'plan_id': 'plan',
    'number': 3,
    'due_date': '2026-12-30',
    'principal': 400000,
    'paid_by_transaction_id': 'mov-cardPayment',
    'paid_manually_on': day,
    'interest_transaction_id': 'mov-cardFee',
  });

  await insert('loan_details', {
    'account_id': loan,
    'principal': 1000000000,
    'interest_rate': 18000,
    'interest_basis': InterestBasis.annual.name,
    'term_count': 36,
    'installment': 36000000,
    'insurance': 500000,
    'first_due': '2026-12-15',
    'prior_paid_count': 4,
    'priority': RecurringPriority.flexible.name,
    'disbursement_id': 'mov-bankLoan',
  });
  await insert('loan_payments', {
    'transaction_id': 'mov-bankLoanPayment',
    'loan_id': loan,
    'interest': 1200000,
    'insurance': 500000,
    'kind': LoanPaymentKind.extra.name,
    'new_installment': 30000000,
  });

  await insert('people', {
    'id': 'persona',
    'name': 'Persona inventada',
    'note': 'Nota de prueba',
    'archived_at': when,
  });
  await insert('debt_details', {
    'account_id': debt,
    'person_id': 'persona',
    'due_date': '2027-02-28',
  });
  await insert('shared_expense_parts', {
    'id': 'parte',
    'transaction_id': 'mov-sharedExpense',
    'person_id': 'persona',
    'share': 250000,
    'debt_account_id': debt,
    'is_payer': 1,
    'sort_order': 2,
  });

  await insert('budgets', {
    'id': 'presupuesto',
    'category_id': 'categoria',
    'limit_amount': 60000000,
    'currency_code': 'COP',
    'alert_percent': 65,
  });
  await insert('notification_log', {'key': 'aviso-de-prueba'});
  await insert('recurring_occurrences', {
    'rule_id': 'recurrente',
    'date': day,
    'status': OccurrenceStatus.confirmed.name,
    'transaction_id': 'mov-transfer',
  });
  await insert('exchange_rates', {
    'id': 'cambio',
    'base_code': 'USD',
    'quote_code': 'COP',
    'value': 40000000,
    'last_used_at': when,
  });
  await insert('reference_rates', {
    'currency_code': 'COP',
    'per_usd': 3405700000,
    'rate_date': day,
    'provider': 'BANREP',
    'fetched_at': when,
  });
  await insert('interest_rates', {
    'id': 'interes',
    'value': 21000,
    'basis': InterestBasis.monthly.name,
    'note': 'Nota de prueba',
    'last_used_at': when,
  });

  await insert('detected_transactions', {
    'id': 'detectado',
    'sources': CaptureSource.sms.name,
    'type': DetectedType.expense.name,
    'amount': 800000,
    'currency_code': 'COP',
    'merchant': 'Comercio inventado',
    'merchant_key': 'comercio inventado',
    'last4': '1234',
    'occurred_at': when,
    'received_at': when,
    'confidence': CaptureConfidence.high.name,
    'layer': ExtractionLayer.template.name,
    'template_id': 'plantilla',
    'fingerprint': 'huella',
    'status': DetectedStatus.confirmed.name,
    'recurring_rule_id': 'recurrente',
    'recurring_occurrence': day,
    'dismissed_rule_ids': 'recurrente',
    'duplicate_dismissed': 1,
    'transaction_id': 'mov-expense',
    'masked_snippet': 'Compra por ***',
    'resolved_at': when,
  });
  await insert('parser_templates', {
    'id': 'plantilla',
    'issuer': 'Entidad de prueba',
    'origin': TemplateOrigin.learned.name,
    'version': 1,
    'definition': '{}',
  });
  await insert('keyword_rules', {
    'word': 'prueba',
    'type': DetectedType.expense.name,
    'is_active': 0,
  });
  await insert('merchant_rules', {
    'merchant_key': 'comercio inventado',
    'name': 'Comercio inventado',
    'category_id': 'categoria',
    'account_id': bank,
  });
  await insert('recurring_aliases', {
    'rule_id': 'recurrente',
    'alias': 'otro nombre',
  });
  await insert('achievements', {
    'key': 'greenMonth',
    'count': 2,
    'celebrated': 1,
    'earned_at': when,
  });
}
