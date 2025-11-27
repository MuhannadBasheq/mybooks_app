// lib/presentation/screens/home_screen.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_staggered_animations/flutter_staggered_animations.dart';
import 'package:mybooks/presentation/providers/theme_provider.dart';
import 'package:mybooks/presentation/screens/pdf_viewer_screen.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// =====================
/// Animation helpers (Top-level)
/// =====================
Widget animatedListItem({
  required int index,
  required Widget child,
  double offset = 50.0,
  Duration duration = const Duration(milliseconds: 375),
}) {
  return AnimationConfiguration.staggeredList(
    position: index,
    duration: duration,
    child: SlideAnimation(
      verticalOffset: offset,
      child: FadeInAnimation(child: child),
    ),
  );
}

Widget animatedGridItem({
  required int index,
  required int columnCount,
  required Widget child,
  Duration duration = const Duration(milliseconds: 375),
}) {
  return AnimationConfiguration.staggeredGrid(
    position: index,
    duration: duration,
    columnCount: columnCount,
    child: ScaleAnimation(
      child: FadeInAnimation(child: child),
    ),
  );
}

/// نموذج كتاب
class Book {
  final String path;
  final String name;
  double progress;

  Book({required this.path, required this.name, this.progress = 0.0});

  Map<String, dynamic> toJson() => {'path': path, 'name': name, 'progress': progress};

  factory Book.fromJson(Map<String, dynamic> m) => Book(
    path: m['path'] as String,
    name: m['name'] as String,
    progress: (m['progress'] as num).toDouble(),
  );
}

enum HomeTab { library, playlists, favorites }
enum SortMode { recent, nameAZ, nameZA, progressAsc, progressDesc }

class HomeScreen extends StatefulWidget {
  const HomeScreen({Key? key}) : super(key: key);
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // ======== State ========
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _playlistsScroll = ScrollController();
  List<Book> _allBooks = [];
  List<Book> _displayedBooks = [];
  bool _isGridView = false;
  bool _loading = true;

  Set<String> _favorites = {};
  Map<String, List<String>> _playlists = {}; // اسم القائمة -> مسارات
  List<String> _playlistOrder = [];

  HomeTab _selectedTab = HomeTab.library;

  // تحديد جماعي
  bool _selectionMode = false;
  final Set<String> _selectedBookPaths = {};
  final Set<String> _selectedPlaylistNames = {};

  // فرز
  SortMode _sortMode = SortMode.recent;

  static const platform = MethodChannel('app.channel.shared.data');

  // مفاتيح التخزين
  static const String _kRecentFiles = 'recent_files';
  static const String _kFavorites = 'favorites';
  static const String _kPlaylists = 'playlists';
  static const String _kPlaylistOrder = 'playlist_order';
  static const String _kGridPref = 'pref_is_grid';
  static const String _kSortPref = 'pref_sort_mode';

  @override
  void initState() {
    super.initState();
    _initAll();
    _searchController.addListener(_filterBooks);
  }

  @override
  void dispose() {
    _playlistsScroll.dispose();
    _searchController.removeListener(_filterBooks);
    _searchController.dispose();
    super.dispose();
  }

  String _norm(String p) => p.replaceAll('\\', '/').toLowerCase();
  String _extractFileName(String path) => path.split(Platform.pathSeparator).last;

  Future<void> _initAll() async {
    await _loadFromStorage();
    await _loadInitialIntentFile(); // بعد التحميل عشان الواجهة جاهزة
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadInitialIntentFile() async {
    try {
      final String? filePath = await platform.invokeMethod('getInitialFile');
      if (filePath != null && filePath.isNotEmpty) {
        await _addFileNoConfirm(filePath); // بدون حوار
      }
    } on PlatformException catch (_) {
    } catch (_) {}
  }

  // ======== Storage ========
  Future<void> _loadFromStorage() async {
    final prefs = await SharedPreferences.getInstance();

    // مكتبة
    final recent = prefs.getStringList(_kRecentFiles) ?? [];
    final loaded = <Book>[];
    for (final p in recent) {
      if (p.isEmpty) continue;
      if (!File(p).existsSync()) continue;
      final currPage = prefs.getInt(p) ?? 1;
      final total = prefs.getInt('${p}_totalPages') ?? 0;
      double prog = 0.0;
      if (total > 0) prog = (currPage / total).clamp(0.0, 1.0);
      loaded.add(Book(path: p, name: _extractFileName(p), progress: prog));
    }
    _allBooks = loaded;

    // مفضلات
    _favorites = (prefs.getStringList(_kFavorites) ?? []).toSet();

    // قوائم + ترتيب
    final playlistsRaw = prefs.getString(_kPlaylists);
    if (playlistsRaw != null && playlistsRaw.isNotEmpty) {
      try {
        final Map decoded = jsonDecode(playlistsRaw);
        _playlists = decoded.map((key, value) {
          final list = List<String>.from(value as List);
          return MapEntry(key as String, list);
        });
      } catch (e) {
        debugPrint('خطأ قراءة القوائم: $e');
        _playlists = {};
      }
    }
    _playlistOrder = prefs.getStringList(_kPlaylistOrder) ?? _playlists.keys.toList();
    _playlistOrder = [
      ..._playlistOrder.where((n) => _playlists.containsKey(n)),
      ..._playlists.keys.where((n) => !_playlistOrder.contains(n)),
    ];

    // إعدادات
    _isGridView = prefs.getBool(_kGridPref) ?? false;
    _sortMode = SortMode.values[(prefs.getInt(_kSortPref) ?? SortMode.recent.index).clamp(0, SortMode.values.length - 1)];

    _filterBooks();
  }

  Future<void> _saveRecentFilePaths() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kRecentFiles, _allBooks.map((b) => b.path).toList());
  }

  Future<void> _saveFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kFavorites, _favorites.toList());
  }

  Future<void> _savePlaylists() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPlaylists, jsonEncode(_playlists));
    await prefs.setStringList(_kPlaylistOrder, _playlistOrder);
  }

  Future<void> _saveGridPref() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kGridPref, _isGridView);
  }

  Future<void> _saveSortPref() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kSortPref, _sortMode.index);
  }

  // ======== مكتبة: إضافة بدون حوار تكرار ========
  bool _existsInLibrary(String path) {
    final np = _norm(path);
    return _allBooks.any((b) => _norm(b.path) == np);
  }

  Future<void> _addFileNoConfirm(String path) async {
    if (!File(path).existsSync()) return;
    _allBooks.removeWhere((b) => _norm(b.path) == _norm(path));
    _allBooks.insert(0, Book(path: path, name: _extractFileName(path), progress: 0.0));
    await _saveRecentFilePaths();
    _filterBooks();
    if (mounted) _openFile(path);
  }

  Future<bool> _ensureInLibrarySilent(String path) async {
    if (!File(path).existsSync()) return false;
    if (_existsInLibrary(path)) return true;
    _allBooks.removeWhere((b) => _norm(b.path) == _norm(path));
    _allBooks.insert(0, Book(path: path, name: _extractFileName(path), progress: 0.0));
    await _saveRecentFilePaths();
    _filterBooks();
    return true;
  }

  // ======== فلترة + فرز ========
  void _filterBooks() {
    final q = _searchController.text.trim().toLowerCase();
    if (q.isEmpty) {
      _displayedBooks = List<Book>.from(_allBooks);
    } else {
      _displayedBooks = _allBooks.where((b) => b.name.toLowerCase().contains(q)).toList();
    }
    _applySortOnDisplayed();
    setState(() {});
  }

  void _applySortOnDisplayed() {
    switch (_sortMode) {
      case SortMode.recent:
        break;
      case SortMode.nameAZ:
        _displayedBooks.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
      case SortMode.nameZA:
        _displayedBooks.sort((a, b) => b.name.toLowerCase().compareTo(a.name.toLowerCase()));
        break;
      case SortMode.progressAsc:
        _displayedBooks.sort((a, b) => a.progress.compareTo(b.progress));
        break;
      case SortMode.progressDesc:
        _displayedBooks.sort((a, b) => b.progress.compareTo(a.progress));
        break;
    }
  }

  // ======== أذونات و FilePicker ========
  Future<bool> _ensurePermissions() async {
    try {
      if (!Platform.isAndroid) return true;
      var status = await Permission.storage.status;
      if (status.isGranted) return true;
      status = await Permission.storage.request();
      if (status.isGranted) return true;

      // Android 13+
      try {
        if (await Permission.photos.request().isGranted) return true;
      } catch (_) {}
      try {
        if (await Permission.videos.request().isGranted) return true;
      } catch (_) {}
      try {
        if (await Permission.audio.request().isGranted) return true;
      } catch (_) {}

      return false;
    } catch (e) {
      debugPrint('Permission error: $e');
      return false;
    }
  }

  Future<void> _pickAndAddFile() async {
    final granted = await _ensurePermissions();
    if (!granted) {
      if (await Permission.storage.isPermanentlyDenied) {
        await openAppSettings();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('مطلوب إذن الوصول إلى الملفات')));
      }
      return;
    }

    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (res == null) return;
      final path = res.files.single.path;
      if (path == null) return;

      await _addFileNoConfirm(path);
    } catch (e) {
      debugPrint('File pick error: $e');
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('خطأ أثناء اختيار الملف')));
    }
  }

  // ======== فتح / حذف ========
  void _openFile(String path) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => PdfViewerScreen(filePath: path)))
        .then((_) => _loadFromStorage());
  }

  Future<void> _deleteFromLibrary(String path) async {
    _allBooks.removeWhere((b) => _norm(b.path) == _norm(path));
    _filterBooks();
    await _saveRecentFilePaths();
    // إزالة من المفضلة والقوائم
    _favorites.removeWhere((p) => _norm(p) == _norm(path));
    _playlists.forEach((k, list) => list.removeWhere((p) => _norm(p) == _norm(path)));
    await _saveFavorites();
    await _savePlaylists();
  }

  // ======== Favorites ========
  bool _isFavorite(String path) => _favorites.any((p) => _norm(p) == _norm(path));

  Future<void> _toggleFavorite(String path) async {
    final np = _norm(path);
    final exists = _favorites.any((p) => _norm(p) == np);
    if (exists) {
      _favorites.removeWhere((p) => _norm(p) == np);
    } else {
      _favorites.add(path);
    }
    await _saveFavorites();
    setState(() {});
  }

  Future<void> _removeFromFavorites(String path) async {
    final np = _norm(path);
    final existed = _favorites.any((p) => _norm(p) == np);
    if (!existed) return;
    _favorites.removeWhere((p) => _norm(p) == np);
    await _saveFavorites();
    if (mounted) setState(() {});
  }

  // ======== Playlists ========
  Future<void> _createPlaylistDialog() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إنشاء قائمة جديدة'),
        content: TextField(controller: ctrl, decoration: const InputDecoration(hintText: 'اسم القائمة')),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('إنشاء')),
        ],
      ),
    );
    if (ok != true) return;
    final name = ctrl.text.trim();
    if (name.isEmpty) return;
    if (_playlists.containsKey(name)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الاسم مستخدم بالفعل')));
      return;
    }
    _playlists[name] = [];
    _playlistOrder.insert(0, name);
    await _savePlaylists();
    setState(() {});
  }

  Future<void> _renamePlaylistDialog(String oldName) async {
    final ctrl = TextEditingController(text: oldName);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إعادة تسمية القائمة'),
        content: TextField(controller: ctrl, decoration: const InputDecoration(hintText: 'اسم جديد')),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final newName = ctrl.text.trim();
    if (newName.isEmpty || newName == oldName) return;
    if (_playlists.containsKey(newName)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الاسم مستخدم')));
      return;
    }
    final list = _playlists.remove(oldName) ?? [];
    _playlists[newName] = list;
    final idx = _playlistOrder.indexOf(oldName);
    if (idx >= 0) _playlistOrder[idx] = newName;
    await _savePlaylists();
    setState(() {});
  }

  Future<void> _deletePlaylist(String name) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف القائمة'),
        content: Text('هل تريد حذف القائمة "$name"؟'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('حذف', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (confirm == true) {
      _playlists.remove(name);
      _playlistOrder.remove(name);
      await _savePlaylists();
      setState(() {});
    }
  }

  /// إضافة/إزالة عنصر داخل قائمة (لو موجود يُزال، لو غير موجود يُضاف للأعلى)
  Future<void> _addOrRemoveFromPlaylist(String playlistName, String path) async {
    final list = _playlists[playlistName] ?? [];
    final np = _norm(path);
    final exists = list.any((p) => _norm(p) == np);

    // ضم للمكتبة أولًا (بدون حوار للتكرار)
    final okLib = await _ensureInLibrarySilent(path);
    if (!okLib) return;

    if (exists) {
      list.removeWhere((p) => _norm(p) == np);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('أُزيل من "$playlistName"')));
    } else {
      list.insert(0, path);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('أُضيف إلى "$playlistName"')));
    }
    _playlists[playlistName] = list;
    await _savePlaylists();
    setState(() {});
  }

  // ======== Selection ========
  void _enterSelectionMode() {
    setState(() {
      _selectionMode = true;
      _selectedBookPaths.clear();
      _selectedPlaylistNames.clear();
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _selectionMode = false;
      _selectedBookPaths.clear();
      _selectedPlaylistNames.clear();
    });
  }

  void _selectAllForCurrentTab() {
    setState(() {
      if (_selectedTab == HomeTab.library) {
        _selectedBookPaths
          ..clear()
          ..addAll(_displayedBooks.map((b) => b.path));
      } else if (_selectedTab == HomeTab.playlists) {
        _selectedPlaylistNames
          ..clear()
          ..addAll(_playlistOrder);
      }
      // أعجبني: عندك تفريغ المفضلات
    });
  }

  Future<void> _deleteSelectedForCurrentTab() async {
    final count = _selectedTab == HomeTab.playlists ? _selectedPlaylistNames.length : _selectedBookPaths.length;
    if (count == 0) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد الحذف'),
        content: Text('سيتم حذف $count عنصر. هل أنت متأكد؟'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('حذف', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;

    if (_selectedTab == HomeTab.library) {
      final toDelete = List<String>.from(_selectedBookPaths);
      for (final p in toDelete) {
        await _deleteFromLibrary(p);
      }
    } else if (_selectedTab == HomeTab.favorites) {
      for (final p in List<String>.from(_selectedBookPaths)) {
        _favorites.removeWhere((x) => _norm(x) == _norm(p));
      }
      await _saveFavorites();
      setState(() {});
    } else if (_selectedTab == HomeTab.playlists) {
      for (final n in List<String>.from(_selectedPlaylistNames)) {
        _playlists.remove(n);
        _playlistOrder.remove(n);
      }
      await _savePlaylists();
      setState(() {});
    }

    _exitSelectionMode();
  }

  // ======== UI ========
  PreferredSizeWidget _buildTopBar(BuildContext context) {
    // وضع التحديد
    if (_selectionMode) {
      final isFav = _selectedTab == HomeTab.favorites;
      final selectedCount = _selectedTab == HomeTab.playlists ? _selectedPlaylistNames.length : _selectedBookPaths.length;

      return AppBar(
        leading: IconButton(icon: const Icon(Icons.close), onPressed: _exitSelectionMode, tooltip: 'إنهاء التحديد'),
        title: Text('تم تحديد $selectedCount'),
        actions: [
          if (!isFav)
            PopupMenuButton<int>(
              tooltip: 'خيارات التحديد',
              onSelected: (v) {
                if (v == 0) _selectAllForCurrentTab();
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 0, child: Text('تحديد الكل'))],
            ),
          IconButton(icon: const Icon(Icons.delete_outline), onPressed: _deleteSelectedForCurrentTab, tooltip: 'حذف المحدد'),
        ],
      );
    }

    // الوضع العادي
    switch (_selectedTab) {
      case HomeTab.library:
        return AppBar(
          title: Container(
            height: 40,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceVariant.withOpacity(0.5),
              borderRadius: BorderRadius.circular(20),
            ),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'ابحث في مكتبتك...',
                border: InputBorder.none,
                prefixIcon: Icon(Icons.search, color: Theme.of(context).colorScheme.onSurfaceVariant),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                  icon: Icon(Icons.clear, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  onPressed: () {
                    _searchController.clear();
                    _filterBooks();
                    setState(() {});
                  },
                )
                    : null,
              ),
            ),
          ),
          actions: [
            // فرز
            PopupMenuButton<int>(
              tooltip: 'الفرز',
              icon: const Icon(Icons.sort),
              onSelected: (v) async {
                _sortMode = SortMode.values[v];
                _filterBooks();
                await _saveSortPref();
              },
              itemBuilder: (_) => [
                _sortItem('الأحدث إضافة', SortMode.recent),
                _sortItem('الاسم (أ → ي)', SortMode.nameAZ),
                _sortItem('الاسم (ي → أ)', SortMode.nameZA),
                _sortItem('التقدّم (تصاعدي)', SortMode.progressAsc),
                _sortItem('التقدّم (تنازلي)', SortMode.progressDesc),
              ],
            ),
            IconButton(
              icon: Icon(_isGridView ? Icons.view_list : Icons.grid_view),
              onPressed: () async {
                setState(() => _isGridView = !_isGridView);
                await _saveGridPref();
              },
              tooltip: 'تغيير طريقة العرض',
            ),
            PopupMenuButton<int>(
              onSelected: (value) {
                if (value == 99) _enterSelectionMode();
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 99, child: Text('تحديد عناصر'))],
            ),
          ],
        );

      case HomeTab.playlists:
        return AppBar(
          title: const Text('القوائم'),
          actions: [
            PopupMenuButton<int>(
              onSelected: (value) async {
                if (value == 0) {
                  await _createPlaylistDialog();
                } else if (value == 99) {
                  _enterSelectionMode();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 0, child: Text('إنشاء قائمة جديدة')),
                PopupMenuItem(value: 99, child: Text('تحديد قوائم')),
              ],
            ),
          ],
        );

      case HomeTab.favorites:
        return AppBar(
          title: const Text('أعجبني'),
          actions: [
            PopupMenuButton<int>(
              onSelected: (value) async {
                if (value == 1) {
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('تفريغ المفضلات'),
                      content: const Text('هل تريد إزالة كل العناصر من المفضلات؟'),
                      actions: [
                        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
                        TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('نعم', style: TextStyle(color: Colors.red))),
                      ],
                    ),
                  );
                  if (confirm == true) {
                    _favorites.clear();
                    await _saveFavorites();
                    setState(() {});
                  }
                } else if (value == 99) {
                  _enterSelectionMode();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 1, child: Text('تفريغ المفضلات')),
                PopupMenuItem(value: 99, child: Text('تحديد عناصر')),
              ],
            ),
          ],
        );
    }
  }

  PopupMenuItem<int> _sortItem(String title, SortMode m) {
    return PopupMenuItem(
      value: m.index,
      child: Row(
        children: [
          if (_sortMode == m) const Icon(Icons.check, size: 18),
          if (_sortMode == m) const SizedBox(width: 8),
          Text(title),
        ],
      ),
    );
  }

  Widget _buildBottomNav() {
    return BottomNavigationBar(
      currentIndex: HomeTab.values.indexOf(_selectedTab),
      onTap: (i) {
        setState(() {
          _selectedTab = HomeTab.values[i];
          _exitSelectionMode();
        });
      },
      items: const [
        BottomNavigationBarItem(icon: Icon(Icons.library_books), label: 'مكتبتي'),
        BottomNavigationBarItem(icon: Icon(Icons.list_alt), label: 'قوائم'),
        BottomNavigationBarItem(icon: Icon(Icons.favorite), label: 'اعجبني'),
      ],
    );
  }

  // ======== Views ========
  Widget _libraryView() {
    if (_displayedBooks.isEmpty) return const _EmptyPlaceholder();
    final grid = _isGridView;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: grid ? _libraryGrid() : _libraryList(),
    );
  }

  Widget _libraryGrid() {
    return AnimationLimiter(
      child: GridView.builder(
        key: const ValueKey('grid'),
        padding: const EdgeInsets.all(8).copyWith(bottom: 88),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          childAspectRatio: 0.72,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
        itemCount: _displayedBooks.length,
        itemBuilder: (ctx, i) {
          final b = _displayedBooks[i];
          final selected = _selectedBookPaths.contains(b.path);

          final card = Stack(
            children: [
              Card(
                elevation: 2,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _selectionMode ? () => _toggleSelectBook(b.path) : () => _openFile(b.path),
                  onLongPress: () {
                    if (!_selectionMode) _enterSelectionMode();
                    _toggleSelectBook(b.path);
                  },
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        color: Theme.of(context).colorScheme.secondaryContainer,
                        child: Icon(Icons.picture_as_pdf, size: 60, color: Theme.of(context).colorScheme.onSecondaryContainer),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Text(b.name, style: const TextStyle(fontWeight: FontWeight.bold), maxLines: 2, overflow: TextOverflow.ellipsis),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8.0),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: LinearProgressIndicator(value: b.progress, backgroundColor: Colors.grey.shade300, minHeight: 6),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                      child: Text('${(b.progress * 100).toStringAsFixed(0)}% مكتمل', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                    ),
                  ]),
                ),
              ),
              if (!_selectionMode)
                Positioned(
                  top: 6,
                  right: 6,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    _circleOverlayIcon(
                      icon: _isFavorite(b.path) ? Icons.favorite : Icons.favorite_border,
                      color: _isFavorite(b.path) ? Colors.pinkAccent : Colors.white,
                      onTap: () => _toggleFavorite(b.path),
                    ),
                    const SizedBox(width: 6),
                    _circleOverlayIcon(icon: Icons.delete_outline, color: Colors.red, onTap: () => _confirmDelete(b.path)),
                    const SizedBox(width: 6),
                    _circleOverlayIcon(icon: Icons.playlist_add, color: Colors.white, onTap: () => _showAddToPlaylistSheet(b.path)),
                  ]),
                ),
              if (_selectionMode)
                Positioned(
                  top: 8,
                  left: 8,
                  child: GestureDetector(
                    onTap: () => _toggleSelectBook(b.path),
                    child: CircleAvatar(
                      radius: 14,
                      backgroundColor: selected ? Theme.of(context).colorScheme.primary : Colors.white,
                      child: Icon(selected ? Icons.check : Icons.circle_outlined, size: 18, color: selected ? Colors.white : Colors.grey),
                    ),
                  ),
                ),
            ],
          );

          return animatedGridItem(index: i, columnCount: 2, child: card);
        },
      ),
    );
  }

  Widget _libraryList() {
    return AnimationLimiter(
      child: ListView.builder(
        key: const ValueKey('list'),
        padding: const EdgeInsets.only(top: 8, bottom: 88),
        itemCount: _displayedBooks.length,
        itemBuilder: (ctx, i) {
          final book = _displayedBooks[i];
          final tile = _BookListTile(
            book: book,
            isFav: _isFavorite(book.path),
            onFavToggle: () => _toggleFavorite(book.path),
            onOpen: _selectionMode ? () => _toggleSelectBook(book.path) : () => _openFile(book.path),
            onDelete: () => _confirmDelete(book.path),
            onAddToPlaylist: _showAddToPlaylistSheet,
            selectionMode: _selectionMode,
            selected: _selectedBookPaths.contains(book.path),
            onSelectToggle: () {
              if (!_selectionMode) _enterSelectionMode();
              _toggleSelectBook(book.path);
            },
          );
          return animatedListItem(index: i, child: tile);
        },
      ),
    );
  }

  Widget _playlistsView() {
    if (_playlists.isEmpty) {
      return Center(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.list_alt, size: 80, color: Colors.grey.shade400),
          const SizedBox(height: 12),
          const Text('لم تنشئ قوائم بعد', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ElevatedButton.icon(onPressed: _createPlaylistDialog, icon: const Icon(Icons.add), label: const Text('إنشاء قائمة')),
        ]),
      );
    }

    return ReorderableListView.builder(
      scrollController: _playlistsScroll,
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      padding: const EdgeInsets.only(top: 8, bottom: 88),
      itemCount: _playlistOrder.length,
      onReorder: (oldIndex, newIndex) async {
        setState(() {
          if (newIndex > oldIndex) newIndex -= 1;
          final item = _playlistOrder.removeAt(oldIndex);
          _playlistOrder.insert(newIndex, item);
        });
        await _savePlaylists();

        // حركة لطيفة عند نهاية القائمة
        if (_playlistsScroll.hasClients) {
          final max = _playlistsScroll.position.maxScrollExtent;
          await _playlistsScroll.animateTo(max, duration: const Duration(milliseconds: 140), curve: Curves.easeOut);
          await _playlistsScroll.animateTo((max - 16).clamp(0.0, max),
              duration: const Duration(milliseconds: 120), curve: Curves.easeInOut);
          await _playlistsScroll.animateTo(max, duration: const Duration(milliseconds: 140), curve: Curves.easeOut);
        }
      },
      buildDefaultDragHandles: false,
      proxyDecorator: (child, index, animation) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutBack);
        return ScaleTransition(
          scale: Tween<double>(begin: 1.0, end: 1.04).animate(curved),
          child: Material(
            elevation: 10,
            color: Colors.transparent,
            shadowColor: Colors.black38,
            child: child,
          ),
        );
      },
      itemBuilder: (ctx, i) {
        final name = _playlistOrder[i];
        final items = _playlists[name] ?? [];
        final selected = _selectedPlaylistNames.contains(name);

        final listTile = ListTile(
          leading: const Icon(Icons.folder_special_outlined),
          title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text('${items.length} عنصر'),
          onTap: _selectionMode
              ? () => _toggleSelectPlaylist(name)
              : () async {
            if (!mounted) return;
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => PlaylistDetailScreen(
                  name: name,
                  items: items,
                  onRemove: (p) async {
                    _playlists[name]?.removeWhere((x) => _norm(x) == _norm(p));
                    await _savePlaylists();
                    setState(() {});
                  },
                  onOpen: (p) => _openFile(p),
                  onReorderSave: (newItems) async {
                    _playlists[name] = newItems;
                    await _savePlaylists();
                    setState(() {});
                  },
                  onAddManyFromPicker: (paths) async {
                    int added = 0, removed = 0, canceled = 0;
                    for (final raw in paths) {
                      if (raw == null) continue;
                      final path = raw;

                      final okLib = await _ensureInLibrarySilent(path);
                      if (!okLib) {
                        canceled++;
                        continue;
                      }

                      final list = _playlists[name] ?? [];
                      final np = _norm(path);
                      final exists = list.any((p) => _norm(p) == np);
                      if (exists) {
                        list.removeWhere((p) => _norm(p) == np);
                        removed++;
                      } else {
                        list.insert(0, path);
                        added++;
                      }
                      _playlists[name] = list;
                    }
                    await _saveRecentFilePaths();
                    await _savePlaylists();
                    setState(() {});
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('أضيف $added • أُزيل $removed • أُلغي $canceled في "$name"')),
                    );
                  },
                ),
              ),
            );
          },
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (_selectionMode)
              Checkbox(value: selected, onChanged: (_) => _toggleSelectPlaylist(name))
            else
              ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
            if (!_selectionMode)
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'rename') {
                    await _renamePlaylistDialog(name);
                  } else if (v == 'delete') {
                    await _deletePlaylist(name);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('إعادة التسمية')),
                  PopupMenuItem(value: 'delete', child: Text('حذف', style: TextStyle(color: Colors.red))),
                ],
              ),
          ]),
          onLongPress: () {
            if (!_selectionMode) _enterSelectionMode();
            _toggleSelectPlaylist(name);
          },
        );

        // اختياري: سوايب للحذف مع مفتاحه الداخلي
        final dismissible = Dismissible(
          key: ValueKey('dismiss-$name'),
          direction: _selectionMode ? DismissDirection.none : DismissDirection.endToStart,
          background: Container(
            color: Colors.red,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: const Icon(Icons.delete, color: Colors.white),
          ),
          confirmDismiss: (_) async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('حذف القائمة'),
                content: Text('هل تريد حذف القائمة "$name"؟'),
                actions: [
                  TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
                  TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('حذف', style: TextStyle(color: Colors.red))),
                ],
              ),
            );
            if (ok == true) {
              _playlists.remove(name);
              _playlistOrder.remove(name);
              await _savePlaylists();
              setState(() {});
            }
            return false;
          },
          child: listTile,
        );

        // المفتاح الذي يحتاجه ReorderableListView: أعلى عنصر
        return KeyedSubtree(
          key: ValueKey('pl-$name'),
          child: animatedListItem(index: i, child: dismissible),
        );
      },
    );
  }

  Widget _favoritesView() {
    final favBooks = _allBooks.where((b) => _favorites.any((p) => _norm(p) == _norm(b.path))).toList();

    // فرز مشابه
    switch (_sortMode) {
      case SortMode.nameAZ:
        favBooks.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
      case SortMode.nameZA:
        favBooks.sort((a, b) => b.name.toLowerCase().compareTo(a.name.toLowerCase()));
        break;
      case SortMode.progressAsc:
        favBooks.sort((a, b) => a.progress.compareTo(b.progress));
        break;
      case SortMode.progressDesc:
        favBooks.sort((a, b) => b.progress.compareTo(a.progress));
        break;
      case SortMode.recent:
        break;
    }

    if (favBooks.isEmpty) return const _EmptyPlaceholder(message: 'لم تحدد كتب مفضلة بعد');

    return AnimationLimiter(
      child: ListView.builder(
        key: ValueKey('fav_${_sortMode.index}_${favBooks.length}'),
        padding: const EdgeInsets.only(top: 8, bottom: 88),
        itemCount: favBooks.length,
        itemBuilder: (ctx, i) {
          final book = favBooks[i];
          final tile = _BookListTile(
            book: book,
            isFav: true,
            onFavToggle: () => _toggleFavorite(book.path),
            onOpen: _selectionMode ? () => _toggleSelectBook(book.path) : () => _openFile(book.path),
            onDelete: () => _removeFromFavorites(book.path), // حذف من أعجبني فقط
            onAddToPlaylist: _showAddToPlaylistSheet,
            selectionMode: _selectionMode,
            selected: _selectedBookPaths.contains(book.path),
            onSelectToggle: () {
              if (!_selectionMode) _enterSelectionMode();
              _toggleSelectBook(book.path);
            },
          );
          return animatedListItem(index: i, child: tile);
        },
      ),
    );
  }

  // ======== Helpers UI ========
  Widget _circleOverlayIcon({required IconData icon, required Color color, required VoidCallback onTap}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(color: Colors.black.withOpacity(0.45), shape: BoxShape.circle),
          child: Icon(icon, color: color, size: 18),
        ),
      ),
    );
  }

  void _toggleSelectBook(String path) {
    setState(() {
      if (_selectedBookPaths.contains(path)) {
        _selectedBookPaths.remove(path);
      } else {
        _selectedBookPaths.add(path);
      }
    });
  }

  void _toggleSelectPlaylist(String name) {
    setState(() {
      if (_selectedPlaylistNames.contains(name)) {
        _selectedPlaylistNames.remove(name);
      } else {
        _selectedPlaylistNames.add(name);
      }
    });
  }

  Future<void> _confirmDelete(String path) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد الحذف'),
        content: const Text('هل تريد إزالة هذا الكتاب من المكتبة؟ (لن يُحذف الملف من الجهاز)'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('حذف', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok == true) {
      await _deleteFromLibrary(path);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أُزيل الكتاب من المكتبة')));
    }
  }

  void _showAddToPlaylistSheet(String path) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) {
        final names = _playlistOrder;
        return SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              title: const Text('أضف إلى قائمة'),
              trailing: IconButton(
                icon: const Icon(Icons.add),
                onPressed: () async {
                  Navigator.of(ctx).pop();
                  await _createPlaylistDialog();
                  _showAddToPlaylistSheet(path);
                },
              ),
            ),
            if (names.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Text('لا توجد قوائم. أنشئ قائمة أولاً.', style: TextStyle(color: Colors.grey.shade600)),
              ),
            ...names.map((n) {
              final contains = (_playlists[n] ?? []).any((p) => _norm(p) == _norm(path));
              return ListTile(
                leading: const Icon(Icons.folder_special_outlined),
                title: Text(n),
                trailing: Icon(contains ? Icons.remove : Icons.add),
                onTap: () async {
                  await _addOrRemoveFromPlaylist(n, path);
                  if (mounted) Navigator.of(ctx).pop();
                },
              );
            }).toList(),
            const SizedBox(height: 8),
          ]),
        );
      },
    );
  }

  // ======== Build ========
  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    return Scaffold(
      appBar: _buildTopBar(context),
      drawer: _buildDrawer(themeProvider),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: _loading ? const Center(child: CircularProgressIndicator()) : _contentForSelectedTab(),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _selectedTab == HomeTab.library && !_selectionMode
          ? FloatingActionButton.extended(
        onPressed: _pickAndAddFile,
        icon: const Icon(Icons.add),
        label: const Text('اضافة كتب'),
      )
          : null,
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  Widget _contentForSelectedTab() {
    switch (_selectedTab) {
      case HomeTab.library:
        return _libraryView();
      case HomeTab.playlists:
        return _playlistsView();
      case HomeTab.favorites:
        return _favoritesView();
    }
  }

  Widget _buildDrawer(ThemeProvider themeProvider) {
    return Drawer(
      child: ListView(padding: EdgeInsets.zero, children: [
        DrawerHeader(
          decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer),
          child: Text('الإعدادات', style: TextStyle(fontSize: 22, color: Theme.of(context).colorScheme.onPrimaryContainer)),
        ),
        ListTile(
          leading: Icon(themeProvider.isDarkMode ? Icons.dark_mode : Icons.light_mode),
          title: const Text('الوضع الداكن'),
          trailing: Switch.adaptive(
            value: themeProvider.isDarkMode,
            onChanged: (v) => Provider.of<ThemeProvider>(context, listen: false).toggleTheme(v),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('حول التطبيق'),
          onTap: () => showAboutDialog(
            context: context,
            applicationName: 'مكتبتي',
            applicationVersion: ' 1.1.0+2 ',
            children: const [Text('تم تطويره بواسطة مهند باشق')],
          ),
        ),
      ]),
    );
  }
}

/// عنصر فارغ
class _EmptyPlaceholder extends StatelessWidget {
  final String message;
  const _EmptyPlaceholder({this.message = 'مكتبتك فارغة', Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.menu_book, size: 80, color: Colors.grey),
        const SizedBox(height: 16),
        Text(message, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Text('اضف كتابك الأول بالضغط على الزر أدناه', style: TextStyle(color: Colors.grey.shade600)),
      ]),
    );
  }
}

/// ListTile للكتاب مع وضع التحديد
class _BookListTile extends StatelessWidget {
  final Book book;
  final VoidCallback onOpen;
  final VoidCallback onFavToggle;
  final VoidCallback onDelete;
  final void Function(String path) onAddToPlaylist;
  final bool isFav;

  final bool selectionMode;
  final bool selected;
  final VoidCallback? onSelectToggle;

  const _BookListTile({
    Key? key,
    required this.book,
    required this.onOpen,
    required this.onFavToggle,
    required this.onDelete,
    required this.onAddToPlaylist,
    required this.isFav,
    this.selectionMode = false,
    this.selected = false,
    this.onSelectToggle,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: ListTile(
          leading: selectionMode
              ? Checkbox(value: selected, onChanged: (_) => onSelectToggle?.call())
              : const Icon(Icons.picture_as_pdf, color: Colors.redAccent, size: 36),
          title: Text(book.name, style: const TextStyle(fontWeight: FontWeight.bold), maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 4),
            ClipRRect(borderRadius: BorderRadius.circular(5), child: LinearProgressIndicator(value: book.progress, backgroundColor: Colors.grey.shade300, minHeight: 6)),
            const SizedBox(height: 4),
            Text('${(book.progress * 100).toStringAsFixed(0)}% مكتمل', style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ]),
          trailing: selectionMode
              ? null
              : Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(icon: Icon(isFav ? Icons.favorite : Icons.favorite_border, color: isFav ? Colors.pinkAccent : Colors.grey), onPressed: onFavToggle),
            IconButton(icon: const Icon(Icons.more_vert), onPressed: () => onAddToPlaylist(book.path)),
            IconButton(icon: const Icon(Icons.delete_outline, color: Colors.red), onPressed: onDelete),
          ]),
          onTap: selectionMode ? onSelectToggle : onOpen,
          onLongPress: selectionMode ? null : onSelectToggle,
        ),
      ),
    );
  }
}

/// شاشة تفاصيل القائمة
class PlaylistDetailScreen extends StatefulWidget {
  final String name;
  final List<String> items;
  final Future<void> Function(String path) onRemove;
  final void Function(String path) onOpen;
  final Future<void> Function(List<String> newItems) onReorderSave;
  final Future<void> Function(List<String?> paths) onAddManyFromPicker;

  const PlaylistDetailScreen({
    Key? key,
    required this.name,
    required this.items,
    required this.onRemove,
    required this.onOpen,
    required this.onReorderSave,
    required this.onAddManyFromPicker,
  }) : super(key: key);

  @override
  State<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends State<PlaylistDetailScreen> {
  late List<String> _items;
  final ScrollController _scroll = ScrollController();
  bool _selectionMode = false;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _items = List<String>.from(widget.items);
  }

  // أذونات محلية
  Future<bool> _ensurePermissionsLocal() async {
    try {
      if (!Platform.isAndroid) return true;
      var status = await Permission.storage.status;
      if (status.isGranted) return true;
      status = await Permission.storage.request();
      if (status.isGranted) return true;
      try {
        if (await Permission.photos.request().isGranted) return true;
      } catch (_) {}
      try {
        if (await Permission.videos.request().isGranted) return true;
      } catch (_) {}
      try {
        if (await Permission.audio.request().isGranted) return true;
      } catch (_) {}
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _pickAndAddMany() async {
    final granted = await _ensurePermissionsLocal();
    if (!granted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('مطلوب إذن الوصول إلى الملفات')));
      }
      return;
    }
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      allowMultiple: true,
    );
    if (res == null) return;
    final paths = res.files.map((f) => f.path).toList();
    await widget.onAddManyFromPicker(paths);
    if (mounted) {
      setState(() {
        for (final p in paths.whereType<String>()) {
          if (!_items.contains(p)) _items.insert(0, p);
        }
      });
    }
  }

  Future<void> _removeSingle(String p) async {
    await widget.onRemove(p);
    setState(() => _items.remove(p));
    await widget.onReorderSave(_items);
  }

  void _enterSelectWith(String p) {
    setState(() {
      _selectionMode = true;
      _selected
        ..clear()
        ..add(p);
    });
  }

  void _toggleSelect(String p) {
    setState(() {
      if (_selected.contains(p)) {
        _selected.remove(p);
      } else {
        _selected.add(p);
      }
    });
  }

  void _selectAll() {
    setState(() {
      _selected
        ..clear()
        ..addAll(_items);
    });
  }

  Future<void> _deleteSelected() async {
    if (_selected.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد الحذف'),
        content: Text('سيتم حذف ${_selected.length} عنصر من هذه القائمة. هل أنت متأكد؟'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('حذف', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;

    for (final p in List<String>.from(_selected)) {
      await widget.onRemove(p);
      _items.remove(p);
    }
    setState(() {
      _selected.clear();
      _selectionMode = false;
    });
    await widget.onReorderSave(_items);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _selectionMode
          ? AppBar(
        leading: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _selectionMode = false)),
        title: Text('تم تحديد ${_selected.length}'),
        actions: [
          PopupMenuButton<int>(
            onSelected: (v) {
              if (v == 0) _selectAll();
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 0, child: Text('تحديد الكل'))],
          ),
          IconButton(icon: const Icon(Icons.delete_outline), onPressed: _deleteSelected),
        ],
      )
          : AppBar(title: Text(widget.name)),
      body: _items.isEmpty
          ? const Center(child: Text('لا توجد عناصر في هذه القائمة'))
          : AnimationLimiter(
        child: ReorderableListView.builder(
          scrollController: _scroll,
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          padding: const EdgeInsets.only(top: 8, bottom: 88),
          itemCount: _items.length,
          onReorder: (oldIndex, newIndex) async {
            setState(() {
              if (newIndex > oldIndex) newIndex -= 1;
              final item = _items.removeAt(oldIndex);
              _items.insert(newIndex, item);
            });
            await widget.onReorderSave(_items);

            // نطّة لطيفة بنهاية القائمة
            if (_scroll.hasClients) {
              final max = _scroll.position.maxScrollExtent;
              await _scroll.animateTo(max, duration: const Duration(milliseconds: 140), curve: Curves.easeOut);
              await _scroll.animateTo((max - 16).clamp(0.0, max),
                  duration: const Duration(milliseconds: 120), curve: Curves.easeInOut);
              await _scroll.animateTo(max, duration: const Duration(milliseconds: 140), curve: Curves.easeOut);
            }
          },
          buildDefaultDragHandles: false,
          proxyDecorator: (child, index, animation) {
            final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutBack);
            return ScaleTransition(
              scale: Tween<double>(begin: 1.0, end: 1.04).animate(curved),
              child: Material(
                elevation: 10,
                shadowColor: Colors.black38,
                color: Colors.transparent,
                child: child,
              ),
            );
          },
          itemBuilder: (ctx, i) {
            final p = _items[i];
            final fname = p.split(Platform.pathSeparator).last;
            final selected = _selected.contains(p);

            final tile = ListTile(
              key: ValueKey('tile-$p'),
              leading: _selectionMode
                  ? Checkbox(value: selected, onChanged: (_) => _toggleSelect(p))
                  : const Icon(Icons.picture_as_pdf, color: Colors.redAccent),
              title: Text(fname, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                if (!_selectionMode) ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                if (!_selectionMode) IconButton(icon: const Icon(Icons.delete_outline, color: Colors.red), onPressed: () => _removeSingle(p)),
              ]),
              onTap: _selectionMode ? () => _toggleSelect(p) : () => widget.onOpen(p),
              onLongPress: _selectionMode ? null : () => _enterSelectWith(p),
            );

            // المفتاح يجب أن يكون على أعلى عنصر يُعاد:
            return KeyedSubtree(
              key: ValueKey('item-$p'),
              child: animatedListItem(index: i, child: tile),
            );
          },
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _pickAndAddMany,
        icon: const Icon(Icons.playlist_add),
        label: const Text('اضافة ملفات كتب للقائمة'),
      ),
    );
  }
}
