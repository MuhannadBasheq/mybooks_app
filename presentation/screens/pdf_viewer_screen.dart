import 'dart:async';
import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mybooks/presentation/providers/theme_provider.dart';
import 'package:mybooks/presentation/widgets/arrow_slider_thumb_shape.dart';
import 'package:pdfx/pdfx.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PdfViewerScreen extends StatefulWidget {
  final String filePath;
  const PdfViewerScreen({super.key, required this.filePath});

  @override
  State<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<PdfViewerScreen> {
  // --- المتغيرات ---
  PdfController? _pdfController;
  int _initialPage = 1;
  bool _isLoading = true;
  int _currentPage = 1;
  List<int> _bookmarks = [];
  bool _areOverlaysVisible = true;
  bool _isLandscape = false;
  bool _isScrollbarVisible = false;
  bool _isDraggingSlider = false;
  Timer? _hideTimer;
  String get _bookmarksKey => '${widget.filePath}_bookmarks';

  Offset? _tapDownPosition;
  Timer? _tapTimer;

  // --- دوال دورة حياة الويدجت ---
  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    _pdfController?.dispose();
    _hideTimer?.cancel();
    _tapTimer?.cancel();
    super.dispose();
  }

  // --- دوال المنطق ---
  String _getFileName(String path) {
    return path.split(Platform.pathSeparator).last;
  }

  Future<void> _loadInitialData() async {
    await _loadBookmarks();
    await _loadLastPageAndInitController();
  }

  Future<void> _loadLastPageAndInitController() async {
    final prefs = await SharedPreferences.getInstance();
    _initialPage = prefs.getInt(widget.filePath) ?? 1;
    _currentPage = _initialPage;
    _pdfController = PdfController(
      document: PdfDocument.openFile(widget.filePath),
      initialPage: _initialPage,
    );
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _loadBookmarks() async {
    final prefs = await SharedPreferences.getInstance();
    final savedBookmarks = prefs.getStringList(_bookmarksKey) ?? [];
    if (mounted) {
      setState(() {
        _bookmarks = savedBookmarks.map((p) => int.parse(p)).toList();
      });
    }
  }

  Future<void> _saveBookmarks() async {
    final prefs = await SharedPreferences.getInstance();
    final bookmarksAsString = _bookmarks.map((p) => p.toString()).toList();
    await prefs.setStringList(_bookmarksKey, bookmarksAsString);
  }

  void _toggleBookmark(int page) {
    setState(() {
      if (_bookmarks.contains(page)) {
        _bookmarks.remove(page);
      } else {
        _bookmarks.add(page);
        _bookmarks.sort();
      }
    });
    _saveBookmarks();
  }

  void _showBookmarksList(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (context) {
        if (_bookmarks.isEmpty) {
          return const Center(child: Padding(padding: EdgeInsets.all(20.0), child: Text('لا توجد علامات مرجعية', style: TextStyle(fontSize: 18))));
        }
        return ListView.builder(
          itemCount: _bookmarks.length,
          itemBuilder: (context, index) {
            final page = _bookmarks[index];
            return ListTile(
              leading: const Icon(Icons.bookmark),
              title: Text('صفحة رقم $page'),
              onTap: () {
                _pdfController?.jumpToPage(page);
                Navigator.pop(context);
              },
            );
          },
        );
      },
    );
  }

  void _goToNextBookmark() {
    if (_bookmarks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لا توجد علامات مرجعية محفوظة.')));
      return;
    }
    int nextPage = _bookmarks.firstWhere((page) => page > _currentPage, orElse: () => -1);
    if (nextPage != -1) {
      _pdfController?.jumpToPage(nextPage);
    } else {
      _pdfController?.jumpToPage(_bookmarks.first);
    }
  }

  Future<void> _saveCurrentPage(int page) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(widget.filePath, page);
    final totalPagesKey = '${widget.filePath}_totalPages';
    if (prefs.getInt(totalPagesKey) == null && _pdfController != null) {
      await prefs.setInt(totalPagesKey, _pdfController!.pagesCount ?? 0);
    }
  }

  void _showScrollbar() {
    _hideTimer?.cancel();
    if (!_isScrollbarVisible) setState(() => _isScrollbarVisible = true);
  }

  void _hideScrollbarAfterDelay() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && !_isDraggingSlider) setState(() => _isScrollbarVisible = false);
    });
  }

  void _toggleFullscreen() {
    setState(() {
      _areOverlaysVisible = !_areOverlaysVisible;
      if (_areOverlaysVisible) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      } else {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      }
    });
  }

  void _toggleRotation() {
    setState(() {
      _isLandscape = !_isLandscape;
      if (_isLandscape) {
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeRight,
          DeviceOrientation.landscapeLeft,
        ]);
      } else {
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
        ]);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isBookmarked = _bookmarks.contains(_currentPage);

    return Scaffold(
      extendBodyBehindAppBar: true,
      extendBody: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: AnimatedOpacity(
          opacity: _areOverlaysVisible ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 250),
          child: AppBar(
            backgroundColor: Theme.of(context).appBarTheme.backgroundColor?.withOpacity(0.95),
            elevation: 1.0,
            title: Text(
              _isLoading ? "جاري التحميل..." : _getFileName(widget.filePath),
              style: const TextStyle(fontSize: 16),
            ),
            actions: [
              if (!_isLoading)
                IconButton(
                  icon: const Icon(Icons.screen_rotation_outlined),
                  tooltip: 'تدوير الشاشة',
                  onPressed: _toggleRotation,
                ),
              if (!_isLoading)
                IconButton(
                  icon: Icon(isBookmarked ? Icons.bookmark : Icons.bookmark_border, color: isBookmarked ? Theme.of(context).colorScheme.primary : null),
                  tooltip: 'حفظ/إزالة علامة',
                  onPressed: () => _toggleBookmark(_currentPage),
                ),
              // --- القائمة الجديدة هنا ---
              if (!_isLoading)
                PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'goto') {
                      _goToNextBookmark();
                    } else if (value == 'list') {
                      _showBookmarksList(context);
                    }
                  },
                  itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                    const PopupMenuItem<String>(
                      value: 'goto',
                      child: ListTile(leading: Icon(Icons.find_in_page), title: Text('انتقل بين العلامات')),
                    ),
                    const PopupMenuItem<String>(
                      value: 'list',
                      child: ListTile(leading: Icon(Icons.list_alt), title: Text('عرض العلامات المحفوظة')),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : buildViewerStack(),
      bottomNavigationBar: AnimatedOpacity(
        opacity: _areOverlaysVisible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 250),
        child: _isLoading ? null : buildBottomAppBar(),
      ),
    );
  }

  Widget buildViewerStack() {
    final theme = Theme.of(context);
    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);

    final pdfViewerContent = themeProvider.isDarkMode
        ? ColorFiltered(
      colorFilter: const ColorFilter.matrix([-1, 0, 0, 0, 255, 0, -1, 0, 0, 255, 0, 0, -1, 0, 255, 0, 0, 0, 1, 0]),
      child: buildPdfView(),
    )
        : buildPdfView();

    return Stack(
      alignment: Alignment.centerRight,
      children: [
        pdfViewerContent,
        if (_isScrollbarVisible)
          Positioned(
            right: 0, top: 0, bottom: 0,
            child: Container(
              width: 30,
              child: ValueListenableBuilder<int>(
                valueListenable: _pdfController!.pageListenable,
                builder: (context, currentPage, child) {
                  return RotatedBox(
                    quarterTurns: 1,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2,
                        activeTrackColor: Colors.transparent,
                        inactiveTrackColor: Colors.transparent,
                        thumbColor: _isDraggingSlider ? theme.colorScheme.primary : Colors.grey.shade600,
                        thumbShape: ArrowSliderThumbShape(isDragging: _isDraggingSlider),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 0),
                      ),
                      child: Slider(
                        value: currentPage.toDouble(),
                        min: 1,
                        max: (_pdfController!.pagesCount ?? 1).toDouble(),
                        onChangeStart: (_) { _showScrollbar(); setState(() => _isDraggingSlider = true); },
                        onChangeEnd: (_) { _hideScrollbarAfterDelay(); setState(() => _isDraggingSlider = false); },
                        onChanged: (value) => _pdfController!.jumpToPage(value.toInt()),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }

  Widget buildPdfView() {
    return Listener(
      onPointerDown: (event) {
        _tapDownPosition = event.position;
        _tapTimer = Timer(kDoubleTapTimeout, () {});
      },
      onPointerMove: (event) {
        if (_tapDownPosition != null && (event.position - _tapDownPosition!).distance > kTouchSlop) {
          _tapTimer?.cancel();
          _tapDownPosition = null;
        }
      },
      onPointerUp: (event) {
        if (_tapTimer != null && _tapTimer!.isActive) {
          _toggleFullscreen();
        }
        _tapTimer?.cancel();
        _tapDownPosition = null;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is ScrollUpdateNotification) {
            final page = _pdfController!.pageListenable.value;
            if (page != _currentPage) {
              if (mounted) setState(() => _currentPage = page);
            }
          }
          if (notification is ScrollStartNotification) _showScrollbar();
          else if (notification is ScrollEndNotification) _hideScrollbarAfterDelay();
          return false;
        },
        child: PdfView(
          controller: _pdfController!,
          scrollDirection: Axis.vertical,
          onPageChanged: (page) {
            if (mounted) setState(() => _currentPage = page);
            _saveCurrentPage(page);
          },
        ),
      ),
    );
  }

  BottomAppBar buildBottomAppBar() {
    final totalPages = _pdfController?.pagesCount ?? 0;
    final bool isFirstPage = _currentPage == 1;
    final bool isLastPage = _currentPage == totalPages;
    final safeAreaBottom = MediaQuery.of(context).padding.bottom;

    return BottomAppBar(
      padding: EdgeInsets.only(bottom: safeAreaBottom > 0 ? safeAreaBottom / 2 : 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          IconButton(
            icon: const Icon(Icons.first_page), tooltip: 'الصفحة الأولى',
            onPressed: isFirstPage ? null : () => _pdfController?.jumpToPage(1),
          ),
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_new), tooltip: 'الصفحة السابقة',
            onPressed: isFirstPage ? null : () => _pdfController?.previousPage(duration: const Duration(milliseconds: 250), curve: Curves.easeIn),
          ),
          if (!_isLoading)
            PdfPageNumber(
              controller: _pdfController!,
              builder: (_, state, page, totalPages) =>
                  Text('$page / ${totalPages ?? 0}', style: const TextStyle(fontSize: 16)),
            ),
          IconButton(
            icon: const Icon(Icons.arrow_forward_ios), tooltip: 'الصفحة التالية',
            onPressed: isLastPage ? null : () => _pdfController?.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeIn),
          ),
          IconButton(
            icon: const Icon(Icons.last_page), tooltip: 'الصفحة الأخيرة',
            onPressed: isLastPage ? null : () {
              if (_pdfController != null && _pdfController!.pagesCount != null) {
                _pdfController!.jumpToPage(_pdfController!.pagesCount!);
              }
            },
          ),
        ],
      ),
    );
  }
} // نهاية الكلاس _PdfViewerScreenState

// ============== الكلاس الخاص بشكل المقبض (مكانه الصحيح هنا) ==============
class ArrowSliderThumbShape extends SliderComponentShape {
  final bool isDragging;
  final double thumbWidth;
  final double thumbHeight;

  const ArrowSliderThumbShape({
    this.isDragging = false,
    this.thumbWidth = 32.0,
    this.thumbHeight = 40.0,
  });

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) {
    return Size(thumbWidth, thumbHeight);
  }

  @override
  void paint(
      PaintingContext context,
      Offset center, {
        required Animation<double> activationAnimation,
        required Animation<double> enableAnimation,
        required bool isDiscrete,
        required TextPainter labelPainter,
        required RenderBox parentBox,
        required SliderThemeData sliderTheme,
        required TextDirection textDirection,
        required double value,
        required double textScaleFactor,
        required Size sizeWithOverflow,
      }) {
    final Canvas canvas = context.canvas;
    final Color backgroundColor = isDragging ? sliderTheme.thumbColor! : Colors.white;
    final Color arrowColor = isDragging ? Colors.white : sliderTheme.thumbColor!;
    final backgroundPaint = Paint()
      ..color = backgroundColor
      ..style = PaintingStyle.fill;
    final shadowPaint = Paint()
      ..color = Colors.black.withOpacity(0.3)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.0);
    final rect = Rect.fromCenter(
      center: center,
      width: thumbHeight,
      height: thumbWidth,
    );
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(4.0));
    canvas.drawRRect(rrect, shadowPaint);
    canvas.drawRRect(rrect, backgroundPaint);
    final arrowPaint = Paint()
      ..color = arrowColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    final double arrowBoxWidth = thumbHeight / 2;
    final double arrowBoxHeight = thumbWidth / 2;
    final Path pathRight = Path();
    pathRight.moveTo(center.dx + arrowBoxWidth * 0.2, center.dy - arrowBoxHeight / 2);
    pathRight.lineTo(center.dx + arrowBoxWidth * 0.6, center.dy);
    pathRight.lineTo(center.dx + arrowBoxWidth * 0.2, center.dy + arrowBoxHeight / 2);
    canvas.drawPath(pathRight, arrowPaint);
    final Path pathLeft = Path();
    pathLeft.moveTo(center.dx - arrowBoxWidth * 0.2, center.dy - arrowBoxHeight / 2);
    pathLeft.lineTo(center.dx - arrowBoxWidth * 0.6, center.dy);
    pathLeft.lineTo(center.dx - arrowBoxWidth * 0.2, center.dy + arrowBoxHeight / 2);
    canvas.drawPath(pathLeft, arrowPaint);
  }
}