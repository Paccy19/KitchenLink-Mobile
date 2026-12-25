# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

One Flutter app, **KitchenLink**, for every kind of user. Its single entry point is `lib/main.dart`. It talks to the KitchenLink backend (`../KitchenLink-backend`) using the same endpoints as the website (`../KitchenLink-frontend/API_CONTRACT.md` and its `src/api/`).

**The front door (`lib/root/`), modelled on the website:**
- The app opens on the public marketplace.
- **Sign in** opens "How do you want to sign in?", the same three choices as the website's `RoleSelectModal.jsx`: Customer, Vendor and Delivery Worker. There is no public Admin choice.
- Each choice leads to that role's own sign-in. Each role has its own endpoint and token, as on the backend. Every sign-in field takes a phone number or an email address (`identifier`; the server decides which). Email codes are never shown; SMS codes only come back (`dev_otp`) from a development server.
- **Admins** sign in from Customer with their verified phone. After the code, `/auth/verify-otp` answers `admin_verification_required` with a one-time challenge (no session). `AdminVerifyScreen` (`lib/client/screens/admin_verify_screen.dart`) then takes the admin's email and password (`POST /admin/auth/phone-login`), saves the admin token under `ofk_admin_token` and opens the admin role. It can also "Continue as a customer" (`/auth/continue-as-customer`). A remembered admin role still opens the admin screens directly.
- Every role's sign-in screen has an "Other ways to sign in" button (`OtherSignInButton`) back to the marketplace.
- `KitchenLinkRoot` remembers the last role (`ofk_app_role` in secure storage), so a kitchen or delivery worker reopening the app goes straight to their screens. `RoleStore.read()` reopens a remembered role only while that role's token is still saved; otherwise the app opens on the homepage, never on a sign-in screen.
- Switching role rebuilds that role's screens from scratch (`KeyedSubtree` per role).
- A signed-in kitchen (More → "Back to the marketplace") or delivery worker (Account → "Visit the marketplace") can browse the marketplace without signing out: `RoleSwitcher.visitMarketplace()`. That's a visit, not a switch. The saved role isn't changed, the marketplace shows `ReturnToRoleButton` ("Back to deliveries" / "Back to my kitchen"), and reopening the app goes back to the role. The delivery screens close during the visit, so their GPS stops. Mid-trip, the driver is asked to confirm first.
- Customer sign-in, basket, checkout, orders, chats and support are in `lib/client/` (Provider + http, like the website's customer pages).

| Role | Built by | Stack | Code lives in |
| --- | --- | --- | --- |
| Marketplace (customers) | `buildMarketApp()` in `lib/client/market_app.dart` | Provider + `package:http` | `lib/client/` (+ `lib/api/`, `lib/config.dart`) |
| Admin | `buildAdminApp()` in `lib/screens/admin_app.dart` | Provider + `package:http`, imperative navigation | `lib/api/`, `lib/state/`, `lib/screens/`, `lib/nav/`, `lib/ui/`, `lib/demo/`, `lib/config.dart` |
| Kitchen (vendor) | `KitchenLinkApp` in `lib/app/app.dart` | Riverpod 3 + go_router + Dio | `lib/app/`, `lib/core/`, `lib/features/` |
| Delivery worker (driver) | `KitchenLinkDeliveryApp` in `lib/driver/app/driver_app.dart` | Riverpod 3 + go_router + Dio + geolocator | `lib/driver/`, plus the shared `lib/core/` |

**Two stacks for now.** The marketplace and admin halves (Provider/http) share no code with the kitchen and delivery halves (Riverpod/Dio). The plan is to move everything to Riverpod step by step. Until then, keep each change inside the half that owns it, and don't bring Provider into a Riverpod half or the reverse. The kitchen and delivery halves share `lib/core/`, so a change there affects both. Each role still has its own `MaterialApp` and theme.

## Design system (`lib/design/`)

One look for every role, so the four halves read as one app:
- `tokens.dart`: `KLColors.light` / `.dark` (warm ivory and espresso by day, roasted brown and caramel at night), the type scale (`KLType`: Plus Jakarta Sans for everything people read, DM Serif Display only for large display titles), spacing, radii and shadows.
- `theme.dart`: `klTheme(colors)` is the Material theme every role builds from: `AppTheme` (kitchen, delivery worker), `buildAdminTheme` / `buildTheme` (admin, root) and `buildClientTheme` (marketplace). It sets iOS-style page transitions and back chevron, filled borderless fields, 14 px buttons, 20 px cards and 28 px sheets.
- Role accents (`KLRole`, a theme extension): espresso for customers and kitchens, olive for delivery workers, warm graphite with caramel for admins. They colour only wayfinding (the selected tab, the role's hero card, the route line). Buttons stay espresso in every role.
- `motion.dart`, shared by all roles, and every piece respects the phone's reduce-motion setting:
  - springs
  - `PressScale`: press on touch-down, plus a hover lift and hand cursor for mouse users
  - `Reveal`: a staggered fade-and-rise when a section first appears, with no timers
  - `Bump`: a spring pop when a value changes, used on basket counts and saved hearts
  - `SoftSwitcher`: a cross-fade between two states
- The marketplace's `K` palette (`lib/client/client_theme.dart`) and the admin's `Palette` keep their names, but their values are these tokens. Add new colours to the tokens, not to a screen. `K.strong` / `K.onStrong` are the selected-state fill (espresso by day, caramel at night).
- Design review screenshots: `flutter test tool/shots/market_shots_test.dart --update-goldens` (also `roles_` and `admin_shots_test.dart`) renders real screens at iPhone size in light and dark into `tool/shots/out/` (git-ignored). `SHOTS_IMAGES=<folder of .jpg>` serves photos to the marketplace shots.

## Commands

```bash
flutter pub get
flutter analyze
flutter test                                   # all tests
flutter test test/features/session_test.dart   # one file
flutter test --plain-name "a stored token restores the session"   # one test by name
flutter test test/driver/driver_test.dart      # delivery worker tests
flutter test test/root_test.dart               # front door (role choice) tests
flutter run --dart-define=DEMO_MODE=false      # the app, against a real backend
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:4000/api/v1 --dart-define=DEMO_MODE=false   # web, always served on localhost:5300 (web_dev_config.yaml)
flutter build apk --dart-define=API_BASE_URL=https://api.example.rw/api/v1 --dart-define=DEMO_MODE=false
```

Build-time settings use `--dart-define`:
- **API address.** Use `API_BASE_URL` (or `--dart-define-from-file=<file>.json`, a JSON file of defines you create; none ships in the repo). The default is `10.0.2.2:4000` (the Android emulator's address for the host computer), or `localhost:4000` on web for the admin app. A real phone needs the computer's LAN IP, which can also be typed on the sign-in screen and is saved on the device.
- **Live builds.** An `https` `API_BASE_URL` makes a live build (`AppConfig.isLiveBuild`): it always uses that server, forgets any address saved on the phone, and hides the "Server address" option. The hosted backend is `https://igikoni.online/api/v1`:
  `flutter build apk --release --dart-define-from-file=dart_defines.json --dart-define=API_BASE_URL=https://igikoni.online/api/v1 --dart-define=MARKETPLACE_URL=https://igikoni.online/ --dart-define=DEMO_MODE=false`
- **Admin role only:** `DEMO_MODE` defaults to **true**. The admin screens answer every call on the device from `lib/demo/demo_server.dart` (any email and password, any code `123456`) unless it's built with `--dart-define=DEMO_MODE=false`. The other roles have no demo mode and always need a backend.
- **Other defines:** `MARKETPLACE_URL`, `API_TIMEOUT` and `CARTO_API_KEY`.

**Release signing.** Release builds are signed with KitchenLink's own key when `android/key.properties` exists (git-ignored: `storePassword`, `keyPassword`, `keyAlias` = `kitchenlink`, `storeFile`); the keystore lives outside the repo (`~/.kitchenlink-signing/kitchenlink-release.jks` on the machine that made it, SHA-256 `03:2D:48:74:…:C6:52:48`). Without the file a release build falls back to the debug key, and that APK can't update a phone with the properly signed app. Never commit the keystore or `key.properties`; losing the key means no more updates to installed apps.

**Toolchain:** this machine has Flutter 3.38.7 / Dart 3.10.7. `pubspec.yaml` is pinned for them (`sdk: ^3.10.0`, `go_router ^17`, `flutter_riverpod ^3.3`, `geolocator ^14`). The Android build files use the Flutter 3.38 template's plugin versions (AGP 8.11.1, Kotlin 2.2.20) with Gradle 9.1.0. Gradle has to be 9.1 or newer because the only JDK here is Android Studio's bundled JDK 25, and Gradle 8.x refuses Java 25. Don't raise either without upgrading Flutter. Linting is `flutter_lints` with no custom rules.

## Kitchen (vendor) architecture (`lib/core`, `lib/features`)

- Each feature folder (auth, dashboard, orders, menu, wallet, promotions, chat, notifications, settings, support) has four layers: `data/` (a repository that calls the API), `models/` (JSON parsing and payload building), `application/` (Riverpod notifiers) and `presentation/` (screens and widgets).
- `lib/core/providers.dart` wires the shared `ApiClient` (Dio), `TokenStore` (flutter_secure_storage) and every repository.
- **Routing:** `lib/app/router.dart` uses go_router with one global `redirect` driven by the session status (`appRedirect`). It has a splash screen, `/offline` (no connection at launch), `/blocked` (suspended or rejected account) and login/register screens. The five main tabs sit in a `StatefulShellRoute`: dashboard, orders, menu, wallet and more. A deep link is remembered across sign-in.
- **Polling:** `lib/core/polled_notifier.dart` is the base for live screens. It loads once and then refreshes in the background. A failed background refresh keeps the last good data and never replaces it with an error. Retries are turned off globally (`ProviderScope(retry: (_, _) => null)`), so a failure shows "Try again".
- **Session rules** (`test/features/session_test.dart`): a 401 on a signed-in call ends the session, but a 401 on a public call and a 500 don't. No network at launch keeps the token. Suspended and pending-review accounts are reported separately.
- The backend decides which order actions are allowed (`allowed_next_statuses`). The app never offers "complete". Validation in models (big-event guest ranges, delivery fee ranges, bank account length) mirrors the backend and has tests in `test/features/models_test.dart`.

## Delivery worker architecture (`lib/driver`)

It covers the website's delivery worker pages (`src/pages/driver/`, `src/context/DriverContext.jsx`): offers, active trip, earnings and wallet, history, profile, notifications and support.
- **Layers:** `models/` (JSON parsing), `data/driver_repository.dart` (every `/driver/*` endpoint, one for one with the website's `src/api/driverApi.js`), `application/` (session, live data, GPS, actions) and `presentation/`.
- **Shared code:**
  - `lib/driver/app/driver_app.dart` (`driverOverrides`) gives the app its own token key, `ofk_driver_token`.
  - It reuses the vendor app's `WithdrawScreen` and support screens by pointing `WalletRepository` and `SupportRepository` at `/driver/wallet` and `/driver/support` (`basePath`).
  - Tests skip the first override (`driverOverrides.skip(1)`) to use a memory token store, so keep the token store first in that list.
- **Trip steps come from the server.** `TripAction.forDelivery` offers pickup or start only when `allowed_next_statuses` contains them. The order is assigned → picked_up → out_for_delivery, and then the customer's 6-digit code (`otp_code`, plus an optional `proof_photo_base64` data URI) completes it. Picking up before `kitchen_ready` is refused by the server, and the UI disables it too.
- **Polling:**
  - Offers, the active trip and stats refresh every 10 s.
  - Notifications refresh every 15 s. New offers and trip updates raise `offerAlertProvider` and `tripAlertProvider`, which the shell turns into haptics and a snackbar.
  - Offers load only while the worker is online.
- **GPS** (`application/location.dart`, `LocationTracker`) runs in the foreground only, with no background location.
  - While online: the position is sent once a minute.
  - During a trip: a live stream, sent at most every 4 s when the rider has moved 8 m or more, and at least every 15 s (`shouldSendLiveFix`, the website's rules).
  - Going online shares the position first, so the very first offers are nearby.
- **One trip at a time.** The backend allows several (`max_active_deliveries`), but `/driver/deliveries/active` returns only the newest, so offers are blocked while a trip is open, which keeps an older trip from disappearing.
- **Motion** (`presentation/widgets/motion.dart`):
  - Springs use damping ratio and response.
  - Press feedback starts on touch-down (`PressScale`).
  - Irreversible trip steps use `SlideToConfirm`: it tracks the finger 1:1, projects momentum, rubber-bands at the ends, and has a tap action for screen readers.
  - With the phone's reduce-motion setting on, it uses cross-fades and no springs.

## Admin architecture (`lib/api`, `lib/state`, `lib/screens`)

- `AdminSession` (a ChangeNotifier) holds the token and restores it at launch. `lib/screens/admin_app.dart` switches between the splash, `LoginScreen` and `AdminShell`.
- `lib/api/admin_api.dart` mirrors the website's `src/api/adminApi.js` one for one: the same paths, bodies and query parameters.
- `lib/nav/admin_nav.dart` maps website notification links (`/admin-dashboard/...`) to the app's pages.
- The side menu (`_Drawer` in `admin_shell.dart`) is laid out like the website's: Overview, then one dropdown per section of `Pages.sections` (Operations, Support, Money, Partnerships, Owner, Account), open while one of its pages is showing.
- Ported from the website: Partnerships → Hosts & events (`partnerships_page.dart`: approve / reject / suspend hosts, verify event attendance, mark payouts paid or failed), Operations → Big events (`big_events_page.dart`: pricing, special-delivery requests, resolving disputes), per-order commission on the order screen, the delivery fee records card under Delivery fee by distance.
- **Kitchen consent** (`vendors_page.dart`, the website's VendorConsentAdmin): an admin never sets a kitchen's type or nationwide events directly (`PATCH /admin/vendors/:id/nationwide` is refused, 403 CONSENT_REQUIRED). The kitchen's own type request is approved or declined; otherwise the admin proposes a type or invites to nationwide events (`POST /admin/vendors/:id/consent-requests`), can withdraw it, and sees the history. The vendors list shows the kitchens whose nationwide consent needs review.
- **Signed-in devices** (`lib/design/trusted_devices.dart`, the website's TrustedDevices) is one plain widget for every role on its own token: admin Profile (`/admin/auth/sessions`), the customer profile (`/auth/sessions`), kitchen More and delivery worker Account (`openRoleDevices` in `lib/core/widgets/devices_entry.dart`, `/vendor` and `/driver`).
- `test/e2e/admin_ports_e2e_test.dart` drives these admin screens against a real scratch backend (see `test/e2e/e2e_support.dart`).
- Pages are in `lib/screens/pages/`, and shared UI (theme, format, validation, vendor types) is in `lib/ui/`.
- **When you add or change an admin endpoint, update `lib/demo/demo_server.dart` too**, because the admin app runs on it by default.

## Big-event delivery (customers and kitchens)

- **Pricing:** KitchenLink prices big-event delivery (starting fee + road meters × rate, up to an automatic ceiling). Kitchens never set delivery prices.
- **Kitchens:** More → Delivery coverage (`lib/features/special_delivery/`, `/vendor/delivery-coverage`) chooses where the kitchen delivers (districts or "within N km"). The event package screen has no fee ranges any more.
- **Customers:** `EventOrderScreen` reads the quote's `delivery.status`:
  - `automatic`: the fee comes from the quote.
  - `negotiation_required`: "Request special delivery" (`POST /special-deliveries`).
  - `unavailable`: pick up instead.
  - `pending_location`: pin the venue first.
- **Negotiation:** `SpecialDeliveryScreen` (customer) and `SpecialDeliveryDetailScreen` (kitchen) show only the server's `allowed_actions`: accept to negotiate / ask for information / decline, versioned quotations, and the chat.
- **Booking:** an accepted quotation is booked with `EventOrderScreen(agreementId: …)`. Its venue and fee are locked, and `special_delivery_request_id` is sent at checkout.
- **Delivery confirmation codes**: for food orders they go only to the customer's verified email (or SMS) and are never in the app: the order screen says where the code went and offers "Send my delivery code". Grocery orders need no email: the code is shown on the customer's own order screen (`delivery.code`) and also sent by SMS when SMS is connected. The delivery worker's sheet never shows it.

## Kinyarwanda (`lib/i18n/`)

The EN / RW switch (marketplace header, "How do you want to sign in?", kitchen More, delivery worker account, admin sidebar) is remembered on the phone (`kl_language` in secure storage) and every screen follows at once (`LanguageScope` redraws in place). Screens stay written in English:
- Every screen file imports Material with `hide Text` and `lib/i18n/kl_text.dart`, whose `Text` looks its words up. Strings Material draws itself (field labels and hints, tooltips, bottom-bar and snackbar labels) go through `tr()` / `trn()`. A new screen file: use the same two imports.
- The dictionary is the website's (`rw_phrases.dart`, generated: `node tool/gen_rw_phrases.mjs`) plus the app's own wording (`rw_app.dart`: `rwAppPhrases`, and `rwAppPatterns` for sentences with a number or a name). Anything not in it (names, dishes, amounts) stays as it is; a section title in capitals is looked up in its ordinary spelling.
- `SHOTS_LANGUAGE=rw flutter test tool/shots/<x>_shots_test.dart --update-goldens` renders the screens in Kinyarwanda and prints `KL_MISSING [...]`, the English still without Kinyarwanda.

## Kitchen deliveries and modules

- **Deliveries** (`lib/features/deliveries/`, More → Deliveries): the website's VendorDeliveriesPage on `/vendor/deliveries` and `/vendor/orders/:id/courier/*`. Couriers take deliveries offered to the kitchen's couriers ("I'll deliver it") and finish with the customer's code; coordinators assign couriers or send an order to KitchenLink workers.
- **Workspace** (`lib/features/workspace/workspace.dart`): `GET /vendor/workspace` every 10 s gives permissions and counts. New deliveries waiting for a courier, new store orders and applications to review ring and badge More, like the website.
- **Modules** (`lib/features/modules/`): Store, Programmes and the Report builder show in More only when the kitchen turned them on (`/vendor/modules`) and the person may use them; Settings → Modules turns them on (kitchen admins). Reports download as PDF / Excel through the phone's save dialog.
- **Customers** (`lib/client/screens/module_screens.dart`): a kitchen page links to its store (products go into the same basket, signed-in only) and its programmes (apply, also without dates: "Next intake"); the account menu has "My programme applications".
- **Admin**: Operations → Kitchen modules (`lib/screens/pages/modules_page.dart`), answered by the demo server too.
- **Bookings** (`lib/features/bookings/`, More → Bookings): `GET /vendor/bookings`, tables in use now, table bookings and big events with their exact times.
- **Team inbox** (`lib/features/inbox/`, More → Team inbox): `/vendor/inbox`, the alerts for the person's role (a new big event, an event tomorrow, a table booking an hour away…) and team messages: the website's *Team messages* page, with its Everything / Messages / Alerts filter, "Send a message" (`POST /vendor/inbox`, `notifications.internal`) and "Alerts I get" (staff, `/vendor/inbox/preferences`). `teamAlertProvider` polls it every 15 s and the shell rings for a new one; `appRouteFor` maps the website link in an alert to an app route.

## Kitchen operations pages (`lib/features/ops/`)

The website's floor, money and team pages (`src/pages/vendor/Vendor*Page.jsx`, `kitchenApi.js`), one file per page, shown in More → Work only to whoever the website's menu (`VendorLayout.jsx` `perm`) shows them to:
- Cooking (`/cooking`), Floor and a table's visit (`/floor`), My tables, Take order (`/take-order?table=`), Service & pickup, Tables & QR (seat balances: `SeatBalancesScreen`), Packing.
- Team queue (`/team-queue`, the website's *Team inbox* `VendorTeamQueuePage`, `/vendor/team/queue`, for everyone; the buttons are the server's `actions`).
- Reservations (Bookings / Free tables / Dining now; times are Rwanda time whatever the phone's zone: `rwandaTime`, `pickRwandaDateTime`), Invoices & payments (`/invoices?invoice=`: a payment keeps its `idempotency_key` until the server answers), Cashier till.
- Staff & roles (employees, the once-shown password, roles from the permission catalogue, schedules; Attendance opens the existing `/attendance`), Departments ("Who makes what"), Activity log, Customers (profile, points, discount, feedback, reviews, message customers).
- Inventory (`/inventory`: Stock, History, Purchase orders, Suppliers; a grocery shop sees only "Suppliers & purchases", its stock is its products; receiving a purchase order is the only thing that adds its stock), Finance (`/finance`: Profit & loss, Expenses, Money in & out), Reports (`/kitchen-reports`, the website's period reports with PDF / CSV; the Report builder stays `/reports/builder`), Operations settings (`/operations`: each part is sent only when the role may change it, like the website).
- Kitchen consent: Settings → Kitchen type and Nationwide events show KitchenLink's requests (`ConsentRequestsCard`, Accept / Reject with a note) and "Stop taking nationwide orders" (`POST /vendor/nationwide/withdraw`).
- `ops_kit.dart` is their shared kit: `OpsPage` (one GET, polled; a failed background refresh keeps what is shown; `run()` does one write and shows the server's message), `allowed(route)` (the server's `GET /vendor/permissions` routes, the website's `canRoute`), `askText`, `pickOne`, `Segments`, `Note`, `saveDownload`. `KitchenWorkspace.canIn(permission, [departmentId])` is the website's `canDo`.
- Kitchen tools on an order (`order_tools.dart`, the website's OrderTools, on the order screen): priority, who looks after it, serve at / move to a table, the kitchen's courier, one more / one less / remove / add a dish (bills paid in person, before payment), which department makes each dish, reopen, full history; each control only with its permission (`KitchenWorkspace.canIn`).
- Attendance (`/attendance`) has the website's three views: Today (the board), Register (`attendance_more.dart`: clockings between two days, totals per person, add / correct / delete a clocking) and Regular hours (each person's usual week, `/vendor/work-hours`, for `staff.schedules`).
- `test/e2e/kitchen_floor_e2e_test.dart`, `kitchen_bills_e2e_test.dart`, `kitchen_team_e2e_test.dart` `kitchen_money_e2e_test.dart` and `website_gaps_e2e_test.dart` drive them against a real scratch backend.

## Groceries and Taxi (the marketplace's other two services)

- **Groceries.** A grocery shop is a seller whose type is a grocery type (`serviceOfType` in `lib/ui/vendor_types.dart`); its products go in the grocery basket. Products are sold in steps (`unit` + `unit_amount`, e.g. 0.5 kg); quantities stay whole numbers and the server prices each step. Customers choose what happens if an item runs out (`substitution`: `similar` / `ask` / `none`) on the product sheet and in the basket. With `ask`, the order screen shows "Can we replace an item?" for the shop's offer (`proposed_substitute`); yes or no goes to `POST /orders/:id/items/:itemId/substitution`. Lines the shop weighed show "Weighed: 0.93 kg" and cost what was weighed (`subtotal_rwf`). The Groceries screen searches products across shops (`GET /grocery/products`). A delivered order can be rated once (`POST /orders/:id/review`, `my_review` on the order).
- **The shop's side** is the kitchen half's Store screen (`lib/features/modules/store_screen.dart`, titled "Shop" for grocery shops): step and price per kg in the product form, stock history per product, "not available" on an order line (replace with a similar product, never for more; offer one when the customer said "ask me first"; or take it off and refund), and "Weigh" on lines sold by weight or volume (`POST /vendor/store/orders/:id/items/:itemId/weight`). The product form also takes barcode, cost price, VAT and a promotion (price + dates), each only for those whose permission allows it; it edits `regular_price_rwf`, never the promotional `price_rwf`. Product cards show "in open orders" (`reserved`), the next expiry and the promotion; "Add stock" may record a batch number and expiry date, and a write-off may name the batch. Customers see the regular price crossed out while a product is on promotion. Stocktakes and Returns (`lib/features/modules/shop_counts_returns.dart`, tabs on the Shop screen for those allowed): start a count, enter counts, submit; someone else approves or sends it back. "Record a return" on a finished order; someone else approves (stock back, money back) or refuses. The server's `can_count` / `can_approve` / `can_decide` decide the buttons. Till (`lib/features/modules/shop_till.dart`, a Shop tab for those who take payments): type or scan a barcode (a Bluetooth scanner types like a keyboard) or search, quantities, payment method, change; `POST /vendor/store/till/sales` needs the cashier's open till and records the payment there.
- **Taxi** (`lib/client/screens/taxi_screens.dart`, `lib/client/taxi_api.dart`, one for one with the website's `taxiApi`): "Coming soon" until `/home/services` says taxi is available, then Find a ride / My rides / Drive. As on the website, the Find tab starts with three choices (`_CategoryPicker`): **Taxi** (a car just for you), **Ride** (a seat on a posted ride, below) and **Move in/out** (a rifani, pickup or truck); the first tab is named after the choice ("Find a taxi", "Find pickups"). Taxi and Move use `_HireFinder` (the website's HireFinder): pickup and drop-off, for a move also when (now or a date), loaders and what is moved; `POST /taxi/hire/vehicles` gives the server's price (road km × the vehicle's price per km, plus loaders) and the vehicles with `now` (Available, In use, Off duty); taxis near you are listed before that (`GET /taxi/taxis`, every 20 s). Hiring (`POST /taxi/hire`) is paid in the app like a seat. My rides has All / Taxi / Ride / Move in/out chips over one list (`bookings('all', service)`), split Current / Past. A hire's booking hides Seats, shows the move's details, "Add a photo of your things" (`items-photo`) and "Call the driver". Drivers apply as Ride, Taxi (with a stage) or Move in/out (vehicle type, no seats); Taxi and Move drivers go on and off duty (`PUT /taxi/driver/availability`, the position again every minute while Drive is open), a car can switch Ride ↔ Taxi (`PATCH /taxi/driver`), and a moving job must be accepted (`POST /taxi/journeys/:id/accept`) before it can start. Kept simple: "Find a ride" lists every upcoming ride with a free seat (filter by place); a passenger books instantly and pays by mobile money in the app (no cash, no seat requests, no driver approval). The server prices each seat by the distance travelled on the driver's route, with the delivery fee prices; unpaid bookings are freed after 15 minutes. Drivers post a ride without a price. A driver is a customer account that applied and was approved; the application is kept short: the car (one "Car" field, colour, plate, seats) and a photo of the driving licence (`ApiClient.multipart`). Name and phone come from the account; ID number, licence number/expiry, year, registration and insurance are no longer asked. The server's `allowed_actions` decide every button. The driver's position is sent every 15 s while their journey screen is open and the trip is on.
- **Signing up a shop.** Kitchen sign-up asks "What do you sell?" with the website's three choices: Food (a kitchen), Groceries (a shop) and Products (a shop), a Marketplace shop sent as `service: 'shop'` with one of the Marketplace types (`listing: marketplace`).
- **The shop's product form** keeps five things in front (name, sold by, price, how many you have now, photo); category, brand, SKU, barcode, cost price, VAT, store status, description, promotion, low-stock warning, options and extra photos sit under "More details (optional)", so nothing a shop used is gone. A new product goes straight into the store (`published`) and needs a price unless it is saved as Draft.
- **Order changes and the kitchen's news** (`order_screen.dart`, the website's OrderChanges / OrderIssues): "Change my order" (one less, or take a dish off: `POST /orders/:id/changes`; each line's `change.mode` from the server says now / the kitchen answers / not possible) and the kitchen's messages (a dish late, or one it can't make) with the server's `choices` (`POST /orders/:id/issues/:issueId/respond`).
- **Booking a table** (`lib/client/screens/table_booking_screens.dart`, the website's BookTable / BookingPage): a food kitchen's page shows "Book a table" when `/bookings/kitchens/:id/slots` answers; guests, day, a free time, name and phone. The private booking token (the website's `/booking/:token` link) is kept on the phone (`BookingStore`) and sent as `X-Booking-Token`; "My table bookings" (home and account menus) lists them, with Cancel.
- **Paying at a restaurant table** (`lib/client/screens/table_pay_screen.dart`, `lib/client/table_api.dart`, the website's DineInEntry + the table menu's "Pay for Others"): a food kitchen's page has "At a table here?". The guest types the table and seat numbers (`POST /dine-in/kitchens/:id/seat-sessions`), and the seat's `session_key` goes in `X-Dining-Session-Key` on every `/tables/:token/...` call (`ApiClient.request(headers:)`). They pay their seat, create a one-time code so someone else may pay it, or use another seat's code and pay that seat too (amount per seat, mobile money, `idempotency_key`, polled with `/payments/:id/check`). The seat is remembered per kitchen on the phone. "Not sure of your table or seat?" calls a waiter (`/dine-in/kitchens/:id/assistance`, followed every 4 s); the seat the waiter assigns opens by itself, the request's `assistance_key` being its session key. The seat screen has "Order from the menu" and "Scan the table's QR code".
- **Ordering at a table** (`lib/client/screens/table_menu_screen.dart`, the website's TableMenuPage, `/menu/:token`): what a table's QR code opens. `scanTableQr` (mobile_scanner; home and account menus "Scan a table QR code", `MarketNav.scanTable`, and the seat screen) reads `/menu/<token>` from the code (`tableTokenFromQr`). The screen loads `GET /tables/:token`, opens the seat session for a seat code (`POST /tables/:token/session`, key kept as `ofk_table_session_<token>`), and has: a food basket for that kitchen brought to the table, Call the waiter / Bring the bill (`/tables/:token/requests`, every 15 s), promotions, department chips, the menu with an options sheet, a cart kept per table (`ofk_table_cart_<token>`), "Send order to the kitchen" (`POST /tables/:token/orders`). My orders (`ofk_table_orders_<token>`, each order's `guest_key` sent as `X-Guest-Key`, polled every 8 s): each department's progress, the kitchen's news and choices, Change my order / "Add something (same bill)", a rating once served, the bill, "Keep this link" (copies the website's `menu/<token>#keep=…` link) and "Pay my bill or pay for others" (`openSeatPayments`). `test/e2e/table_menu_e2e_test.dart` drives it. **Table links open in the app** (Android): the manifest's verified intent filter takes `https://igikoni.online/menu/…` and `/taxi/shared/…`; `main.dart` passes `AppLinks().uriLinkStream` to `KitchenLinkRoot(links:)`, `TableLinks.open` (`lib/client/table_link.dart`) imports a `#keep=` link's orders and seat (`importKept`) and sets `TableLinks.pending`, and the marketplace's `_TableLinkOpener` pushes the menu; a signed-in kitchen, delivery worker or admin gets a marketplace visit (role kept). Flutter's own deep linking is off (`flutter_deeplinking_enabled` false) so go_router never sees these links. Android verifies the website's `public/.well-known/assetlinks.json`, which lists the signing certificate's SHA-256 (the release key's, plus the old debug key's for phones still on 1.11.0 or older; drop that one once they have reinstalled). iPhone universal links need an Apple team and Associated Domains, not set up yet. `test/client_table_link_test.dart`.
- **Home and kitchens list**: the home ends with "All dishes" (`GET /home/dishes`, category chips, sort, "Load more dishes"). The kitchens list has the website's browse categories (`GET /vendors/categories` → `?category=`: Kitchen, Coffee, Bakery, Juice bar, Bar, Desserts, with counts), and kitchen cards show what a kitchen offers besides its main type (`offerings`, `Vendor.extraOfferings`).
- **A shared taxi ride** (`taxi_shared_screen.dart`, the website's TaxiSharedPage): the live view of a ride someone shared (`GET /taxi/shared/:token`, every 15 s); `/taxi/shared/…` links open it in the app like table links.
- **Location report**: a signed-in customer's fresh GPS fix is sent to the server (`PUT /auth/me/location`, `LocationReporter` in `location.dart`), like the website; admins see it on the customer.
- **The service tiles** (`ServiceSwitcher` in `service_screens.dart`) each show a small drawn scene (`lib/client/widgets/service_scene.dart`, a CustomPainter matching the website's `ServiceScene.jsx`): steam over a bowl, a basket settling, a taxi on a moving road. It stands still when the phone asks for less motion.
- **Admin:** Settings → Admin approval (`ApprovalSwitchPage`, `/admin/settings/approvals`, owner only; off = new businesses, hosts and taxi drivers are approved at once). Operations → Grocery products and Taxi (`lib/screens/pages/grocery_products_page.dart`, `taxi_page.dart`); Vendors filters by service. The demo server answers them (taxi closed, like the website's demo).

## My Neighbour (`lib/neighbour/`)

The website's My Neighbour (`/neighbour/*`): chats, Everyone, groups, posts, block and report, and Nearby services (find, book and pay, bookings with the 4-digit code, my services, earnings). One self-contained module of plain StatefulWidgets on `NeighbourApi(ApiClient)`, with no Provider or Riverpod inside, so every role opens the same screens with its own token: customers from the home and account menus (`MarketNav.neighbour`), kitchens from More and delivery workers from My account (`openRoleNeighbour` in `lib/core/widgets/neighbour_entry.dart`). Colours come from `KLColors` for the current brightness. As on the website, a chat opens in the body of My Neighbour (`NbConversationView`): in place of the list on a phone (back returns to the list, which keeps its tab), beside it from 768 px wide; bubbles and background use `KLChat` (espresso gradient by day, caramel at night). A My Neighbour account (`home_app: neighbour`) signing in from the header starts in My Neighbour. The account menu's "My accounts" opens the profile on the My accounts card (Switch account). Chats poll every 4 s, the inbox and groups every 10 s (`NbPolling`). Customer sign-in also offers a username and password, a password reset, the recovery code and "Create a My Neighbour account" (`lib/client/widgets/password_sign_in.dart`); the profile's "Username and password" sets them. Admin: Support → My Neighbour reports, Finance → Service bookings and Service payouts (`lib/screens/pages/neighbour_admin_pages.dart`). Uploads send a real content type (`ApiClient.mediaTypeOf`), because the backend checks it.

## Hosts (`lib/client/screens/host_screens.dart`)

A host is a customer account (apply, then wait for approval while approval is on). An approved host's page has the website's five tabs: Overview (stats, Get started, codes, next event, best restaurants, latest earnings), Businesses (invitations, partners with what each earned, "Find a restaurant or shop" through `GET /host/businesses`, kitchens, grocery shops and Marketplace shops), Codes, Events and Money (Withdraw / Withdraw all, payouts, earnings filter). Amounts and statuses come from the server.

## Maps

Every map draws `BaseMapTiles` (`lib/design/base_map.dart`): CARTO's street map, or satellite photos (Esri World Imagery) with CARTO's names on top. `MapStyleButton` switches it for every map at once (`mapSatellite`), and `MapCreditsText` shows the credits the shown map needs. The big-event venue (`VenueSearchField` in `event_order_screen.dart`) suggests places as the customer types and pins the best match by itself until they tap the map.

## Shared rules

- Money is whole RWF from `*_rwf` fields, and the server computes every amount.
- Show the backend's `error.message` to the user.
- Relative upload paths are resolved against the API origin.
- Changing an endpoint here means checking the backend route and the website's `src/api/` for the same change.
