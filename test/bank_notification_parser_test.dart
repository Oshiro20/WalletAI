import 'package:flutter_test/flutter_test.dart';
import 'package:wallet_ai/core/services/bank_notification_parser.dart';

void main() {
  final now = DateTime(2026, 11, 30, 14, 30);

  group('BankNotificationParser (bancos y billeteras peruanas)', () {
    test('detecta gasto de Yape con destinatario', () {
      final res = BankNotificationParser.parse(
        id: '1',
        packageName: 'com.bcp.innovacxion.yapeapp',
        bankLabel: 'Yape',
        title: '¡Yapeaste!',
        text: 'Yapeaste S/ 15.50 a JUAN PEREZ',
        timestamp: now,
      );
      expect(res, isNotNull);
      expect(res!.amount, 15.5);
      expect(res.currency, 'PEN');
      expect(res.type, 'expense');
      expect(res.bankLabel, 'Yape');
      expect(res.counterparty, 'Juan Perez');
    });

    test('detecta ingreso de Yape ("te envió un pago")', () {
      final res = BankNotificationParser.parse(
        id: '2',
        packageName: 'com.bcp.innovacxion.yapeapp',
        bankLabel: 'Yape',
        title: 'Confirmación de Pago',
        text: 'MARIA LOPEZ te envió un pago por S/ 50.00',
        timestamp: now,
      );
      expect(res, isNotNull);
      expect(res!.amount, 50.0);
      expect(res.type, 'income');
      expect(res.counterparty, 'Maria Lopez');
    });

    test('detecta compra con tarjeta Interbank en comercio', () {
      final res = BankNotificationParser.parse(
        id: '3',
        packageName: 'pe.com.interbank.mobilebanking',
        bankLabel: 'Interbank',
        title: 'Compra aprobada',
        text: 'Realizaste una compra por S/ 145.90 en PLAZA VEA con tu tarjeta',
        timestamp: now,
      );
      expect(res, isNotNull);
      expect(res!.amount, 145.9);
      expect(res.currency, 'PEN');
      expect(res.type, 'expense');
      expect(res.counterparty, 'Plaza Vea');
    });

    test('detecta Plin recibido dentro de Interbank', () {
      final res = BankNotificationParser.parse(
        id: '4',
        packageName: 'pe.com.interbank.mobilebanking',
        bankLabel: 'Interbank',
        title: '¡Recibiste un Plin!',
        text: 'Recibiste un Plin de S/ 35.00 de Ana Torres',
        timestamp: now,
      );
      expect(res, isNotNull);
      expect(res!.amount, 35.0);
      expect(res.type, 'income');
      expect(res.bankLabel, 'Interbank (Plin)');
      expect(res.counterparty, 'Ana Torres');
    });

    test('detecta consumo en dólares (USD) en BCP/BBVA', () {
      final res = BankNotificationParser.parse(
        id: '5',
        packageName: 'com.bcp.bank.bcp',
        bankLabel: 'BCP',
        title: 'Consumo con tarjeta',
        text: 'Consumo por US\$ 12.99 en NETFLIX el 30/11',
        timestamp: now,
      );
      expect(res, isNotNull);
      expect(res!.amount, 12.99);
      expect(res.currency, 'USD');
      expect(res.type, 'expense');
      expect(res.counterparty, 'Netflix');
    });

    test('descarta códigos OTP, claves y publicidad bancaria', () {
      final otp = BankNotificationParser.parse(
        id: '6',
        packageName: 'com.bcp.bank.bcp',
        bankLabel: 'BCP',
        title: 'Clave dinámica',
        text: 'Tu código de verificación es 482910 para S/ 100.00',
        timestamp: now,
      );
      expect(otp, isNull);

      final promo = BankNotificationParser.parse(
        id: '7',
        packageName: 'pe.com.interbank.mobilebanking',
        bankLabel: 'Interbank',
        title: 'Promoción exclusiva',
        text: 'Aprovecha 30% de descuento hasta S/ 50.00 hoy',
        timestamp: now,
      );
      expect(promo, isNull);
    });
  });
}
