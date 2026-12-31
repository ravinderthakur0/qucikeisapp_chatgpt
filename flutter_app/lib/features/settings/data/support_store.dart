import 'package:quickies/core/data/technical_log.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart' show SK2Transaction;

import '../../../core/data/bounded_http.dart';
import '../../news/data/rss_health.dart';

const tipsUnavailable = 'Tips unavailable.';
const tipAmounts = [1, 2, 5, 10, 50, 100];
String tipId(int amount) => 'quickies_tip_$amount';

class SupportStore extends ChangeNotifier {
  SupportStore(this.http);
  final BoundedHttp http;
  static const mode = String.fromEnvironment('QUICKIES_BILLING_MODE');
  static const endpoint = String.fromEnvironment('QUICKIES_VERIFY_URL');
  static const _appId = String.fromEnvironment('QUICKIES_FIREBASE_APP_ID');
  static final _ids = tipAmounts.map(tipId).toSet();
  final products = <String, ProductDetails>{};
  final _pending = <String>{};
  final _verifying = <String>{};
  final _finished = <String>{};
  StreamSubscription<List<PurchaseDetails>>? _subscription;
  late final _store = InAppPurchase.instance;
  bool _closed = false;
  bool _checking = false;
  String? _order;
  String status = tipsUnavailable;

  bool get configured => (Platform.isIOS || Platform.isAndroid) &&
      const {'sandbox', 'production'}.contains(mode) && _appId.isNotEmpty &&
      endpoint == 'https://us-central1-quickiesnewsapp.cloudfunctions.net/verifySupport';
  bool get busy => _checking || _order != null || _verifying.isNotEmpty;
  bool get canBuy => !busy && _pending.isEmpty && products.isNotEmpty;

  void _show(String value) {
    status = value;
    if (!_closed) notifyListeners();
  }

  void start() {
    if (!configured || _subscription != null) return;
    try {
      _subscription = _store.purchaseStream.listen((events) {
      for (final purchase in events) {
        unawaited(_receive(purchase));
      }
    }, onError: (Object _) {
      _order = null;
      _show('The store is unavailable. Check unfinished purchases before retrying.');
    });
      unawaited(refresh());
    } on Object catch (error, stack) {
      tech.event(Op.payments, error: error, stack: stack);
      _show(tipsUnavailable);
    }
  }

  Future<void> _server(Map<String, Object> data) async {
    final token = await RssHealth.appCheckToken();
    if (token == null || token.isEmpty) throw StateError('App verification unavailable');
    final reply = await http.get(Uri.parse(endpoint),
      limit: 4096, headers: {'X-Firebase-AppCheck': token},
      jsonQuery: {'data': {'mode': mode, 'platform': Platform.isIOS ? 'ios' : 'android', ...data}},
    );
    final body = jsonDecode(utf8.decode(reply.bytes)) as Map<String, Object?>;
    final result = body['result'] as Map<String, Object?>;
    if (result[data['probe'] == true ? 'ready' : 'verified'] != true) {
      throw StateError('Unverified');
    }
  }

  Future<void> refresh() async {
    if (!configured || busy || _closed) return;
    _checking = true;
    products.clear();
    _show('Checking the store…');
    try {
      if (!await _store.isAvailable().timeout(const Duration(seconds: 8))) {
        throw StateError('No store');
      }
      await _server({'probe': true});
      final response = await _store.queryProductDetails(_ids).timeout(const Duration(seconds: 12));
      if (response.error != null) throw StateError('Store query failed');
      for (final p in response.productDetails) {
        if (_ids.contains(p.id) && p.rawPrice > 0 && p.price.isNotEmpty) products[p.id] = p;
      }
      status = products.isEmpty ? tipsUnavailable : '';
      // Consumed tips have no restorable entitlement. Recover unfinished orders only.
      if (Platform.isAndroid) {
        final android = _store.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
        final past = await android.queryPastPurchases().timeout(const Duration(seconds: 12));
        if (past.error != null) throw StateError('Purchase history unavailable');
        _pending.clear();
        for (final purchase in past.pastPurchases) {
          await _receive(purchase);
        }
      } else {
        final past = await SK2Transaction.unfinishedTransactions().timeout(const Duration(seconds: 12));
        for (final purchase in past) {
          await _verify(purchase.productId, purchase.receiptData ?? '', purchase.id);
        }
      }
    } on Object catch (error, stack) {
      tech.event(Op.payments, error: error, stack: stack);
      products.clear();
      status = tipsUnavailable;
    } finally {
      _checking = false;
      _show(_pending.isEmpty ? status : 'A contribution is awaiting confirmation. Check again later.');
    }
  }

  Future<void> buy(int amount) async {
    final product = products[tipId(amount)];
    if (!canBuy || product == null || _closed) return;
    _order = product.id;
    _show('Waiting for the store…');
    try {
      await _server({'probe': true});
      if (_closed || _order != product.id) return;
      final opened = await _store.buyConsumable(
        purchaseParam: PurchaseParam(productDetails: product),
        autoConsume: Platform.isIOS,
      );
      tech.event(Op.payments, failed: !opened);
      if (!opened) throw StateError('Checkout unavailable');
    } on Object catch (error, stack) {
      tech.event(Op.payments, error: error, stack: stack);
      if (_order == product.id) {
        _order = null;
        _show('Checkout did not open. Check your store account and retry.');
      }
    }
  }

  Future<void> _receive(PurchaseDetails event) async {
    final id = event.productID;
    if (!_ids.contains(id) || _closed) return;
    if (id == _order) _order = null;
    switch (event.status) {
      case PurchaseStatus.pending:
        _pending.add(id);
        _show('Pending store approval. No further action is needed.');
      case PurchaseStatus.canceled:
      case PurchaseStatus.error:
        tech.event(Op.payments, failed: event.status == PurchaseStatus.error);
        _pending.remove(id);
        _show(event.status == PurchaseStatus.canceled ? 'Purchase canceled.' : 'Purchase failed. Check your store account.');
      case PurchaseStatus.purchased:
      case PurchaseStatus.restored:
        await _verify(id, event.verificationData.serverVerificationData, event.purchaseID);
    }
  }

  Future<void> _verify(String product, String proof, String? id) async {
    if (!_ids.contains(product) || _closed) return;
    final key = Platform.isIOS ? id ?? '' : proof;
    if (_finished.contains(key) || !_verifying.add(key)) return;
    _pending.add(product);
    _show('Verifying your contribution…');
    try {
      if (proof.isEmpty || key.isEmpty) throw StateError('Missing receipt');
      await _server({'product': product, 'proof': proof, if (Platform.isIOS) 'transaction': key});
      // Play is consumed and acknowledged by the verifier. StoreKit needs local finish.
      if (Platform.isIOS) await SK2Transaction.finish(int.parse(key));
      _finished.add(key);
      _pending.remove(product);
      status = 'Thank you for supporting Quickies.';
    } on Object catch (error, stack) {
      tech.event(Op.payments, error: error, stack: stack);
      status = 'Confirmation pending. Check again before making another purchase.';
    } finally {
      _verifying.remove(key);
      _show(status);
    }
  }

  @override
  void dispose() {
    _closed = true;
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
