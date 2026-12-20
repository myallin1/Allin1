// ================================================================
// chitti_tool_registry.dart — the SINGLE source of truth for every
// tool Chitti can call, in every app variant.
// ================================================================
// WHY THIS FILE EXISTS (Aug 27 2026 — Nizam: "ovvoru work um
// pannuvan ... ipothikku avanuku taxi and transport pathi sonna
// mattum than pandrane thavira a to z namma app la yenna sonnalum
// avan panna therila").
//
// The old setup had the tool list written inline inside
// GuruApiService.extractAgentAction, and then the SET OF ACTIONS THAT
// ARE ACTUALLY ALLOWED TO RUN hard-coded a second and third time, as
// long `if (action != 'x' && action != 'y' ...)` chains in BOTH
// guru_chat_screen.dart and guru_overlay_service.dart.
//
// That is what made the agent feel transport-only. The floating
// overlay bubble — the Chitti users actually reach from any screen —
// listed only SIX actions. create_service_request, report_app_bug and
// analyze_screen_with_vision were defined, described to the model,
// and successfully called by it... and then silently dropped on the
// floor by the overlay's allow-list, falling through to a prose
// reply. Booking a ride worked because book_transport happened to be
// in that list. Ordering food did not.
//
// So the registry does not just hold schemas. It holds the ONE
// answer to all three questions the two executors used to answer
// separately and inconsistently:
//   • is this action real?              → isKnownAction()
//   • may THIS app variant run it?      → isAllowedFor()
//   • must a human confirm it first?    → requiresConfirmation()
// A new tool added here is live in both surfaces at once. There is no
// second list to remember, which is precisely the bug class this
// replaces.
//
// TOKEN BUDGET — why the domain router exists.
// Nizam has already been burned by API quota drain ("api key limit
// theenthurum"). Going from 9 tools to ~30 would multiply the tool
// block on EVERY message by roughly 3-4x, and a bigger menu also
// measurably raises wrong-tool picks. So the tool list sent on a
// request is filtered twice before it leaves the device:
//   1. by app variant  — a Hero is never shown customer order tools;
//   2. by DOMAIN       — routeDomains() reads the user's own words
//                        and sends only the 1-3 relevant groups.
// The router is local keyword matching, not a model call: it costs
// zero tokens and zero latency, and when it cannot decide it widens
// to the variant's core bundle rather than guessing. That keeps the
// common case cheaper than the old 9-tool flat list while covering
// three times as much of the app.
//
// NOT IN SCOPE: the Admin Quick Task co-pilot
// (admin_quick_task_service.dart + admin_ai_tools_schema.dart) is a
// separate, already-working pipeline with its own 5 tools and its own
// propose-then-confirm write gate. It is deliberately untouched. What
// the 'admin' variant gets here is the Chitti bubble's own
// navigation/support/read tools, which is what was missing.
library;

import '../../config/app_variant.dart';
import 'chitti_section_registry.dart';

/// Tool groups. The router picks these, not individual tools, because
/// tools within a group get confused with each other far more often
/// than across groups — sending a whole coherent group is what keeps
/// the model's choice sensible.
enum ChittiDomain {
  /// Rides, parcels, trucks, SOS transport.
  transport,

  /// Placing / repeating / cancelling orders and cart edits.
  ordering,

  /// Opening a screen.
  navigation,

  /// Balances, points, history, profile, language — mostly reads.
  account,

  /// Bugs, updates, vision, referral — "help me with the app itself".
  support,

  /// Hero-only working tools.
  hero,

  /// Seller-only shop tools.
  seller,

  /// Admin-only oversight reads — approval queues, today's volume,
  /// open bugs, waiting enquiries.
  ///
  /// Separate from [support] on purpose. Support is "something in the
  /// app is broken, help me"; this is "how is the business doing right
  /// now". An owner asking about the approval backlog and a customer
  /// reporting a crash want opposite tools, and folding them together
  /// made the model reach for report_app_bug on every admin question
  /// containing the word "problem".
  admin,
}

/// One callable tool.
class ChittiTool {
  const ChittiTool({
    required this.name,
    required this.domain,
    required this.variants,
    required this.description,
    this.parameters = const <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{},
      'required': <String>[],
    },
    this.requiresConfirmation = false,
    this.keywords = const <String>[],
    this.needsSectionEnum = false,
  });

  final String name;
  final ChittiDomain domain;
  final Set<String> variants;
  final String description;

  /// JSON-schema `parameters` object, exactly as the OpenAI/Groq
  /// chat-completions API expects it.
  final Map<String, dynamic> parameters;

  /// True for anything that spends money or destroys work — per
  /// Nizam's decision: confirm ONLY for money and cancellations,
  /// everything else executes immediately.
  final bool requiresConfirmation;

  /// Router hints. Never sent to the model.
  final List<String> keywords;

  /// When true, the `section` enum is injected from
  /// [chittiSectionsFor] at build time instead of being written out
  /// here — that is the whole point of the section registry.
  final bool needsSectionEnum;
}

/// Every tool, all variants. Filtered before use — never sent whole.
const List<ChittiTool> kChittiTools = <ChittiTool>[
  // ── TRANSPORT (customer) ────────────────────────────────────────
  ChittiTool(
    name: 'book_transport',
    domain: ChittiDomain.transport,
    variants: {'customer'},
    description:
        'Start booking a transport or delivery service for the customer.',
    keywords: [
      'ride',
      'book',
      'bike',
      'auto',
      'cab',
      'taxi',
      'parcel',
      'truck',
      'lorry',
      'drop',
      'pickup',
      'go to',
      'sos',
      'emergency',
      'poganum',
      'send',
      'courier',
      'shifting',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'service': <String, dynamic>{
          'type': 'string',
          'enum': [
            'bike',
            'auto',
            'cab',
            'parcel',
            'mini_truck',
            'lorry',
            'sos',
          ],
          'description': 'Which service the customer wants.',
        },
        'destination': <String, dynamic>{
          'type': 'string',
          'description':
              'Where the customer wants to go or send something, in their '
                  'own words. Omit for sos.',
        },
      },
      'required': ['service'],
    },
  ),

  // ── ORDERING (customer) ─────────────────────────────────────────
  ChittiTool(
    name: 'create_service_request',
    domain: ChittiDomain.ordering,
    variants: {'customer'},
    description:
        'Place a REAL order/booking for the customer and dispatch it to nearby '
        'Heroes. Use for food orders, grocery orders, hero bookings (errands, '
        'pickup/drop, help), and custom orders. Call this as soon as you know '
        'the request type and what the customer wants — do not describe the '
        'steps, just place it.',
    requiresConfirmation: true,
    keywords: [
      'order',
      'buy',
      'get me',
      'bring',
      'food',
      'biryani',
      'meals',
      'grocery',
      'vegetables',
      'errand',
      'vaangi',
      'venum',
      'sapadu',
      'hotel',
      'deliver',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'request_type': <String, dynamic>{
          'type': 'string',
          'enum': [
            'hero_booking',
            'custom_food_order',
            'grocery_order',
            'custom_order',
          ],
          'description': 'hero_booking = errand/help/pickup-drop task. '
              'custom_food_order = food from a hotel/restaurant. '
              'grocery_order = groceries/provisions. '
              'custom_order = anything else the customer wants bought/collected.',
        },
        'items': <String, dynamic>{
          'type': 'string',
          'description':
              'What the customer wants, in their own words, including '
                  'quantities if they said any.',
        },
        'vendor': <String, dynamic>{
          'type': 'string',
          'description':
              'Hotel/shop/store name if the customer named one. Omit if not '
                  'mentioned — never invent one.',
        },
        'address': <String, dynamic>{
          'type': 'string',
          'description':
              'Delivery or task address if the customer gave one. Omit if not '
                  'mentioned.',
        },
        'note': <String, dynamic>{
          'type': 'string',
          'description': 'Any extra instruction from the customer.',
        },
      },
      'required': ['request_type', 'items'],
    },
  ),
  ChittiTool(
    name: 'add_to_grocery_cart',
    domain: ChittiDomain.ordering,
    variants: {'customer'},
    description:
        'Add an item to the grocery list. Never executes a purchase — only '
        'notes the item for the existing grocery order form.',
    keywords: [
      'add',
      'list',
      'grocery',
      'milk',
      'rice',
      'onion',
      'sugar',
      'sernthu',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'item': <String, dynamic>{
          'type': 'string',
          'description': 'The grocery item name, e.g. "milk".',
        },
        'quantity': <String, dynamic>{
          'type': 'string',
          'description':
              'How much/many, in the customer own words, e.g. "2 packs" or '
                  '"1 kg". Omit if not stated.',
        },
      },
      'required': ['item'],
    },
  ),
  ChittiTool(
    name: 'repeat_last_order',
    domain: ChittiDomain.ordering,
    variants: {'customer'},
    description:
        'Re-open the customer most recent order with the same items pre-filled, '
        'so they only have to confirm. Use for "same as last time", "order it '
        'again", "repeat my usual".',
    keywords: [
      'again',
      'repeat',
      'same as last',
      'usual',
      'marupadiyum',
      'rethaa',
    ],
  ),
  ChittiTool(
    name: 'cancel_order',
    domain: ChittiDomain.ordering,
    variants: {'customer'},
    description:
        'Cancel the customer current active order or ride. Only call this when '
        'they clearly ask to cancel. This cannot be undone.',
    requiresConfirmation: true,
    keywords: ['cancel', 'stop', 'vendaam', 'venda', 'dont want', 'call off'],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'reason': <String, dynamic>{
          'type': 'string',
          'description':
              'Why they are cancelling, in their own words. Omit if not said.',
        },
      },
      'required': <String>[],
    },
  ),

  // ── NAVIGATION (all variants) ───────────────────────────────────
  ChittiTool(
    name: 'navigate_to_section',
    domain: ChittiDomain.navigation,
    variants: {'customer', 'hero', 'seller', 'admin'},
    description: 'Open a specific section of the app.',
    needsSectionEnum: true,
    keywords: [
      'open',
      'show',
      'where',
      'go to',
      'take me',
      'kaatu',
      'kaattu',
      'page',
      'screen',
      'section',
    ],
  ),
  ChittiTool(
    name: 'navigate_back',
    domain: ChittiDomain.navigation,
    variants: {'customer', 'hero', 'seller', 'admin'},
    description: 'Go back to the previous screen or close the current page.',
    keywords: [
      'back',
      'go back',
      'பேக்',
      'பின்னாடி',
      'திரும்பு',
      'previous screen',
      'close this',
      'mudi',
    ],
  ),

  // ── ACCOUNT / READS (customer) ──────────────────────────────────
  ChittiTool(
    name: 'check_wallet_balance',
    domain: ChittiDomain.account,
    variants: {'customer'},
    description:
        'Check the customer current Allin1 wallet balance. Call whenever they '
        'ask how much money/balance they have. Read-only — never call this to '
        'add or spend money.',
    keywords: ['balance', 'wallet', 'money', 'panam', 'how much', 'evlo'],
  ),
  ChittiTool(
    name: 'check_rewards_balance',
    domain: ChittiDomain.account,
    variants: {'customer'},
    description:
        'Check the customer reward coins/points and anything waiting to be '
        'redeemed. Read-only.',
    keywords: ['points', 'coins', 'rewards', 'scratch', 'redeem', 'cashback'],
  ),
  ChittiTool(
    name: 'check_order_status',
    domain: ChittiDomain.account,
    variants: {'customer'},
    description:
        'Check the live status of the customer current ride and active '
        'food/grocery/hero orders. Read-only — never call this to create or '
        'change an order.',
    keywords: [
      'where is',
      'status',
      'track',
      'my hero',
      'my ride',
      'my order',
      'reach',
      'engaya',
      'vandhutaanga',
    ],
  ),
  ChittiTool(
    name: 'list_recent_orders',
    domain: ChittiDomain.account,
    variants: {'customer'},
    description:
        'List the customer recent past orders and rides with their dates and '
        'amounts. Read-only. Use for "what did I order last week", "my past '
        'orders", "how much did I spend".',
    keywords: [
      'past orders',
      'history',
      'last week',
      'spent',
      'previous',
      'munnadi',
    ],
  ),
  ChittiTool(
    name: 'check_notifications',
    domain: ChittiDomain.account,
    variants: {'customer'},
    description:
        'Read out the customer unread notifications and alerts. Read-only.',
    keywords: ['notification', 'alert', 'message', 'update me', 'anything new'],
  ),
  ChittiTool(
    name: 'check_profile_summary',
    domain: ChittiDomain.account,
    variants: {'customer'},
    description:
        'Read back the customer saved name, phone, and default address, and '
        'whether SOS KYC is approved. Read-only.',
    keywords: [
      'my address',
      'my number',
      'my name',
      'profile',
      'kyc',
      'account details',
    ],
  ),
  ChittiTool(
    name: 'set_app_language',
    domain: ChittiDomain.account,
    variants: {'customer', 'hero', 'seller'},
    description:
        'Switch the app language. Call when the user asks to change language '
        'or asks to be spoken to in another language.',
    keywords: ['language', 'tamil', 'english', 'hindi', 'malayalam', 'mozhi'],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'language': <String, dynamic>{
          'type': 'string',
          'enum': ['ta', 'en', 'hi', 'ml'],
          'description':
              'ta = Tamil, en = English, hi = Hindi, ml = Malayalam.',
        },
      },
      'required': ['language'],
    },
  ),

  // ── SUPPORT (all variants) ──────────────────────────────────────
  ChittiTool(
    name: 'report_app_bug',
    domain: ChittiDomain.support,
    variants: {'customer', 'hero', 'seller', 'admin'},
    description:
        'File a bug report when the user says something in the app is broken, '
        'stuck, not loading, showing a wrong value, or otherwise not working. '
        'Use this INSTEAD of only apologising. Ask at most one short question '
        'first if you do not know which screen, then call this.',
    keywords: [
      'not working',
      'broken',
      'stuck',
      'error',
      'crash',
      'blank',
      'hang',
      'bug',
      'problem',
      'velai seyyala',
      'varala',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'summary': <String, dynamic>{
          'type': 'string',
          'description': 'One-line summary of the problem, in plain English.',
        },
        'details': <String, dynamic>{
          'type': 'string',
          'description':
              'What happened, what they expected, and any error text. Use their '
                  'own words — do not invent details they did not say.',
        },
        'screen': <String, dynamic>{
          'type': 'string',
          'description':
              'Which screen the problem happened on, if they said. Omit if unknown.',
        },
        'severity': <String, dynamic>{
          'type': 'string',
          'enum': ['low', 'medium', 'high'],
          'description':
              'high = cannot use the app or lost money; medium = a feature is '
                  'broken but there is a workaround; low = cosmetic or minor.',
        },
      },
      'required': ['summary', 'details'],
    },
  ),
  ChittiTool(
    name: 'check_and_update_app',
    domain: ChittiDomain.support,
    variants: {'customer', 'hero', 'seller', 'admin'},
    description:
        'Check whether a newer version of the app is available and, if so, '
        'apply the update.',
    keywords: ['update', 'new version', 'latest', 'upgrade', 'puthusa'],
  ),
  ChittiTool(
    name: 'analyze_screen_with_vision',
    domain: ChittiDomain.support,
    variants: {'customer'},
    description:
        'Hand off to the vision agent to read the attached photo/screenshot, '
        'identify the products shown, and add them to the grocery list. Only '
        'call this when an image is attached to the current message.',
    keywords: ['this photo', 'screenshot', 'image', 'what is this', 'padam'],
  ),
  ChittiTool(
    name: 'share_referral',
    domain: ChittiDomain.support,
    variants: {'customer'},
    description:
        'Open the share sheet with the customer own referral/invite link so '
        'they can send it to a friend.',
    keywords: ['invite', 'refer', 'share app', 'friend', 'referral code'],
  ),
  // NEW (Aug 29 2026 — Nizam: system-wide agent request, scoped down to
  // the Play-Store-safe version after the Accessibility Service option
  // was ruled out). Chitti can hand a task OFF to another app — open it
  // ready to go — but never taps a button inside it. That distinction
  // is the whole feature: url_launcher intents only, same as the
  // existing Call/WhatsApp buttons on car_wash_screen.dart and
  // biriyani_menu_screen.dart, nothing that reads or controls another
  // app's screen.
  ChittiTool(
    name: 'send_whatsapp',
    domain: ChittiDomain.support,
    variants: {'customer', 'hero', 'seller', 'admin'},
    description:
        'Send a WhatsApp text to a specific phone number using the enabled '
        'accessibility service. Requires explicit human confirmation and '
        'reports whether the Send button was actually tapped.',
    requiresConfirmation: true,
    keywords: [
      'send whatsapp',
      'whatsapp send',
      'whatsapp message anupu',
      'message anupu',
      'send this message',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'phone': <String, dynamic>{
          'type': 'string',
          'description': 'Recipient phone number with country code.',
        },
        'message': <String, dynamic>{
          'type': 'string',
          'description': 'Exact WhatsApp message to send.',
        },
      },
      'required': ['phone', 'message'],
    },
  ),
  ChittiTool(
    name: 'open_external_app',
    domain: ChittiDomain.support,
    variants: {'customer', 'hero', 'seller', 'admin'},
    description: 'Open WhatsApp with a message pre-filled, Google Maps with '
        'directions set, or the phone dialer with a number ready. Only '
        'OPENS the app for the user to review and send/call themselves — '
        'never sends a message or places a call on its own.',
    keywords: [
      'whatsapp',
      'message him',
      'message her',
      'text him',
      'text her',
      'directions',
      'maps',
      'navigate to',
      'call him',
      'call her',
      'phone number',
      'dial',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'target': <String, dynamic>{
          'type': 'string',
          'enum': ['whatsapp', 'maps', 'call'],
          'description': 'whatsapp = open WhatsApp with a message pre-filled. '
              'maps = open Google Maps with directions to a place. '
              'call = open the phone dialer with a number ready.',
        },
        'phone': <String, dynamic>{
          'type': 'string',
          'description':
              'Phone number for whatsapp/call, in the customer own words '
                  '(digits, may include +country code). Omit for maps.',
        },
        'contactName': <String, dynamic>{
          'type': 'string',
          'description':
              'Contact name to look up on the device when the user names a '
                  'person or shop instead of giving digits (for call/whatsapp).',
        },
        'message': <String, dynamic>{
          'type': 'string',
          'description':
              'Message text to pre-fill in WhatsApp. Omit for maps/call.',
        },
        'destination': <String, dynamic>{
          'type': 'string',
          'description': 'Place name or address for Maps directions. Omit for '
              'whatsapp/call.',
        },
      },
      'required': ['target'],
    },
  ),

  // ── HERO ────────────────────────────────────────────────────────
  ChittiTool(
    name: 'hero_set_online_status',
    domain: ChittiDomain.hero,
    variants: {'hero'},
    description:
        'Take the Hero online (available for job pings) or offline. Call when '
        'they say they are starting work, going home, taking a break, or ask '
        'to go online/offline.',
    keywords: [
      'online',
      'offline',
      'duty',
      'start work',
      'break',
      'stop',
      'going home',
      'veetuku',
      'velai',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'online': <String, dynamic>{
          'type': 'boolean',
          'description':
              'true = go online and receive pings, false = go offline.',
        },
      },
      'required': ['online'],
    },
  ),
  ChittiTool(
    name: 'hero_today_earnings',
    domain: ChittiDomain.hero,
    variants: {'hero'},
    description:
        'Read the Hero earnings so far today — trips completed and amount '
        'earned. Read-only. Never invent a number.',
    keywords: [
      'earned',
      'earning',
      'income',
      'today',
      'sambadhichen',
      'sambalam',
      'how much',
      'evlo',
    ],
  ),
  ChittiTool(
    name: 'hero_active_job_status',
    domain: ChittiDomain.hero,
    variants: {'hero'},
    description:
        'Read the Hero current accepted job — customer, pickup, drop, and '
        'stage. Read-only.',
    keywords: [
      'current job',
      'my ride',
      'active',
      'pickup',
      'drop',
      'customer',
    ],
  ),
  ChittiTool(
    name: 'hero_wallet_balance',
    domain: ChittiDomain.hero,
    variants: {'hero'},
    description:
        'Read the Hero wallet balance and how much is due for settlement. '
        'Read-only.',
    keywords: ['wallet', 'balance', 'due', 'settlement', 'panam'],
  ),

  // ── SELLER ──────────────────────────────────────────────────────
  ChittiTool(
    name: 'seller_pending_orders',
    domain: ChittiDomain.seller,
    variants: {'seller'},
    description:
        'Read the orders waiting for this shop to accept or prepare. Read-only.',
    keywords: ['orders', 'pending', 'new order', 'waiting', 'incoming'],
  ),
  ChittiTool(
    name: 'seller_set_shop_open',
    domain: ChittiDomain.seller,
    variants: {'seller'},
    description:
        'Open or close the shop for new orders. Call when the seller says they '
        'are closing, taking a break, or reopening.',
    keywords: ['close', 'open', 'shut', 'break', 'closing', 'moodu', 'thora'],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'open': <String, dynamic>{
          'type': 'boolean',
          'description': 'true = accepting orders, false = closed.',
        },
      },
      'required': ['open'],
    },
  ),
  ChittiTool(
    name: 'seller_today_earnings',
    domain: ChittiDomain.seller,
    variants: {'seller'},
    description:
        'Read this shop earnings and order count for today. Read-only. Never '
        'invent a number.',
    keywords: ['earning', 'sales', 'today', 'revenue', 'income', 'vyabaram'],
  ),
  ChittiTool(
    name: 'seller_set_item_availability',
    domain: ChittiDomain.seller,
    variants: {'seller'},
    description:
        'Mark a menu item as available or sold out. Call when the seller says '
        'an item is finished, out of stock, or back on.',
    keywords: [
      'sold out',
      'stock',
      'finished',
      'available',
      'theenthiduchu',
      'item',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'item': <String, dynamic>{
          'type': 'string',
          'description': 'The menu item name, in the seller own words.',
        },
        'available': <String, dynamic>{
          'type': 'boolean',
          'description': 'true = available again, false = sold out.',
        },
      },
      'required': ['item', 'available'],
    },
  ),
  // ── HERO / SELLER / ADMIN parity ────────────────────────────────
  //
  // NEW (Aug 28 2026 — Nizam: "admin, seller, hero app la iruka
  // chittikum intha customer app mari power kudu").
  //
  // The customer build had 17 tools; admin had 3, all navigation or
  // plumbing. Chitti could open the approvals screen for an owner and
  // then had nothing to say about what was on it — which is worse than
  // useless, because its persona in those builds promises exact
  // figures. These close the gap with reads only: no tool here writes.
  ChittiTool(
    name: 'hero_pending_work',
    domain: ChittiDomain.hero,
    variants: {'hero'},
    description: 'Read how many jobs are still open on this Hero. Read-only. '
        'Never invent a number.',
    keywords: [
      'pending',
      'bakki',
      'left',
      'remaining',
      'open job',
      'unfinished',
      'still',
      'mudikala',
    ],
  ),
  ChittiTool(
    name: 'seller_shop_status',
    domain: ChittiDomain.seller,
    variants: {'seller'},
    description:
        'Read whether this shop is currently open or closed for orders. '
        'Read-only — does NOT change it.',
    keywords: [
      'shop open',
      'kadai',
      'is my shop',
      'open ah',
      'closed',
      'status',
      'shop status',
    ],
  ),
  ChittiTool(
    name: 'admin_pending_approvals',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description: 'Read how many heroes and sellers are waiting for approval. '
        'Read-only. Never invent a number.',
    keywords: [
      'approval',
      'approve',
      'pending',
      'waiting',
      'queue',
      'new hero',
      'new seller',
      'signup',
    ],
  ),
  ChittiTool(
    name: 'admin_today_activity',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        "Read today's order count across the platform and how many are "
        'still in progress. Read-only.',
    keywords: [
      'today',
      'orders today',
      'business',
      'how many order',
      'innaiku',
      'activity',
      'sales today',
    ],
  ),
  ChittiTool(
    name: 'admin_open_bugs',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description: 'Read how many bug reports are still unresolved, and how many '
        'are high severity. Read-only.',
    keywords: [
      'bug',
      'bugs',
      'issue',
      'crash',
      'report',
      'problem',
      'unresolved',
    ],
  ),
  ChittiTool(
    name: 'admin_open_enquiries',
    domain: ChittiDomain.admin,
    variants: {'admin', 'seller'},
    description:
        'Read the customer price enquiries still waiting for an answer '
        'from NJ Tech. Read-only.',
    keywords: [
      'enquiry',
      'enquiries',
      'inquiry',
      'lead',
      'price question',
      'customer asking',
      'rate kekuranga',
      'quote',
    ],
  ),
  ChittiTool(
    name: 'get_app_error_logs',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description: "Read today's (or a specific date's) app error logs and crash "
        'diagnostics from the on-device error monitor. Read-only.',
    keywords: [
      'error log',
      'app errors',
      'crash log',
      'today errors',
      'recent errors',
      'error vandhucha',
      'app crash',
      'exceptions',
      'check error log',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'date': <String, dynamic>{
          'type': 'string',
          'description':
              "Date in YYYY-MM-DD format. Omit to read today's errors.",
        },
      },
      'required': <String>[],
    },
  ),
  ChittiTool(
    name: 'create_dev_task_from_error',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        'Take an on-device error log and create a GitHub plan issue with its '
        'stack trace and screen context for Claude, Gemini, or Antigravity to '
        'propose a fix. Requires explicit human confirmation.',
    requiresConfirmation: true,
    keywords: [
      'fix error',
      'fix crash',
      'create fix pr',
      'error ah fix pannu',
      'fix this bug',
      'error pr',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'errorId': <String, dynamic>{
          'type': 'string',
          'description':
              'ID of the logged error entry. Omit to use the most recent error.',
        },
        'engine': <String, dynamic>{
          'type': 'string',
          'enum': ['claude', 'gemini', 'antigravity', 'codex'],
          'description':
              'Which AI coding engine should audit and propose the fix. Defaults to claude.',
        },
      },
      'required': <String>[],
    },
  ),
  ChittiTool(
    name: 'rearrange_admin_layout',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        'Rearrange or customize the layout and order of tiles on the Admin '
        'HomeScreen / Dashboard. Call when the admin asks to move specific '
        'features to the top, reorder cards, or reset to default layout.',
    requiresConfirmation: true,
    keywords: [
      'layout',
      'rearrange',
      'customize',
      'move to top',
      'mela kondu va',
      'order',
      'align',
      'reset layout',
      'change order',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'section_key': <String, dynamic>{
          'type': 'string',
          'description':
              'Section key to rearrange, e.g., "super_admin_home.services", '
                  '"super_admin_home.dev", "super_admin_home.approvals", or "all".',
        },
        'priority_tiles': <String, dynamic>{
          'type': 'array',
          'items': <String, dynamic>{'type': 'string'},
          'description':
              'Keywords or IDs of tiles to move to the front / top, e.g., '
                  '["approvals", "errors", "campaigns", "finance", "browser"].',
        },
        'action_type': <String, dynamic>{
          'type': 'string',
          'enum': ['move_to_top', 'reorder', 'reset'],
          'description': 'Action to perform: move_to_top, reorder, or reset.',
        },
      },
      'required': ['action_type'],
    },
  ),
  ChittiTool(
    name: 'save_shop_memory',
    domain: ChittiDomain.support,
    variants: {'customer', 'seller', 'admin', 'hero'},
    description:
        'Save an explicit shop or user preference the owner asked Chitti to remember. Never infer or save secrets, passwords, payment data, or raw transcripts.',
    keywords: [
      'remember',
      'save this',
      'keep in mind',
      'nyabagam vachuko',
      'gnabagam vachuko',
      'marakkathe',
      'ஞாபகம்',
      'நோட்',
      'நினைவு',
      'வச்சுக்கோ',
      'குறிப்பு',
      'note panniko',
      'maranthudathe',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'dimension': <String, dynamic>{
          'type': 'string',
          'enum': ['party', 'sales', 'stock', 'alias', 'habit', 'preference'],
        },
        'insight': <String, dynamic>{
          'type': 'string',
          'description': 'One short, explicit fact to remember.',
        },
      },
      'required': ['dimension', 'insight'],
    },
  ),
  ChittiTool(
    name: 'share_work_item',
    domain: ChittiDomain.support,
    variants: {'admin', 'seller', 'hero', 'customer'},
    requiresConfirmation: true,
    description:
        'Open the saved work share flow. The user reviews the work and '
        'chooses WhatsApp or another app; never send silently.',
    keywords: [
      'share work',
      'share file',
      'send this work',
      'whatsapp this file',
      'வேலை share',
      'ஃபைல் அனுப்பு',
      'whatsapp அனுப்பு',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'title': <String, dynamic>{'type': 'string'},
      },
      'required': ['title'],
    },
  ),
  ChittiTool(
    name: 'rename_work_item',
    domain: ChittiDomain.support,
    variants: {'admin', 'seller', 'hero', 'customer'},
    requiresConfirmation: true,
    description: 'Rename one saved work item without deleting its history.',
    keywords: [
      'rename work',
      'rename file',
      'வேலை பெயர் மாற்று',
      'ஃபைல் rename',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'current_title': <String, dynamic>{'type': 'string'},
        'new_title': <String, dynamic>{'type': 'string'},
      },
      'required': ['current_title', 'new_title'],
    },
  ),
  ChittiTool(
    name: 'archive_work_item',
    domain: ChittiDomain.support,
    variants: {'admin', 'seller', 'hero', 'customer'},
    requiresConfirmation: true,
    description:
        'Archive saved work without deleting it; it can be restored later.',
    keywords: ['archive work', 'hide work', 'வேலை archive', 'வேண்டாம் archive'],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'title': <String, dynamic>{'type': 'string'},
      },
      'required': ['title'],
    },
  ),
  ChittiTool(
    name: 'save_work_item',
    domain: ChittiDomain.support,
    variants: {'admin', 'seller', 'hero', 'customer'},
    description:
        'Save or update a recoverable local work item so it can be resumed '
        'after an app crash or phone restart. Never delete work items; '
        'archive them when they are no longer active.',
    keywords: [
      'save work',
      'remember this work',
      'resume later',
      'work file',
      'save this file',
      'வேலை சேமி',
      'பிறகு தொடரு',
      'ஃபைல் சேமி',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'title': <String, dynamic>{'type': 'string'},
        'summary': <String, dynamic>{'type': 'string'},
        'filePath': <String, dynamic>{'type': 'string'},
        'stage': <String, dynamic>{'type': 'string'},
        'resumeRoute': <String, dynamic>{
          'type': 'string',
          'description': 'Optional safe named route to reopen on Continue.',
        },
        'resumeArgs': <String, dynamic>{
          'type': 'object',
          'description': 'Small JSON-safe arguments for the resume route.',
        },
      },
      'required': ['title'],
    },
  ),
  ChittiTool(
    name: 'list_work_history',
    domain: ChittiDomain.support,
    variants: {'admin', 'seller', 'hero', 'customer'},
    description:
        'List recoverable local work items and identify the latest one to resume.',
    keywords: [
      'work history',
      'show saved work',
      'what was I doing',
      'continue my work',
      'வேலை history',
      'முந்தைய வேலை',
      'தொடரு',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{},
    },
  ),
  ChittiTool(
    name: 'system_perform_action',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        'Perform an autonomous system or phone action on the users device. '
        'Used for voice control assistant commands to click elements, type text, '
        'scroll, go back, go home, read screen, or launch an app.',
    keywords: [
      'click',
      'type',
      'scroll',
      'go back',
      'go home',
      'home screen',
      'launch app',
      'open whatsapp',
      'whatsapp reply',
      'read screen',
      'system control',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'actionType': <String, dynamic>{
          'type': 'string',
          'enum': [
            'click',
            'type',
            'scroll',
            'go_back',
            'go_home',
            'read_screen',
            'launch_app',
          ],
          'description': 'The type of automation action to execute.',
        },
        'targetText': <String, dynamic>{
          'type': 'string',
          'description':
              'The label, text, button name, or app name to target (for click, type, launch_app).',
        },
        'inputValue': <String, dynamic>{
          'type': 'string',
          'description':
              'The text value to type into the input field (for type).',
        },
        'scrollDirection': <String, dynamic>{
          'type': 'string',
          'enum': ['up', 'down'],
          'description': 'The direction to scroll (for scroll).',
        },
      },
      'required': ['actionType'],
    },
    requiresConfirmation: true,
  ),

  ChittiTool(
    name: 'search_order',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        'Search for a customer service request or taxi order by its ID or keyword in the Admin Panel.',
    keywords: [
      'search order',
      'find order',
      'order search',
      'order details',
      'find ride',
      'search ride',
      'request search',
      'request details',
      'order pathu',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'query': <String, dynamic>{
          'type': 'string',
          'description': 'The order ID or search keyword.',
        },
      },
      'required': ['query'],
    },
  ),
  ChittiTool(
    name: 'search_customer',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        'Search for a customer or user profile by name, phone number, or ID in the Admin Panel.',
    keywords: [
      'search customer',
      'find customer',
      'customer details',
      'search user',
      'find user',
      'user details',
      'customer profile',
      'user profile',
      'customer pathu',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'query': <String, dynamic>{
          'type': 'string',
          'description':
              'The customer name, phone number, or user ID to search for.',
        },
      },
      'required': ['query'],
    },
  ),

  ChittiTool(
    name: 'audit_ui_sections',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description: 'Read-only audit comparing what each admin UI screen shows '
        'against the full database, to surface DB leakage, unused '
        'nodes, or storage wastage. No arguments.',
    keywords: [
      'audit',
      'db audit',
      'leakage',
      'unused node',
      'database check',
      'audit database',
      'db check',
      'wastage',
    ],
  ),
  ChittiTool(
    name: 'generate_kyc_report',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description: 'Read-only: fetch a pending Hero or Seller registration, '
        'cross-verify their submitted details/photos with OCR & facial verification, '
        'and produce a concise KYC verification report with approve/reject recommendations.',
    keywords: [
      'kyc report',
      'verify hero',
      'check kyc',
      'check seller kyc',
      'verify documents',
      'kyc check',
      'aadhaar check',
      'pan check',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'type': <String, dynamic>{
          'type': 'string',
          'enum': ['hero', 'seller', 'sos'],
          'description':
              'Which registration type to check (hero, seller, or sos).',
        },
        'targetUid': <String, dynamic>{
          'type': 'string',
          'description': 'Optional specific uid to check. Omit to check the '
              'oldest pending submission of that type.',
        },
      },
      'required': ['type'],
    },
  ),
  ChittiTool(
    name: 'run_ux_audit',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description: 'Read-only: fetch a short summary of the Synthetic QA test '
        "bot's most recent findings from the ux_audit_reports collection.",
    keywords: [
      'ux audit',
      'qa audit',
      'test bot',
      'qa report',
      'test results',
      'synthetic qa',
      'bugs found by bot',
    ],
  ),
  ChittiTool(
    name: 'propose_write_action',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        'Execute or record a proposed approval or rejection for a Hero, Seller, or SOS KYC request. '
        'Requires explicit human confirmation before updating the database.',
    requiresConfirmation: true,
    keywords: [
      'approve hero',
      'reject hero',
      'approve seller',
      'reject seller',
      'approve kyc',
      'reject kyc',
      'approve',
      'reject',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'actionType': <String, dynamic>{
          'type': 'string',
          'description':
              "Action kind, e.g. 'approve_hero', 'reject_hero', 'approve_seller', 'reject_seller', 'approve_sos', 'reject_sos'.",
        },
        'targetUid': <String, dynamic>{
          'type': 'string',
          'description':
              'The UID of the hero, seller, or user to approve/reject.',
        },
        'targetType': <String, dynamic>{
          'type': 'string',
          'enum': ['hero', 'seller', 'sos'],
          'description': 'Target category: hero, seller, or sos.',
        },
        'targetLabel': <String, dynamic>{
          'type': 'string',
          'description': 'Human-readable name of the person/shop.',
        },
        'reason': <String, dynamic>{
          'type': 'string',
          'description': 'Optional reason for rejection or approval notes.',
        },
      },
      'required': ['actionType'],
    },
  ),
  ChittiTool(
    name: 'send_sms',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        'Send an official text message (SMS) to a customer, hero, or phone number. '
        'Requires explicit human confirmation before sending.',
    requiresConfirmation: true,
    keywords: [
      'sms',
      'send sms',
      'text message',
      'send message',
      'sms anupu',
      'message anupu',
      'send text',
      'text',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'phoneNumber': <String, dynamic>{
          'type': 'string',
          'description': 'The target phone number to send the SMS to.',
        },
        'message': <String, dynamic>{
          'type': 'string',
          'description': 'The text message content to send.',
        },
      },
      'required': ['phoneNumber', 'message'],
    },
  ),

  ChittiTool(
    name: 'read_recent_sms',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        'Read recent incoming SMS messages received on this device. Read-only.',
    keywords: [
      'read sms',
      'check sms',
      'recent sms',
      'incoming sms',
      'sms paaru',
      'messages',
      'new sms',
    ],
  ),
  ChittiTool(
    name: 'summarize_last_call',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        'Summarize the most recent customer phone call screened by Chitti and fetch the call recording link. Read-only.',
    keywords: [
      'last call',
      'kadasia vantha call',
      'call summary',
      'who called',
      'screened call',
      'call transcript',
      'call audio',
      'call recording',
      'caller enna sonnanga',
      'call enna sonnanga',
      'recent call',
      'கால் சம்மரி',
      'கடைசி கால்',
    ],
  ),

  // NEW (Aug 31 2026 — Nizam: "namma chitty AI valiyavum develop panna
  // structure build pannamudiyuma"). Bridges Chitti to the Claude Code
  // GitHub App already installed on this repo — see
  // chitti_dev_task_service.dart for the full why/how. Confirm-gated
  // like every other write: this creates a real, visible GitHub issue
  // that kicks off an automated coding run, so a hallucinated call is
  // not something to risk running unconfirmed.
  ChittiTool(
    name: 'create_dev_task',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description: 'Queue a development task for the active project. Antigravity '
        'returns a plan for admin approval; Claude/Gemini use a GitHub '
        'plan issue for Allin1. Code does not start until plan approval. '
        'Use when the admin asks to build/add/fix something in the app '
        'itself. Requires explicit human confirmation before creating.',
    requiresConfirmation: true,
    keywords: [
      'develop',
      'build feature',
      'add feature',
      'fix bug',
      'code panu',
      'feature venum',
      'github issue',
      'create task',
      'dev task',
      'claude panu',
      'gemini panu',
      'antigravity panu',
      'agy panu',
      'app la add pannu',
      'new feature',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'title': <String, dynamic>{
          'type': 'string',
          'description':
              'Short title summarizing the requested feature or fix.',
        },
        'description': <String, dynamic>{
          'type': 'string',
          'description':
              "Detailed description of what's needed, in the admin's own "
                  'words for the selected project.',
        },
        'projectId': <String, dynamic>{
          'type': 'string',
          'description': 'Optional project ID. Use the project named in the '
              'request: allin1, mbook, mbook_api, vendor_assistant, '
              'mobile_cctv, dadcare_cctv, subagent_system, kathai_studio.',
        },
        // NEW (Sep 17 2026 — Nizam: "admin app la enaku anti gravity and
        // claude 2um namma app kulla varanum"). Which coding engine's
        // GitHub Actions workflow should pick up an Allin1 issue.
        // Antigravity uses the laptop bridge and is the default.
        'engine': <String, dynamic>{
          'type': 'string',
          'enum': ['claude', 'gemini', 'antigravity', 'codex'],
          'description':
              'Which engine should prepare the plan. Antigravity is the '
                  'default for all local projects. Claude or Gemini '
                  'can be selected for the Allin1 GitHub issue path.',
        },
      },
      'required': ['title', 'description'],
    },
  ),

  // NEW (Sep 16 2026 — Nizam: "chitti admin oda intent purinjukutu boss
  // kita implementation plan sollitu... git la oru issue create pannum
  // claude ku, apo claude namma soldra plan kaga oru audit panni report
  // and plan chitti kitta solluvan, apo boss discuss pannitu execute
  // panna solluvom"). Phase 1 of a two-step flow: instead of
  // create_dev_task's "implement this now," this asks Claude Code to
  // come back with an audit + plan FIRST and explicitly not touch code
  // yet — see createPlanIssue's comment for the exact wording. Chitti
  // should only call this after it has already talked the request
  // through with the admin (clarified any doubts, summarized its own
  // understanding of the intent) — this tool is what turns that
  // *agreed* understanding into a GitHub issue, not a shortcut around
  // the conversation.
  ChittiTool(
    name: 'propose_dev_plan',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        'Open a GitHub issue asking Claude Code to audit the request and '
        'reply with an implementation plan ONLY — no code, no PR yet. Use '
        'this instead of create_dev_task when the admin wants to see a '
        'plan first before any building starts. Only call this after '
        'clarifying the request with the admin and stating back your '
        'understanding of it. Requires explicit human confirmation.',
    requiresConfirmation: true,
    keywords: [
      'plan pannu',
      'plan first',
      'implementation plan',
      'audit pannu claude',
      'claude ah plan kelu',
      'plan solu',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'title': <String, dynamic>{
          'type': 'string',
          'description':
              'Short title summarizing the requested feature or fix.',
        },
        'description': <String, dynamic>{
          'type': 'string',
          'description':
              "The agreed understanding of what is needed, in the admin's "
                  'own words plus any clarification Chitti gathered — this '
                  'becomes the GitHub issue body the coding engine audits.',
        },
        // Mirrors create_dev_task's 'engine' param (see that schema's
        // comment above) — without this, a plan request has no way to
        // reach Gemini/Antigravity and silently defaults to Claude even
        // when the admin explicitly names another engine.
        'engine': <String, dynamic>{
          'type': 'string',
          'enum': ['claude', 'gemini', 'antigravity', 'codex'],
          'description':
              'Which AI coding engine should audit this and propose a '
                  'plan. "claude" (default) — most reliable, unlimited via '
                  'Claude Pro. "gemini" or "antigravity" — only when the '
                  'admin explicitly names one.',
        },
      },
      'required': ['title', 'description'],
    },
  ),

  // NEW (Sep 16 2026): read-only half of propose_dev_plan — fetches
  // whatever Claude posted back on that issue so Chitti can read the
  // plan out to the admin instead of them opening GitHub themselves.
  ChittiTool(
    name: 'check_dev_plan',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        'Check whether Claude Code has replied with its audit/plan on the '
        'most recent (or a given) plan issue, and read it back. Read-only.',
    keywords: [
      'plan vandhucha',
      'claude plan sonnacha',
      'check the plan',
      'plan status',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'issueNumber': <String, dynamic>{
          'type': 'integer',
          'description':
              'GitHub issue number to check. Omit to use the most recent '
                  'plan issue Chitti created.',
        },
      },
      'required': <String>[],
    },
  ),

  // NEW (Sep 16 2026): phase 2 — after the admin has discussed the plan
  // Claude posted and tells Chitti to go ahead, this comments
  // "@claude proceed" on the same issue so Claude actually implements
  // it and opens a PR. Kept as its own confirm-gated tool (not a flag
  // on propose_dev_plan) so voice/text intent to "go build it now" is
  // an explicit, separate command from "just plan it."
  ChittiTool(
    name: 'approve_dev_plan',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        'Tell Claude Code to go ahead and implement the plan it already '
        'posted on a plan issue, opening a pull request. Use only after '
        'the admin has reviewed the plan and explicitly approved it. '
        'Requires explicit human confirmation.',
    requiresConfirmation: true,
    keywords: [
      'plan ah execute pannu',
      'proceed pannu',
      'go ahead build it',
      'implement the plan',
      'approve the plan',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'issueNumber': <String, dynamic>{
          'type': 'integer',
          'description':
              'GitHub issue number to approve. Omit to use the most recent '
                  'plan issue Chitti created.',
        },
        'note': <String, dynamic>{
          'type': 'string',
          'description':
              'Optional extra instruction from the admin to include, e.g. '
                  'a tweak to the plan before Claude builds it.',
        },
      },
      'required': <String>[],
    },
  ),

  // NEW (Sep 6 2026 — Nizam: "pr verify pandrathum app kullaye
  // pannalam"). The read-only counterpart to create_dev_task: that
  // tool opens the GitHub issue and tells the admin "I'll let you know
  // once a PR is ready" — this is how Chitti actually answers when
  // asked, instead of that promise depending on the admin remembering
  // to open the Dev Monitor screen themselves. No confirmation needed;
  // it never writes anything.
  ChittiTool(
    name: 'check_pr_status',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        'Check the status of a pull request Claude Code opened (or any '
        'recent PR) on this GitHub repo — open/merged, draft, mergeable '
        'state. Read-only. If no PR number is given, reports the most '
        'recently updated one.',
    keywords: [
      'pr status',
      'pr verify',
      'check pr',
      'pull request',
      'pr ready ah',
      'merge aachaa',
      'pr eppadi irukku',
      'claude code work mudinjacha',
      'develop pannathu ready ah',
      'code ready ah',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'prNumber': <String, dynamic>{
          'type': 'integer',
          'description': 'Specific PR number to check. Omit to get the most '
              'recently updated pull request instead.',
        },
      },
      'required': <String>[],
    },
  ),
  ChittiTool(
    name: 'switch_active_project',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        'Switch the active project or sub-workspace for Antigravity remote dev. '
        'Known projects: allin1, mbook, mbook_api, vendor_assistant, mobile_cctv, '
        'dadcare_cctv, subagent_system, kathai_studio.',
    keywords: [
      'switch project',
      'change project',
      'project mathu',
      'mbook project',
      'allin1 project',
      'cctv project',
      'vendor assistant',
      'ப்ராஜெக்ட் மாத்து',
      'ப்ராஜெக்ட்',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'projectId': <String, dynamic>{
          'type': 'string',
          'description':
              'Target project ID: allin1, mbook, mbook_api, vendor_assistant, mobile_cctv, dadcare_cctv, subagent_system, kathai_studio.',
        },
      },
      'required': ['projectId'],
    },
  ),
  ChittiTool(
    name: 'get_project_status',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        'Get the status, active branch, or recent tasks for the currently active project or a specified project.',
    keywords: [
      'project status',
      'project enna aachu',
      'project report',
      'mbook status',
      'allin1 status',
      'ப்ராஜெக்ட் ஸ்டேட்டஸ்',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'projectId': <String, dynamic>{
          'type': 'string',
          'description':
              'Optional project ID to check. Defaults to active project.',
        },
      },
      'required': <String>[],
    },
  ),
  // NEW (Sep 10 2026 — Nizam: "namma admin app la browser irukulla
  // athu chitti ku full access power irukka namma command ketutu
  // chitti atha open pannuvana? ... success agitha ilayanu namma app
  // la chittti paathute irukanum"). Drives the SAME embedded GitHub
  // WebView the Dev Monitor's own issue/PR tiles already open
  // (openGitHubIssueInAdminTab) rather than a second browser surface.
  // Read-only navigation, no confirmation needed — it cannot write
  // anything, only bring a page to the front. Unlike a plain
  // fire-and-forget open, GitHubEmbeddedScreen.open() now actually
  // waits for the page to settle (or fail) before returning, so
  // Chitti reports back what really happened instead of assuming the
  // tap worked.
  ChittiTool(
    name: 'open_admin_browser',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description: "Open a URL in the admin app's own embedded browser tab (the "
        'same one the Dev Monitor uses for GitHub) and confirm whether '
        'it actually loaded. Restricted to github.com and its asset '
        "domains — same as the embedded browser's own navigation rules. "
        'Read-only.',
    keywords: [
      'open github',
      'open browser',
      'open the pr',
      'open that issue',
      'kaatu github',
      'browser open pannu',
      'github ah open pannu',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'url': <String, dynamic>{
          'type': 'string',
          'description':
              'The github.com URL to open. Omit to open the PR list.',
        },
      },
      'required': <String>[],
    },
  ),
  // NEW (Sep 10 2026 — Nizam: "nammaa chitti browser um handle
  // pannanum and embedded la github irunthuchulla athayum handle
  // pannanum"). The GENERAL-purpose browser segment next to the
  // GitHub tab (AdminWebBrowserScreen) — any http(s) site, not just
  // github.com. Kept as a SEPARATE tool from open_admin_browser rather
  // than one tool with an "any site" flag, so the safety boundary
  // (GitHub-only vs. anywhere) stays an explicit choice of which tool
  // gets called, not a parameter a misheard word could flip. Same
  // wait-for-load-then-report contract as open_admin_browser.
  ChittiTool(
    name: 'browse_admin_url',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        "Open any http(s) URL in the admin app's general-purpose browser "
        'tab (next to the GitHub tab) and confirm whether it actually '
        'loaded. Not restricted to github.com — use open_admin_browser '
        'instead for GitHub links. Read-only.',
    keywords: [
      'browse to',
      'open website',
      'open this site',
      'go to this url',
      'website open pannu',
      'oru site open pannu',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'url': <String, dynamic>{
          'type': 'string',
          'description': 'The http(s) URL to open.',
        },
      },
      'required': ['url'],
    },
  ),
  ChittiTool(
    name: 'google_search',
    domain: ChittiDomain.support,
    variants: {'customer', 'hero', 'seller', 'admin'},
    description:
        'Perform a live Google AI Web Search to get up-to-date real-world facts, news, prices, weather, technical info, or general knowledge. Read-only.',
    keywords: [
      'google search',
      'search google',
      'net la thedu',
      'google la paaru',
      'weather',
      'petrol price',
      'gold rate',
      'market price',
      'news',
      'live search',
      'கூகுள்',
      'தேடு',
      'கூகுள்ல பாரு',
      'லைவ் சர்ச்',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'query': <String, dynamic>{
          'type': 'string',
          'description': 'The search query or question to search on Google.',
        },
      },
      'required': ['query'],
    },
  ),

  // NEW (Aug 31 2026 — the generic screen loop; CTO-approved 8-step
  // cap, Groq primary). This is the tool that replaces "add a function
  // call for every feature": it reads whatever is on screen and works
  // toward a goal on pages nobody described to Chitti in advance.
  //
  // requiresConfirmation is deliberately FALSE, and that is not an
  // oversight. Per Nizam's explicit choice of "act freely, confirm
  // only risky taps", the gate lives per-STEP inside the loop
  // (ChittiScreenAgent), not on starting it — gating both would mean
  // approving twice for the same job, which is the friction this whole
  // change exists to remove. Opening an app or scrolling needs no
  // ceremony; the pay/delete/approve button inside it still stops.
  ChittiTool(
    name: 'control_screen',
    domain: ChittiDomain.admin,
    variants: {'admin'},
    description:
        'Work toward a goal on the phone by reading the current screen and '
        'acting on it step by step — for anything that is NOT already a '
        'dedicated tool. Use for opening other apps, finding a setting, or '
        'navigating a page Chitti has no specific tool for.',
    keywords: [
      'open gallery',
      'open settings',
      'open app',
      'go to',
      'find setting',
      'phone la',
      'screen la',
      'navigate',
      'take me to',
      'thora',
    ],
    parameters: <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'goal': <String, dynamic>{
          'type': 'string',
          'description':
              "What the admin wants done, in their own words — e.g. 'open "
                  "the gallery and show recent photos'.",
        },
      },
      'required': ['goal'],
    },
  ),

  // ── SCREEN GUIDANCE (Aug 28 2026) ───────────────────────────────
  //
  // Nizam: "all screen voice guidance tamil" — answered as ON DEMAND
  // ("kettaa mattum pesanum"). Available in every build, not just
  // admin: a hero or seller who does not know what a screen does has
  // exactly the same problem, and the registry already covers them.
  //
  // Answered locally, never by the model — see chitti_screen_guide.dart
  // on why a screen explanation must work with no key and no signal.
  ChittiTool(
    name: 'explain_this_screen',
    domain: ChittiDomain.support,
    variants: {'customer', 'hero', 'seller', 'admin'},
    description: 'Explain what the screen the user is currently looking at is '
        'for, and what they can do on it. Use when they ask what this '
        'page is, what to do here, or how something works.',
    keywords: [
      'what is this',
      'what can i do',
      'how does this work',
      'explain',
      'guide me',
      'help me here',
      'this screen',
      'this page',
      'enna pannalam',
      'idhu enna',
      'eppadi',
      'sollu',
      'இது என்ன',
      'என்ன பண்ணலாம்',
      'எப்படி',
    ],
  ),
];

/// The groups a variant always falls back to when the router cannot
/// tell what the user meant. Deliberately small — this is the bundle
/// that gets sent on vague input, so it must stay cheap.
const Map<String, List<ChittiDomain>> _coreDomains =
    <String, List<ChittiDomain>>{
  'customer': [
    ChittiDomain.navigation,
    ChittiDomain.transport,
    ChittiDomain.ordering,
  ],
  'hero': [ChittiDomain.hero, ChittiDomain.navigation],
  'seller': [ChittiDomain.seller, ChittiDomain.navigation, ChittiDomain.admin],
  'admin': [ChittiDomain.admin, ChittiDomain.navigation, ChittiDomain.support],
};

/// Registry queries + the local domain router.
class ChittiToolRegistry {
  ChittiToolRegistry._();

  /// Tools that exist at all. Used by the executors to reject a
  /// hallucinated tool name before it reaches a switch.
  static bool isKnownAction(String? name) =>
      name != null && kChittiTools.any((t) => t.name == name);

  /// Whether [variant] may run [name]. This is the HARD gate the old
  /// code only had for create_service_request — now every tool gets
  /// it, in code, not only in the prompt. A prompt is a suggestion to
  /// a model; this is not.
  static bool isAllowedFor(String? name, [String? variant]) {
    final tool = byName(name);
    if (tool == null) return false;
    return tool.variants.contains(variant ?? currentAppVariant);
  }

  /// Per Nizam decision (Aug 27 2026): confirm ONLY for money and
  /// cancellation. Navigation, reads, status toggles and bug reports
  /// all execute immediately — that is the existing Autonomous
  /// Interaction Rule, preserved.
  static bool requiresConfirmation(String? name) =>
      byName(name)?.requiresConfirmation ?? false;

  static ChittiTool? byName(String? name) {
    if (name == null) return null;
    for (final t in kChittiTools) {
      if (t.name == name) return t;
    }
    return null;
  }

  /// Which tool groups this message is about.
  ///
  /// Pure local keyword scoring — no API call, so it costs nothing and
  /// adds no latency. Returns at most 3 domains, and never fewer than
  /// the variant core bundle, so a miss degrades to "slightly more
  /// tokens" rather than "the tool was not offered at all". Getting
  /// that failure direction right matters more than precision here:
  /// an unmatched tool is invisible to the model, and an invisible
  /// tool is exactly the bug this whole change fixes.
  static Set<ChittiDomain> routeDomains(String message, {String? variant}) {
    final v = variant ?? currentAppVariant;
    final text = message.toLowerCase();
    final core = _coreDomains[v] ?? _coreDomains['customer']!;
    if (text.trim().isEmpty) return core.toSet();

    final scores = <ChittiDomain, int>{};
    void bump(ChittiDomain d, int by) => scores[d] = (scores[d] ?? 0) + by;

    for (final tool in kChittiTools) {
      if (!tool.variants.contains(v)) continue;
      for (final kw in tool.keywords) {
        if (text.contains(kw)) bump(tool.domain, kw.length > 4 ? 2 : 1);
      }
    }
    // Section names are strong navigation signals, and they are the
    // half the old 12-entry enum was missing entirely.
    for (final section in chittiSectionsFor(v)) {
      for (final alias in section.aliases) {
        if (text.contains(alias)) bump(ChittiDomain.navigation, 2);
      }
    }
    // "not working" style complaints must always be able to reach
    // report_app_bug, whatever else the sentence mentions.
    if (scores.containsKey(ChittiDomain.support)) {
      bump(ChittiDomain.support, 1);
    }

    if (scores.isEmpty) return core.toSet();

    final ranked = scores.keys.toList()
      ..sort((a, b) => scores[b]!.compareTo(scores[a]!));
    final picked = ranked.take(3).toSet();
    // Navigation is cheap relative to how often it is the real intent
    // ("show me X"), so it rides along whenever there is room.
    if (picked.length < 3) picked.add(ChittiDomain.navigation);
    return picked;
  }

  /// The `tools` array to send, already filtered by variant and by the
  /// routed domains, with the section enum injected.
  ///
  /// [extraDomains] lets a caller force a group in regardless of the
  /// router — used for the vision domain when an image is attached,
  /// where the trigger is the attachment, not the words.
  static List<Map<String, dynamic>> toolSchemasFor({
    required String message,
    String? variant,
    Set<ChittiDomain> extraDomains = const <ChittiDomain>{},
    bool hasAttachedImage = false,
  }) {
    final v = variant ?? currentAppVariant;
    final domains = <ChittiDomain>{
      ...routeDomains(message, variant: v),
      ...extraDomains,
      // An attached image is itself the intent signal.
      if (hasAttachedImage) ChittiDomain.support,
    };

    final sections = chittiSectionsFor(v);
    final out = <Map<String, dynamic>>[];
    for (final tool in kChittiTools) {
      if (!tool.variants.contains(v)) continue;
      if (!domains.contains(tool.domain)) continue;
      // Nothing to navigate to in this variant — drop the tool rather
      // than send an empty enum, which models handle badly.
      if (tool.needsSectionEnum && sections.isEmpty) continue;
      // Never offer the vision handoff with no image; the model
      // calling it would be a guaranteed dead end.
      if (tool.name == 'analyze_screen_with_vision' && !hasAttachedImage) {
        continue;
      }

      out.add(<String, dynamic>{
        'type': 'function',
        'function': <String, dynamic>{
          'name': tool.name,
          'description': tool.description,
          'parameters': tool.needsSectionEnum
              ? _sectionParameters(sections)
              : tool.parameters,
        },
      });
    }
    return out;
  }

  /// Tool schemas formatted for Anthropic Messages API (Claude).
  ///
  /// Maps each tool's definition into Anthropic's expected shape:
  /// `{"name": "...", "description": "...", "input_schema": {...}}`.
  static List<Map<String, dynamic>> anthropicToolSchemasFor({
    required String message,
    String? variant,
    bool hasAttachedImage = false,
    Iterable<ChittiDomain> extraDomains = const <ChittiDomain>[],
  }) {
    final v = variant ?? currentAppVariant;
    final domains = <ChittiDomain>{
      ...routeDomains(message, variant: v),
      ...extraDomains,
      if (hasAttachedImage) ChittiDomain.support,
    };

    final sections = chittiSectionsFor(v);
    final out = <Map<String, dynamic>>[];
    for (final tool in kChittiTools) {
      if (!tool.variants.contains(v)) continue;
      if (!domains.contains(tool.domain)) continue;
      if (tool.needsSectionEnum && sections.isEmpty) continue;
      if (tool.name == 'analyze_screen_with_vision' && !hasAttachedImage) {
        continue;
      }

      out.add(<String, dynamic>{
        'name': tool.name,
        'description': tool.description,
        'input_schema': tool.needsSectionEnum
            ? _sectionParameters(sections)
            : tool.parameters,
      });
    }
    return out;
  }

  static Map<String, dynamic> _sectionParameters(List<ChittiSection> sections) {
    // The per-section descriptions are folded into ONE description
    // string rather than emitted as a JSON-schema `oneOf` — the enum
    // plus a compact legend costs roughly a third of the tokens and,
    // in practice, picks correctly at least as often.
    final legend = sections.map((s) => '${s.key}=${s.description}').join(' ');
    return <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'section': <String, dynamic>{
          'type': 'string',
          'enum': sections.map((s) => s.key).toList(growable: false),
          'description': 'Which app section to open. $legend',
        },
      },
      'required': ['section'],
    };
  }
}
