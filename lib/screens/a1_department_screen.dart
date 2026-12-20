import 'package:flutter/material.dart';

/// Customer-facing A1 Department demo.
///
/// This intentionally mirrors the familiar online supermarket flow without
/// wiring inventory or seller data yet: location, search, categories, offers,
/// product cards and a cart affordance are all ready for that later backend.
class A1DepartmentScreen extends StatefulWidget {
  const A1DepartmentScreen({super.key});

  @override
  State<A1DepartmentScreen> createState() => _A1DepartmentScreenState();
}

class _A1DepartmentScreenState extends State<A1DepartmentScreen> {
  Color get _accent => Theme.of(context).colorScheme.secondary;
  Color get _accentDark => Theme.of(context).colorScheme.primary;
  Color get _text => Theme.of(context).colorScheme.onSurface;
  Color get _surface => Theme.of(context).colorScheme.surface;

  final _products = const [
    (
      'Daily Staples',
      'Rice, dhal, oil and flour',
      Icons.rice_bowl_rounded,
      'https://images.unsplash.com/photo-1586201375761-83865001e31c?w=800&q=80'
    ),
    (
      'Snacks & Drinks',
      'Biscuits, juices and favourites',
      Icons.local_drink_rounded,
      'https://images.unsplash.com/photo-1621939514649-280e2aa63a0e?w=800&q=80'
    ),
    (
      'Home Essentials',
      'Cleaning and kitchen needs',
      Icons.home_rounded,
      'https://images.unsplash.com/photo-1583947215259-38e31be8751f?w=800&q=80'
    ),
    (
      'Personal Care',
      'Everyday care for your family',
      Icons.spa_rounded,
      'https://images.unsplash.com/photo-1556228578-8c89e6adf883?w=800&q=80'
    ),
    (
      'Fresh Picks',
      'Fruits and vegetables',
      Icons.eco_rounded,
      'https://images.unsplash.com/photo-1610832958506-aa56368176cf?w=800&q=80'
    ),
    (
      'Baby & Kids',
      'Thoughtful family essentials',
      Icons.child_friendly_rounded,
      'https://images.unsplash.com/photo-1516627145497-ae6968895b74?w=800&q=80'
    ),
  ];

  int _cartCount = 0;

  void _addToCart(String product) {
    setState(() => _cartCount++);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$product added to your A1 cart'),
        backgroundColor: _accentDark,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 720 ? 3 : 2;
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: _accent,
        foregroundColor: theme.colorScheme.onSecondary,
        title: const Text('A1 Department',
            style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(
              child: Badge(
                isLabelVisible: _cartCount > 0,
                label: Text('$_cartCount'),
                child: const Icon(Icons.shopping_cart_rounded),
              ),
            ),
          ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _buildHeader()),
          SliverToBoxAdapter(child: _buildCategories()),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Expanded(
                    child: Text('Best Offers',
                        style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            color: _text)),
                  ),
                  Text('Coming soon',
                      style: TextStyle(
                          color: _accentDark, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = _products[index];
                  return _ProductCard(
                    title: item.$1,
                    subtitle: item.$2,
                    icon: item.$3,
                    imageUrl: item.$4,
                    onAdd: () => _addToCart(item.$1),
                  );
                },
                childCount: _products.length,
              ),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: width >= 720 ? 1.35 : 0.92,
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 28)),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [_accent, _accentDark]),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
              color: _accent.withValues(alpha: 0.24),
              blurRadius: 18,
              offset: const Offset(0, 8))
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Smart shopping for Erode',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          const Text('Everyday essentials, great value and simple ordering.',
              style: TextStyle(color: Colors.white70)),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(14)),
            child: TextField(
              decoration: InputDecoration(
                  icon: Icon(Icons.search_rounded, color: _accent),
                  hintText: 'Search products',
                  border: InputBorder.none),
            ),
          ),
          const SizedBox(height: 12),
          const Row(children: [
            Icon(Icons.location_on_rounded, color: Colors.white, size: 18),
            SizedBox(width: 6),
            Text('Delivering in Erode • Select location',
                style:
                    TextStyle(color: Colors.white, fontWeight: FontWeight.w700))
          ]),
        ],
      ),
    );
  }

  Widget _buildCategories() {
    const categories = [
      ('Groceries', Icons.local_grocery_store_rounded),
      ('Fresh Picks', Icons.eco_rounded),
      ('Home Needs', Icons.home_work_rounded),
      ('Personal Care', Icons.spa_rounded),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
            padding: EdgeInsets.fromLTRB(16, 22, 16, 12),
            child: Text('Shop by category',
                style: TextStyle(
                    fontSize: 20, fontWeight: FontWeight.w900, color: _text))),
        SizedBox(
          height: 102,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: categories.length,
            separatorBuilder: (_, _index) => const SizedBox(width: 12),
            itemBuilder: (context, index) => Container(
              width: 112,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                  color: _surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: _accent.withValues(alpha: 0.18)),
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x10000000),
                        blurRadius: 8,
                        offset: Offset(0, 3))
                  ]),
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(categories[index].$2, color: _accent, size: 30),
                    const SizedBox(height: 7),
                    Text(categories[index].$1,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: _text,
                            fontSize: 12,
                            fontWeight: FontWeight.w800))
                  ]),
            ),
          ),
        ),
      ],
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard(
      {required this.title,
      required this.subtitle,
      required this.icon,
      required this.imageUrl,
      required this.onAdd});

  final String title;
  final String subtitle;
  final IconData icon;
  final String imageUrl;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.colorScheme.onSurface;
    final muted = theme.textTheme.bodyMedium?.color ??
        text.withValues(alpha: 0.7);
    final accent = theme.colorScheme.secondary;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: accent.withValues(alpha: 0.3)),
          boxShadow: const [
            BoxShadow(
                color: Color(0x10000000), blurRadius: 10, offset: Offset(0, 4))
          ]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.network(
              imageUrl,
              width: double.infinity,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) => Center(
                child: Icon(icon, size: 54, color: accent),
              ),
            ),
          ),
        ),
        Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: text, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        Text(subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: muted, fontSize: 11)),
        const SizedBox(height: 10),
        SizedBox(
            width: double.infinity,
            child: OutlinedButton(
                onPressed: onAdd,
                style: OutlinedButton.styleFrom(
                    foregroundColor: accent,
                    side: BorderSide(color: accent)),
                child: const Text('ADD'))),
      ]),
    );
  }
}
