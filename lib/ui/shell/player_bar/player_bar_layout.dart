/// @docImport 'package:nordplayer/ui/shell/player_bar/player_bar.dart';
library;

import 'package:nordplayer/core/layout/layout.dart';

/// Dockable widget types available inside the [PlayerBar].
enum PlayerBarWidgetType(final String label) {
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
  nowPlaying('Now Playing');

  static PlayerBarWidgetType? tryFromName(String name) =>
      values.where((v) => v.name == name).firstOrNull;
}

/// Default Nordplayer player bar layout:
/// - Left (2fr): Album Art + Track Info (Title, Artist)
/// - Center (4fr): Playback control buttons above Progress Bar
/// - Right (2fr): Volume slider and Now Playing toggle aligned right
const LayoutNode defaultPlayerBarLayout = SplitContainer(
  id: 'pb_root',
  name: 'Player Bar',
  axis: .horizontal,
  spacing: 16.0,
  padding: .only(left: 16.0, right: 12.0),
  children: [
    SplitContainer(
      id: 'pb_left',
      name: 'Track Section',
      size: FlexSize(2.0),
      bounds: LayoutBounds(minWidth: 140.0),
      axis: .horizontal,
      spacing: 12.0,
      children: [
        GroupContainer(
          id: 'pb_album_art',
          name: 'Album Art',
          size: FitContentSize(),
          bounds: LayoutBounds(maxWidth: 68.0),
          axis: .vertical,
          padding: .symmetric(vertical: 8.0),
          items: [LayoutWidgetItem(id: 'pb_w_album_art', type: 'albumArt')],
        ),
        GroupContainer(
          id: 'pb_track_meta',
          name: 'Track Info',
          size: FlexSize(1.0),
          axis: .vertical,
          crossAlignment: .start,
          items: [
            LayoutWidgetItem(id: 'pb_w_track_title', type: 'trackTitle'),
            LayoutWidgetItem(id: 'pb_w_track_artist', type: 'trackArtist'),
          ],
        ),
      ],
    ),
    SplitContainer(
      id: 'pb_center',
      name: 'Center Section',
      size: FlexSize(4.0),
      bounds: LayoutBounds(minWidth: 200.0),
      axis: .vertical,
      padding: .symmetric(vertical: 4.0),
      children: [
        GroupContainer(
          id: 'pb_controls',
          name: 'Playback Controls',
          size: FlexSize(1.4),
          bounds: LayoutBounds(minHeight: 28.0),
          crossAlignment: .end,
          spacing: 0.0,
          items: [
            LayoutWidgetItem(id: 'pb_w_shuffle', type: 'shuffle'),
            LayoutWidgetItem(id: 'pb_w_previous', type: 'previous'),
            LayoutWidgetItem(id: 'pb_w_play_pause', type: 'playPause'),
            LayoutWidgetItem(id: 'pb_w_next', type: 'next'),
            LayoutWidgetItem(id: 'pb_w_repeat', type: 'repeat'),
          ],
        ),
        GroupContainer(
          id: 'pb_progress',
          name: 'Progress Section',
          size: FlexSize(1.0),
          bounds: LayoutBounds(minHeight: 20.0),
          items: [LayoutWidgetItem(id: 'pb_w_progress', type: 'progressBar')],
        ),
      ],
    ),
    GroupContainer(
      id: 'pb_right',
      name: 'Right Section',
      size: FlexSize(2.0),
      bounds: LayoutBounds(minWidth: 120.0),
      mainAlignment: .end,
      spacing: 8.0,
      items: [
        LayoutWidgetItem(id: 'pb_w_volume', type: 'volumeSlider'),
        LayoutWidgetItem(id: 'pb_w_now_playing', type: 'nowPlaying'),
      ],
    ),
  ],
);
