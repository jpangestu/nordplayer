import 'package:nordplayer/core/layout/layout.dart';

/// Dockable widget types available inside the Now Playing view.
enum NowPlayingWidgetType(final String label) {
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

  static NowPlayingWidgetType? tryFromName(String name) =>
      values.where((v) => v.name == name).firstOrNull;
}

/// Default Nordplayer Now Playing layout:
/// - Window Controls (`34px` fixed range): top-right window caption buttons
/// - Body: player column (artwork + metadata + progress + transport), lyrics pane, and
///   bottom-right close button
const LayoutNode defaultNowPlayingLayout = SplitContainer(
  id: 'np_root',
  name: 'Now Playing',
  size: FlexSize(1.0),
  axis: .vertical,
  children: [
    GroupContainer(
      id: 'np_window_controls',
      name: 'Window Controls',
      size: FlexSize(0.08),
      bounds: LayoutBounds(minHeight: 34.0, maxHeight: 34.0),
      axis: .horizontal,
      mainAlignment: .end,
      crossAlignment: .center,
      items: [LayoutWidgetItem(id: 'np_w_window_controls', type: 'windowControls')],
    ),
    SplitContainer(
      id: 'np_body',
      name: 'Body',
      size: FlexSize(1.92),
      axis: .horizontal,
      mainAlignment: .center,
      spacing: 24.0,
      padding: .only(left: 24.0),
      children: [
        SplitContainer(
          id: 'np_player',
          name: 'Player Column',
          size: FlexSize(4.0),
          bounds: LayoutBounds(minWidth: 270.0),
          axis: .vertical,
          mainAlignment: .center,
          crossAlignment: .center,
          spacing: 24.0,
          padding: .only(bottom: 24.0),
          children: [
            GroupContainer(
              id: 'np_artwork',
              name: 'Artwork',
              size: FitContentSize(),
              bounds: LayoutBounds(maxWidth: 420.0, maxHeight: 420.0),
              axis: .vertical,
              mainAlignment: .center,
              crossAlignment: .center,
              items: [LayoutWidgetItem(id: 'np_w_album_art', type: 'albumArt')],
            ),
            SplitContainer(
              id: 'np_controls',
              name: 'Controls',
              size: FitContentSize(),
              bounds: LayoutBounds(maxWidth: 420.0),
              axis: .vertical,
              mainAlignment: .center,
              spacing: 12.0,
              children: [
                GroupContainer(
                  id: 'np_track_meta',
                  name: 'Track Info',
                  size: FitContentSize(),
                  axis: .vertical,
                  mainAlignment: .center,
                  crossAlignment: .start,
                  items: [
                    LayoutWidgetItem(id: 'np_w_track_title', type: 'trackTitle'),
                    LayoutWidgetItem(id: 'np_w_track_artist', type: 'trackArtist'),
                  ],
                ),
                GroupContainer(
                  id: 'np_progress',
                  name: 'Progress',
                  size: FitContentSize(),
                  axis: .horizontal,
                  mainAlignment: .center,
                  crossAlignment: .center,
                  items: [LayoutWidgetItem(id: 'np_w_progress', type: 'progressBar')],
                ),
                SplitContainer(
                  id: 'np_transport_row',
                  name: 'Transport Row',
                  size: FitContentSize(),
                  axis: .horizontal,
                  mainAlignment: .center,
                  crossAlignment: .center,
                  children: [
                    GroupContainer(
                      id: 'np_volume',
                      name: 'Volume',
                      size: FlexSize(1.0),
                      axis: .horizontal,
                      mainAlignment: .start,
                      crossAlignment: .center,
                      spacing: 8.0,
                      items: [LayoutWidgetItem(id: 'np_w_hover_volume', type: 'hoverVolume')],
                    ),
                    GroupContainer(
                      id: 'np_transport',
                      name: 'Playback Controls',
                      size: FlexSize(6.0),
                      axis: .horizontal,
                      mainAlignment: .center,
                      crossAlignment: .center,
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
                      axis: .horizontal,
                      mainAlignment: .end,
                      crossAlignment: .center,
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
          axis: .vertical,
          mainAlignment: .center,
          crossAlignment: .stretch,
          padding: .symmetric(vertical: 24.0),
          items: [LayoutWidgetItem(id: 'np_w_lyrics', type: 'lyrics')],
        ),
        GroupContainer(
          id: 'np_close',
          name: 'Close',
          size: FitContentSize(),
          axis: .horizontal,
          mainAlignment: .end,
          crossAlignment: .end,
          padding: .only(right: 12.0, bottom: 16.0),
          items: [LayoutWidgetItem(id: 'np_w_close', type: 'closeNowPlaying')],
        ),
      ],
    ),
  ],
);
