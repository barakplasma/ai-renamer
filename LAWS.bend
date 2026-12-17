import Base
import ./Options.bend as Options
import 0x64697f57fea19681b5fa4f87014ce63d/main.bend as Shake
import ./Core.bend as Core
import ./Rollback.bend as Rollback
import ./RenameSafety.bend as RenameSafety
import ./JsonData.bend as JsonData
import ./Pattern.bend as Pattern
import 0x597f8af3f77d8983aacfa076df42d235/main.bend as Json

# The only text sent to a rename operation comes from a size-limited stem.
law zero_limit_means_no_stem:
  for text: String
  for style: String
  {Core.filename(text, style, 0n) == "" : String}

# Separators in a model response never become directory components.
law path_style_stays_in_directory:
  {Core.filename("../two/words", "pathCase", 20n) == "two-words" : String}

law image_extensions:
  {Core.classify("JPG") == Core.Image{} : Core.FileKind} &
  {Core.classify("png") == Core.Image{} : Core.FileKind}

law video_extensions:
  {Core.classify("mp4") == Core.Video{} : Core.FileKind} &
  {Core.classify("avi") == Core.Video{} : Core.FileKind}

law distinguish_document_and_unknown:
  {Core.classify("pdf") == Core.PDF{} : Core.FileKind} &
  {Core.classify("txt") == Core.TextFile{} : Core.FileKind} &
  {Core.classify("exe") == Core.Unsupported{} : Core.FileKind}

law collision_candidates_have_a_clean_stem:
  {Core.filename("QuarterlyReport", "snakeCase", 30n) == "quarterly_report" : String}

law progress_reaches_100_percent:
  {Core.progress(3n, 3n, 42n) == "Processing |========================================| 100% || 3/3 Files || ETA: 0s" : String}

law rollback_when_source_name_is_free:
  {Rollback.decide(Rollback.Missing{}, Rollback.Matching{}) == Rollback.Restore{} : Rollback.Decision}

law rollback_never_overwrites_different_file:
  for renamed: Rollback.PathState
  {Rollback.decide(Rollback.Different{}, renamed) == Rollback.Conflict{} : Rollback.Decision}

law rollback_when_original_already_restored:
  {Rollback.decide(Rollback.Matching{}, Rollback.Missing{}) == Rollback.Skip{} : Rollback.Decision}

law rollback_leaves_reused_destination_alone:
  {Rollback.decide(Rollback.Matching{}, Rollback.Different{}) == Rollback.Skip{} : Rollback.Decision}

# Both names on one file: a link+unlink move was interrupted between its two steps.
law rollback_unlinks_new_name_of_interrupted_move:
  {Rollback.decide(Rollback.Matching{}, Rollback.Matching{}) == Rollback.Unlink{} : Rollback.Decision}

law rollback_detects_two_missing_paths:
  {Rollback.decide(Rollback.Missing{}, Rollback.Missing{}) == Rollback.Conflict{} : Rollback.Decision}

law rollback_does_not_move_replacement_file:
  {Rollback.decide(Rollback.Missing{}, Rollback.Different{}) == Rollback.Conflict{} : Rollback.Decision}

law rollback_policy_matches_host_order:
  {Rollback.policy() == "crcsusccc" : String}

law slash_cannot_enter_a_word:
  {Core.word_char('/') == False{} : Bool}

law backslash_cannot_enter_a_word:
  {Core.word_char(Char.from_u32(92)) == False{} : Bool}

law null_cannot_enter_a_word:
  {Core.word_char(Char.from_u32(0)) == False{} : Bool}

law dot_only_names_become_empty:
  for style: String
  {Core.filename("..", style, 30n) == "" : String}

law blank_model_output_becomes_empty:
  for style: String
  {Core.filename(" \n\t ", style, 30n) == "" : String}

law rendered_stem_is_truncated:
  {Core.filename("Quarterly Report", "snakeCase", 5n) == "quart" : String}

law empty_run_has_no_pending_work:
  {Core.percent_done(0n, 0n) == 100n : Nat}

law null_response_has_no_filename:
  {JsonData.string(Json.null()) == "" : String}

law numeric_response_has_no_filename:
  {JsonData.string(Json.num("123")) == "" : String}

law filename_response_preserves_escaped_text:
  {JsonData.parse_string(Json.parse("\"first\\nsecond\"")) == "first\nsecond" : String}

law generated_filename_obeys_the_requested_length:
  for text: String
  for style: String
  for limit: Nat
  {String.length(Core.filename(text, style, limit)) ==
    Nat.min(limit, String.length(Core.styled(style, Core.words(String.trim(text), "", [])))) : Nat}

law cli_spec_has_no_conflicting_options:
  {Shake.check(Options.spec()) == [] : List<&2, Shake.SpecErr>}

law docling_routes_pdf_and_office_formats:
  {Core.docling_extension("PDF") == True{} : Bool} &
  {Core.docling_extension("docx") == True{} : Bool} &
  {Core.docling_extension("xlsx") == True{} : Bool} &
  {Core.docling_extension("pptx") == True{} : Bool}

law docling_does_not_receive_model_images_or_plain_text:
  {Core.docling_extension("png") == False{} : Bool} &
  {Core.docling_extension("mp4") == False{} : Bool} &
  {Core.docling_extension("txt") == False{} : Bool}

law chat_end_marker_does_not_enter_filename:
  {Core.filename(Core.clean_model_text("qtr_sales_report<|eot_id|>"), "kebabCase", 20n) == "qtr-sales-report" : String}

# These laws cover the rename model. Native tests check it against the filesystem.
law rename_preserves_file_identity_and_size:
  for inode: Nat
  for size: Nat
  {RenameSafety.decide(True{}, True{}, True{}, RenameSafety.FileStamp{inode, size}) ==
    RenameSafety.MoveToDestination{RenameSafety.FileStamp{inode, size}} : RenameSafety.Move}

law invalid_destination_keeps_source:
  for source: RenameSafety.FileStamp
  {RenameSafety.decide(False{}, True{}, True{}, source) ==
    RenameSafety.KeepSource{source} : RenameSafety.Move}

law occupied_destination_keeps_source:
  for source: RenameSafety.FileStamp
  {RenameSafety.decide(True{}, False{}, True{}, source) ==
    RenameSafety.KeepSource{source} : RenameSafety.Move}

law unsynced_journal_keeps_source:
  for source: RenameSafety.FileStamp
  {RenameSafety.decide(True{}, True{}, False{}, source) ==
    RenameSafety.KeepSource{source} : RenameSafety.Move}

# --pattern picks files. With no pattern every file is picked.
law no_pattern_picks_every_file:
  for shown: String
  {Pattern.matches([], shown) == True{} : Bool}

# A file is picked when any one of the patterns picks it.
law any_pattern_can_pick_a_file:
  for pattern: String
  for rest: List<&2, String>
  for shown: String
  {Pattern.any(pattern <> rest, shown) == (Pattern.one(pattern, shown) || Pattern.any(rest, shown)) : Bool}

# ** picks every name, whatever its letters.
law double_star_picks_every_name:
  for text: String
  {Pattern.glob("**", text) == True{} : Bool}

law patterns_ignore_letter_case:
  {Pattern.matches(["*.png"], "IMG_0001.PNG") == True{} : Bool} &
  {Pattern.matches(["screenshot*"], "Screenshot 2026.png") == True{} : Bool}

# A pattern without a slash is matched against the filename, in any folder.
law name_pattern_matches_in_any_folder:
  {Pattern.matches(["*.jpg"], "2026/trip/a.jpg") == True{} : Bool} &
  {Pattern.matches(["*.jpg"], "2026/trip/a.png") == False{} : Bool}

# * and ? never cross a folder boundary.
law star_stays_in_one_folder:
  {Pattern.matches(["photos/*.jpg"], "photos/a.jpg") == True{} : Bool} &
  {Pattern.matches(["photos/*.jpg"], "photos/2026/a.jpg") == False{} : Bool} &
  {Pattern.matches(["photos?a.jpg"], "photos/a.jpg") == False{} : Bool}

# **/ matches zero or more whole folders.
law double_star_slash_crosses_folders:
  {Pattern.matches(["photos/**/*.jpg"], "photos/a.jpg") == True{} : Bool} &
  {Pattern.matches(["photos/**/*.jpg"], "photos/2026/trip/a.jpg") == True{} : Bool} &
  {Pattern.matches(["photos/**/*.jpg"], "photosx/a.jpg") == False{} : Bool}

law question_mark_is_one_letter:
  {Pattern.matches(["img?.png"], "img1.png") == True{} : Bool} &
  {Pattern.matches(["img?.png"], "img.png") == False{} : Bool} &
  {Pattern.matches(["img?.png"], "img12.png") == False{} : Bool}

law brackets_pick_one_listed_letter:
  {Pattern.matches(["[abc].txt"], "b.txt") == True{} : Bool} &
  {Pattern.matches(["[abc].txt"], "d.txt") == False{} : Bool} &
  {Pattern.matches(["[!abc].txt"], "d.txt") == True{} : Bool} &
  {Pattern.matches(["img[0-9].png"], "img7.png") == True{} : Bool} &
  {Pattern.matches(["img[0-9].png"], "imgx.png") == False{} : Bool}

law braces_pick_either_word:
  {Pattern.matches(["*.{png,jpg}"], "a.jpg") == True{} : Bool} &
  {Pattern.matches(["*.{png,jpg}"], "a.png") == True{} : Bool} &
  {Pattern.matches(["*.{png,jpg}"], "a.gif") == False{} : Bool}

law leading_dot_slash_is_ignored:
  {Pattern.matches(["./photos/*.jpg"], "photos/a.jpg") == True{} : Bool}

law any_listed_pattern_picks_a_file:
  {Pattern.matches(["*.pdf", "*.jpg"], "a.jpg") == True{} : Bool} &
  {Pattern.matches(["*.pdf", "*.jpg"], "a.png") == False{} : Bool}

# A pattern between slashes is a regular expression, matched by the host.
law slashes_mark_a_regular_expression:
  {Pattern.regex("/^img_[0-9]+/i") == Some{Pattern.Regex{"^img_[0-9]+", "i"}} : Maybe<&2, Pattern.Regex>} &
  {Pattern.regex("photos/*.jpg") == None{} : Maybe<&2, Pattern.Regex>} &
  {Pattern.regex("/a/B") == None{} : Maybe<&2, Pattern.Regex>}
