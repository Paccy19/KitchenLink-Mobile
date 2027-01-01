import 'api_client.dart';

/// Every `/admin/*` call the website's `src/api/adminApi.js` makes, with the
/// same paths, bodies and query parameters.
class AdminApi {
  AdminApi(this.client);

  final ApiClient client;

  Future<dynamic> _get(String path, [Map<String, Object?>? params]) => client.request('$path${ApiClient.qs(params)}');
  Future<dynamic> _post(String path, [Object? body]) => client.request(path, method: 'POST', body: body);
  Future<dynamic> _put(String path, Object? body) => client.request(path, method: 'PUT', body: body);
  Future<dynamic> _patch(String path, Object? body) => client.request(path, method: 'PATCH', body: body);
  Future<dynamic> _delete(String path) => client.request(path, method: 'DELETE');

  String _id(String value) => ApiClient.id(value);

  // ---- Sign-in and account security --------------------------------------
  Future<dynamic> login(String email, String password) =>
      _post('/admin/auth/login', {'email': email, 'password': password});
  Future<dynamic> me() => _get('/admin/auth/me');
  // Trusted devices: where this account is signed in; sign one or all others out.
  Future<dynamic> devices() => _get('/admin/auth/sessions');
  Future<dynamic> revokeDevice(String id) => _delete('/admin/auth/sessions/${ApiClient.id(id)}');
  Future<dynamic> revokeOtherDevices() => _post('/admin/auth/sessions/revoke-others', {});
  Future<dynamic> changePassword(Json payload) => _post('/admin/auth/change-password', payload);
  // SMS codes: second sign-in step, setup, and codes confirming money actions.
  Future<dynamic> verifyTwoFactor(String challengeToken, String code) =>
      _post('/admin/auth/verify-2fa', {'challenge_token': challengeToken, 'code': code});
  Future<dynamic> startTwoFactor(String phone) => _post('/admin/auth/2fa/start', {'phone': phone});
  Future<dynamic> enableTwoFactor(String phone, String code) =>
      _post('/admin/auth/2fa/enable', {'phone': phone, 'code': code});
  Future<dynamic> disableTwoFactor(String code) => _post('/admin/auth/2fa/disable', {'code': code});
  Future<dynamic> sendActionCode(String purpose) => _post('/admin/auth/action-code', {'purpose': purpose});

  // ---- The owner's platform money (super admin only) ----------------------
  Future<dynamic> ownerOverview() => _get('/admin/platform/owner');
  Future<dynamic> ownerWithdraw(Json body) => _post('/admin/platform/owner/withdrawals', body);
  Future<dynamic> ownerCompleteWithdrawal(String id, Json body) =>
      _post('/admin/platform/owner/withdrawals/${_id(id)}/complete', body);
  Future<dynamic> ownerCancelWithdrawal(String id, Json body) =>
      _post('/admin/platform/owner/withdrawals/${_id(id)}/cancel', body);
  Future<dynamic> ownerAddDestination(Json body) => _post('/admin/platform/owner/destinations', body);
  Future<dynamic> ownerRemoveDestination(String id, Json body) =>
      _post('/admin/platform/owner/destinations/${_id(id)}/remove', body);
  Future<dynamic> ownerAdjustment(Json body) => _post('/admin/platform/owner/adjustments', body);
  Future<dynamic> ownerReconciliation(Json body) => _post('/admin/platform/owner/reconciliations', body);
  Future<dynamic> ownerSavePayoutSettings(Json body) => _put('/admin/platform/owner/payout-settings', body);

  Future<dynamic> dashboard() => _get('/admin/dashboard/overview');

  // ---- The platform's money books (finance role) --------------------------
  Future<dynamic> platformWallet([Map<String, Object?>? params]) => _get('/admin/platform/wallet', params);
  Future<dynamic> platformTransactions([Map<String, Object?>? params]) => _get('/admin/platform/transactions', params);

  Future<dynamic> listNotifications([Map<String, Object?>? params]) => _get('/admin/notifications', params);
  Future<dynamic> markNotificationRead(String id) => _post('/admin/notifications/${_id(id)}/read');
  Future<dynamic> markAllNotificationsRead() => _post('/admin/notifications/read-all');

  Future<dynamic> listUsers([Map<String, Object?>? params]) => _get('/admin/users', params);
  Future<dynamic> getUser(String id, [Map<String, Object?>? params]) => _get('/admin/users/${_id(id)}', params);
  // Erases a customer's personal data on request (cannot be undone).
  Future<dynamic> eraseCustomer(String id) => _post('/admin/users/${_id(id)}/erase', {'confirm': 'ERASE'});
  Future<dynamic> setUserStatus(String id, Json body) => _patch('/admin/users/${_id(id)}/status', body);

  // Customer–kitchen chats, read only.
  Future<dynamic> listChats([Map<String, Object?>? params]) => _get('/admin/chats', params);
  Future<dynamic> getChat(String id, [Map<String, Object?>? params]) => _get('/admin/chats/${_id(id)}', params);
  // My Neighbour reports: only the reported message, never the whole chat.
  Future<dynamic> neighbourReports([Map<String, Object?>? params]) => _get('/admin/neighbour/reports', params);
  Future<dynamic> resolveNeighbourReport(String id, Json body) => _post('/admin/neighbour/reports/${_id(id)}/resolve', body);
  Future<dynamic> liftNeighbourRestriction(String id) => _post('/admin/neighbour/reports/${_id(id)}/lift-restriction', <String, dynamic>{});
  // My Neighbour nearby services: bookings, and provider payouts (sent with a reference).
  Future<dynamic> serviceBookings([Map<String, Object?>? params]) => _get('/admin/neighbour/service-bookings', params);
  Future<dynamic> servicePayouts([Map<String, Object?>? params]) => _get('/admin/neighbour/service-payouts', params);
  Future<dynamic> completeServicePayout(String id, String reference) => _post('/admin/neighbour/service-payouts/${_id(id)}/complete', {'reference': reference});
  Future<dynamic> failServicePayout(String id, String reason) => _post('/admin/neighbour/service-payouts/${_id(id)}/fail', {'reason': reason});
  // Nearby services catalogue (the website's serviceCatalog … reviewCustomService).
  Future<dynamic> serviceCatalog() => _get('/admin/neighbour/service-catalog');
  Future<dynamic> createServiceCategory(Json body) => _post('/admin/neighbour/service-categories', body);
  Future<dynamic> updateServiceCategory(String key, Json body) => _put('/admin/neighbour/service-categories/${_id(key)}', body);
  Future<dynamic> createServiceTemplate(Json body) => _post('/admin/neighbour/service-templates', body);
  Future<dynamic> updateServiceTemplate(String id, Json body) => _put('/admin/neighbour/service-templates/${_id(id)}', body);
  Future<dynamic> updateServiceSettings(Json body) => _put('/admin/neighbour/service-settings', body);
  Future<dynamic> customServices([Map<String, Object?>? params]) => _get('/admin/neighbour/custom-services', params);
  Future<dynamic> reviewCustomService(String id, Json body) => _post('/admin/neighbour/custom-services/${_id(id)}/review', body);
  // Car rental (the backend's CAR_RENTAL.md): cars listed for rent, a check or a pause, and disputed extra charges.
  Future<dynamic> rentalVehicles([Map<String, Object?>? params]) => _get('/admin/neighbour/rentals/vehicles', params);
  Future<dynamic> reviewRentalVehicle(String id, Json body) => _post('/admin/neighbour/rentals/vehicles/${_id(id)}/review', body);
  Future<dynamic> resolveRentalCharges(String id, Json body) => _post('/admin/neighbour/rentals/bookings/${_id(id)}/resolve', body);

  Future<dynamic> listVendors([Map<String, Object?>? params]) => _get('/admin/vendors', params);
  Future<dynamic> vendorCounts() => _get('/admin/vendors/counts');
  // GROCERIES: products of every grocery shop; hide one (with a reason the shop sees) or show it again.
  Future<dynamic> groceryProducts([Map<String, Object?>? params]) => _get('/admin/grocery/products', params);
  Future<dynamic> setGroceryProductStatus(String id, Json body) => _patch('/admin/grocery/products/${ApiClient.id(id)}', body);

  // This order's commission % (null = back to the commission rules), until the kitchen is paid.
  Future<dynamic> setOrderCommission(String id, Json body) => _put('/admin/orders/${ApiClient.id(id)}/commission', body);

  // Every order charged the standard delivery fee: distance, calculation and the worker's trip.
  Future<dynamic> deliveryFeeRecords([Map<String, Object?>? params]) => _get('/admin/settings/delivery-fees/records', params);

  // Changes that need the kitchen's consent: {kind: 'vendor_type' | 'nationwide', proposed_value, reason}.
  Future<dynamic> proposeVendorChange(String id, Json body) => _post('/admin/vendors/${ApiClient.id(id)}/consent-requests', body);
  Future<dynamic> vendorConsentRequests(String id) => _get('/admin/vendors/${ApiClient.id(id)}/consent-requests');
  // Every request ({status, kind, vendor_id, page, limit}) and the kitchens whose nationwide consent needs review.
  Future<dynamic> consentRequests([Map<String, Object?>? params]) => _get('/admin/consent-requests', params);
  Future<dynamic> withdrawConsentRequest(String requestId, [String note = '']) => _post('/admin/consent-requests/${ApiClient.id(requestId)}/withdraw', {'note': note});

  // DELIVERIES → Big events: big-event delivery pricing and special delivery negotiations (AdminDeliveryManagementPage).
  Future<dynamic> bigEventDelivery() => _get('/admin/settings/big-event-delivery');
  Future<dynamic> saveBigEventDelivery(Json body) => _put('/admin/settings/big-event-delivery', body);
  Future<dynamic> specialDeliveries([Map<String, Object?>? params]) => _get('/admin/special-deliveries', params);
  Future<dynamic> specialDelivery(String id) => _get('/admin/special-deliveries/${ApiClient.id(id)}');
  Future<dynamic> resolveSpecialDeliveryDispute(String id, Json body) => _post('/admin/special-deliveries/${ApiClient.id(id)}/resolve-dispute', body);

  // PARTNERSHIPS: host applications, host events to verify and host payouts (the website's AdminHostsPage).
  Future<dynamic> listHosts([Map<String, Object?>? params]) => _get('/admin/hosts', params);
  Future<dynamic> setHostStatus(String id, Json body) => _post('/admin/hosts/${ApiClient.id(id)}/status', body);
  Future<dynamic> listHostEvents([Map<String, Object?>? params]) => _get('/admin/hosts/events', params);
  Future<dynamic> verifyHostEvent(String id, Json body) => _post('/admin/hosts/events/${ApiClient.id(id)}/verify', body);
  Future<dynamic> listHostWithdrawals([Map<String, Object?>? params]) => _get('/admin/host-withdrawals', params);
  Future<dynamic> setHostWithdrawalStatus(String id, Json body) => _post('/admin/host-withdrawals/${ApiClient.id(id)}/status', body);

  // TAXI: the website's `adminTaxiApi` (src/api/taxiApi.js), one for one.
  Future<dynamic> taxiDrivers([Map<String, Object?>? params]) => _get('/admin/taxi/drivers', params);
  Future<dynamic> taxiDriver(String id) => _get('/admin/taxi/drivers/${ApiClient.id(id)}');
  Future<dynamic> reviewTaxiDriver(String id, String decision, [String reason = '']) =>
      _post('/admin/taxi/drivers/${ApiClient.id(id)}/review', {'decision': decision, 'reason': reason});
  /// The private document file (licence, ID, registration): fetch with [ApiClient.file].
  String taxiDriverDocumentPath(String id, int index) => '/admin/taxi/drivers/${ApiClient.id(id)}/documents/$index';
  Future<dynamic> taxiOverview() => _get('/admin/taxi/overview');
  Future<dynamic> taxiJourneys([Map<String, Object?>? params]) => _get('/admin/taxi/journeys', params);
  Future<dynamic> taxiBookings([Map<String, Object?>? params]) => _get('/admin/taxi/bookings', params);
  Future<dynamic> resolveTaxiBooking(String id, Json body) => _post('/admin/taxi/bookings/${ApiClient.id(id)}/resolve', body);
  Future<dynamic> taxiReports([Map<String, Object?>? params]) => _get('/admin/taxi/reports', params);
  Future<dynamic> updateTaxiReport(String id, Json body) => _post('/admin/taxi/reports/${ApiClient.id(id)}', body);
  Future<dynamic> taxiPayouts([Map<String, Object?>? params]) => _get('/admin/taxi/payouts', params);
  Future<dynamic> completeTaxiPayout(String id, String reference) => _post('/admin/taxi/payouts/${ApiClient.id(id)}/complete', {'reference': reference});
  Future<dynamic> failTaxiPayout(String id, String reason) => _post('/admin/taxi/payouts/${ApiClient.id(id)}/fail', {'reason': reason});
  Future<dynamic> getVendor(String id) => _get('/admin/vendors/${_id(id)}');
  Future<dynamic> reviewVendorDocuments(String id) => _post('/admin/vendors/${_id(id)}/documents/review');
  Future<dynamic> setVendorStatus(String id, Json body) => _patch('/admin/vendors/${_id(id)}/status', body);
  // { vendor_type } to set it directly, or { decision: 'approve' | 'reject' } for the vendor's request.
  Future<dynamic> setVendorType(String id, Json body) => _patch('/admin/vendors/${_id(id)}/type', body);
  // Nationwide events: true / false, or null for the type default (Caterers on).
  Future<dynamic> setVendorNationwide(String id, bool? enabled) =>
      _patch('/admin/vendors/${_id(id)}/nationwide', {'enabled': enabled});

  Future<dynamic> listDrivers([Map<String, Object?>? params]) => _get('/admin/drivers', params);
  Future<dynamic> driverCounts() => _get('/admin/drivers/counts');
  Future<dynamic> getDriver(String id) => _get('/admin/drivers/${_id(id)}');
  Future<dynamic> setDriverStatus(String id, Json body) => _patch('/admin/drivers/${_id(id)}/status', body);
  Future<dynamic> liveDeliveries([Map<String, Object?>? params]) => _get('/admin/deliveries/live', params);
  // One delivery's rider position, route and ETA.
  Future<dynamic> deliveryLive(String deliveryId) => _get('/admin/deliveries/${_id(deliveryId)}/live');
  // Operations: live map, late pickups, rules in force.
  Future<dynamic> liveMap() => _get('/admin/operations/live-map');
  Future<dynamic> latePickups([Map<String, Object?>? params]) => _get('/admin/operations/late-pickups', params);
  Future<dynamic> operationsRules() => _get('/admin/operations/rules');
  // Dispatch and customer-pickup rules (notification radius, re-offer interval...).
  Future<dynamic> saveOperationsRules(Json body) => _put('/admin/operations/rules', body);
  // Delivery fee by distance ranges.
  Future<dynamic> deliveryFees() => _get('/admin/settings/delivery-fees');
  Future<dynamic> saveDeliveryFees(Json body) => _put('/admin/settings/delivery-fees', body);
  // Banks for withdrawals and each bank's account-number length.
  Future<dynamic> bankFormats() => _get('/admin/settings/banks');
  Future<dynamic> saveBankFormats(Json body) => _put('/admin/settings/banks', body);
  // Admin approval on or off (owner only). Off: new businesses, hosts and taxi drivers are approved at once.
  Future<dynamic> approvalSettings() => _get('/admin/settings/approvals');
  Future<dynamic> saveApprovalSettings(Json body) => _put('/admin/settings/approvals', body);
  // Delivery timing rules (warning / late / automatic reassign), in minutes.
  Future<dynamic> deliveryTiming() => _get('/admin/operations/delivery-timing');
  Future<dynamic> saveDeliveryTiming(Json body) => _put('/admin/operations/delivery-timing', body);

  Future<dynamic> listOrders([Map<String, Object?>? params]) => _get('/admin/orders', params);
  Future<dynamic> getOrder(String id) => _get('/admin/orders/${_id(id)}');
  // Delivery workers near the kitchen, for support to call before reassigning.
  Future<dynamic> nearbyDrivers(String id, [Map<String, Object?>? params]) =>
      _get('/admin/orders/${_id(id)}/nearby-drivers', params);
  Future<dynamic> updateOrderStatus(String id, Json body) => _patch('/admin/orders/${_id(id)}/status', body);
  Future<dynamic> cancelOrder(String id, Json body) => _post('/admin/orders/${_id(id)}/cancel', body);
  Future<dynamic> reassignDriver(String id, Json body) => _post('/admin/orders/${_id(id)}/reassign-driver', body);

  Future<dynamic> listPayments([Map<String, Object?>? params]) => _get('/admin/payments', params);
  Future<dynamic> paymentSummary([Map<String, Object?>? params]) => _get('/admin/payments/summary', params);

  Future<dynamic> listCommissions([Map<String, Object?>? params]) => _get('/admin/commissions', params);
  Future<dynamic> createCommission(Json body) => _post('/admin/commissions', body);
  Future<dynamic> updateCommission(String id, Json body) => _put('/admin/commissions/${_id(id)}', body);
  Future<dynamic> deleteCommission(String id) => _delete('/admin/commissions/${_id(id)}');

  Future<dynamic> listPayouts([Map<String, Object?>? params]) => _get('/admin/payouts', params);
  Future<dynamic> payoutBalances([Map<String, Object?>? params]) => _get('/admin/payouts/balances', params);
  Future<dynamic> payoutSummary([Map<String, Object?>? params]) => _get('/admin/payouts/summary', params);
  Future<dynamic> updatePayout(String id, Json body) => _patch('/admin/payouts/${_id(id)}', body);

  Future<dynamic> listRefunds([Map<String, Object?>? params]) => _get('/admin/refunds', params);
  Future<dynamic> updateRefund(String id, Json body) => _patch('/admin/refunds/${_id(id)}', body);

  Future<dynamic> listCategories() => _get('/admin/categories');

  // Kitchen modules (the website's adminModulesApi).
  Future<dynamic> modulesOverview() => _get('/admin/modules');
  Future<dynamic> setModuleAvailable(String key, bool available) => _put('/admin/modules/${_id(key)}', {'available': available});
  Future<dynamic> modulesForVendor(String vendorId) => _get('/admin/modules/vendors/${_id(vendorId)}');
  Future<dynamic> setModuleForVendor(String vendorId, String key, bool allowed) =>
      _put('/admin/modules/vendors/${_id(vendorId)}/${_id(key)}', {'allowed': allowed});
  Future<dynamic> createCategory(Json body) => _post('/admin/categories', body);
  Future<dynamic> updateCategory(String id, Json body) => _put('/admin/categories/${_id(id)}', body);
  Future<dynamic> deleteCategory(String id, {bool force = false}) =>
      _delete('/admin/categories/${_id(id)}${force ? '?force=true' : ''}');
  Future<dynamic> reorderCategories(List<Json> items) => _patch('/admin/categories/reorder', {'items': items});

  // ---- Marketplace catalogue: one global category tree, its fields, shops' requests ----
  // Hero adverts (owner): the pictures turning in each service's hero.
  Future<dynamic> heroAdverts([Map<String, Object?>? params]) => _get('/admin/hero-adverts', params);
  Future<dynamic> createHeroAdvert(Json body) => _post('/admin/hero-adverts', body);
  Future<dynamic> updateHeroAdvert(String id, Json body) => _patch('/admin/hero-adverts/${ApiClient.id(id)}', body);
  Future<dynamic> deleteHeroAdvert(String id) => _delete('/admin/hero-adverts/${ApiClient.id(id)}');
  // Adverts customers asked for (they pay once approved).
  Future<dynamic> approveHeroAdvert(String id) => _post('/admin/hero-adverts/${ApiClient.id(id)}/approve', <String, dynamic>{});
  Future<dynamic> rejectHeroAdvert(String id, String reason) => _post('/admin/hero-adverts/${ApiClient.id(id)}/reject', {'reason': reason});
  Future<dynamic> marketCategories() => _get('/admin/marketplace/categories');
  Future<dynamic> createMarketCategory(Json body) => _post('/admin/marketplace/categories', body);
  Future<dynamic> updateMarketCategory(String id, Json body) => _patch('/admin/marketplace/categories/${_id(id)}', body);
  Future<dynamic> reorderMarketCategories(Json body) => _patch('/admin/marketplace/categories/reorder', body);
  Future<dynamic> marketTemplate(String id) => _get('/admin/marketplace/categories/${_id(id)}/template');
  Future<dynamic> saveMarketTemplate(String id, List<Json> attributes) =>
      _put('/admin/marketplace/categories/${_id(id)}/template', {'attributes': attributes});
  Future<dynamic> marketAttributes([Map<String, Object?>? params]) => _get('/admin/marketplace/attributes', params);
  Future<dynamic> createMarketAttribute(Json body) => _post('/admin/marketplace/attributes', body);
  Future<dynamic> updateMarketAttribute(String id, Json body) => _patch('/admin/marketplace/attributes/${_id(id)}', body);
  Future<dynamic> categoryRequests([Map<String, Object?>? params]) => _get('/admin/marketplace/category-requests', params);
  Future<dynamic> reviewCategoryRequest(String id, Json body) => _post('/admin/marketplace/category-requests/${_id(id)}/review', body);

  Future<dynamic> listComplaints([Map<String, Object?>? params]) => _get('/admin/complaints', params);
  Future<dynamic> getComplaint(String id) => _get('/admin/complaints/${_id(id)}');
  Future<dynamic> createComplaint(Json body) => _post('/admin/complaints', body);
  Future<dynamic> updateComplaint(String id, Json body) => _patch('/admin/complaints/${_id(id)}', body);

  Future<dynamic> analyticsOverview([Map<String, Object?>? params]) => _get('/admin/analytics/overview', params);
  Future<dynamic> analyticsSales([Map<String, Object?>? params]) => _get('/admin/analytics/sales', params);
  Future<dynamic> analyticsPayouts([Map<String, Object?>? params]) => _get('/admin/analytics/payouts', params);

  Future<dynamic> listActions([Map<String, Object?>? params]) => _get('/admin/actions', params);

  // ---- Team (owner only) --------------------------------------------------
  Future<dynamic> listTeam() => _get('/admin/team');
  Future<dynamic> inviteMember(Json body) => _post('/admin/team/invitations', body);
  Future<dynamic> resendInvitation(String id) => _post('/admin/team/${_id(id)}/resend-invitation');
  Future<dynamic> changeMemberRole(String id, Json body) => _patch('/admin/team/${_id(id)}/role', body);
  Future<dynamic> deactivateMember(String id) => _post('/admin/team/${_id(id)}/deactivate');
  Future<dynamic> reactivateMember(String id, Json body) => _post('/admin/team/${_id(id)}/reactivate', body);
  Future<dynamic> removeMember(String id) => _delete('/admin/team/${_id(id)}');

  // ---- Invitation link (no sign-in) ---------------------------------------
  Future<dynamic> getInvitation(String token) => _get('/admin/auth/invitations/${_id(token)}');
  Future<dynamic> acceptInvitation(String token, Json body) =>
      _post('/admin/auth/invitations/${_id(token)}/accept', body);
}
