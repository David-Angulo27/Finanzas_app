import 'package:material_ui/material_ui.dart';

import '../../domain/accounts/account.dart';

IconData accountIcon(AccountKind kind) => switch (kind) {
  AccountKind.cash => Icons.payments_outlined,
  AccountKind.bank => Icons.account_balance_outlined,
  AccountKind.savings => Icons.savings_outlined,
  AccountKind.checking => Icons.account_balance_wallet_outlined,
  AccountKind.wallet => Icons.phone_android_outlined,
  AccountKind.creditCard => Icons.credit_card,
  AccountKind.personPayable => Icons.person_outline,
  AccountKind.personReceivable => Icons.person_outline,
};
