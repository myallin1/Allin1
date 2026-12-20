# Codex Work Completion Protocol (User-Mandated)

- Windows runner accepts `--console` to open a live diagnostic console when
  launched outside a terminal. Console stream redirection checks successful
  `freopen_s` results; startup/window creation diagnostics go to stderr.
  Build/install verification is required before claiming this flag is live.

- Windows remote host revokes PIN authorization and rotates its session PIN
  when the peer disconnects/fails and before asynchronous stop cleanup.
  Reconnection must authenticate again; installed binaries require rebuilding
  before this source change can be claimed as live verified.

## Admin mobile development bridge (in progress)

- Codex GitHub issues use an exact `[chitti-codex]` marker and are handled by
  `tools/codex_issue_worker.js` on this laptop using its ChatGPT-signed-in
  Codex CLI. An `@codex` issue mention alone does not start implementation.
- The Codex worker accepts only open issues authored by `myallin1`. It posts
  a `[chitti-codex-plan]` comment, waits for a later owner-authored
  `[chitti-codex-approved]` comment, then codes in an isolated Git worktree
  and opens a draft PR. It never merges or deploys. Up to five issues run
  concurrently. Chitti's Development Monitor displays their GitHub labels and
  PR links; the user supervises Chitti from the Admin app.
- `tools/start_codex_issue_worker.ps1` starts this runner at Windows login.
  An off or sleeping laptop cannot process these issues. This path uses the
  ChatGPT login on the laptop, not a paid API key. Its child Codex process
  omits this desktop app's stale `CODEX_WINDOWS_REGISTERED_CORE` setting so
  the installed sandbox runtime can run; it does not disable sandboxing.
- Live laptop smoke evidence: owner issue #298 reached plan, approval, and
  review-ready; draft PR #299 contains only the requested documentation file.
  That proves issue-to-PR on this repo, not phone UI, app build/install, or
  delivery across all registered projects.

- Admin app tasks use `antigravity_bridge_tasks` in Firestore. A queued task is
  not proof that the laptop IDE has received it.
- `tools/antigravity_bridge_worker.js` is the laptop consumer. It requires
  either Google Application Default Credentials supplied outside this
  repository or `--firebase-cli-account` with the signed-in project account.
  The latter creates a process-lifetime ADC file in the user's temp folder.
  Never embed credentials in app code or commit a service-account file.
- `tools/start_bridge_worker.ps1` starts the worker hidden at user login.
  Firestore snapshot listening handles new tasks; an infrequent recovery query
  requeues tasks whose worker lease expired. A sleeping/off laptop cannot
  process bridge tasks until it starts again.
- The worker runs Antigravity in plan mode first. Only an admin approval of
  `awaiting_approval` may advance a task to coding. Coding uses a separate Git
  worktree and opens a draft PR; a draft PR is not a verified build or release.
- Firestore client rules allow admin reads/creates and only the approval
  transition. Worker status changes require server credentials.
- This bridge has not been verified end to end on a phone. Do not describe it
  as connected or complete until a live task reaches a reviewed PR and build.

These rules apply to every task worked on in this repository:

- Treat a started task as active until the requested end state is actually
  reached and verified. Do not stop at a plan, partial patch, or plausible
  explanation.
- Before editing, inspect the current worktree, relevant source files, routes,
  providers, tests, and applicable child `AGENTS.md` files.
- Work in a loop: audit current behavior, identify the concrete cause,
  implement the fix, re-audit the affected surface, run the strongest
  practical analyzer/tests, and fix every failure found. Repeat until the
  audit is clean or a genuine external blocker requires user direction.
- After every meaningful edit, inspect the current files/diff again. Do not
  rely only on intent, a grep with no obvious hit, or an old report.
- Match verification scope to the request: a narrow check cannot prove a
  repository-wide requirement. For broad work, maintain a written audit with
  findings, fixed items, remaining items, and evidence.
- Do not claim completion while known required work remains. If verification
  is slow or inconclusive, report it accurately and continue with other safe
  evidence-gathering or fixes; do not call an unverified result green.
- Preserve unrelated user changes. Use localized patches, keep documentation
  and durable project instructions in sync, and leave the repository
  buildable and reviewable.

# Allin1 Super App - Trae AI Developer Guidelines

## 1. Project Context & Brand Identity

- **Business:** NJ Tech (Mobile, Laptops & Electronic Gadgets Service Center), located in Erode, Tamil Nadu.
- **App Name:** Allin1 Super App.
- **Core Theme:** Premium Pink & White signature theme. Always utilize existing color variables (e.g., `kPink`, `kBg`, `kSurface`, `kText`).

## 2. UI/UX Design Standards

- **Inspiration:** Follow PhonePe, Spotify, and Zaaroz app design standards for premium feel.
- **Components:** \* Use rounded corners heavily (`BorderRadius.circular(16)` to `24`).
  - Keep layouts clean, breathable, and avoid cluttered elements.
  - Use optimistic UI updates for Wallets and Rewards.
- **Banners & Ads:** Implement auto-scrolling features (PageViews with Timers) for promotional banners at the top or bottom of tabs.

## 3. Coding & Execution Rules

- **MANDATORY 4-PHASE EXECUTION PROTOCOL (Analyze -> Plan -> Confirm -> Execute):** 
  - **NO IMMEDIATE CODING / EDITING:** NEVER start writing or modifying code immediately upon receiving a prompt or task.
  - **Phase 1: Deep Analysis:** Inspect existing code, dependencies, data models, routes, and `AGENTS.md` contracts first.
  - **Phase 2: Comprehensive Plan:** Formulate an exact step-by-step implementation plan covering potential side effects, state management, and edge cases.
  - **Phase 3: User Confirmation:** Present the plan clearly to Nizam/Admin for review and approval BEFORE executing.
  - **Phase 4: Surgical Execution & Self-Audit:** Only after explicit approval, apply surgical patches, run `flutter analyze` & relevant tests, self-audit using grep, and report back.
- **Surgical Strikes Only:** NEVER rewrite or delete entire files unless explicitly instructed. Apply exact, localized patches to specific widgets or methods.
- **Zero Breakage:** Ensure new UI features (like buttons or carousels) integrate seamlessly without breaking existing layouts, `SingleChildScrollView` structures, or Stack positions.
- **No Hallucinations:** Do not invent non-existent third-party packages or dummy assets. Stick strictly to the provided codebase architecture and imports.

***

## 4. graphify Rules (Knowledge Graph Navigation)

This project has a graphify knowledge graph at `graphify-out/`.

Rules:

- Before answering architecture or codebase questions, read `graphify-out/GRAPH_REPORT.md` for god nodes and community structure.
- If `graphify-out/wiki/index.md` exists, navigate it instead of reading raw files.
- For cross-module "how does X relate to Y" questions, prefer `graphify query "<question>"`, `graphify path "<A>" "<B>"`, or `graphify explain "<concept>"` over grep — these traverse the graph's EXTRACTED + INFERRED edges instead of scanning files.
- After modifying code files in this session, run `graphify update .` to keep the graph current (AST-only, no API cost).

## 5. Repository Knowledge & Durable Memory (DOCS-INDEX)

- **Agent Neutrality:** Agents must prioritize durable repository contracts (`AGENTS.md`, maps) over conversational memory. Do not rely on chat history for architectural rules.
- **Read Before Editing:** Agents MUST read this root `AGENTS.md` and any relevant child `AGENTS.md` before making changes.
- **Update After Editing:** If a meaningful change affects architecture, permissions, routing, or workflows, the agent MUST update this `AGENTS.md` (or the child doc) before concluding the task.

## 6. GitHub, PR, & Versioning Workflow

Treat feature requests and bug reports as issue work.

- **Branch Naming:** Use `agent/issue-<number>-<slug>` for existing issues, or `agent/<type>-<slug>` for issue-less work.
- **Versioning:** Use semantic versioning (vX.Y.Z).
- **Changelog:** Record user-facing, product, architecture, and workflow changes in `CHANGELOG.md` before a merge or release.

## 7. Hierarchical Documentation & Design Contracts

- **Child Docs:** When a folder becomes a durable boundary with its own specific rules, create a nested child `AGENTS.md` inside that folder. Child docs control local work details but cannot weaken root DOCS-INDEX rules.
- **Design Contracts:** Any major visual/UI project should route layout and brand work to a `Design.md` file before scaffolding the actual code.

## 8. Notification & Ping Timing Contracts (Hero App)

These are the CURRENT, verified values in code — keep this section in
sync whenever any of these constants change, so future agents don't
have to re-derive them from source:

- **Service-request broadcast ping expiry:** 90 seconds
  (`kServiceRequestPingExpirySeconds` in
  `lib/services/service_request_service.dart`). Applies to Hero
  Booking, Custom Order, Custom Food Order, and Grocery Order pings.
- **Ride-taxi ping staleness window:** 10 seconds (hardcoded as
  `pingExpiresAt - 10000` in `hero_home_screen.dart`'s
  `_listenForHeroPings`). Used only to derive when a ride ping was
  created from its expiry timestamp.
- **Ride-alert local-notification auto-dismiss:** 15000ms
  (`timeoutAfter: 15000` in
  `lib/services/hero_ride_notification_service.dart`). This is an
  Android notification auto-dismiss timer, NOT a ping or ringtone
  timeout — do not confuse it with the two values above.
- **Hero-side notification de-duplication window:** 18 seconds
  (`_deduplicationWindow` in `hero_ride_notification_service.dart`),
  backed by `HiveCache` (persists across the FCM background-isolate /
  main-isolate boundary, unlike a plain static field). Prevents the
  same ride/service ping from firing a duplicate ringtone+notification
  when the hero backgrounds and then reopens the app shortly after a
  push already arrived.

## 9. Notification Architecture Contracts (read before touching any push/alert code)

- **No Cloud Functions / no Blaze plan — deliberate decision, not TODO.**
  Two dormant Cloud Function files exist (`functions/notifyAdminOnNewRide.ts`,
  `functions/notifyAdminOnNewServiceRequest.ts`, exported from
  `functions/index.ts`) but must NOT be deployed unless Nizam explicitly
  says he's upgraded to Blaze. `firebase deploy --only functions` should
  not be run casually.
- **Admin app notifications are 100% client-side, free-tier**: a
  low-priority Android foreground service
  (`lib/services/admin_foreground_service.dart`) keeps the process alive
  while an admin is logged in, so a live Firestore listener
  (`lib/services/admin_live_alert_service.dart`, watching `rides`/
  `service_requests` for docs created after the listener started) can
  fire a local notification
  (`lib/services/admin_alert_notification_service.dart`) even with the
  app closed. Ceiling: force-stopping the app from Android Settings, or
  a device reboot without reopening the app, stops this until the app
  is opened again — accepted trade-off, do not "fix" by silently
  re-introducing Cloud Functions.
- **Hero's ride/service-request alert channel** already plays a loud
  custom tone (`ride_alert.mp3`) through the Android ALARM audio stream
  (`audioAttributesUsage: AudioAttributesUsage.alarm` in
  `AndroidNotificationDetails`) — this alone bypasses silent mode/DND.
  Never add a second, separate `FlutterRingtonePlayer`/system-alarm call
  alongside a notification that already has this — that's a
  double-sound bug already found and fixed once this project
  (`hero_ride_notification_service.dart`'s `showRideAssigned`).
- **`flutter_local_notifications` v21 API**: `_plugin.show()` takes
  NAMED parameters (`id:`, `title:`, `body:`, `notificationDetails:`),
  not positional ones. A positional call is a build error, not a
  runtime warning.
- **Ride-taxi ping window is now 90 seconds, matching service-request
  pings** (changed Aug 8 2026, Task 2 broadcast dispatch — see below).
  If you ever see `- 10000` near `pingExpiresAt` in
  `hero_home_screen.dart`'s `_listenForHeroPings`, that's the OLD
  15s-per-hero sequential-model magic number and is a bug — it must be
  `- 90000` to match the current broadcast window, or the "ignore
  pings that existed before this listener attached" dedup silently
  stops working and dismissed rides can re-pop the Accept dialog.
- **RTDB rules discipline**: `database.rules.json` defaults to
  `.read: false, .write: false` at the top level. Every `.ref('...')`
  path used anywhere in `lib/` needs its own explicit rule block, or
  every write to it silently permission-denies. When a hero/customer
  reports a "permission error" or a write that "does nothing," check
  this file FIRST — grep every `.ref('` path against the rules file's
  top-level keys before looking anywhere else.

## 10. Unified Popup, Admin Lazy-Load & KYC Guard Contracts (Aug 8 2026)

### Chitti Work-History Resume Contract (Nov 14 2026)

- `ChittiWorkHistoryService` is local-first and archive-only: work items must
  not be deleted from the user's recoverable history.
- A saved item may carry a safe named route and JSON-primitive arguments. The
  route must pass `isRouteSafeToRestore()` before it is persisted or opened.
- Saved route checkpoints are tagged with the originating app flavor; a
  customer checkpoint must not be blindly pushed by the seller, hero, or admin
  app. Cross-flavor items remain visible and shareable, but Continue falls back
  safely instead of guessing a route.
- Continue must never reopen checkout, payment, OTP, verification, or other
  state-changing routes. If a saved route is missing or invalid, remain in the
  history screen and show a recoverable message rather than crashing.
- Named-route breadcrumbs are only a best-effort resume point; unnamed
  `MaterialPageRoute`s and transaction screens must not be guessed or silently
  reconstructed.

- **Unified Accept/Minimize/Reject popup**: both the taxi ping dialog
  (`_PingCountdownDialog` in `hero_home_screen.dart`) and the service-
  request dialog (`_doShowServiceDialog`) now expose the same 3-button
  contract. MINIMIZE never touches the RTDB ping node (request stays
  valid for the rest of its window) — only REJECT removes it.
- **Service-request location display**: grocery/food/hero-booking DO
  capture pickup/delivery locations at creation
  (`grocery_order_screen.dart` -> `details['deliveryAddress']`;
  `custom_food_order_screen.dart` -> `details['shopAddress']`/
  `details['deliveryAddress']`; `hero_booking_screen.dart` ->
  `details['fromLocation']`/`details['location']`) and it already
  reaches the hero's RTDB ping intact. `_serviceRequestLocationLines()`
  in `hero_home_screen.dart` is what renders it — if a location ever
  looks missing from the popup, check that function's field-name
  mapping first, not the write path.
- **Admin lists must never open per-row live listeners.** Two real
  instances of this were found and fixed: `admin_ride_tracking_screen.dart`
  (was an unbounded `.snapshots()` on `rides`, now a one-time
  `.get(limit: 50)` + pull-to-refresh) and
  `admin_service_requests_screen.dart` (was opening a live RTDB
  `active_service_requests/{id}` listener PER RENDERED CARD, now
  removed — the list only shows the Firestore-derived status). Live
  per-task data (RTDB location/transient-status merges) must only ever
  be opened by a detail/tracking screen after the admin taps into that
  one specific task — see `admin_ride_tracking_detail_screen.dart` and
  `service_request_tracking_screen.dart` for the correct pattern.
- **Hero KYC approval is now gated**, not automatic. Both approve paths
  (`hero_approvals_screen.dart`'s `_approveHero`/`_missingKycItems`, and
  the AI co-pilot's `AdminKycWriteService.approveHero`) check
  `selfieUrl`, `aadhaarDocUrl`, `panDocUrl`, `licenseDocUrl`, `name`,
  `phone` are non-empty before allowing approval — these two checks are
  a deliberate byte-for-byte mirror (per that file's own header
  comment) and MUST be kept in sync if the required-fields list ever
  changes.

- **A leftover service worker from an old deploy can permanently shadow
  Firebase Hosting's `no-cache` headers on a specific device.** If
  someone reports a bug that a fresh rebuild+redeploy doesn't fix
  (e.g. Aug 8 2026's Hero PWA selfie `MissingPluginException` that
  persisted after multiple correct rebuilds), suspect a stale
  `flutter_service_worker.js` still controlling that browser/device
  from before `pwa_fallback_sw.js` was introduced — a controlling SW's
  fetch handler runs before Cache-Control is ever consulted, and
  survives normal hard-reloads. `web/index.html` now self-heals this
  automatically (unregisters anything that isn't
  `pwa_fallback_sw.js` on every load), but any device that already hit
  this needs one more visit for the fix itself to take effect.

- **Hero notification payloads now carry a `type` field** (`'ride'` or
  `'service_request'`) — added Aug 8 2026 to fix a real bug where
  EVERY notification tap (regardless of real type) wrote the tapped id
  into the ride-only `kPendingHeroRideIdKey`/`kPendingHeroAcceptRideIdKey`
  SharedPreferences keys, so tapping a grocery/food/hero-booking
  notification silently never opened its accept dialog (the id got
  looked up in the wrong Firestore collection by the ride-only
  consumer). Every `showRideAssigned(...)` call site for a
  service-request push MUST pass `pushType: 'service_request'` — grep
  for `showRideAssigned(` before adding a new call site and check
  whether it needs this param.
- **Every ride/service-request local notification now has 3 actions:
  VIEW / ACCEPT / MINIMIZE** (`hero_ride_notification_service.dart`'s
  `viewRideActionId`/`acceptRideActionId`/`minimizeRideActionId`).
  MINIMIZE deliberately writes NO pending-* key — that's what stops the
  accept dialog from opening; the request itself stays untouched (no
  reject write), mirroring the in-app dialogs' own MINIMIZE button.
  VIEW and ACCEPT both open the dialog; ACCEPT additionally fast-accepts
  for rides only (service requests still need the dialog's own ACCEPT
  tap).
- **`didChangeAppLifecycleState`'s resumed-case handler
  (`hero_home_screen.dart`) must never be gated on `_isOnline`.** It
  was previously `if (!_isOnline || _user == null) return;` at the top
  of the whole method — since presence (`_isOnline`) routinely reads
  false for a moment right after a background→foreground transition
  (the RTDB WebSocket drops while backgrounded), this silently skipped
  `_consumePendingRidePush()`/`_consumePendingServiceRequestPush()` on
  exactly the most common real path: hero backgrounds the app, gets a
  push, taps the notification to bring it forward. Fixed to only gate
  on `_user == null`.
- **`HeroRideNotificationService.initialize()` now calls
  `getNotificationAppLaunchDetails()`** to recover a tap that
  cold-launched a fully-killed app — `onDidReceiveNotificationResponse`
  never fires for that specific tap (nothing was listening yet). Without
  this, a hero tapping ACCEPT directly from the lock screen on a killed
  app silently downgraded to "just open the dialog" instead of
  fast-accepting, since `kPendingHeroAcceptRideIdKey` was only ever set
  inside the (never-called-on-cold-launch) response handler.
- **`_HeroSetupGate` in `main_hero.dart` must never decide "needs
  registration" from `users/{uid}.isSetupComplete` alone.** It now
  falls back to checking `heroes/{uid}.approvalStatus` first if
  `isSetupComplete` reads false — an already-submitted-but-not-yet-
  approved hero must never be sent back through the registration form.
  `hero_register_screen.dart`'s `_submitRegistration()` now writes both
  `heroes/{uid}` and `users/{uid}` in a single `WriteBatch` (was two
  independent `.set()` calls) specifically so this desync can't happen
  for a fresh submission going forward.

- **Hero selfie capture on web (`selfie_capture_screen.dart`) no longer
  uses `camera`/`image_picker` at all** — after extensive investigation
  those two plugins persistently threw `MissingPluginException` in the
  deployed Hero PWA despite every structural check (manifest, pubspec,
  plugin registration, fresh builds/deploys) coming back correct. The
  one plugin proven to actually work on web in this exact deployment is
  `file_picker` (used by the 3 KYC doc uploads on the same registration
  flow) — `_initCamera()` now skips straight to the file-picker fallback
  on `kIsWeb` instead of attempting `availableCameras()`, and
  `_useGalleryFallback()` uses `FilePicker.platform.pickFiles(...)` on
  web instead of `ImagePicker().pickImage(...)`. Native (Android/iOS)
  behavior is completely unchanged — still live in-app camera preview
  via `camera`, gallery fallback via `image_picker`. If `camera`/
  `image_picker` are ever confirmed working on web again (e.g. after a
  Flutter/plugin upgrade), this can be revisited — but don't remove the
  `kIsWeb` branch without re-testing on an actual deployed PWA first.

- **`hero_approvals_screen.dart` now has a Pending / Rejected tab
  toggle** (Aug 8 2026) — it used to ONLY ever query
  `approvalStatus == 'pending'`, so a rejected hero vanished from admin
  view entirely with no way to reverse the decision, while
  `hero_pending_screen.dart` signs that hero straight out with a
  "Contact Admin" message and no in-app path back in. The Rejected tab
  reuses the exact same `_HeroApprovalCard`/`_approveHero`/`_rejectHero`
  methods as Pending — re-approving a rejected hero from this tab
  passes the same KYC/selfie completeness guard as any other approval
  (their original selfie/doc URLs are still on the doc, reject never
  clears them), so it just works the same way approving a fresh
  submission does.

- **`custom_hotel_orders` now has a `firestore.rules` block (Aug 20
  2026)** — it previously had NONE, so every write silently hit the
  catch-all `if false` deny and the custom-hotel checkout died with
  permission-denied before `createServiceRequest` was ever called.
  Contract: create = `isRealUser()` with matching `customerId` (or
  admin); read = ordering customer / owning seller (`sellerId`) / admin;
  update = customer may ONLY merge `serviceRequestId`+`updatedAt` via a
  `hasOnly()` pin (linkServiceRequest), seller/admin may update; delete
  = admin only. If `CustomHotelService` ever writes new fields on
  create/update, re-check this block.

- **Custom-food menus render ONLY inside the seller's own shop page
  (Aug 20 2026)** — the duplicated global "Custom Hotels" grids in
  `food_hub_screen.dart` and `custom_food_order_screen.dart` were
  removed. A seller's `custom_hotels/{sellerId}/items` are now surfaced
  exclusively through `seller_detail_screen.dart`'s "Custom Menu" card
  (which opens `CustomHotelViewScreen` for that one seller). If you add
  a new customer-facing entry to `custom_hotels` data, it must go
  through the seller's own menu — do NOT reintroduce a global
  custom-hotel grid.

- **Firestore collection-group reads need an explicit recursive rule.** A
  nested rule such as `sellers/{sellerId}/mobile_listings/{listingId}` is
  not sufficient for `collectionGroup('mobile_listings')`; use the
  version-2 collection-ID recursive match for authenticated reads, while
  keeping seller-owned writes in the nested rule. Collection-group rules
  apply to that collection ID at every path, so reserve it for this data.
  Validate locally with the Firestore Emulator and never deploy rules
  without explicit user approval.

## 11. Known Bugs & Audits (Aug 27 2026)

- **Custom Hotel Order Payout Bug (DO NOT FIX UNLESS INSTRUCTED):** In `service_request_service.dart` (`_completeAndCreditSeller`), the system attempts to credit a seller using `details['subtotal']`. However, `custom_hotel_view_screen.dart` stores the order value as `details['totalAmount']`. If an admin manually completes the task without a hero-entered `finalAmount`, `creditAmount` evaluates to `0.0`, resulting in a ₹0 payout for the seller. **This is a known structural bug documented for future reference.**

- **`MainActivity.kt` nullable-`Intent` Kotlin compile error (fixed Oct 10 2026):**
  `maybeWakeOverLockScreen(intent: Intent?)` stored its null-checks in two local
  `val`s and combined them with `!isAssistWake && !isIncomingCall`, so Kotlin
  could NOT smart-cast `intent`; the bare `intent.removeExtra(...)` calls failed
  to compile and were blocking **every** Android build (`assembleCustomerRelease`
  died before the Dart mattered). Fixed to `intent?.removeExtra(...)`. The
  sibling functions (`maybeHandleOpenDialer` / `maybeHandleAssistTrigger`) are
  fine — their inline `if (intent?.getBooleanExtra(...) != true) return` guard
  DOES smart-cast. If this shape is ever reintroduced, it is a build error, not a
  runtime warning.

## 12. Chitti AI Agent Contracts (Aug 27 2026)

Chitti's tool-calling is now driven by **one registry**, not by lists
repeated per surface. Read this before adding, removing or renaming any
Chitti tool.

- **`lib/services/chitti/chitti_tool_registry.dart` is the single source
  of truth.** It answers all three questions the old code answered in
  three separate places: is this action real (`isKnownAction`), may this
  app variant run it (`isAllowedFor`), and must a human confirm it
  (`requiresConfirmation`). Adding a tool there makes it live in BOTH
  the full chat screen and the floating overlay bubble at once.

- **Never reintroduce a per-surface allow-list.** The reason Chitti only
  ever acted on transport was that `guru_overlay_service.dart` listed
  six actions while the model was offered nine — `create_service_request`
  and `report_app_bug` were called correctly and then silently dropped.
  If you find yourself writing `if (action != 'x' && action != 'y')`,
  the registry is what you actually want.

- **`lib/services/chitti/chitti_section_registry.dart` owns every
  navigable section**, per variant, and the `navigate_to_section` enum is
  DERIVED from it. Do not hand-write section keys into a tool schema or
  a `switch` — add a `ChittiSection` instead.

- **`lib/services/chitti/chitti_action_executor.dart` owns what each
  tool DOES.** Hosts keep only what genuinely differs: rendering a
  message and pushing on their own Navigator. Two actions stay with the
  hosts by design — `check_and_update_app` (needs the host's PWA/native
  branch) and `analyze_screen_with_vision` (needs the attached image
  bytes, which only the chat screen has).

- **Token budget is a real constraint.** `routeDomains()` is local
  keyword matching, costs zero tokens, and sends only the 1–3 relevant
  tool groups. Do not replace it with "send everything" — the tool block
  ships on every message, and a bigger menu also raises wrong-tool picks.

- **Confirmation gate: money and cancellations only.** Today that is
  `create_service_request` and `cancel_order`. Everything else —
  navigation, every read, status toggles, bug reports — executes
  immediately (the Autonomous Interaction Rule). This is asserted in
  `test/chitti_tool_registry_test.dart`; changing it should mean changing
  that test deliberately.

- **Never let Chitti write state a screen owns.** Going online as a Hero
  needs a location fix, the RTDB radar entry and the ping listeners —
  writing the flag alone produces a hero who looks online to dispatch and
  receives nothing. `chitti_host_bridge.dart` is how a mounted screen
  lends Chitti its own logic; when no handler is registered, navigate
  there and say so instead of guessing.

- **Reads return finished sentences, never raw data**
  (`chitti_status_lookup_service.dart`,
  `chitti_role_lookup_service.dart`). A model handed a map will
  paraphrase a number wrong; a model handed a sentence relays it. Every
  query copies a shape an existing screen already uses, and filters
  date/status locally rather than depending on a composite index that may
  not be deployed — on Spark, a missing index is a hard failure.

- **Chitti reads the screen from the SEMANTICS TREE, never by OCR.**
  `chitti_screen_reader.dart` walks Flutter's accessibility tree for
  labels, values, buttons and fields — the original text, with roles,
  on web and native, for zero tokens. OCR was evaluated and rejected:
  we own the widget tree, so rendering it to pixels and guessing it
  back throws away perfect data (and Tamil OCR is materially worse),
  ML Kit does not run on the PWA, a screenshot costs a raster plus
  encode on budget phones, and screenshotting wallet balances and KYC
  documents is a privacy problem. OCR stays for content we do NOT own
  — a customer's DMart screenshot — which already has a vision path.

- **`ensureSemantics()` must be released.** The reader enables
  semantics, waits one frame, reads, and disposes the handle in a
  `finally`. Holding it open taxes every frame for the rest of the
  session. It is a per-request read, never a poll.

- **A new screen must work with nobody registering it.** That is the
  point of `chitti_screen_advisor.dart`: it offers the screen's OWN
  buttons as chips and names the blank field the customer still has to
  fill. The section registry is a nicety on top, not a prerequisite —
  if a change makes an unregistered screen useless to Chitti, the
  change is wrong.

- **The personality has a gate, and the gate is pessimistic.**
  `ChittiBuddy.isSafeMoment()` silences quips on money, SOS,
  cancellations, KYC, complaints and failures — including politely
  phrased ones ("I couldn't place that order" contains no failure
  word; the tests caught exactly that). Quips fire ~1 in 3, never
  twice running, and always AFTER the work. A missed joke costs
  nothing; a joke beside a lost payment costs the customer's trust.

- **The spoken welcome carries the day's quote from
  `DailyQuoteService`** — the same line the app displays. Never add a
  second quote list: hearing one quote and reading a different one is
  worse than silence.

## 13. Local-First Data Contracts (Aug 28 2026 — the WhatsApp model)

The customer's data lives on their phone and in THEIR Google Drive. Our
database holds what admin needs, written once. Breaking any of these
costs real money on a Spark plan and was measured, not guessed.

- **Read from the device, not the database.** Every Chitti lookup goes
  through `ChittiLocalRead`, which serves from Firestore's on-device
  cache (not billed, works offline) and reaches the server only when the
  cache is empty. Before this, one hero asking "how much did I earn
  today" cost **200 document reads**; a hundred heroes asking twice a day
  was 40,000 against a 50,000/day free quota, for that question alone.
  Never add a bare `.get()` to a Chitti path.

- **The wallet is the one exception, and it is deliberate.** Money stays
  server-authoritative so a balance cannot be edited on-device. It is
  still not read on every glance: `ChittiLocalRead.wallet()` goes to the
  server only when `markWalletChanged()` has been called, and clears its
  dirty flag only on a read that actually reached the server — a cache
  fallback must never leave a stale balance looking authoritative.

- **One Firestore write per activity, on completion.** Analytics used to
  emit `intent_requested` AND `intent_resolved` — two documents for one
  event, ~40,000 writes/day at a thousand customers against a 20,000/day
  quota, and it fired even for purely on-device Tier 1 actions, so the
  cheapest path in the app was the one paying the bill.

- **Backups go to the customer's Drive, never to Firestore.**
  `ChittiBackupService` writes one JSON file to Drive's private
  `appDataFolder`. In: chat history, Chitti's memory, order memory,
  recent places, theme/language/voice. **Out: the wallet and any API
  key** — a balance in a file the customer controls is a balance the
  customer can edit. Both are asserted in
  `test/chitti_backup_service_test.dart`.

- **A backup carries `ownerUid`, and restore checks it.** A phone can be
  shared, and the Google account on the device is not necessarily the
  account in the app. Without the check, one person's history silently
  overwrites another's. Auto-backup requires a real (non-anonymous)
  account for the same reason.

- **Restoring must rehydrate in-memory caches.**
  `ChittiOrderMemoryService` reads its box once at boot, so writing Hive
  alone leaves Chitti not remembering the customer until the app is
  killed — precisely when the feature is meant to prove itself.
  `applyPayload()` calls `preload()`; keep it.

- **Tier 1.5 answers questions offline.**
  `chitti_local_answer_service.dart` answers "what is this page?", "what
  can you do?" and "how do I X?" from `kChittiSections` / `kChittiTools`
  / `currentScreen` — no API call. It runs only when there is no key
  (with one, the model answers better) and BEFORE the failure message.
  It must keep returning null for anything it does not genuinely know:
  a confidently wrong answer about the customer's own app is worse than
  admitting the full AI is unreachable. Never restore a bare "Chitti
  isn't available" dead end — say what still works.

- **Screen awareness comes from the Navigator, and has TWO paths.**
  Where the push site holds the widget, `ChittiNav` writes the registry
  label into `RouteSettings.name`. Everything else — the dashboard's
  direct pushes, Chitti's own navigation, every future screen — arrives
  unnamed and falls back to reading the screen's own title from the
  semantics tree. Both feed `ChittiScreenObserver`, which keeps
  `currentScreen` in step (pop restores from `previousRoute`, so there
  is no side map to drift). Do not delete the unnamed fallback: without
  it, coverage silently collapses to the handful of named routes, which
  is what the Aug 28 re-audit found.

- **Anything that opens a screen must carry its label.**
  `ChittiActionResult.openScreenLabel` travels with `openScreen` because
  a `WidgetBuilder` cannot be asked what it builds. Dropping it means
  Chitti opens a page and then cannot say which page you are on.

- **One voice at a time.** Five `FlutterTts` instances exist (chat,
  overlay, welcome, settings preview, admin). `ChittiVoiceService.apply()`
  claims the speech channel and stops whoever had it — the likely
  collision is the first-touch welcome against whatever that first touch
  opened. Every surface gets this by configuring its voice before
  speaking; do not speak without calling `apply()` first.

- **A modal must never race the mic.** The voice claim sheet is awaited,
  not fire-and-forget: unawaited, the mic began recording behind a sheet
  the customer had not finished reading.

- **`ChittiSection.screenType` must match what `builder` returns.** It
  is declared because a `WidgetBuilder` cannot be asked what it builds
  without building it, and it is what turns a pushed widget back into a
  section. A wrong type silently breaks screen awareness for that page.

- **Tier 1 runs before the model, always.**
  `chitti_local_intent_engine.dart` is a scored intent matcher over the
  same registries the cloud path uses — not a language model. It resolves
  navigation, every read, cancellations, language switches and the
  hero/seller toggles on device, in under a millisecond, offline, for
  zero tokens. Both surfaces call it before `extractAgentAction`, and
  both feed the result into the SAME `_dispatchAgentAction` the model
  feeds, so a local action and a model action are indistinguishable
  downstream. Analytics carry a `source` field (`local_engine` / `groq`)
  so the real hit rate is measurable rather than guessed.

- **Do not extend Tier 1 to slot-extracting tools.**
  `create_service_request`, `report_app_bug` and
  `seller_set_item_availability` need free text pulled out of a sentence
  and belong to the model. A wrong guess there places a wrong paid order
  or silently hides the wrong menu item; falling through costs a few
  hundred milliseconds. A Tier 1 miss must cost latency, never
  correctness — that is why `confidenceThreshold` is set high.

- **Section aliases are nouns, intent phrases are verbs.** Sections live
  in `chitti_section_registry.dart`'s `aliases`; tool phrasings live in
  the engine's `_rules`. Adding a section must not require editing the
  engine.

- **An offline LLM was evaluated and rejected (Aug 28 2026).** ~550MB for
  the smallest usable model against a 50-80MB APK; unusable on the PWA
  (WebGPU, ~1GB browser memory, cross-origin isolation); poor colloquial
  Tamil at that size; unreliable tool selection across ~27 tools. The
  header of `chitti_local_intent_engine.dart` records this so it is not
  re-litigated. Chitti's intent space is closed, which makes matching the
  correct tool for the job.

- **The spoken welcome is tap-gated, not on-open.** Browsers discard
  speech synthesis issued before a user gesture, and the customer build
  is a PWA — greeting from `initState` would pass a native APK test and
  silently do nothing for most real customers. `ChittiFirstTouchGreeter`
  wraps the app in `main_customer.dart` and fires on the first
  pointer-down. Never "simplify" it back to an on-open call.

- **Every question Chitti asks must carry tappable options.** Executor
  paths that ask something populate `ChittiActionResult.suggestions`, and
  the conversational prompt makes the `[SUGGESTIONS: ...]` line mandatory
  whenever the reply asks a question. Both surfaces already render these
  as chips; the failure mode to avoid is a question the user has to type
  a free-text answer to.

- **Chitti is never gated behind an API key.** Three gates used to hide
  it: the whole-chat `_SuperHeroActivationScreen` swap, the mic's
  `isProUnlocked` claim sheet, and `_isGatedApp()` hiding the FAB for
  Hero/Seller. All removed — 20 of 25 tools run on device. The
  activation flow is still reachable from the banner in the chat, so
  unlocking full model-backed chat is one tap; do not re-add a blocking
  gate.

- **Swapping the splash logo means THREE sources, and never editing
  `launch_background.xml` by hand.**
  1. `web/splash_logo.png` + `web/icons/splash_logo.webp` — what
     `web/index.html` actually loads. (`assets/images/myallin1_splash_logo.*`
     is only `BrandedLoadingScreen`, an admin/hero fallback frame — a
     customer never sees it, so changing only that changes nothing.)
  2. `assets/splash/splash_logo.png` — the SOURCE for native, then run
     `dart run flutter_native_splash:create`. Android and iOS launch
     resources are generated; editing `launch_background.xml` directly
     works until the next regeneration silently reverts it. Keep the
     428x428 canvas with the art inside ~62% — Android 12+ masks the
     splash icon to a circle and clips anything wider.
  3. The launcher icon is separate again (`assets/images/app_icon.png`,
     via flutter_launcher_icons) — do not touch it when swapping the
     splash.

- **`setSpeechRate` means different things on web and native.**
  flutter_tts documents 0.0–1.0, and Android (`rate * 2.0`) and iOS
  (AVSpeech, 0.5 = normal) honour it — but web assigns the value
  straight to `SpeechSynthesisUtterance.rate`, where **1.0** is normal.
  Every profile rate therefore ran at half speed on the PWA until
  `ChittiVoiceService.platformRate()` was added. Write profile rates on
  the 0.5-is-normal scale and let that function convert; never call
  `setSpeechRate` with a raw profile value. Pitch needs no such
  handling — all three pass it through with 1.0 as normal.

- **Never pitch-shift UP to sound less feminine.** Pitch moves the
  fundamental, not the formants, so raising it on a female voice makes
  it childlike, not male; lowering it too far makes it sound like a
  slowed recording. Take drag out with RATE, keep pitch moderate, and
  treat the voice picker as the real fix. `ChittiVoiceService.apply()`
  logs when no male voice exists — that log is the diagnosis.

- **`awaitSpeakCompletion` can never fire on web.** Both `_speak()`
  implementations wrap `speak()` in a 20s timeout for exactly that
  reason; without it the hands-free loop freezes with no error. Do not
  remove the timeout, and do not "fix" a voice hang by lengthening the
  silence timer — that makes it worse.

- **The overlay panel stacks by insertion order.** Anything shown after
  it lands on top, so `bringToFront()` (remove + re-insert) is what puts
  it back above dialogs. Position is unrelated. The positioning clamp
  must keep using `_kPanelWidth`/`_kPanelHeight` with the limit floored
  at zero — `num.clamp` throws when lower > upper, which is a real crash
  in landscape.

- **Address terms are noise; stated needs are intents.** `_fillerWords`
  in the intent engine strips dude/bro/machan/boss/பாஸ் and trailing
  da/na/ya so casual speech collapses onto phrasing the tables already
  know. Separately, a stated NEED with no service named ("pasikuthu",
  "phone odanjiduchu", "veetuku poganum") maps straight to an intent.
  Keep those phrases multi-word and specific — a bare "pasi" would fire
  on half the sentences in Tamil.

- **Hands-free loop: the echo guard is load-bearing.** Barge-in means
  the mic stays open while Chitti speaks, so on a phone speaker it hears
  its own TTS. `ChittiConversationController.isSelfEcho()` discards
  anything overlapping what Chitti is currently saying; without it,
  Chitti answers itself forever and burns the quota doing it. `_speak()`
  must keep using `awaitSpeakCompletion(true)` — reopening the mic
  before playback finishes recreates the loop.

- **The loop has three exits and the user picks the policy.** Stop word
  (English/Tanglish/Tamil), silence, or task completion.
  `ChittiConversationPrefs` stores auto-stop (default) vs call mode. A
  pending confirmation always keeps the session alive — never hang up
  inside Chitti's own question.

- **The mic is not API-gated.** `isAiActivated` used to `return` out of
  `_onMicTapped`, so voice did nothing without a key while typing worked
  fine. Since Tier 1, most spoken requests resolve on device; do not
  re-add that gate.

- **Speech input: `ta` and `tg` are NOT the same locale.** `ta` is
  Tamil, `tg` is Tanglish — someone who picked Tanglish has told us they
  code-switch, and a Tamil-constrained recogniser mangles the English
  half of "Bike book pannu". `ChittiVoiceService.speechLocaleFor()` owns
  this: `ta` → Tamil, `tg` → `en-IN`, everything else → device default.
  It is a SPLIT, not a flip — sending everyone to `en-IN` re-opens the
  fragmented "ErodeErode busErode bus stand" bug that made `ta-IN` get
  forced originally.

- **`speech_to_text` already uses Google's networked recogniser** — the
  same engine Gboard's mic uses. `onDevice` defaults to false and is now
  stated explicitly in both surfaces. Do not "switch to Gboard for better
  accuracy": the engine is identical, and Gboard's real advantage
  (editable text) is covered by leaving an unconfident transcript in the
  input box. `RecognizerIntent` was rejected — Android-only, so it does
  nothing on the PWA, which is the primary customer surface.

- **Use the recogniser's `alternates`, do not throw them away.**
  `ChittiLocalIntentEngine.resolveBest()` tests every candidate
  transcription against the intent tables and takes the best confident
  match. The recogniser ranks by how the audio sounded; only the app
  knows which sentences are plausible here. This costs nothing and is
  only possible because Tier 1 exists.

- **Voice goes through Tier 1, not a booking-only parser.** A confident
  match executes immediately; anything else lands in the input box with
  a "I heard: ... — send it, or fix it first" turn. Never auto-send an
  unconfident transcript: it burns an API call and answers a question the
  customer never asked.

- **Voice lives in `chitti_voice_service.dart`, and only there.** Both
  Chitti surfaces used to carry their own `_applyChittiMaleVoice()`, and
  both matched the substring `"male"` against the voice name — which
  Google's Android/Chrome voices (`ta-in-x-tag-local`,
  `en-in-x-ene-network`) never contain, so both always fell through to
  pitching the same female voice down. Voice selection uses a real
  per-engine name/code table with explicit female vetoes, a saved
  per-device override, and three tone profiles. Never re-add a
  `contains('male')` check; add codes/names to the tables instead.

- **Voice availability is device-dependent, so the picker is the real
  fix.** `AiSettingsScreen` lists the voices that exist on THIS device,
  previews them, and pins one. The heuristic is only the default.

- **The "naughty Chitti" character is bounded.** Cheek is allowed in the
  framing and never in the facts, and it switches off entirely for
  money, cancellations, emergencies and complaints. Both prompts in
  `guru_api_service.dart` (conversational and one-line tool replies)
  carry the same rule — changing one without the other produces two
  different-sounding assistants.

- **The Admin Quick Task co-pilot is a separate pipeline**
  (`admin_quick_task_service.dart` + `admin_ai_tools_schema.dart`, 5
  tools, its own propose-then-confirm write gate). It is deliberately NOT
  part of this registry. The `admin` variant here only gets the Chitti
  bubble's own tools — which, since Aug 28 2026, includes oversight
  reads (see below), not navigation alone.

### 12b. Variant parity (Aug 28 2026)

Chitti must be able to say something substantive in EVERY build, not
just the customer one. Admin previously had three tools — navigate,
report a bug, check for updates — so it could open the approvals screen
and then had nothing to say about what was on it, while its own persona
promised exact figures.

Rules when adding a tool for `hero` / `seller` / `admin`:

- **Two places, not one.** `chitti_tool_registry.dart` is what the
  MODEL sees; `chitti_local_intent_engine.dart` is what works with no
  API key. Registering in only the first leaves the tool unreachable
  offline — and the admin build is the one most likely to run without a
  key configured. `chitti_offline_capability_test.dart` fails if a tool
  is classified offline-capable with no phrasing that reaches it.
- **Admin reads are capped and cache-first.** Admin queues are
  unbounded; counting one exactly means reading every document. Use
  `ChittiLocalRead` with `_adminCountCap`, and render through
  `_countLabel()` so a capped count says "100 or more" rather than
  claiming to be exact. On the Spark plan's 50,000 reads/day, one owner
  repeatedly asking "how many pending?" must not spend a meaningful
  slice of the platform's daily budget.
- **Oversight tools are reads only.** No tool in the `admin` domain
  writes, so none needs a confirmation gate — a wrong call yields a
  wrong answer, never a wrong action.
- **`ChittiDomain.admin` is separate from `support` on purpose.**
  Support is "something is broken, help me"; admin is "how is the
  business doing". Folded together, the model reached for
  `report_app_bug` on every admin question containing "problem".
- **Enquiries reach sellers too** (`admin_open_enquiries` is in both
  variants). Nizam's rule: a price enquiry is monitored on "seller and
  admin phone". A seller who cannot see the lead cannot answer it.

### 12c. Chat history is capped

`ChittiChatHistoryService.maxSavedMessages` (300) bounds the saved
conversation, keeping the RECENT tail. This is not a memory
optimisation — the box is part of the Drive backup, so unbounded
history means a backup that grows forever inside the CUSTOMER's own
15GB quota, re-uploaded from their phone. Trimming the wrong end would
make Chitti remember the oldest conversation and forget what was said a
minute ago.

## 14. Live In-App Calling & Persist-Then-Wipe Contracts (Sep 2026)

- **Ephemeral Calling Node in RTDB (`active_calls/{callId}`)**:
  - Live session signaling, caller info, and real-time STT transcripts stream over Firebase Realtime Database (`active_calls`).
  - Active call streams (`watchIncomingRingingCalls()`) must filter for `status == 'ringing' || status == 'chitti_handling'` to catch calls transitioning to automated AI answering.
- **Persist-Then-Wipe Storage Discipline**:
  - Every call's permanent record (`fullTranscript`, `durationSeconds`, `intents`, `outcome`, `adminJoined`, `adminSlaBreached`) MUST be written to Firestore `call_service_requests` FIRST (`await ChittiCallServiceLog.logCall(...)`).
  - The ephemeral RTDB node is deleted immediately afterwards (`await ChittiLiveCallService.instance.cleanupCall(...)`), maintaining RTDB storage at strictly 0 KB.
- **Admin Lock-Screen & Loud Alerts**:
  - `AdminAlertNotificationService` uses `ride_alert.mp3` through the ALARM audio stream (`AudioAttributesUsage.alarm`) with `fullScreenIntent: true` and `timeoutAfter: 45000`.
  - Notification tray alert must be auto-cancelled immediately upon opening `AdminIncomingCallDialog` or call termination.
- **Telephony Handoff Protocol**:
  - Admin Takeover (`_takeOver()`) executes a 300ms propagation delay before launching `launchUrl('tel:<customerPhone>')`.
  - Customer app (`_handleAdminTakeover()`) immediately halts STT and TTS (`_speech.stop()`, `_tts.stop()`, `_conversation.stop()`) and pops the screen with a silent toast, cleanly freeing microphone and speaker hardware before the cellular call connects.

## 15. Closeout & Verification Protocol

1. Run `flutter analyze` and ensure ZERO errors.
2. Run `graphify update .` to keep the AST graph current (as per Section 4).
   - **The `graphify` console script is NOT on PATH on this machine.**
     The Python module IS installed, so the command that actually works is
     `python -m graphify update .` (verified twice on Oct 10 2026: it
     re-extracted 684 files and rewrote `graphify-out/graph.json` +
     `GRAPH_REPORT.md`). Do not conclude "graphify is not installed" from
     the bare `graphify` command failing.
3. Remove stale or contradictory text from documentation.
4. Ensure branch naming, versioning, and CHANGELOG updates are complete if applicable.

### 15a. Stale-build trap — an APK can ship OLD Dart code (verified twice, Oct 10 2026)

`flutter build apk --release --flavor <f> -t lib/main_<f>.dart` can finish
with **exit code 0 while shipping the PREVIOUS Dart snapshot**. Symptom: a
string you just changed still renders the old text on the device even
though the source and the APK timestamp are both new. This is the single
most time-wasting trap in this repo — it has already produced a full round
of "the fix didn't work" that was actually "the fix was never in the
binary".

Rules:
- **After any user-visible change, prove the new build actually landed
  before judging the result.** Cheapest check: look for a string you just
  changed on the device (`strings`-style grep on the APK is unreliable
  when the literal contains Tamil/UTF-16 text — compare the RENDERED
  screen instead).
- If the old text/UI is still showing, run `flutter clean` and rebuild
  once. That has fixed it every time so far; do not start debugging the
  Dart code before you have ruled this out.
- Do not trust "Build succeeded" alone as evidence that a change is on the
  device — that status is about the build, not about which snapshot went
  into it.

## 16. Mandatory Self-Audit Before Reporting Done (Sep 18 2026)

Nizam's standing rule, binding on every agent (Claude, Gemini, Antigravity,
or any future engine) working in this repo:

> After finishing the work, YOU must check your own work again for
> gaps and bugs and finish it off yourself — but no existing feature
> may be disturbed in the process.

This is not optional and not a one-time instruction — it applies to
**every** task, from every agent, every time:

- **Never report a task as done straight after the last code edit.**
  Before replying, re-read your own diff and ask: did I leave a stale
  test, a sibling file with the same bug, a hardcoded value that should
  have moved with the rest of the change, a doc comment that now lies?
  This session's own history is the proof this matters — the
  Groq-vision-model fix alone needed 3 audit passes to catch a stale
  test and two more files with the identical dead-model bug that the
  first pass missed.
- **Zero-disturbance is the hard constraint on the audit itself.** The
  self-check may find and fix genuine gaps in the SAME change you just
  made — it must never turn into an opportunity to refactor, rename, or
  "improve" a working, unrelated feature. If an audit finds something
  outside the current task's scope, report it; do not fix it
  unprompted (see Section 3, Surgical Strikes Only).
- **Verify claims, don't just re-read your own diff.** When a fix
  depends on an external fact (a model ID being live, a package
  version, a deprecation date), confirm it against the authoritative
  source before calling the fix correct — this session found and
  discarded one false alarm (a model wrongly reported deprecated) and
  confirmed one real bug (a model actually shut down) this exact way.
- **Run the relevant tests after the audit, not just after the first
  edit.** A fix applied during self-audit is still a code change and
  needs the same `flutter analyze` / `flutter test` verification as the
  original change before you report back.
- **Reply only after this loop closes.** The expected shape of a
  finished task's reply is: what was built/fixed, what the self-audit
  found (even if "nothing"), and confirmation that analyze/tests still
  pass — not just the first-pass result.

## 17. Verify Claims With `grep`, Not By Re-Reading a Summary (Sep 19 2026)

Nizam's standing rule: whenever one agent's report claims another
agent's work is correct/complete/fixed, the verifying agent MUST use
`grep` (or an equivalent direct source read — `git show`, `git diff`,
opening the actual file) against the CURRENT state of the repo before
agreeing with that claim. This is not optional and applies to every
cross-agent audit round in this project (Claude auditing Gemini,
Gemini auditing Claude, either auditing Antigravity).

- **Never confirm a finding by re-reading the reporting agent's own
  prose.** A report saying "confirmed correct" is a claim, not
  evidence — grep the actual line/file it references and read what is
  really there.
- **Always check which commit is actually at HEAD first** (`git log
  --oneline -1`) before verifying against a specific commit hash a
  report names — this session hit a real case where a re-audit
  verified an OLD commit because a newer one wasn't checked for first,
  and repeated stale findings that were already fixed.
- **A grep that finds nothing is itself a finding.** If a report
  claims a wiring change exists in file X and grep for it comes back
  empty, that is real evidence the claim is wrong — report it as a
  mismatch, do not assume the grep pattern was just wrong and move on
  silently.
- **This applies to yourself too.** Before replying "done" on your own
  work, grep for the pattern you just added/changed to confirm it
  landed exactly where and how you intended, not just that the tool
  call reported success.

## 18. Universal 4-App Error Reporting & Crash Immunity Contracts (Sep 19 2026)

- **Centralized Error Reporting across all 4 apps (Customer, Hero, Seller, Admin)**:
  - Error pipeline is on-device Hive first (`app_error_log` box, capped at 500 entries, 5-minute deduplication window).
  - Background throttled sync to Firestore collection `/app_error_reports/{id}` with 15-minute signature throttle to strictly protect free-tier Spark quotas. Universal client sync writes `authUid` and runs across active sessions.
  - Security rules in `firestore.rules`: authenticated users can `create` error reports; admins can `read`, `list`, `update`, and `delete`. TopBar bug report button in Chitti is strictly gated behind `currentAppVariant == 'admin'`.
- **Zero App Crashes / Crash Immunity (`PlatformDispatcher.instance.onError`)**:
  - `PlatformDispatcher.instance.onError` in all 4 apps (`main_customer.dart`, `main_hero.dart`, `main_seller.dart`, `main_admin.dart`) MUST always return `true`. Returning `false` allows the host OS (Android/iOS) to terminate/force-close the app process.
  - Calling previous Sentry/crash handlers must be wrapped in `try { ... } catch (_) {}` to guarantee no downstream exception kills the app.
- **Graceful Widget Fallback (`ErrorWidget.builder`)**:
  - Configured across all 4 entry points to render an unobtrusive fallback container instead of Flutter's red/grey screen of death, keeping the rest of the app alive and navigable.
- **Admin Error Log Monitoring & Chitti Integration**:
  - `admin_app_error_log_screen.dart` supports Cloud (4 Apps) vs Local mode, Status filtering (Active, Resolved, All), App Variant chips (Customer, Hero, Seller, Admin), and Category chips (`crash`, `network`, `permission`, `ui`, `payment`, `location`).
  - One-tap "Fix with Chitti" exports full context (App variant, error message, stack trace, user auth, and platform) into automated GitHub issue templates for Claude/DeepSeek/Gemini co-pilot pipelines.

## 19. Dynamic UI Layout & Chitti Autonomous Layout Orchestrator Contracts (Sep 19 2026)

- **Universal Dynamic Layout Engine (`DynamicAppLayoutService`)**:
  - Offline-first in-memory cache backed by SharedPreferences (`app_layout_order::<sectionKey>`).
  - Backward compatible with legacy `admin_home_tile_order::<sectionKey>`.
  - Reactive `layoutNotifier` triggers instant UI updates across subscribed widgets (`AdminReorderableTileList`) when Chitti or drag-and-drop reorders tiles.
  - Graceful append: any new tile added to a section in code automatically appends to the end without breaking the saved layout.
- **Chitti `rearrange_admin_layout` Tool**:
  - Registered in `chitti_tool_registry.dart` under `ChittiDomain.admin`, gated with `requiresConfirmation: true`.
  - Intent engine rules in `chitti_local_intent_engine.dart` map Tamil/Tanglish/English voice commands ("approvals mela kondu va", "reset layout", "dev tools top") with 0 token cost.
  - Action executor in `chitti_action_executor.dart` executes `moveTilesToFront` or `resetSectionOrder`, providing interactive conversational feedback.

## 20. Strict Multi-Agent & Chitti Mandatory 4-Phase Protocol (Sep 19 2026)

**RULE FOR ALL AGENTS (Antigravity, Gemini, Claude, DeepSeek) AND CHITTI RUNTIME:**

Under NO circumstances may any agent begin writing, editing, or deleting code immediately upon receiving a task or user prompt. Every task MUST adhere strictly to the following 4 phases:

1. **Phase 1: Deep Analysis (ஆராய்ச்சி & ஆய்வு)**:
   - Read `AGENTS.md` and check all architectural rules and contracts.
   - Use `grep` and file inspection tools to understand existing wiring, data models, state management, and stream listeners.
   - Identify existing god nodes, UI wrappers, and potential blast radius.
2. **Phase 2: Comprehensive Plan (திட்டம் & வரைவு)**:
   - Outline the exact files to create, modify, or test.
   - Specify how zero-breakage and free-tier quota protection are guaranteed.
   - Formulate confirmation questions or clear step-by-step proposals.
3. **Phase 3: User Approval / Confirmation Gate (பயனர் ஒப்புதல்)**:
   - Present the plan clearly and concisely to Nizam/Admin (in English / Tamil as appropriate).
   - In Chitti's runtime voice/chat loop, Chitti must explicitly confirm: *"Boss, neenga sonnathu idhu thaana? Idhai ippo execute pannatuma?"* whenever executing high-impact or structural actions.
   - Wait for explicit user confirmation BEFORE any modification or execution begins.
4. **Phase 4: Surgical Execution & Multi-Model Self-Audit (துல்லியமான செயலாக்கம் & சுய தணிக்கை)**:
   - Apply minimal, surgical diffs.
   - Run `flutter analyze` and tests (`flutter test`).
   - Self-audit code with `grep` to verify claims against actual repository HEAD.
   - Multi-agent collaboration pipeline:
     - **DeepSeek**: Code scanning, grep-based pattern analysis, bug pinpointing, and issue formulation.
     - **Claude**: Architectural verification, surgical code fixing, logic consistency, and test authoring.
     - **Gemini / Antigravity**: System-wide integration audit, build validation, artifact documentation, and delivery.

## 21. Admin AI Dev Studio & Dual-Engine Copilot Contracts (Sep 19 2026)

- **Dedicated AI Dev Studio (`AdminAiDevStudioScreen`)**:
  - Located in the Admin App Development tab between `dev_monitor` and `in_app_browser`.
  - Also accessible via Chitti's section registry with key `admin_ai_dev_studio` and voice aliases ("claude studio", "gemini studio", "ai workspace").
- **Dual-Engine Workspace Architecture**:
  - **Claude Tab (`@claude`)**: Triggers `claude.yml` GitHub Actions workflow. Ideal for deep refactoring, core logic, and multi-file fixes.
  - **Gemini Tab (`@gemini`)**: Triggers `gemini_coder.yml` GitHub Actions workflow. Ideal for UI layouts, multimodal visual inspections, and rapid patches.
  - **Antigravity Tab (`@agy`)**: Autonomous multi-agent pipeline and system verification.
- **Multimodal Issue Attachment & Cloudinary Upload**:
  - Admins can snap or attach error screenshots via `ImagePicker`.
  - Automatically compressed and uploaded to Cloudinary (`dev_issues` folder) and embedded as markdown image links inside GitHub issues.
- **Plan-First Protocol Toggle**:
  - Enabled by default to enforce AGENTS.md 4-phase protocol. Tasks opened via `createPlanIssue` ask AI to provide an audit and implementation plan first before generating pull requests.
- **In-App Browser Integration**:
  - One-tap quick launchers open Claude, Gemini Studio, and GitHub Issues directly inside `AdminTabbedBrowserScreen` with tab persistence.







## 22. Meat Shop Vertical & Saved Addresses (Sep 2026)

- **Meat Shop** mirrors the custom_hotels per-seller-menu model:
  `meat_shops/{sellerId}` (+ `items/`) and `meat_orders/{orderId}`
  (`lib/services/meat_shop_service.dart`), dispatched through the
  unmodified `createServiceRequest(requestType: 'meat_order')`, which
  `serviceKeyForRequestType()` maps to `HeroServiceKeys.foodOrder`.
  Seller root screen is `SellerMeatMenuBuilderScreen`
  (`businessVertical == 'meat'` in `seller_dashboard_screen.dart`).
- **No composite index on meat menus.** `visibleItemsStream` filters on
  `isVisible` only and sorts client-side — the old where+orderBy needed
  an index that was never deployed and made every menu look empty.
- **Photos are pasted links, not uploads** (zero Cloudinary cost).
  Always render through `MeatImage`: it unwraps Google `imgres?imgurl=`
  page links (`normalizeImageLink`) and uses the HTML `<img>` fallback
  on web, since arbitrary hosts send no CORS headers.
- **Saved addresses live on the device** (`SavedAddressesService`, Hive
  box `saved_addresses`, §13 local-first — never Firestore). They are
  surfaced by the shared `LocationCaptureField`, so every order form that
  uses it gets Home/Work/Other chips and a "Save address" button with no
  per-screen change. The section renders nothing until there is an
  address to show, so existing layouts are unchanged.

## 23. Mobile Hub: Signature Store & Used-Phone Evaluation (Sep 2026)

- **Signature store data** (`SignatureMobileService`): `signature_mobile_products`,
  `signature_orders`, `signature_offers`, `signature_promo_codes`. All four
  have `firestore.rules` blocks — before Sep 2026 none existed and every
  order write was silently denied. Admin runs all four from
  `AdminSignatureStoreScreen` (super-admin drawer → "Signature Allin1 Store").
- **The store shows the built-in starter catalog only while
  `signature_mobile_products` is EMPTY.** The admin "Import starter
  catalog" button copies it into Firestore first; adding one product
  without importing makes every starter item disappear at once.
- **Orders are always created `paymentStatus: 'pending'`** — no payment
  gateway runs client-side, and the rule rejects a client-set `paid`.
  Admin marks payment received. Customers may only add
  rating/feedback afterwards.
- **Promo codes: doc id IS the code (upper-case).** Customers may `get`
  a code they typed but never `list` the collection. Discount math lives
  in `SignaturePromoCode.discountFor/rejectReason` and is re-checked on
  every checkout rebuild; the order records `promoCode` + `discount` so
  the shop verifies before collecting.
- **Used-phone price = `used_phone_valuation.dart`, never the AI.**
  Launch price → storage tier → age retention → brand retention →
  condition grade → damage/accessory factors → ±band. Tuned against
  Erode market prices; `test/used_phone_valuation_test.dart` pins the
  ballpark. Update `kUsedPhoneCatalog` as models launch.
- **The vision model only reports what it SEES**
  (`phone_condition_vision_service.dart` → screen/body/model-match/grade
  as strict JSON). Its findings can LOWER the grade or ADD a deduction,
  never raise the price. It uses Chitti's key resolution
  (`resolveBackendDirect(needsVision: true)`), so it only runs where a
  vision key exists; otherwise the wizard says "Estimated from your
  answers" and still submits the photos.
- **Sell/exchange requests stay `electronics_service` enquiries**
  (`intent: sell_used_mobile | exchange_used_mobile`) carrying
  `estimateMin/Max`, `ai*` findings and front/back photo URLs.
- **Admin auto-evaluation** (`admin_used_phone_evaluator.dart` triggered from
  `admin_live_alert_service.dart`): runs in the foreground service on the
  admin device. Downloads front/back photos, runs Gemini vision verification,
  calculates verified valuation range, updates `service_requests/{id}` with
  `adminAutoEvaluated: true` & `adminVerifiedMin/Max`, and posts a
  `used_phone_verified` notification to the customer.
- **Customer Chitti notification** (`used_phone_customer_chitti_service.dart`):
  listens on customer notifications feed. When `used_phone_verified` arrives,
  Chitti opens the overlay bubble (`announceAssistantMessage`) and informs
  the customer in Tamil & English ("Unga phone market-la ₹X–₹Y varai pogum")
  with spoken TTS and action chips.
- **The Mobiles hub opens on a STOREFRONT, not a bare grid** (Oct 10 2026).
  `mobile_store_home.dart` (`MobileStoreHome`) renders as the first sliver of
  the New Mobiles tab: an auto-scrolling offer carousel
  (`SignatureMobileService.getActiveOffers()` — one read, static fallback
  slides when the store has none), gradient category tiles, a trust strip, and
  a "Trending" rail built from listings the tab has ALREADY fetched (zero
  extra reads). It is presentation-only: navigation is delegated through
  `onOpenCategory` / `onSwitchToUsed`, and `MobileListingsTab.onSelectTab`
  carries the tab jump back up to `MobileHubScreen` (the "Pre-Owned" tile).
  The hub bottom nav also paints a soft pink pill behind the active tab. The
  old `_buildSignatureEmptyHeroCard()` was removed — the storefront now owns
  that store-entry role.

## 24. Performance Contracts (Oct 10 2026)

- **`lib/widgets/on_screen.dart` (`widgetIsOnScreen`) is the ONE gate for
  "should this auto-animation tick?".** The dashboard home is a
  `SingleChildScrollView` that eagerly builds ~71 `AutoImageSlider` /
  `AutoWidgetSlider` tiles, each with its own 3 s `Timer.periodic`. Every one
  used to keep ticking while scrolled far off-screen, which is ~24
  `setState`/second (plus a 1.2 s cross-fade each) for pixels nobody can see.
  `AutoWidgetSlider`, `AutoImageSlider`, `BannerAdsSlider` and the dashboard's
  `_CategorySlidingBanner` now call `widgetIsOnScreen(context)` inside their
  timer callback and simply skip the tick when it is false. Any NEW auto-scroll
  widget must do the same — do not add a bare `Timer.periodic` + `setState`.
- **The check is TWO conditions, and neither is redundant.** `TickerMode.of`
  catches a MUTED tab; the viewport-rect test catches a tile merely scrolled
  away. An `IndexedStack` lays its hidden children out in the SAME box, so the
  rect test cannot tell an inactive tab apart — only `TickerMode` can.
- **`dashboard_screen.dart` wraps each IndexedStack child in
  `TickerMode(enabled: _navIndex == i)`.** This is what makes the switch
  meaningful: `IndexedStack` + `AutomaticKeepAliveClientMixin` keep every
  visited tab MOUNTED (that is what makes tab switching instant), but they also
  keep every timer and `AnimationController` inside them alive. Muting an
  inactive tab stops all of it — `AnimationController`s (e.g. the Diwali diya
  flame in `diwali_decoration.dart`) respect `TickerMode` for free. Removing
  this wrapper silently restores the old always-on behaviour.
- **`device_diagnostics_screen.dart` runs the two connectivity probes with
  `Future.wait`**, not sequentially (4 s Wi-Fi timeout + up to 4 s + 3 s GPS
  timeouts stacked = a ~11 s spinner on step 1). It also pre-resolves the
  customer's phone in the BACKGROUND (`_resolveCustomerPhone` in `initState`)
  so the "Get Verified Price" tap never awaits a network round-trip.
- **Cold-load: `web/index.html` preloads `main.dart.js`.** The ~9 MB bundle
  starts downloading during HTML parse instead of waiting for
  `flutter_bootstrap.js` to inject the tag. Deliberately NO `crossorigin`
  attribute — adding one makes the preload a CORS fetch the real no-cors
  script tag cannot reuse, causing a DOUBLE download.
- **Measured cold-load facts (do not re-derive):** `main.dart.js` 8.96 MB and
  `canvaskit.wasm` 6.89 MB uncompressed, served brotli by Firebase Hosting;
  repeat opens cost ~0 bytes (service worker). `web/index.html.bak` was being
  deployed (56 KB dead) and has been deleted — do not re-create it.
- **Deliberately NOT changed, and why** (so this is not re-litigated):
  `app_splash.mp4` (2.07 MB) is the branded boot video every flavor plays on
  purpose — do not remove/defer it without Nizam. `MapSimulationService`'s 1 s
  tick is Nizam's explicitly requested fake-vehicles feature on the customer
  app. `SentryFlutter.init` must stay before `runApp` to catch early errors
  (§18). The two bundled catalog JSONs are only 11 KB / 47 KB, so `compute()`
  would cost more than it saves.
- **Deferred loading (`deferred as`) for map/webrtc/video is NOT done and is a
  dedicated round, not a quick edit.** `package:flutter_map/` alone is imported
  directly by 9 files (`allin1_map_widget.dart`, `location_picker_screen.dart`,
  `bike_booking_screen.dart`, the bike_taxi screens...). Deferring only works
  if EVERY non-deferred importer is converted, so it is an invasive change with
  real breakage risk — do it with a full test pass, not opportunistically.

- **Mobile Hub landing (Oct 14 2026):** Store categories and Featured phones
  precede the offers/trust sections in `mobile_store_home.dart`. Exchange and
  diagnostics remain reachable through compact actions using existing handlers.
  `MobileHubScreen` wraps its four retained tabs in `TickerMode`; the storefront
  offer timer checks `widgetIsOnScreen`. Preserve these visibility gates and the
  existing fetching, pagination, checkout and order contracts. Design scope is
  recorded in `docs/mobile-hub-Design.md`.

## 25. Mobile Hub Five-Section Navigation (Oct 14 2026)

- Visual tabs: New Mobiles, Used Mobiles, Accessories, Service, Order & Status.
- `MobileHubTab.fromLegacyIndex` preserves existing `initialTab` 0/1/2/3
  destinations (New/Used/Service/Status), mapping to visual 0/1/3/4. Use
  `initialSection` for explicit new navigation; `/exchange` remains Used.
- Accessories reuses `SignatureMobilesScreen(embedded: true, lockCategory:
  true, initialCategory: accessory)` and mounts on first visit. Service owns
  diagnostics and a locked sparePart catalog link. New and Used catalog entry
  points are locked to their respective category.
- Category lock hides cross-category chips/global offer banners and survives
  Clear filters. UI filters service results again because the existing error
  fallback can return all starter categories. Preserve this fallback guard.
- No model, service, rules, payment, delivery or Chitti contracts changed.
- Customer mobile listing page 1 uses a 15-minute Hive cache keyed by
  condition. A cached page deliberately has no Firestore cursor and therefore
  reports `hasMore: false`; pagination is only enabled after a fresh network
  page, so a local cache can never fabricate a `startAfterDocument` cursor.
- Customer mobile partner offers use the same 15-minute cache-first policy;
  seller/admin offer writes remain live and unchanged, and the next refresh
  after expiry sees the current offer state.

## Usage telemetry cost guard (Nov 16 2026)

- `DbUsageTracker` is approximate diagnostics, not a billing ledger. It must
  not create one Firestore write per user session. It flushes at most every 15
  minutes and only when pending reads reach 100 or writes reach 10; small
  counters remain in memory until a threshold is reached or an explicit
  `flushNow()` is requested.
- Do not shorten this interval or remove the thresholds while scaling. The
  tracked application reads/writes are independent of the telemetry document
  write itself.

## 26. Signature Checkout and Promo Eligibility (Oct 15 2026)

- The previous section records the five-tab change only. The later checkout
  audit adds model and service changes; do not apply its no-backend statement
  to this follow-up.
- `SignaturePromoCode` may restrict eligible product IDs and listed product
  price range. Empty IDs and null price bounds preserve older unrestricted
  codes. `minOrder` still applies to order subtotal. Customer checkout and
  `SignatureMobileService.placeOrder` both validate eligibility; admin owns
  the discount value. Do not add a fixed exchange/promo amount to banners.
- `placeOrder` uses a stable client order ID on retries and validates current
  product price and stock. It does not reserve inventory: customer rules give
  no product write permission. Keep this limitation visible to fulfillment.
- Doorstep checkout passes `persistWithRequest` to
  `ServiceRequestService.createServiceRequest` to batch the order and service
  request documents. The optional hook is null for all other callers, which
  keep their existing write, RTDB mirror and hero broadcast sequence. A batch
  commit followed by dispatch failure raises `SignatureOrderDispatchException`
  with the saved order so tracking can open and staff can intervene.
- Checkout quote mode makes no Firestore service request and uploads no photo;
  standalone Sell/Exchange continues its booking workflow.

## 27. Admin Embedded Browser Session, Power & Back Contracts (Nov 11 2026)

- **`AdminWebViewPower` (`lib/services/admin_webview_power.dart`) uses
  coalesced source leases (`setSourceActive`) and window foreground state
  (`setForeground`), never bare single-tab `setActive` overrides.**
  Android's `WebView.pauseTimers()` freezes timers process-wide across ALL
  WebViews (`AdminWebTabsScreen` and `AdminClaudeDevTabsScreen`). Both
  `AdminWebTabsScreen` (`'web_tabs'`) and `AdminClaudeDevTabsScreen`
  (`'claude_dev_tabs'`, active when `widget.visible && (_segment == 0 ||
  _segment == 1)`) own named leases; `SuperAdminHomeScreen._goToTab()` must
  NOT call `AdminWebViewPower.setActive(active: index == 5)` directly.
- **`inactive` stays in the foreground (`AdminWebViewSession.isForegroundLifecycle`).**
  Only `paused` / `hidden` / `detached` pause WebViews, so Android IME,
  Autofill, Password Manager, and notification overlays never freeze in-flight
  OAuth flows.
- **Embedded `AdminTabbedBrowserScreen` (`embedded: true`) must NOT wrap in
  `PopScope`, pop `Navigator`, or manage `AdminWebViewPower` itself.**
  `AdminClaudeDevTabsScreen` owns `'claude_dev_tabs'` power and routes back
  presses through `AdminClaudeDevTabsScreen.goBackIfPossible()` ->
  `AdminTabbedBrowserScreen.goBackIfPossible()` (`_segment == 0`) or
  `AdminWebBrowserScreen.goBackIfPossible(sessionKey: 'chatgpt')`
  (`_segment == 1`), so Back never pops `SuperAdminHomeScreen` to black or
  finishes `MainActivity`.
- **`AdminWebViewSession.configureController(..., useChromeUserAgent: true)`
  must complete BEFORE `controller.loadRequest(...)`.** It enables third-party
  cookies and strips `; wv` / `Version/x.y` from Android WebView's runtime UA
  (keeping the real Chromium version aligned with native Client Hints instead
  of hardcoding `Android 13; Chrome/124.0.0.0`). Never call synchronous
  `setUserAgent` after or before `loadRequest` asynchronously.
- **`AdminWebViewSession.sanitizePersistableUrl` strips transient ChatGPT auth
  query flags (`lightweight_authenticated`, `mweb_fallback`) and drops
  transient OAuth/error URLs (`auth.openai.com/error`, `/auth/*`,
  `accounts.google.com`, etc. for `sessionKey != null`)** on both read
  (`_restoreOrLoad`) and write (`_rememberUrl`).
- **`MainActivity.onStop()` calls `CookieManager.getInstance().flush()`**
  so Chromium WebView OAuth/session cookies persist to SQLite immediately when
  switching apps (e.g. Gmail OTP) or stopping the activity.
- **Embedded `AdminTabbedBrowserScreen` tracks `_restoringTabs` during async
  session restore and wraps `_emptyTabsView()` in a `LayoutBuilder` +
  `SingleChildScrollView`** so landscape cold-starts never flash or trigger
  a `RenderFlex` overflow (which also cascades into `SentryFlutter`'s async
  `debugTransformDebugCreator` deactivated-ancestor exception).

## 28. Mobile Seller Portal, Shop Offers & Admin Control Contracts (Nov 12 2026)

- **Store ID + PIN provisioning & placeholder UID migration:**
  `FoodSellerService.migratePlaceholderSellerIfNeeded` (called after `cred.user != null`
  in `login_screen.dart`) migrates `sellers/mob_*` or `sellers/tech_*` placeholder documents along with
  both `mobile_listings` and `shop_offers` subcollections onto the signed-in Firebase
  Auth `uid`, rewriting `sellerId`. `firestore.rules` explicitly scopes placeholder
  deletions to `(sellerId.matches('^mob_.*') || sellerId.matches('^tech_.*'))` with matching `authEmail == request.auth.token.email`.
  `FoodSellerService.deleteMobileSeller` deletes `mobile_listings` and `shop_offers`
  subcollections in batches before deleting the seller document so orphaned items
  do not persist in collection-group queries.
- **Mobile Technician / Service Role & Category Support:**
  - `SellerModel` and `createMobileSellerWithCode` support `serviceRole` (`'shop'`, `'technician'`, or `'both'`).
  - Technicians receive `TECH-XXXX` credentials and can log in directly via the shortcut on the Seller App Login screen (`Store / Tech PIN` tab).
  - `SellerMobileDashboardScreen` provides a dedicated **Repairs (🛠️)** tab streaming `electronics_service` requests (`intent: 'mobile_repair'`) assigned to that technician (or unassigned in the pool), with phone model, issue breakdown, direct customer `tel:` calling, and lifecycle stage chips (`diagnosing`, `spare_parts`, `in_progress`, `ready_for_pickup`, `completed`).
  - For pure technician accounts (`serviceRole == 'technician'`), the Repairs tab is prioritized on dashboard launch.
- **Seller Shop Offers (`sellers/{sellerId}/shop_offers/{offerId}`):**
  - Firestore rules authorize nested owner/admin CRUD under `sellers/{sellerId}/shop_offers`
    AND root-level collection-group reads via `match /{path=**}/shop_offers/{offerId} { allow read: if isAuth(); }`.
  - `MobileListingService.fetchActiveShopOffers()` reads via `.collectionGroup('shop_offers').limit(limit).get()`
    with NO `.where()` or `.orderBy()` (Spark-plan safe, zero composite indexes required),
    filtering `isActive == true`, excluding `isOpen == false` mobile sellers via single-equality
    `_fetchClosedMobileSellerIds()`, and sorting client-side.
  - Both `SellerMobileDashboardScreen` (`Offers` tab) and `AdminSignatureStoreScreen`
    (`_SellerOffersSheet`) share `MobileListingService.saveSellerOffer` / `setOfferActive` /
    `deleteSellerOffer` and support both cross-platform `pickAndCropMenuPhoto` Cloudinary upload
    and direct Image URL entry.
- **Customer Mobile Hub Offer Carousel (`mobile_store_home.dart`):**
  `_buildOfferCarousel()` is NOT gated behind seasonal `DiwaliVisibility`; it merges active
  partner `ShopOffer`s and `SignatureOffer`s (falling back to `_kFallbackOffers` only when both
  are empty) and lets customers filter `MobileListingsTab` by a shop directly from an offer sheet.
- **Admin Monitoring without per-row listeners (`AGENTS.md §10`):**
  `_MobileSellerCard` in `admin_signature_store_screen.dart` holds NO per-row `StreamBuilder`;
  Admin opens `_SellerStockSheet`, `_SellerOffersSheet`, or `AdminServiceRequestsScreen`
  (`sellerIdFilter`) on demand for one seller at a time. Mobile Seller dashboard enquiries tab
  drives `sellerStage` + `status` (`completed`/`cancelled`) updates within Clause 6's
  `hasOnly(['sellerStage', 'sellerStageAt', 'updatedAt', 'status', 'pingExpiresAt'])` contract.
