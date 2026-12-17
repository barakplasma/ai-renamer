import Base
import 0x15432fae482a0916f1cfffa8b5e1a335/string.bend as MathString
import ./Core.bend as Core
import ./Rollback.bend as Rollback
import ./RenameSafety.bend as RenameSafety
import ./JsonData.bend as JsonData
import ./Pattern.bend as Pattern
import ./Template.bend as Template
import ./Cost.bend as Cost
import ./Plan.bend as Plan
import ./Watch.bend as Watch
import ./Retry.bend as Retry
import ./Folder.bend as Folder
import ./Photo.bend as Photo
import ./Providers.bend as Providers
import ./Batch.bend as Batch
import 0x597f8af3f77d8983aacfa076df42d235/main.bend as Json
import ./LAWS.bend as Laws

def take_zero(s: String) -> {String.take(s, 0n) == "" : String}:
  match s:
    case SNil{}:
      {==}
    case SCon{_, _}:
      {==}

def Laws.zero_limit_means_no_stem(text, style):
  take_zero(Core.styled(style, Core.words(String.trim(text), "", [])))

def Laws.path_style_stays_in_directory():
  {==}

def Laws.image_extensions():
  ({==}, {==})

def Laws.video_extensions():
  ({==}, {==})

def Laws.distinguish_document_and_unknown():
  ({==}, ({==}, {==}))

def Laws.collision_candidates_have_a_clean_stem():
  {==}

def Laws.progress_reaches_100_percent():
  {==}

def Laws.rollback_when_source_name_is_free():
  {==}

def Laws.rollback_never_overwrites_different_file(renamed):
  match renamed:
    case Rollback.Missing{}:
      {==}
    case Rollback.Matching{}:
      {==}
    case Rollback.Different{}:
      {==}

def Laws.rollback_when_original_already_restored():
  {==}

def Laws.rollback_leaves_reused_destination_alone():
  {==}

def Laws.rollback_unlinks_new_name_of_interrupted_move():
  {==}

def Laws.rollback_detects_two_missing_paths():
  {==}

def Laws.rollback_does_not_move_replacement_file():
  {==}

def Laws.rollback_policy_matches_host_order():
  {==}

def Laws.slash_cannot_enter_a_word():
  {==}

def Laws.backslash_cannot_enter_a_word():
  {==}

def Laws.null_cannot_enter_a_word():
  {==}

def Laws.dot_only_names_become_empty(style):
  {==}

def Laws.blank_model_output_becomes_empty(style):
  {==}

def Laws.rendered_stem_is_truncated():
  {==}

def Laws.empty_run_has_no_pending_work():
  {==}

def Laws.null_response_has_no_filename():
  {==}

def Laws.numeric_response_has_no_filename():
  {==}

def Laws.filename_response_preserves_escaped_text():
  {==}

def Laws.generated_filename_obeys_the_requested_length(text, style, limit):
  MathString.length_take(Core.styled(style, Core.words(String.trim(text), "", [])), limit)

def Laws.cli_spec_has_no_conflicting_options():
  {==}

def Laws.docling_routes_pdf_and_office_formats():
  ({==}, ({==}, ({==}, {==})))

def Laws.docling_does_not_receive_model_images_or_plain_text():
  ({==}, ({==}, {==}))

def Laws.chat_end_marker_does_not_enter_filename():
  {==}

def Laws.rename_preserves_file_identity_and_size(inode, size):
  {==}

def Laws.invalid_destination_keeps_source(source):
  {==}

def Laws.occupied_destination_keeps_source(source):
  {==}

def Laws.unsynced_journal_keeps_source(source):
  {==}

def Laws.no_pattern_picks_every_file(shown):
  {==}

def Laws.any_pattern_can_pick_a_file(pattern, rest, shown):
  {==}

def deep_runs(text: String) -> {Pattern.run(text, [[], [Pattern.Deep{}]]) == True{} : Bool}:
  match text:
    case SNil{}:
      {==}
    case SCon{_, rest}:
      deep_runs(rest)

def Laws.double_star_picks_every_name(text):
  %Equal.sym(Bool, Pattern.run(String.to_lower(text), [[], [Pattern.Deep{}]]), True{}, deep_runs(String.to_lower(text))) :
    {Bool.or(_, False{}) == True{} : Bool}
  {==}

def Laws.patterns_ignore_letter_case():
  ({==}, {==})

def Laws.name_pattern_matches_in_any_folder():
  ({==}, {==})

def Laws.star_stays_in_one_folder():
  ({==}, ({==}, {==}))

def Laws.double_star_slash_crosses_folders():
  ({==}, ({==}, {==}))

def Laws.question_mark_is_one_letter():
  ({==}, ({==}, {==}))

def Laws.brackets_pick_one_listed_letter():
  ({==}, ({==}, ({==}, ({==}, {==}))))

def Laws.braces_pick_either_word():
  ({==}, ({==}, {==}))

def Laws.leading_dot_slash_is_ignored():
  {==}

def Laws.any_listed_pattern_picks_a_file():
  ({==}, {==})

def Laws.slashes_mark_a_regular_expression():
  ({==}, ({==}, {==}))

def Laws.template_fields_keep_their_order():
  {==}

def Laws.empty_field_takes_its_gap_along():
  {==}

def Laws.leading_empty_fields_leave_no_gap():
  {==}

def Laws.text_around_fields_stays():
  {==}

def Laws.brackets_and_signs_go_with_their_field():
  ({==}, ({==}, {==}))

def Laws.dates_follow_the_date_format():
  ({==}, ({==}, {==}))

def Laws.only_real_date_formats_are_accepted():
  ({==}, ({==}, ({==}, {==})))

def Laws.date_falls_back_to_the_modified_day():
  {==}

def Laws.title_keeps_the_length_limit():
  ({==}, {==})

def Laws.numbers_stay_whole():
  ({==}, {==})

def Laws.filename_characters_are_removed_from_values():
  {==}

def Laws.no_values_give_no_name():
  {==}

def Laws.templates_are_checked_before_a_run():
  ({==}, ({==}, ({==}, ({==}, {==}))))

def Laws.model_fills_only_its_own_fields():
  {==}

def Laws.answers_in_lines_are_read():
  ({==}, ({==}, {==}))

def Laws.the_json_object_is_found_after_thinking():
  {==}

def Laws.the_original_name_has_no_folder_or_extension():
  ({==}, ({==}, {==}))

def Laws.zero_price_costs_nothing():
  {==}

def Laws.costs_add_up():
  {==}

def Laws.costs_round_up():
  ({==}, ({==}, {==}))

def Laws.more_tokens_never_cost_less():
  {==}

def Laws.huge_costs_saturate():
  {==}

def Laws.prices_are_read_as_dollars_per_million_tokens():
  ({==}, ({==}, ({==}, ({==}, ({==}, {==})))))

def Laws.budgets_are_read_as_dollars():
  ({==}, ({==}, {==}))

def Laws.a_file_is_sent_only_when_it_fits():
  ({==}, ({==}, {==}))

def Laws.settling_releases_the_reservation():
  {==}

def Laws.without_a_budget_every_file_goes():
  {==}

def Laws.shown_amounts_round_up():
  ({==}, ({==}, {==}))

def Laws.reservations_cover_the_typical_cost():
  ({==}, ({==}, ({==}, {==})))
def Laws.real_costs_come_from_reported_usage():
  ({==}, ({==}, ({==}, {==})))


def Laws.apply_moves_an_unchanged_file_to_a_free_name():
  {==}

def Laws.apply_twice_leaves_renamed_files_alone():
  {==}

def Laws.apply_never_moves_a_changed_file(planned):
  match planned:
    case Rollback.Missing{}:
      {==}
    case Rollback.Matching{}:
      {==}
    case Rollback.Different{}:
      {==}

def Laws.apply_never_overwrites_a_taken_name():
  ({==}, {==})

def Laws.apply_policy_matches_host_order():
  {==}

def Laws.dry_run_reports_what_it_would_rename():
  ({==}, ({==}, {==}))

def Laws.watch_leaves_known_files_alone(previous, stamp):
  {==}

def Laws.watch_waits_while_a_file_is_empty(previous):
  {==}

def Laws.watch_waits_until_a_file_stops_changing():
  ({==}, {==})

def Laws.watch_renames_a_file_that_stopped_changing():
  {==}

def Laws.watch_leaves_files_there_at_start_alone():
  {==}

def Laws.watch_renames_a_new_file_once():
  ({==}, ({==}, {==}))

def Laws.watch_renames_a_download_once_its_content_comes():
  {==}

def Laws.watch_skips_hidden_and_unsupported_files():
  ({==}, ({==}, ({==}, {==})))

def Laws.a_free_or_own_name_is_used(asked, most):
  ({==}, {==})

def Laws.a_taken_name_is_asked_again():
  ({==}, {==})

def Laws.asking_stops_after_three_answers():
  {==}

def Laws.a_budget_allows_one_ask():
  {==}

def Laws.the_check_reads_the_host_answer():
  ({==}, ({==}, {==}))

def Laws.the_prompt_names_every_taken_name():
  ({==}, {==})

def Laws.usage_adds_up_over_asks(more):
  ({==}, ({==}, {==}))


def Laws.no_subfolders_unless_asked(kind, date, field, style):
  ({==}, {==})

def Laws.subfolders_reads_its_modes():
  ({==}, ({==}, {==}))

def Laws.file_type_folders_follow_the_kind(date, field):
  ({==}, ({==}, ({==}, {==})))

def Laws.date_folders_are_year_then_month(kind, field, style):
  ({==}, ({==}, {==}))

def Laws.field_folders_stay_one_folder(kind, date):
  ({==}, ({==}, {==}))

def Laws.a_file_in_its_folder_stays():
  ({==}, ({==}, ({==}, ({==}, ({==}, {==})))))

def Laws.documents_go_together():
  ({==}, ({==}, {==}))

def Laws.photo_formats_are_images():
  ({==}, ({==}, ({==}, ({==}, {==}))))

def Laws.no_details_without_metadata(place):
  match place:
    case True{}:
      {==}
    case False{}:
      {==}

def Laws.a_hidden_place_is_left_out():
  ({==}, {==})

def Laws.the_place_is_where_it_was_taken():
  ({==}, {==})

def Laws.a_photo_is_dated_by_its_day():
  ({==}, ({==}, {==}))

def Laws.dates_fall_back_to_the_photo():
  ({==}, ({==}, ({==}, {==})))

def Laws.taken_is_the_photo_date():
  ({==}, {==})

def Laws.presets_have_addresses():
  ({==}, ({==}, ({==}, ({==}, {==}))))

def Laws.presets_read_their_keys():
  ({==}, ({==}, ({==}, {==})))

def Laws.versioned_bases_get_no_second_version():
  ({==}, ({==}, ({==}, {==})))

def Laws.presets_pick_the_newest_flash():
  ({==}, ({==}, ({==}, {==})))

def Laws.other_providers_keep_their_choice():
  ({==}, {==})

def Laws.batch_styles():
  ({==}, ({==}, ({==}, ({==}, ({==}, {==})))))

def Laws.batch_states():
  ({==}, ({==}, ({==}, ({==}, {==}))))

def Laws.batch_window_defaults():
  ({==}, {==})

def Laws.batch_polls_back_off():
  ({==}, ({==}, {==}))

def Laws.batch_creates_a_files_batch():
  {==}
