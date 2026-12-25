import 'package:material_ui/material_ui.dart' show EdgeInsets;
import 'package:nordplayer/core/layout/layout.dart';

/// Dockable widget types available inside the Now Playing view.
enum const NowPlayingWidgetType(final String label) {
  albumArt('Album Art'),
  trackTitle('Title'),
  trackArtist('Artist'),
  trackAlbum('Album'),
  favorite('Favorite'),
  shuffle('Shuffle'),
  previous('Previous'),
  playPause('Play / Pause'),
  next('Next'),
  repeat('Repeat'),
  progressBar('Progress Bar'),
  volumeSlider('Volume'),
  hoverVolume('Hover Volume'),
  lyricsToggle('Lyrics Toggle'),
  lyrics('Lyrics'),
  closeNowPlaying('Close Now Playing'),
  windowControls('Window Controls'),
  performanceIndicator('Performance Readout');

  static NowPlayingWidgetType? tryFromName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }
}

/// Default Nordplayer Now Playing layout:
/// - Window Controls (`maxHeight: 34.0`): top-right window caption buttons
/// - Body (1fr): player column (artwork + metadata + progress + transport), lyrics pane, and
///   bottom-right close button
const LayoutNode defaultNowPlayingLayout = SplitContainer(
  id: 'np_root',
  name: 'Now Playing',
  size: FlexSize(1.0),
  axis: LayoutAxis.vertical,
  children: [
    GroupContainer(
      id: 'np_window_controls',
      name: 'Window Controls',
      size: FlexSize(1.0),
      bounds: LayoutBounds(maxHeight: 34.0),
      axis: LayoutAxis.horizontal,
      mainAlignment: LayoutAlign.end,
      crossAlignment: LayoutCrossAlign.center,
      items: [LayoutWidgetItem(id: 'np_w_window_controls', type: 'windowControls')],
    ),
    SplitContainer(
      id: 'np_body',
      name: 'Body',
      size: FlexSize(1.0),
      axis: LayoutAxis.horizontal,
      mainAlignment: LayoutAlign.center,
      spacing: 24.0,
      padding: EdgeInsets.only(left: 24.0),
      children: [
        SplitContainer(
          id: 'np_player',
          name: 'Player Column',
          size: FlexSize(4.0),
          bounds: LayoutBounds(minWidth: 270.0),
          axis: LayoutAxis.vertical,
          mainAlignment: LayoutAlign.center,
          crossAlignment: LayoutCrossAlign.center,
          spacing: 24.0,
          padding: EdgeInsets.only(bottom: 24.0),
          children: [
            GroupContainer(
              id: 'np_artwork',
              name: 'Artwork',
              size: FlexSize(1.0),
              bounds: LayoutBounds(maxWidth: 420.0, maxHeight: 420.0),
              axis: LayoutAxis.vertical,
              mainAlignment: LayoutAlign.center,
              crossAlignment: LayoutCrossAlign.center,
              items: [LayoutWidgetItem(id: 'np_w_album_art', type: 'albumArt')],
            ),
            SplitContainer(
              id: 'np_controls',
              name: 'Controls',
              size: FitContentSize(),
              bounds: LayoutBounds(maxWidth: 420.0),
              axis: LayoutAxis.vertical,
              mainAlignment: LayoutAlign.center,
              spacing: 12.0,
              children: [
                GroupContainer(
                  id: 'np_track_meta',
                  name: 'Track Info',
                  size: FitContentSize(),
                  axis: LayoutAxis.vertical,
                  mainAlignment: LayoutAlign.center,
                  crossAlignment: LayoutCrossAlign.start,
                  items: [
                    LayoutWidgetItem(id: 'np_w_track_title', type: 'trackTitle'),
                    LayoutWidgetItem(id: 'np_w_track_artist', type: 'trackArtist'),
                  ],
                ),
                GroupContainer(
                  id: 'np_progress',
                  name: 'Progress',
                  size: FitContentSize(),
                  axis: LayoutAxis.horizontal,
                  mainAlignment: LayoutAlign.center,
                  crossAlignment: LayoutCrossAlign.center,
                  items: [LayoutWidgetItem(id: 'np_w_progress', type: 'progressBar')],
                ),
                SplitContainer(
                  id: 'np_transport_row',
                  name: 'Transport Row',
                  size: FitContentSize(),
                  axis: LayoutAxis.horizontal,
                  mainAlignment: LayoutAlign.center,
                  crossAlignment: LayoutCrossAlign.center,
                  children: [
                    GroupContainer(
                      id: 'np_volume',
                      name: 'Volume',
                      size: FlexSize(1.0),
                      axis: LayoutAxis.horizontal,
                      mainAlignment: LayoutAlign.start,
                      crossAlignment: LayoutCrossAlign.center,
                      spacing: 8.0,
                      items: [LayoutWidgetItem(id: 'np_w_hover_volume', type: 'hoverVolume')],
                    ),
                    GroupContainer(
                      id: 'np_transport',
                      name: 'Playback Controls',
                      size: FlexSize(6.0),
                      axis: LayoutAxis.horizontal,
                      mainAlignment: LayoutAlign.center,
                      crossAlignment: LayoutCrossAlign.center,
                      items: [
                        LayoutWidgetItem(id: 'np_w_shuffle', type: 'shuffle'),
                        LayoutWidgetItem(id: 'np_w_previous', type: 'previous'),
                        LayoutWidgetItem(id: 'np_w_play_pause', type: 'playPause'),
                        LayoutWidgetItem(id: 'np_w_next', type: 'next'),
                        LayoutWidgetItem(id: 'np_w_repeat', type: 'repeat'),
                      ],
                    ),
                    GroupContainer(
                      id: 'np_lyrics_toggle',
                      name: 'Lyrics Toggle',
                      size: FlexSize(1.0),
                      axis: LayoutAxis.horizontal,
                      mainAlignment: LayoutAlign.end,
                      crossAlignment: LayoutCrossAlign.center,
                      items: [LayoutWidgetItem(id: 'np_w_lyrics_toggle', type: 'lyricsToggle')],
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        GroupContainer(
          id: 'np_lyrics',
          name: 'Lyrics Pane',
          size: FlexSize(6.0),
          axis: LayoutAxis.vertical,
          mainAlignment: LayoutAlign.center,
          crossAlignment: LayoutCrossAlign.stretch,
          padding: EdgeInsets.only(bottom: 24.0),
          items: [LayoutWidgetItem(id: 'np_w_lyrics', type: 'lyrics')],
        ),
        GroupContainer(
          id: 'np_close',
          name: 'Close',
          size: FitContentSize(),
          axis: LayoutAxis.horizontal,
          mainAlignment: LayoutAlign.end,
          crossAlignment: LayoutCrossAlign.end,
          padding: EdgeInsets.only(right: 16.0, bottom: 16.0),
          items: [LayoutWidgetItem(id: 'np_w_close', type: 'closeNowPlaying')],
        ),
      ],
    ),
  ],
);
