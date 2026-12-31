import 'package:flutter/material.dart';

/// Store a stable choice per event type. Never store a font code point.
enum CalendarEvent {
  birthday('Birthday', {
    'Cake': Icons.cake_rounded,
    'Present': Icons.redeem_rounded,
    'Party': Icons.celebration_rounded,
    'Flower': Icons.local_florist_rounded,
    'Heart': Icons.favorite_rounded,
  }),
  payday('Payday', {
    'Banknotes': Icons.payments_rounded,
    'Wallet': Icons.account_balance_wallet_rounded,
    'Bank': Icons.account_balance_rounded,
    'Savings': Icons.savings_rounded,
    'Card': Icons.credit_card_rounded,
  }),
  debt('Debt due', {
    'Handshake': Icons.handshake_outlined,
    'Due date': Icons.event_busy_rounded,
    'Clock': Icons.schedule_rounded,
    'Balance': Icons.balance_rounded,
    'Reminder': Icons.notifications_rounded,
  });

  const CalendarEvent(this.label, this.choices);
  final String label;
  final Map<String, IconData> choices;
  String get preferenceKey => 'calendar_icon_$name';
  String get defaultChoice => choices.keys.first;
}
