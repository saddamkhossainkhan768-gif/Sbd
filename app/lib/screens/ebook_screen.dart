import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../language_service.dart';

/// ই-বুক বিভাগ (v1.29.0): ফ্রি বই অ্যাপের ভেতরে পড়া/PDF ডাউনলোড,
/// আর LekhaPora ওয়েবসাইটের প্রকাশিত (approved) বইয়ের তালিকা।
/// বইয়ে চাপ দিলে LekhaPora চেকআউট পেজ ব্রাউজারে খোলে।
class EbookScreen extends StatefulWidget {
  const EbookScreen({super.key});

  @override
  State<EbookScreen> createState() => _EbookScreenState();
}

class _LekhaPoraBook {
  const _LekhaPoraBook({
    required this.id,
    required this.title,
    required this.authorName,
    required this.category,
    required this.description,
    required this.priceTaka,
    required this.coverUrl,
  });

  final String id;
  final String title;
  final String authorName;
  final String category;
  final String description;
  final int priceTaka;
  final String? coverUrl;
}

Future<List<_LekhaPoraBook>> _loadLekhaPoraBooks({int? limit}) async {
  final client = Supabase.instance.client;
  var query = client
      .from('lekhapora_books')
      .select(
        'id,author_id,author_name,title,category,description,price_taka,cover_path',
      )
      .eq('status', 'approved')
      .order('created_at', ascending: false);
  final rows = limit == null ? await query : await query.limit(limit);
  final authorIds = <String>{
    for (final row in rows)
      if ((row['author_id'] as String?)?.isNotEmpty ?? false)
        row['author_id'] as String,
  }.toList();
  final profileNames = <String, String>{};
  if (authorIds.isNotEmpty) {
    try {
      final profiles = await client
          .from('lekhapora_profiles')
          .select('id,name')
          .inFilter('id', authorIds);
      for (final profile in profiles) {
        final name = (profile['name'] as String? ?? '').trim();
        if (name.isNotEmpty) profileNames[profile['id'] as String] = name;
      }
    } catch (_) {}
  }
  String? coverUrl(String? coverPath) {
    if (coverPath == null || coverPath.trim().isEmpty) return null;
    return client.storage
        .from('lekhapora-covers')
        .getPublicUrl(coverPath.trim());
  }

  return [
    for (final row in rows)
      _LekhaPoraBook(
        id: row['id'] as String,
        title: (row['title'] as String? ?? '').trim(),
        authorName:
            profileNames[row['author_id']] ??
            (row['author_name'] as String? ?? '').trim(),
        category: (row['category'] as String? ?? '').trim(),
        description: (row['description'] as String? ?? '').trim(),
        priceTaka: (row['price_taka'] as num? ?? 0).toInt(),
        coverUrl: coverUrl(row['cover_path'] as String?),
      ),
  ];
}

/// হোম/চ্যাট পর্দার ওপরে: শুধু ই-বুক ও সব বই বোতাম (v1.29.0)।
/// LekhaPora বইয়ের কার্ড হোম থেকে সরানো হয়েছে; বই দেখা যাবে ই-বুক পর্দায়।
class LekhaPoraHomeSection extends StatefulWidget {
  const LekhaPoraHomeSection({super.key});

  @override
  State<LekhaPoraHomeSection> createState() => LekhaPoraHomeSectionState();
}

class LekhaPoraHomeSectionState extends State<LekhaPoraHomeSection> {
  void refresh() {}

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              icon: const Icon(Icons.menu_book_outlined),
              label: Text(L.s('ই-বুক / E-Book')),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const EbookScreen()),
              ),
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton(
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const EbookScreen())),
            child: Text(L.s('সব বই')),
          ),
        ],
      ),
    );
  }
}

class _EbookScreenState extends State<EbookScreen> {
  static const _site = 'https://saddamkhossainkhan768-gif.github.io/Lekhapora';
  late Future<List<_LekhaPoraBook>> _books;

  @override
  void initState() {
    super.initState();
    _books = _loadLekhaPoraBooks();
  }

  Future<void> _openSite(String path) async {
    final uri = Uri.parse('$_site/$path');
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(L.s('ওয়েবসাইট খোলা যায়নি, আবার চেষ্টা করুন।')),
        ),
      );
    }
  }

  void _refresh() => setState(() => _books = _loadLekhaPoraBooks());

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(L.s('ই-বুক / E-Book')),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: L.s('নতুন করে দেখুন'),
            onPressed: _refresh,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => _refresh(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _freeBookCard(context, theme),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'LekhaPora লেখাপড়া',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        L.s('প্রকাশিত বই — কিনতে বইয়ে চাপ দিন।'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text(L.s('ওয়েবসাইট')),
                  onPressed: () => _openSite('books.html'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<_LekhaPoraBook>>(
              future: _books,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError) {
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Text(
                            L.s(
                              'বইয়ের তালিকা আনা যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন।',
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _refresh,
                            child: Text(L.s('আবার চেষ্টা করুন')),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                final books = snapshot.data ?? const <_LekhaPoraBook>[];
                if (books.isEmpty) {
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        L.s('এখনো প্রকাশিত বই নেই।'),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final book in books) ...[
                      _bookCard(context, theme, book),
                      const SizedBox(height: 12),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _bookCard(BuildContext context, ThemeData theme, _LekhaPoraBook book) {
    final price = book.priceTaka > 0
        ? '${book.priceTaka} ${L.s('টাকা')}'
        : L.s('ফ্রি');
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openSite('checkout.html?book=${book.id}'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 72,
                  height: 96,
                  child: book.coverUrl == null
                      ? ColoredBox(
                          color: theme.colorScheme.primaryContainer,
                          child: Icon(
                            Icons.menu_book_outlined,
                            size: 34,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        )
                      : Image.network(
                          book.coverUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => ColoredBox(
                            color: theme.colorScheme.primaryContainer,
                            child: Icon(
                              Icons.menu_book_outlined,
                              size: 34,
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      book.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (book.authorName.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text('${L.s('লেখক')}: ${book.authorName}'),
                    ],
                    if (book.description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        book.description,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (book.category.isNotEmpty) ...[
                          Chip(
                            label: Text(book.category),
                            visualDensity: VisualDensity.compact,
                          ),
                          const SizedBox(width: 8),
                        ],
                        Text(
                          price,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const Spacer(),
                        FilledButton(
                          onPressed: () =>
                              _openSite('checkout.html?book=${book.id}'),
                          child: Text(
                            book.priceTaka > 0 ? L.s('কিনুন') : L.s('ফ্রি নিন'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _freeBookCard(BuildContext context, ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: theme.colorScheme.primaryContainer,
                  child: Icon(
                    Icons.menu_book_outlined,
                    size: 28,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ছোট দোকান ও অনলাইন ব্যবসা গাইড',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${L.s('লেখক')}: সাদ্দাম হোসেন (Saddam Hossain)',
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        L.s(
                          'ছোট দোকান ও অনলাইন ব্যবসা শেখার সহজ বাংলা গাইড — পণ্য বাছাই, দাম, ফেসবুক ও Zatiq-এ বিক্রি, ক্যাশ অন ডেলিভারি আর হিসাব রাখা।',
                        ),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.auto_stories_outlined),
                    label: Text(L.s('বইটি পড়ুন')),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const EbookReaderScreen(),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.download_outlined),
                    label: Text(L.s('PDF ডাউনলোড')),
                    onPressed: () => downloadEbookPdf(context),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// PDF সম্পদ থেকে ফোনের Downloads ফোল্ডারে সেভ করা।
Future<void> downloadEbookPdf(BuildContext context) async {
  try {
    final data = await rootBundle.load('assets/ebook/byabsha-guide-ebook.pdf');
    final bytes = data.buffer.asUint8List();
    final saved = await const MethodChannel('sbd/share').invokeMethod<String>(
      'savePdfToDownloads',
      {'bytes': bytes, 'fileName': 'byabsha-guide-ebook.pdf'},
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved == null || saved.isEmpty
              ? L.s('PDF ডাউনলোড হয়েছে — Downloads ফোল্ডারে দেখুন।')
              : '${L.s('PDF ডাউনলোড হয়েছে')}: $saved',
        ),
      ),
    );
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(L.s('PDF ডাউনলোড হয়নি, আবার চেষ্টা করুন।'))),
    );
  }
}

/// অ্যাপের ভেতরে বই পড়ার পর্দা — মার্কডাউন সম্পদ সহজভাবে সাজিয়ে দেখায়।
class EbookReaderScreen extends StatefulWidget {
  const EbookReaderScreen({super.key});

  @override
  State<EbookReaderScreen> createState() => _EbookReaderScreenState();
}

class _EbookReaderScreenState extends State<EbookReaderScreen> {
  double _fontSize = 17;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ছোট দোকান ও অনলাইন ব্যবসা গাইড'),
        actions: [
          IconButton(
            icon: const Icon(Icons.text_decrease),
            tooltip: L.s('লেখা ছোট করুন'),
            onPressed: () =>
                setState(() => _fontSize = (_fontSize - 1).clamp(14, 24)),
          ),
          IconButton(
            icon: const Icon(Icons.text_increase),
            tooltip: L.s('লেখা বড় করুন'),
            onPressed: () =>
                setState(() => _fontSize = (_fontSize + 1).clamp(14, 24)),
          ),
          IconButton(
            icon: const Icon(Icons.download_outlined),
            tooltip: L.s('PDF ডাউনলোড'),
            onPressed: () => downloadEbookPdf(context),
          ),
        ],
      ),
      body: FutureBuilder<String>(
        future: rootBundle.loadString('assets/ebook/byabsha-guide-ebook.md'),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || snapshot.data == null) {
            return Center(child: Text(L.s('বইটি খোলা যায়নি।')));
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
            children: _renderMarkdown(context, snapshot.data!),
          );
        },
      ),
    );
  }

  String _clean(String line) =>
      line.replaceAll('**', '').replaceAll('*', '').trim();

  List<Widget> _renderMarkdown(BuildContext context, String markdown) {
    final theme = Theme.of(context);
    final widgets = <Widget>[];
    for (final raw in markdown.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) {
        widgets.add(const SizedBox(height: 8));
      } else if (line == '---') {
        widgets.add(const Divider(height: 28));
      } else if (line.startsWith('### ')) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 4),
            child: Text(
              _clean(line.substring(4)),
              style: theme.textTheme.titleMedium?.copyWith(
                fontSize: _fontSize + 2,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        );
      } else if (line.startsWith('## ')) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 20, bottom: 6),
            child: Text(
              _clean(line.substring(3)),
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: _fontSize + 5,
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        );
      } else if (line.startsWith('# ')) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 8),
            child: Text(
              _clean(line.substring(2)),
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontSize: _fontSize + 9,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        );
      } else if (line.startsWith('- ')) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(left: 8, top: 2, bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('•  ', style: TextStyle(fontSize: _fontSize, height: 1.5)),
                Expanded(
                  child: Text(
                    _clean(line.substring(2)),
                    style: TextStyle(fontSize: _fontSize, height: 1.5),
                  ),
                ),
              ],
            ),
          ),
        );
      } else {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 2),
            child: Text(
              _clean(line),
              style: TextStyle(fontSize: _fontSize, height: 1.55),
            ),
          ),
        );
      }
    }
    return widgets;
  }
}
