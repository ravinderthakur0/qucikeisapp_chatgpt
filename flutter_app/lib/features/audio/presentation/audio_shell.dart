import 'package:material_ui/material_ui.dart';

import '../../../core/theme/quickies_theme.dart';
import '../data/quickies_audio_handler.dart';
import '../data/radio_directory.dart';
import '../data/spoken_directory.dart';
import '../domain/audio_filter_options.dart';
import 'audio_favorites.dart';
import 'radio_screen.dart';
import 'spoken_screen.dart';

export 'player_panel.dart' show QuickiesMiniPlayer;

class QuickiesAudioScreen extends StatefulWidget {
  const QuickiesAudioScreen({
    required this.player,
    this.radio,
    this.spoken,
    this.filters,
    this.country = '',
    this.newsCountry = '', this.cities = const [], this.province,
    super.key,
  });

  final String country;
  final String newsCountry;
  final List<String> cities;
  final String? province;
  final RadioDirectory? radio;
  final SpokenDirectory? spoken;
  final QuickiesAudioHandler player;
  final AudioFilterOptions? filters;

  @override
  State<QuickiesAudioScreen> createState() => _QuickiesAudioScreenState();
}

class _QuickiesAudioScreenState extends State<QuickiesAudioScreen> {
  int _tab = 0;

  final _pages = PageController();
  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _buildReady(
    context,
    radio: widget.radio!,
    spoken: widget.spoken!,
    filters: widget.filters!,
  );

  Widget _buildReady(
    BuildContext context, {
    required RadioDirectory radio,
    required SpokenDirectory spoken,
    required AudioFilterOptions filters,
  }) => Column(
    children: <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        child: Row(
          children: <Widget>[
            _tabButton(0, Icons.radio_outlined, 'Radio'),
            const SizedBox(width: 6),
            _tabButton(1, Icons.headphones_outlined, 'News Briefs'),
            const SizedBox(width: 6),
            _tabButton(2, Icons.podcasts_outlined, 'Podcasts'),
          ],
        ),
      ),
      Expanded(
        child: PageView(
          controller: _pages,
          onPageChanged: (index) => setState(() => _tab = index),
          children: <Widget>[
            TickerMode(
              enabled: _tab == 0,
              child: RadioScreen(
                country: widget.country,
                key: ValueKey(widget.country),
                directory: radio,
                player: widget.player,
                favoriteList: _favorites(radio, spoken),
                filters: filters,
              ),
            ),

            TickerMode(
              enabled: _tab == 1,
              child: SpokenScreen(
                briefings: true, newsCountry: widget.newsCountry, cities: widget.cities, province: widget.province,
                country: widget.country,
                key: ValueKey(widget.country),
                directory: spoken,
                player: widget.player,
                favoriteList: _favorites(radio, spoken),
                filters: filters,
              ),
            ),

            TickerMode(
              enabled: _tab == 2,
              child: SpokenScreen(
                briefings: false,
                directory: spoken,
                player: widget.player,
                favoriteList: _favorites(radio, spoken),
                filters: filters,
              ),
            ),
          ].map((child) => _AudioPage(child: child)).toList(),
        ),
      ),
    ],
  );

  Widget _tabButton(int index, IconData icon, String label) {
    final bool active = _tab == index;
    return Expanded(
      child: Material(
        color: active ? const Color(0xFF111111) : const Color(0xFF151515),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: active ? QuickiesColors.red : const Color(0xFF343434),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            if ((_tab - index).abs() > 1) {
              _pages.jumpToPage(index);
            } else {
              _pages.animateToPage(
                index,
                duration: const Duration(milliseconds: 190),
                curve: Curves.easeOut,
              );
            }
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 62),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  icon,
                  size: 22,
                  color: active ? QuickiesColors.red : QuickiesColors.muted,
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active ? QuickiesColors.red : QuickiesColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _favorites(RadioDirectory radio, SpokenDirectory spoken) =>
      AudioFavorites(radio: radio, spoken: spoken, player: widget.player);
}

class _AudioPage extends StatefulWidget {
  const _AudioPage({required this.child});
  final Widget child;
  @override
  State<_AudioPage> createState() => _AudioPageState();
}

class _AudioPageState extends State<_AudioPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
