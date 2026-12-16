import Foundation
import SwiftUI

public enum L10n {
    public static func tr(_ key: String, _ args: CVarArg...) -> String {
        let lang = LocaleHelper.getPreferredLanguage()
        let bundle: Bundle
        if let path = Bundle.main.path(forResource: lang, ofType: "lproj"),
           let langBundle = Bundle(path: path) {
            bundle = langBundle
        } else if let fallbackPath = Bundle.main.path(forResource: "en", ofType: "lproj"),
                  let fallbackBundle = Bundle(path: fallbackPath) {
            bundle = fallbackBundle
        } else {
            bundle = Bundle.main
        }

        let format = bundle.localizedString(forKey: key, value: key, table: nil)
        if args.isEmpty {
            return format
        }
        return String(format: format, locale: Locale(identifier: lang), arguments: args)
    }

    // MARK: - Navigation & Tabs
    public static var tabHome: String { tr("tab_home") }
    public static var tabMovies: String { tr("tab_movies") }
    public static var tabSeries: String { tr("tab_series") }
    public static var tabSearch: String { tr("tab_search") }
    public static var tabLibrary: String { tr("tab_library") }

    // MARK: - Home Screen
    public static var continueWatching: String { tr("continue_watching") }
    public static var trendingNow: String { tr("trending_now") }
    public static var popularMovies: String { tr("popular_movies") }
    public static var popularSeries: String { tr("popular_series") }
    public static var actionAdventure: String { tr("action_adventure") }
    public static var animationAnime: String { tr("animation_anime") }
    public static var loadingMovies: String { tr("loading_movies") }
    public static var failedLoadMovies: String { tr("failed_load_movies") }
    public static var checkConnectionHint: String { tr("check_connection_hint") }
    public static var tryAgain: String { tr("try_again") }
    public static var settings: String { tr("settings") }
    public static var play: String { tr("play") }
    public static var detail: String { tr("detail") }
    public static func remainingMinutes<T: BinaryInteger>(_ mins: T) -> String { tr("remaining_minutes", Int(mins)) }

    // MARK: - Movies Screen
    public static var movies: String { tr("movies") }
    public static var sortPopular: String { tr("sort_popular") }
    public static var sortLatest: String { tr("sort_latest") }
    public static var sortTopRated: String { tr("sort_top_rated") }
    public static var genreAll: String { tr("genre_all") }
    public static var noMoviesFound: String { tr("no_movies_found") }

    // MARK: - Series Screen
    public static var series: String { tr("series") }
    public static var noSeriesFound: String { tr("no_series_found") }

    // MARK: - Search Screen
    public static var search: String { tr("search") }
    public static var searchPlaceholder: String { tr("search_placeholder") }
    public static var searchHint: String { tr("search_hint") }
    public static func noResultsFor(_ query: String) -> String { tr("no_results_for", query) }
    public static var badgeFilm: String { tr("badge_film") }
    public static var badgeSeries: String { tr("badge_series") }

    // MARK: - Detail Screen
    public static var loading: String { tr("loading") }
    public static var watchNow: String { tr("watch_now") }
    public static func openingSession<T: BinaryInteger>(_ seconds: T) -> String { tr("opening_session", Int(seconds)) }
    public static var processing: String { tr("processing") }
    public static var download: String { tr("download") }
    public static var downloading: String { tr("downloading") }
    public static var downloaded: String { tr("downloaded") }
    public static var downloadQueuedNotice: String { tr("download_queued_notice") }
    public static var overview: String { tr("overview") }
    public static var episodes: String { tr("episodes") }
    public static var seasons: String { tr("seasons") }
    public static func seasonNumber<T: BinaryInteger>(_ num: T) -> String { tr("season_number", Int(num)) }
    public static func episodeBadge<T: BinaryInteger>(_ ep: T) -> String { tr("episode_badge", Int(ep)) }
    public static var cast: String { tr("cast") }
    public static var similarRecommendations: String { tr("similar_recommendations") }
    public static var failedLoadDetail: String { tr("failed_load_detail") }

    // MARK: - Subtitles & Audio
    public static var audioAndSubtitles: String { tr("audio_and_subtitles") }
    public static var subtitleTracks: String { tr("subtitle_tracks") }
    public static var subtitlesOff: String { tr("subtitles_off") }
    public static var defaultSubtitle: String { tr("default_subtitle") }
    public static var subdlSubtitles: String { tr("subdl_subtitles") }
    public static var searchingSubdl: String { tr("searching_subdl") }
    public static var noSubdlFound: String { tr("no_subdl_found") }
    public static var searchSubdlManual: String { tr("search_subdl_manual") }
    public static var subdlSearchButton: String { tr("subdl_search_button") }
    public static var subdlSearchPlaceholder: String { tr("subdl_search_placeholder") }
    public static var subdlSectionHeader: String { tr("subdl_section_header") }
    public static var subdlSectionFooter: String { tr("subdl_section_footer") }
    public static var subdlKeyMode: String { tr("subdl_key_mode") }
    public static var subdlModeDefault: String { tr("subdl_mode_default") }
    public static var subdlModeCustom: String { tr("subdl_mode_custom") }
    public static func subdlDefaultKeyActive(_ masked: String) -> String { tr("subdl_default_key_active", masked) }
    public static var subdlCustomKeyLabel: String { tr("subdl_custom_key_label") }
    public static var subdlCustomKeyPlaceholder: String { tr("subdl_custom_key_placeholder") }
    public static var subdlSaveKey: String { tr("subdl_save_key") }
    public static var subdlResetKey: String { tr("subdl_reset_key") }
    public static var subdlKeySaved: String { tr("subdl_key_saved") }
    public static var done: String { tr("done") }
    public static var close: String { tr("close") }

    // MARK: - Player
    public static var skipIntro: String { tr("skip_intro") }
    public static var nextEpisode: String { tr("next_episode") }
    public static var playNextEpisode: String { tr("play_next_episode") }
    public static func nextEpisodeIn<T: BinaryInteger>(_ sec: T) -> String { tr("next_episode_in", Int(sec)) }
    public static var forward10s: String { tr("forward_10s") }
    public static var rewind10s: String { tr("rewind_10s") }
    public static var failedToPlay: String { tr("failed_to_play") }
    public static var speed: String { tr("speed") }

    // MARK: - Library Screen
    public static var myLibrary: String { tr("my_library") }
    public static var watchHistory: String { tr("watch_history") }
    public static var offlineDownloads: String { tr("offline_downloads") }
    public static var noHistoryTitle: String { tr("no_history_title") }
    public static var noHistoryDesc: String { tr("no_history_desc") }
    public static var noDownloadTitle: String { tr("no_download_title") }
    public static var noDownloadDesc: String { tr("no_download_desc") }
    public static var clearAll: String { tr("clear_all") }
    public static var historyCompleted: String { tr("history_completed") }
    public static func historyRemaining<T: BinaryInteger>(_ mins: T) -> String { tr("history_remaining", Int(mins)) }
    public static func downloadProgress<A: BinaryInteger, B: BinaryInteger, C: BinaryInteger>(_ curr: A, _ total: B, _ pct: C) -> String {
        tr("download_progress_format", Int(curr), Int(total), Int(pct))
    }
    public static var downloadPreparing: String { tr("download_preparing") }
    public static func downloadFailed(_ err: String) -> String { tr("download_failed_format", err) }
    public static var downloadPaused: String { tr("download_paused") }
    public static var delete: String { tr("delete") }
    public static var clearAllDownloadsTitle: String { tr("clear_all_downloads_title") }
    public static var clearAllDownloadsMessageBoth: String { tr("clear_all_downloads_message_both") }
    public static var clearAllDownloadsMessageMovies: String { tr("clear_all_downloads_message_movies") }
    public static var clearAllDownloadsMessageSeries: String { tr("clear_all_downloads_message_series") }
    public static var deleteDownloadTitle: String { tr("delete_download_title") }
    public static func deleteDownloadMessage(_ title: String) -> String { tr("delete_download_message", title) }

    // MARK: - Settings Screen
    public static var settingsTitle: String { tr("settings_title") }
    public static var serverUrl: String { tr("server_url") }
    public static var test: String { tr("test") }
    public static var testing: String { tr("testing") }
    public static var saveUrl: String { tr("save_url") }
    public static var resetDefault: String { tr("reset_default") }
    public static var networkDohHeader: String { tr("network_doh_header") }
    public static var networkDohFooter: String { tr("network_doh_footer") }
    public static var dnsGoogle: String { tr("dns_google") }
    public static var dnsCloudflare: String { tr("dns_cloudflare") }
    public static var dnsAdguard: String { tr("dns_adguard") }
    public static var dnsSystem: String { tr("dns_system") }
    public static var deviceIdentityHeader: String { tr("device_identity_header") }
    public static var deviceSessionId: String { tr("device_session_id") }
    public static var subtitleAppearanceHeader: String { tr("subtitle_appearance_header") }
    public static var adjustSubtitlePosition: String { tr("adjust_subtitle_position") }
    public static var subtitleTextSize: String { tr("subtitle_text_size") }
    public static var sizeSmall: String { tr("size_small") }
    public static var sizeMedium: String { tr("size_medium") }
    public static var sizeLarge: String { tr("size_large") }
    public static var sizeExtraLarge: String { tr("size_extra_large") }
    public static var subtitleTextColor: String { tr("subtitle_text_color") }
    public static var subtitleBoxBg: String { tr("subtitle_box_bg") }
    public static var boxTransparent: String { tr("box_transparent") }
    public static var boxBlack50: String { tr("box_black_50") }
    public static var boxBlack75: String { tr("box_black_75") }
    public static var boxBlackSolid: String { tr("box_black_solid") }
    public static var storageCacheHeader: String { tr("storage_cache_header") }
    public static var clearCache: String { tr("clear_cache") }
    public static var cacheCleared: String { tr("cache_cleared") }
    public static var aboutHeader: String { tr("about_header") }
    public static var appVersion: String { tr("app_version") }
    public static var madeBy: String { tr("made_by") }
    public static var targetDevice: String { tr("target_device") }
    public static var targetDeviceVal: String { tr("target_device_val") }
    public static func connectedStatus<A: BinaryInteger, B: BinaryInteger>(_ code: A, _ ms: B) -> String {
        tr("connected_status", Int(code), Int(ms))
    }
    public static func failedStatus(_ err: String) -> String { tr("failed_status", err) }

    // MARK: - Subtitle Position Editor
    public static var positionEditorTitle: String { tr("position_editor_title") }
    public static var previewArea: String { tr("preview_area") }
    public static var previewSampleText: String { tr("preview_sample_text") }
    public static var editorInstructions: String { tr("editor_instructions") }
    public static var resetPosition: String { tr("reset_position") }
    public static var saveAndDone: String { tr("save_and_done") }
    public static var back: String { tr("back") }
    public static var save: String { tr("save") }
    public static var cancel: String { tr("cancel") }
    public static var centerPosition: String { tr("center_position") }
    public static var discardChangesTitle: String { tr("discard_changes_title") }
    public static var discardChangesMessage: String { tr("discard_changes_message") }
    public static var discard: String { tr("discard") }
    public static var continueEditing: String { tr("continue_editing") }

    // MARK: - Player Customization
    public static var playerBackgroundColor: String { tr("player_background_color") }
    public static var subtitleBoxBackground: String { tr("subtitle_box_bg") }
    public static var customColor: String { tr("custom_color") }
    public static var customColorWithOpacity: String { tr("custom_color_with_opacity") }
    public static var recentCustomColors: String { tr("recent_custom_colors") }
    public static var subtitlePosition: String { tr("subtitle_position") }
    public static var adjustSubtitlePositionInVideo: String { tr("adjust_subtitle_position_in_video") }
    public static var resetAppearanceDefault: String { tr("reset_appearance_default") }
    public static var subtitleTabTracks: String { tr("subtitle_tab_tracks") }
    public static var subtitleTabAppearance: String { tr("subtitle_tab_appearance") }

    // MARK: - IDLIX Account & Auth
    public static var accountTitle: String { tr("account_title") }
    public static var accountSectionHeader: String { tr("account_section_header") }
    public static var accountSignInHeader: String { tr("account_sign_in_header") }
    public static var accountGuestMode: String { tr("account_guest_mode") }
    public static var accountGuestSubtitle: String { tr("account_guest_subtitle") }
    public static func accountSignedInAs(_ name: String) -> String { tr("account_signed_in_as", name) }
    public static var accountBenefit1080p: String { tr("account_benefit_1080p") }
    public static var accountBenefitLimits: String { tr("account_benefit_limits") }
    public static var accountIdentifierLabel: String { tr("account_identifier_label") }
    public static var accountIdentifierPlaceholder: String { tr("account_identifier_placeholder") }
    public static var accountPasswordLabel: String { tr("account_password_label") }
    public static var accountPasswordPlaceholder: String { tr("account_password_placeholder") }
    public static var accountSignIn: String { tr("account_sign_in") }
    public static var accountManage: String { tr("account_manage") }
    public static var accountSignInQuickAction: String { tr("account_sign_in_quick_action") }
    public static var accountRefresh: String { tr("account_refresh") }
    public static var accountSignOut: String { tr("account_sign_out") }
    public static var accountSignOutAll: String { tr("account_sign_out_all") }
    public static var accountActiveSessions: String { tr("account_active_sessions") }
    public static var accountNoActiveSessions: String { tr("account_no_active_sessions") }
    public static var accountCurrentDevice: String { tr("account_current_device") }
    public static var accountRevoke: String { tr("account_revoke") }
    public static var accountSignOutOthers: String { tr("account_sign_out_others") }
    public static var accountDeviceLimitTitle: String { tr("account_device_limit_title") }
    public static func accountDeviceLimitMessage(_ current: Int, _ limit: Int) -> String {
        tr("account_device_limit_message", current, limit)
    }
    public static var accountReplaceSession: String { tr("account_replace_session") }

    // MARK: - Playback Speed
    public static var playbackSpeedTitle: String { tr("playback_speed_title") }
    public static var playbackSpeedSlow: String { tr("playback_speed_slow") }
    public static var playbackSpeedNormal: String { tr("playback_speed_normal") }
    public static var playbackSpeedFast: String { tr("playback_speed_fast") }

    // MARK: - Volume Boost
    public static var volumeBoostTitle: String { tr("volume_boost_title") }
    public static var volumeBoostNormal: String { tr("volume_boost_normal") }
    public static var volumeBoostMax: String { tr("volume_boost_max") }

    // MARK: - Offline Files Export
    public static func downloadExporting(_ percent: Int) -> String { tr("download_exporting", percent) }
    public static var downloadMissingFile: String { tr("download_missing_file") }
    public static var showInFiles: String { tr("show_in_files") }
    public static var redownload: String { tr("redownload") }
}
