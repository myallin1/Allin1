# Changelog

All notable changes to the Allin1 Super App are recorded here.

## [Unreleased] - 2026-09-28

### Added
- feat(mobiles) — Signature Allin1 Store: Curated new and used phones, certified accessories & spares with YouTube video previews, promo codes, and trade-in exchange discounts. Managed from Super Admin drawer via `AdminSignatureStoreScreen`.
- feat(mobiles) — Used Phone Valuation Engine: Deterministic, AI-hallucination-free pricing model in `used_phone_valuation.dart` tuned for Erode market rates, retention curves, condition tiers, and damage deductions across 41 phone models.
- feat(mobiles) — 4-Step Sell/Exchange Wizard: Model picker, condition assessment, photo capture with cropping, condition-wise price comparison, and Cloudinary image upload.
- feat(admin) — Admin Auto-Evaluation (`AdminUsedPhoneEvaluator`): Automatically runs on the admin device via `AdminLiveAlertService` when an enquiry arrives, downloads photos, runs Gemini vision analysis, verifies price range, updates Firestore, and alerts admin.
- feat(chitti) — Customer Chitti Announcement (`UsedPhoneCustomerChittiService`): Listens for verified phone valuations on customer devices, opens Chitti's floating overlay, and announces the confirmed market valuation with voice and action chips.
- feat(ci) — Dual-engine fallback: when the Sonnet coder (`claude.yml`) fails on a dev-task issue/PR (known upstream `claude-code-action` bug #1720, confirmed via live run logs), it now automatically comments `@gemini please implement this instead` so `gemini_coder.yml`'s existing trigger picks up the same task — closing a gap where the loop silently went nowhere.
- feat(admin) — "Approve & Release to Customers": the Development Monitor's test-build card now has an explicit, confirm-gated button that fires a new `promote-release.yml` workflow, publishing the approved build to `myallin1/Allin1-update-release` (the repo every live app's own update-checker reads) — previously nothing, automated or manual, ever pushed a build there, so customer auto-updates had no real path to ship.

## [Build 0136] - 2026-09-07

### Fixed
- patch — Chitti Voice Locale Fix: `chitti_call_screen.dart`'s speech-recognition locale is now resolved from the device's real registered locales via `ChittiVoiceService.speechLocaleFor()` instead of a hardcoded `ta_IN`/`en_US` guess — fixes English/Tanglish words being mis-transcribed on the in-app voice call.
- patch — Silent Self-Verification: Chitti's system prompt now instructs it to call `google_search` silently to verify an uncertain word/name before answering, rather than asking the customer to repeat themselves first.
- patch — Offline FAQ Coverage Expansion: `ChittiLocalAnswerService` now answers refund/cancellation (routes to real support contact, never invents a policy figure), payment methods, customer support contact, and app troubleshooting questions with no API key required.
- patch — Customer-Facing No-Key Fallback Fix: `guru_api_service.dart`'s `sendMessage()` now consults `ChittiLocalAnswerService` before falling back to the generic greeting when no AI key is configured, instead of repeating the same canned line regardless of what was asked.
- patch — Pinned Voice Reaches Real Phone Calls: the male-voice preference pinned in AI Settings now also applies to `ChittiCallVoice.kt`'s native call-screening TTS engine (previously a completely separate voice pipeline that never saw it), via a `voiceName` parameter threaded through the platform channel.
- patch — New `check_pr_status` Chitti tool: admin can ask Chitti to verify a GitHub PR's status (merged/ready/conflicts/blocked) by voice or chat, reusing the existing authenticated GitHub API wiring; resolves offline for the common "check the latest PR" phrasing.

## [Build 0135] - 2026-09-06

### Fixed
- patch — Chitti Post-Call Speech Teardown: Eliminated autonomous speech after phone calls by adding strict `_isScreening` guards inside `_speak()` (choke-point), after `_api.sendMessage` in `_handleCallerMessage()`, and inside `_speakCouldNotHearAndClose()`.
- patch — Post-Call Proactive Speech Cooldown: Added `isCallActiveOrRecent(60s)` guard to `ChittiFollowUpService.maybeAskOne()` to silence follow-up questions for 60 seconds following call termination.
- patch — Universal Call Teardown Cooldown: Both native `'ended'` telephony broadcasts and internal `stopScreening()` terminations trigger `recordCallEnded()`, ensuring zero gap in post-call cooldown.

## [Build 0133] - 2026-09-06

### Added
- feature — Live In-App Voice Calling & Chitti AI Receptionist: Customer $\leftrightarrow$ Admin real-time audio session streaming live speech-to-text transcripts over Firebase Realtime Database (`active_calls/{callId}`) with instant admin takeover to direct VoLTE cellular phone call (`tel:<phone>`).
- feature — Admin Lock-Screen Loud Incoming Call Alerts: High-decibel `ride_alert.mp3` alarm stream notification (`AdminAlertNotificationService`) with heads-up display, full-screen intent on lock screen, and auto-dismiss on call pickup/hangup.
- feature — Persist-Then-Wipe Call Lifecycle: Every call (transcripts, duration, intents, outcome, and SLA breach tracking) is 100% committed to Firestore `call_service_requests` before wiping the ephemeral RTDB node, ensuring 0 KB persistent RTDB storage footprint.

### Fixed
- patch — Resolved incoming call dialog `calls.first` starvation bug in `super_admin_home_screen.dart` with dismissed-set-aware queue iteration.
- patch — Telephony handoff race: customer app immediately halts STT and TTS before handing over to cellular voice, eliminating audio collision.
- patch — Redundant notification tray alert auto-dismissed immediately on `AdminIncomingCallDialog` mount.


### Fixed

- patch — Custom Hotel checkout was completely broken: `custom_hotel_orders` (written by `CustomHotelService.placeOrder`/`linkServiceRequest`) had no `firestore.rules` block, so every write hit the catch-all deny and the customer's "Place Order" tap died with permission-denied before the `service_requests` dispatch doc was ever created. Added a rules block (create = real user with matching customerId / admin; read = ordering customer, owning seller, or admin; update = customer may only attach `serviceRequestId` via a `hasOnly()` pin, seller/admin full; delete = admin only).
- patch — Sellers never received the loud "New Order Received" foreground alert: `seller_live_alert_service.dart` queried top-level `sellerId`, but `createServiceRequest` stores the seller uid nested at `details.sellerId` (and writes no top-level field), so the query matched zero documents. Fixed to filter `details.sellerId` and moved the `createdAt > session-start` cutoff into the listener so the new equality-only query needs no new composite console index.
- patch — Food/grocery/custom orders deadlocked at `hero_assigned`: the hero's "Start" action waits on `estimateApprovedByCustomer == true`, but the customer approve/negotiate UI existed only in `hero_booking_tracking_screen.dart`. Extracted the estimate card into a shared `lib/widgets/estimate_approval_card.dart` and surfaced it in `ServiceRequestTrackingScreen` (the tracking screen all food/grocery/custom orders use), so customers can approve or counter-offer and unblock the hero. `hero_booking_tracking_screen.dart` now uses the same shared widget (no more drift risk).
- patch — A seller's custom-food menu rendered in two places: the global "Custom Hotels" grids in `food_hub_screen.dart` and `custom_food_order_screen.dart` (both from `openHotelsStream()`) duplicated the seller's own shop menu from `category_screen` → `seller_detail_screen`. Removed both global grids; custom food now renders ONLY inside the seller's own shop page via a new "Custom Menu" card in `seller_detail_screen.dart` that opens `CustomHotelViewScreen` (the custom_hotel_order checkout pipeline is untouched).
- patch — Global Food Theme Overhaul: recolored the last dark-themed screens in the customer food flow to the brand 'Pure White + Vibrant Hot Pink' palette — `seller_detail_screen.dart` (scaffold/cart sheet/dialogs/FAB/checkout), `product_card.dart`, `category_screen.dart`, `seller_card.dart` (food accent red → hot pink), `empty_state.dart`, `order_photo_gallery.dart` (muted tone + placeholder box). The legacy/unreachable food-order screens were also recolored for consistency (`cart_screen.dart`, `checkout_screen.dart`, `order_tracking_screen.dart`, `biriyani_menu_screen.dart`) — pure UI-only, no logic/query/routing changes.

- patch — Customer app no longer gets stuck on the Payment screen after the Hero marks payment as received. `payment_screen.dart`'s `paymentStatus` gate (both the live listener and the lifecycle-resume poll) was missing the `'settled'` and `'confirmed'` values that the Hero-side `_markPaymentReceived()` flow writes, so the customer never unlocked into the rating screen. Added `onError` handling to the ride-status stream listener so a failed snapshot subscription surfaces in logs instead of failing silently.
- patch — Same root cause on the Hero side: `hero_history_screen.dart`'s `paymentSettled` getter and `hero_home_screen.dart`'s one-time "payment received" notification trigger were also missing `'settled'`/`'confirmed'`, so a Hero could still see "Report Payment Issue" as available on an already-settled ride, and never saw the in-app payment-confirmation banner after using the newer `_markPaymentReceived()` flow.
- patch — Customer app's Recent Activity screen (`ride_history_screen.dart`, dashboard drawer → "Activity") always showed "No rides yet!" for every customer, on every ride. The query filtered on a `userId` field that the `rides` schema never consistently writes (only `customerId` is guaranteed present on every ride document); fixed to filter on `customerId`. Also fixed the card display, which read stale/nonexistent field names (`pickup`, `drop`, `rideType`) instead of the actual schema fields (`pickupAddress`, `dropAddress`, `category`) — the ride-type icon now matches against the canonical category keys (`bike`/`auto`/`car`/`parcel`/`mini_truck`/`lorry`/`emergency_manpower`) per AGENTS.md Section 3, instead of the old capitalized `'Auto'`/`'Parcel'` strings that never matched actual data.

