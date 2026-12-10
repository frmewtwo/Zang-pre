import 'package:flutter/material.dart';
import 'package:ming_cute_icons/ming_cute_icons.dart';

/// Filled counterparts for shared mobile controls that accept Material icons.
/// Callers can also supply a MingCute icon or a custom provider glyph directly.
IconData mingCuteIcon(IconData icon) => switch (icon) {
  Icons.add_rounded => MingCuteIcons.mgc_add_line,
  Icons.add_circle_outline_rounded => MingCuteIcons.mgc_add_circle_fill,
  Icons.remove_rounded => MingCuteIcons.mgc_subtract_line,
  Icons.remove_circle_outline_rounded => MingCuteIcons.mgc_minus_circle_fill,
  Icons.arrow_back_ios_new ||
  Icons.arrow_back_ios_new_rounded ||
  Icons.chevron_left_rounded ||
  Icons.chevron_left => MingCuteIcons.mgc_left_line,
  Icons.arrow_back ||
  Icons.arrow_back_rounded => MingCuteIcons.mgc_arrow_left_line,
  Icons.arrow_forward_rounded => MingCuteIcons.mgc_arrow_right_line,
  Icons.chevron_right_rounded ||
  Icons.chevron_right => MingCuteIcons.mgc_right_line,
  Icons.expand_more_rounded ||
  Icons.keyboard_arrow_down_rounded => MingCuteIcons.mgc_down_line,
  Icons.keyboard_arrow_up_rounded => MingCuteIcons.mgc_up_line,
  Icons.keyboard_double_arrow_right_rounded =>
    MingCuteIcons.mgc_arrows_right_line,
  Icons.arrow_outward_rounded ||
  Icons.open_in_new_rounded => MingCuteIcons.mgc_external_link_fill,
  Icons.close_rounded => MingCuteIcons.mgc_close_line,
  Icons.autorenew_rounded ||
  Icons.restart_alt_rounded ||
  Icons.refresh_rounded => MingCuteIcons.mgc_refresh_1_line,
  Icons.menu_rounded => MingCuteIcons.mgc_menu_line,
  Icons.check || Icons.check_rounded => MingCuteIcons.mgc_check_line,
  Icons.check_circle_outline ||
  Icons.check_circle_rounded ||
  Icons.published_with_changes_rounded ||
  Icons.check_circle_outline_rounded => MingCuteIcons.mgc_check_circle_fill,
  Icons.history_outlined ||
  Icons.history_rounded ||
  Icons.restore_rounded => MingCuteIcons.mgc_clock_2_fill,
  Icons.timer_outlined ||
  Icons.timer_rounded ||
  Icons.update_rounded => MingCuteIcons.mgc_time_fill,
  Icons.hourglass_bottom_rounded ||
  Icons.timelapse_rounded => MingCuteIcons.mgc_sandglass_fill,
  Icons.search || Icons.search_rounded => MingCuteIcons.mgc_search_2_fill,
  Icons.search_off_rounded => MingCuteIcons.mgc_search_3_fill,
  Icons.filter_list_rounded ||
  Icons.filter_list_outlined => MingCuteIcons.mgc_filter_fill,
  Icons.tune_rounded => MingCuteIcons.mgc_filter_2_fill,
  Icons.filter_list_off_rounded => MingCuteIcons.mgc_filter_3_fill,
  Icons.more_horiz_rounded => MingCuteIcons.mgc_more_1_fill,
  Icons.more_vert_rounded => MingCuteIcons.mgc_more_2_fill,
  Icons.download_outlined ||
  Icons.download_rounded ||
  Icons.file_download_outlined => MingCuteIcons.mgc_download_2_fill,
  Icons.downloading_outlined ||
  Icons.downloading_rounded => MingCuteIcons.mgc_download_3_fill,
  Icons.notifications_none_rounded ||
  Icons.notifications_rounded ||
  Icons.notifications_outlined => MingCuteIcons.mgc_notification_fill,
  Icons.notifications_active_rounded =>
    MingCuteIcons.mgc_notification_newdot_fill,
  Icons.notifications_off_rounded => MingCuteIcons.mgc_notification_off_fill,
  Icons.person_outline_rounded ||
  Icons.person_outline ||
  Icons.person_rounded => MingCuteIcons.mgc_user_3_fill,
  Icons.group_rounded ||
  Icons.groups_2_outlined ||
  Icons.people_outline_rounded => MingCuteIcons.mgc_group_3_fill,
  Icons.manage_accounts_outlined => MingCuteIcons.mgc_user_setting_fill,
  Icons.extension_outlined ||
  Icons.extension_rounded => MingCuteIcons.mgc_plugin_fill,
  Icons.play_arrow_rounded => MingCuteIcons.mgc_play_fill,
  Icons.play_circle_outline ||
  Icons.smart_display_outlined ||
  Icons.play_circle_filled_rounded ||
  Icons.play_circle_outline_rounded => MingCuteIcons.mgc_play_circle_fill,
  Icons.pause_rounded => MingCuteIcons.mgc_pause_fill,
  Icons.pause_circle_outline_rounded => MingCuteIcons.mgc_pause_circle_fill,
  Icons.skip_next_outlined ||
  Icons.skip_next ||
  Icons.skip_next_rounded => MingCuteIcons.mgc_skip_forward_fill,
  Icons.skip_previous_rounded => MingCuteIcons.mgc_skip_previous_fill,
  Icons.forward_10 => MingCuteIcons.mgc_rewind_forward_10_fill,
  Icons.fast_forward_rounded ||
  Icons.fast_forward_outlined => MingCuteIcons.mgc_fast_forward_fill,
  Icons.fullscreen_rounded ||
  Icons.fit_screen_outlined ||
  Icons.crop_free_rounded ||
  Icons.fit_screen_rounded ||
  Icons.fullscreen ||
  Icons.open_in_full_rounded => MingCuteIcons.mgc_fullscreen_fill,
  Icons.close_fullscreen_rounded => MingCuteIcons.mgc_fullscreen_exit_fill,
  Icons.screen_rotation ||
  Icons.screen_rotation_outlined ||
  Icons.screen_rotation_rounded => MingCuteIcons.mgc_rotate_to_horizontal_fill,
  Icons.screen_lock_portrait_outlined =>
    MingCuteIcons.mgc_rotate_to_vertical_fill,
  Icons.volume_up_rounded => MingCuteIcons.mgc_volume_fill,
  Icons.volume_off_rounded => MingCuteIcons.mgc_volume_off_fill,
  Icons.subtitles_outlined ||
  Icons.subtitles_rounded => MingCuteIcons.mgc_subtitle_fill,
  Icons.surround_sound_outlined ||
  Icons.headphones_outlined => MingCuteIcons.mgc_headphone_fill,
  Icons.bookmark_border_rounded ||
  Icons.bookmark_rounded => MingCuteIcons.mgc_bookmark_fill,
  Icons.playlist_add_check_rounded => MingCuteIcons.mgc_playlist_fill,
  Icons.menu_book_rounded ||
  Icons.menu_book_outlined => MingCuteIcons.mgc_book_2_fill,
  Icons.auto_stories_rounded ||
  Icons.auto_stories_outlined => MingCuteIcons.mgc_book_6_fill,
  Icons.ios_share_rounded ||
  Icons.share_rounded => MingCuteIcons.mgc_share_forward_fill,
  Icons.public_rounded ||
  Icons.language_outlined ||
  Icons.language_rounded => MingCuteIcons.mgc_earth_fill,
  Icons.star_outline_rounded ||
  Icons.star_rounded => MingCuteIcons.mgc_star_fill,
  Icons.favorite_border_rounded ||
  Icons.favorite_rounded => MingCuteIcons.mgc_heart_fill,
  Icons.chat_bubble_outline_rounded ||
  Icons.forum_outlined => MingCuteIcons.mgc_message_3_fill,
  Icons.edit_rounded => MingCuteIcons.mgc_edit_2_fill,
  Icons.delete_outline_rounded ||
  Icons.delete_rounded => MingCuteIcons.mgc_delete_2_fill,
  Icons.image_outlined => MingCuteIcons.mgc_pic_fill,
  Icons.palette_outlined => MingCuteIcons.mgc_palette_fill,
  Icons.format_paint_outlined => MingCuteIcons.mgc_brush_fill,
  Icons.colorize_rounded => MingCuteIcons.mgc_color_picker_fill,
  Icons.filter_b_and_w_rounded => MingCuteIcons.mgc_color_filter_fill,
  Icons.format_color_fill_rounded => MingCuteIcons.mgc_paint_fill,
  Icons.dark_mode_outlined ||
  Icons.dark_mode_rounded ||
  Icons.bedtime_outlined ||
  Icons.bedtime_rounded => MingCuteIcons.mgc_moon_fill,
  Icons.auto_awesome_rounded ||
  Icons.auto_awesome_outlined => MingCuteIcons.mgc_sparkles_fill,
  Icons.movie_outlined ||
  Icons.video_settings_outlined => MingCuteIcons.mgc_movie_fill,
  Icons.animation_outlined ||
  Icons.auto_awesome_motion_outlined ||
  Icons.hd_outlined ||
  Icons.high_quality_outlined ||
  Icons.high_quality_rounded ||
  Icons.video_library_outlined => MingCuteIcons.mgc_film_fill,
  Icons.view_carousel_outlined => MingCuteIcons.mgc_presentation_2_fill,
  Icons.dock_rounded => MingCuteIcons.mgc_layout_bottom_fill,
  Icons.display_settings_outlined ||
  Icons.dashboard_customize_outlined => MingCuteIcons.mgc_layout_fill,
  Icons.vertical_split_rounded => MingCuteIcons.mgc_layout_left_fill,
  Icons.view_agenda_outlined => MingCuteIcons.mgc_layout_top_fill,
  Icons.view_stream_outlined => MingCuteIcons.mgc_layout_bottom_open_fill,
  Icons.grid_view_rounded ||
  Icons.category_outlined => MingCuteIcons.mgc_grid_2_fill,
  Icons.settings_rounded ||
  Icons.settings_outlined => MingCuteIcons.mgc_settings_3_fill,
  Icons.connected_tv_rounded ||
  Icons.tv_outlined ||
  Icons.screenshot_monitor_outlined => MingCuteIcons.mgc_tv_1_fill,
  Icons.smartphone_rounded => MingCuteIcons.mgc_cellphone_fill,
  Icons.picture_in_picture_alt_outlined ||
  Icons.picture_in_picture_alt_rounded => MingCuteIcons.mgc_layout_4_fill,
  Icons.width_full_outlined => MingCuteIcons.mgc_aspect_ratio_fill,
  Icons.format_align_justify_rounded => MingCuteIcons.mgc_align_justify_fill,
  Icons.output => MingCuteIcons.mgc_align_bottom_fill,
  Icons.title_rounded ||
  Icons.text_fields_rounded => MingCuteIcons.mgc_text_fill,
  Icons.format_size_rounded ||
  Icons.font_download_outlined => MingCuteIcons.mgc_text_2_fill,
  Icons.format_textdirection_r_to_l_rounded =>
    MingCuteIcons.mgc_text_direction_right_fill,
  Icons.format_line_spacing_rounded => MingCuteIcons.mgc_line_height_fill,
  Icons.format_indent_increase_rounded =>
    MingCuteIcons.mgc_indent_increase_fill,
  Icons.format_list_numbered_rounded ||
  Icons.low_priority_rounded => MingCuteIcons.mgc_list_ordered_fill,
  Icons.list_alt_rounded ||
  Icons.view_list_rounded ||
  Icons.remove_done_rounded => MingCuteIcons.mgc_list_check_fill,
  Icons.g_translate_outlined ||
  Icons.translate_outlined ||
  Icons.translate_rounded => MingCuteIcons.mgc_translate_2_fill,
  Icons.keyboard_alt_outlined => MingCuteIcons.mgc_keyboard_fill,
  Icons.gamepad_outlined => MingCuteIcons.mgc_game_2_fill,
  Icons.touch_app_outlined => MingCuteIcons.mgc_hand_finger_fill,
  Icons.swipe_outlined => MingCuteIcons.mgc_hand_two_fingers_fill,
  Icons.layers_outlined ||
  Icons.layers_rounded => MingCuteIcons.mgc_layers_fill,
  Icons.gradient_outlined ||
  Icons.blur_on_rounded ||
  Icons.gradient_rounded => MingCuteIcons.mgc_gradienter_fill,
  Icons.swap_horiz_rounded => MingCuteIcons.mgc_transfer_horizontal_line,
  Icons.swap_vert_rounded ||
  Icons.unfold_more_rounded => MingCuteIcons.mgc_transfer_vertical_line,
  Icons.first_page_rounded => MingCuteIcons.mgc_align_arrow_left_line,
  Icons.last_page_rounded => MingCuteIcons.mgc_align_arrow_right_line,
  Icons.crop_outlined ||
  Icons.crop_landscape_rounded ||
  Icons.crop_portrait_rounded => MingCuteIcons.mgc_screenshot_fill,
  Icons.code_rounded => MingCuteIcons.mgc_code_fill,
  Icons.science_outlined ||
  Icons.biotech_outlined => MingCuteIcons.mgc_flask_fill,
  Icons.bug_report_outlined => MingCuteIcons.mgc_bug_fill,
  Icons.cleaning_services_outlined => MingCuteIcons.mgc_broom_fill,
  Icons.coffee_rounded => MingCuteIcons.mgc_teacup_fill,
  Icons.storage_rounded => MingCuteIcons.mgc_storage_fill,
  Icons.dns_rounded || Icons.dns_outlined => MingCuteIcons.mgc_server_fill,
  Icons.sd_storage_outlined ||
  Icons.sd_storage_rounded => MingCuteIcons.mgc_usb_flash_disk_fill,
  Icons.memory_outlined || Icons.memory_rounded => MingCuteIcons.mgc_chip_fill,
  Icons.signal_cellular_alt_rounded => MingCuteIcons.mgc_signal_fill,
  Icons.wifi_off_rounded => MingCuteIcons.mgc_wifi_off_fill,
  Icons.cloud_off_rounded ||
  Icons.cloud_off => MingCuteIcons.mgc_cloud_lightning_fill,
  Icons.cloud_sync_outlined => MingCuteIcons.mgc_cloud_fill,
  Icons.folder_open_outlined ||
  Icons.folder_rounded => MingCuteIcons.mgc_folder_fill,
  Icons.vpn_key_outlined => MingCuteIcons.mgc_key_2_fill,
  Icons.lock_rounded ||
  Icons.lock_outline_rounded => MingCuteIcons.mgc_lock_fill,
  Icons.lock_open_rounded => MingCuteIcons.mgc_unlock_fill,
  Icons.vpn_lock_outlined => MingCuteIcons.mgc_safe_lock_fill,
  Icons.shield_outlined ||
  Icons.shield_rounded ||
  Icons.health_and_safety_outlined => MingCuteIcons.mgc_safe_shield_fill,
  Icons.info_outline_rounded => MingCuteIcons.mgc_information_fill,
  Icons.help_outline ||
  Icons.help_outline_rounded => MingCuteIcons.mgc_question_fill,
  Icons.warning_amber_rounded ||
  Icons.error_outline => MingCuteIcons.mgc_warning_fill,
  Icons.block_outlined ||
  Icons.do_not_disturb_on_rounded => MingCuteIcons.mgc_forbid_circle_fill,
  Icons.visibility_outlined => MingCuteIcons.mgc_eye_fill,
  Icons.visibility_off_outlined => MingCuteIcons.mgc_eye_close_fill,
  Icons.link_rounded => MingCuteIcons.mgc_link_fill,
  Icons.send_rounded => MingCuteIcons.mgc_send_fill,
  Icons.exit_to_app_outlined ||
  Icons.logout_rounded => MingCuteIcons.mgc_exit_fill,
  Icons.explore_outlined => MingCuteIcons.mgc_compass_fill,
  Icons.hub_outlined => MingCuteIcons.mgc_sitemap_fill,
  Icons.speed_rounded ||
  Icons.speed_outlined => MingCuteIcons.mgc_dashboard_2_fill,
  Icons.radio_button_checked_rounded => MingCuteIcons.mgc_target_fill,
  Icons.radio_button_unchecked_rounded ||
  Icons.circle => MingCuteIcons.mgc_round_fill,
  Icons.label_off_outlined => MingCuteIcons.mgc_tag_fill,
  Icons.album_outlined => MingCuteIcons.mgc_disc_fill,
  Icons.discord => MingCuteIcons.mgc_discord_fill,
  Icons.style_outlined => MingCuteIcons.mgc_classify_2_fill,
  Icons.waves_rounded => MingCuteIcons.mgc_wave_fill,
  Icons.drag_indicator_rounded => MingCuteIcons.mgc_move_line,
  Icons.eighteen_up_rating_outlined ||
  Icons.no_adult_content_outlined => MingCuteIcons.mgc_alert_fill,
  Icons.sync_rounded => MingCuteIcons.mgc_refresh_2_line,
  Icons.system_update_rounded => MingCuteIcons.mgc_download_fill,
  Icons.cast || Icons.cast_connected => MingCuteIcons.mgc_airplay_fill,
  Icons.fast_rewind_rounded => MingCuteIcons.mgc_fast_rewind_fill,
  Icons.hearing_rounded => MingCuteIcons.mgc_ear_fill,
  Icons.photo_camera_rounded => MingCuteIcons.mgc_camera_fill,
  Icons.upload_file => MingCuteIcons.mgc_upload_2_fill,
  Icons.volume_down_rounded => MingCuteIcons.mgc_volume_mute_fill,
  Icons.brightness_high_rounded ||
  Icons.brightness_medium_rounded ||
  Icons.brightness_low_rounded => MingCuteIcons.mgc_sun_fill,
  _ => icon,
};
