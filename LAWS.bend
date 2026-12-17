import Base
import ./Options.bend as Options
import 0x64697f57fea19681b5fa4f87014ce63d/main.bend as Shake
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

# --template: fields come out in the order they are written, without letter case.
law template_fields_keep_their_order:
  {Template.keys("{date}_{Company}_{ title }") == ["date", "company", "title"] : List<&2, String>}

# A field without a value takes the text in front of it along.
law empty_field_takes_its_gap_along:
  {Template.name("{date}_{company}_{amount}", [Template.Value{"date", "2024-03-09"}, Template.Value{"amount", "12.50"}],
    "kebabCase", 20n, "YYYY-MM-DD") == "2024-03-09_12.50" : String}

# When the first fields are empty, the text before the first value goes too.
law leading_empty_fields_leave_no_gap:
  {Template.name("{company}_{title}", [Template.Value{"title", "Blue bottle"}], "kebabCase", 20n, "YYYY-MM-DD") == "blue-bottle" : String}

law text_around_fields_stays:
  {Template.name("Scan {title} final", [Template.Value{"title", "receipt"}], "kebabCase", 20n, "YYYY-MM-DD") == "Scan receipt final" : String}

# Brackets go with their field, and a sign the value already has is not doubled.
law brackets_and_signs_go_with_their_field:
  {Template.name("{title} ({original})", [Template.Value{"title", "Trip"}], "kebabCase", 20n, "YYYY-MM-DD") == "trip" : String} &
  {Template.name("{title} ({original})", [Template.Value{"title", "Trip"}, Template.Value{"original", "IMG 1"}], "kebabCase", 20n, "YYYY-MM-DD") ==
    "trip (IMG 1)" : String} &
  {Template.name("${amount}", [Template.Value{"amount", "$18.58"}], "kebabCase", 20n, "YYYY-MM-DD") == "$18.58" : String}

# Dates follow --date-format; text that is not a YYYY-MM-DD date is left out.
law dates_follow_the_date_format:
  {Template.format_date("2024-03-09", "DD.MM.YY") == "09.03.24" : String} &
  {Template.format_date("2024-03-09", "yyyymmdd") == "20240309" : String} &
  {Template.format_date("soon", "YYYY-MM-DD") == "" : String}

law only_real_date_formats_are_accepted:
  {Template.date_format_ok("DD.MM.YYYY") == True{} : Bool} &
  {Template.date_format_ok("YYYY-QQ") == False{} : Bool} &
  {Template.date_format_ok("-") == False{} : Bool} &
  {Template.date_format_ok("YYYY/MM") == False{} : Bool}

# {date} without a date from the model is the day the file last changed.
law date_falls_back_to_the_modified_day:
  {Template.name("{date}_{title}", [Template.Value{"title", "x"}, Template.Value{"modified", "2023-01-02"}], "kebabCase", 20n, "YYYY-MM-DD") ==
    "2023-01-02_x" : String}

# The title keeps the --chars limit; the case style shapes text fields.
law title_keeps_the_length_limit:
  {Template.name("{title}", [Template.Value{"title", "a very long title here"}], "kebabCase", 6n, "YYYY-MM-DD") == "a-very" : String} &
  {Template.name("{company}", [Template.Value{"company", "Blue Bottle Coffee"}], "snakeCase", 6n, "YYYY-MM-DD") == "blue_bottle_coffee" : String}

# A value without letters, like a total, stays whole in every case style.
law numbers_stay_whole:
  {Template.name("{total}", [Template.Value{"total", "1,250.00"}], "kebabCase", 20n, "YYYY-MM-DD") == "1,250.00" : String} &
  {Template.name("{number}", [Template.Value{"number", "INV 0042"}], "snakeCase", 20n, "YYYY-MM-DD") == "INV_0042" : String}

# Characters a filename cannot have never come from a value.
law filename_characters_are_removed_from_values:
  {Template.name("{original}", [Template.Value{"original", "a/b:c"}], "kebabCase", 20n, "YYYY-MM-DD") == "abc" : String}

# No field with a value gives no name, so the file is left alone.
law no_values_give_no_name:
  {Template.name("{date}_{title}", [], "kebabCase", 20n, "YYYY-MM-DD") == "" : String}

law templates_are_checked_before_a_run:
  {Template.check("{date}_{title}") == None{} : Maybe<&2, String>} &
  {Template.check("plain") == Some{"The template \"plain\" has no {fields}. Use a pattern like \"{date}_{title}\""} : Maybe<&2, String>} &
  {Template.check("{YYMMDD}") == Some{"{YYMMDD} is a date format, not a field. Use {date} with --date-format YYMMDD"} : Maybe<&2, String>} &
  {Template.check("{invoice total}") ==
    Some{"{invoice total} is not a field name. Use lowercase letters, numbers and dashes, like {invoice-total}"} : Maybe<&2, String>} &
  {Template.check("{title}/x") ==
    Some{"The template \"{title}/x\" has a character a filename can't have: / \\ : * ? \" < > |"} : Maybe<&2, String>}

# The model is asked only for the fields it fills in, each once.
law model_fills_only_its_own_fields:
  {Template.model_keys(Template.keys("{modified}_{title}_{original}_{title}"), []) == ["title"] : List<&2, String>}

# Answers as "key: value" lines are read too, and a plain answer is the title.
law answers_in_lines_are_read:
  {Template.answer_values("**Title**: Blue Bottle\nInvoice_Total = \"12\"", ["title", "invoice-total"]) ==
    [Template.Value{"title", "Blue Bottle"}, Template.Value{"invoice-total", "12"}] : List<&2, Template.Value>} &
  {Template.answer_values("Coffee receipt\n", ["date"]) == [Template.Value{"title", "Coffee receipt"}] : List<&2, Template.Value>} &
  {Template.answer_values("Date: null", ["date"]) == [Template.Value{"date", ""}] : List<&2, Template.Value>}

law the_json_object_is_found_after_thinking:
  {Template.json_slice("<think>{x}</think>Here: {\"title\": \"a\"} ok") == "{\"title\": \"a\"}" : String}

law the_original_name_has_no_folder_or_extension:
  {Template.stem("photos/IMG_1.jpeg") == "IMG_1" : String} &
  {Template.stem(".bashrc") == ".bashrc" : String} &
  {Template.stem("a.tar.gz") == "a.tar" : String}

# A price of zero costs nothing, whatever the token counts.
law zero_price_costs_nothing:
  {Cost.request_cost(Cost.Price{0, 0}, 123456, 4096) == 0 : U32}

# Costs add up: two requests cost what their tokens cost together.
law costs_add_up:
  {U32.add(Cost.cost(2000, 75), Cost.cost(3000, 75)) == Cost.cost(5000, 75) : U32}

# A cost rounds up to the next micro-dollar, so nothing is free by rounding.
law costs_round_up:
  {Cost.cost(1, 75) == 1 : U32} &
  {Cost.cost(999, 1) == 1 : U32} &
  {Cost.cost(1001, 75) == 76 : U32}

# More tokens never cost less.
law more_tokens_never_cost_less:
  {U32.is_le(Cost.cost(1000, 75), Cost.cost(1001, 75)) == True{} : Bool}

# A cost too large for the counter is held at the largest amount.
law huge_costs_saturate:
  {Cost.cost(4000000000, 1000000) == 4294967295 : U32}

# Prices are US dollars per million tokens; extra decimals round up.
law prices_are_read_as_dollars_per_million_tokens:
  {Cost.price("0.075") == Some{75} : Maybe<&2, U32>} &
  {Cost.price("0.0375") == Some{38} : Maybe<&2, U32>} &
  {Cost.price(" 3 ") == Some{3000} : Maybe<&2, U32>} &
  {Cost.price("1e-5") == None{} : Maybe<&2, U32>} &
  {Cost.price("-1") == None{} : Maybe<&2, U32>} &
  {Cost.price("") == None{} : Maybe<&2, U32>}

# Budgets are US dollars up to $4,000; extra decimals are dropped.
law budgets_are_read_as_dollars:
  {Cost.budget("0.50") == Some{500000} : Maybe<&2, U32>} &
  {Cost.budget("4001") == None{} : Maybe<&2, U32>} &
  {Cost.budget("0.0000009") == Some{0} : Maybe<&2, U32>}

# A file is sent only when its reservation fits next to what is spent and
# held; otherwise it waits for running requests, and is skipped when none run.
law a_file_is_sent_only_when_it_fits:
  {Cost.admit(Cost.Ledger{100, 200}, 300, 600) == Cost.Go{Cost.Ledger{100, 500}} : Cost.Admit} &
  {Cost.admit(Cost.Ledger{100, 200}, 301, 600) == Cost.Hold{} : Cost.Admit} &
  {Cost.admit(Cost.Ledger{100, 0}, 501, 600) == Cost.Drop{} : Cost.Admit}

# Settling a request releases its reservation and spends its real cost.
law settling_releases_the_reservation:
  {Cost.settle(Cost.Ledger{100, 500}, 300, 250) == Cost.Ledger{350, 200} : Cost.Ledger}

# Without a budget (the largest amount) every file is sent, as before.
law without_a_budget_every_file_goes:
  {Cost.admit(Cost.Ledger{4000000000, 290000000}, 5000000, 4294967295) ==
    Cost.Go{Cost.Ledger{4000000000, 295000000}} : Cost.Admit}

# Amounts are shown rounded up to the next hundredth of a cent.
law shown_amounts_round_up:
  {Cost.show(183000) == "$0.1830" : String} &
  {Cost.show(1) == "$0.0001" : String} &
  {Cost.show(0) == "$0.0000" : String}

# The reservation holds the worst case and the estimate a typical case.
law reservations_cover_the_typical_cost:
  {Cost.reservation(Cost.Price{75, 300}, Core.Image{}, 0, 0, 0, 2048) == 848 : U32} &
  {Cost.typical(Cost.Price{75, 300}, Core.Image{}, 0, 0, 0) == 101 : U32} &
  {Cost.reservation(Cost.Price{75, 300}, Core.TextFile{}, 10000, 0, 0, 2048) == 1478 : U32} &
  {Cost.reservation(Cost.Price{75, 300}, Core.Video{}, 0, 3, 0, 2048) == 1088 : U32}

# A request costs what its reported usage costs; without a report it costs
# its whole reservation, and a file that made no request costs nothing.
law real_costs_come_from_reported_usage:
  {Cost.actual("3100 2048", Cost.Price{75, 300}, 5000) == 848 : U32} &
  {Cost.actual("?", Cost.Price{75, 300}, 5000) == 5000 : U32} &
  {Cost.actual("", Cost.Price{75, 300}, 5000) == 0 : U32} &
  {Cost.actual("12x 3", Cost.Price{75, 300}, 5000) == 5000 : U32}

# --apply moves a file only when it is unchanged since the dry run and its
# planned name is free.
law apply_moves_an_unchanged_file_to_a_free_name:
  {Plan.decide(Rollback.Matching{}, Rollback.Missing{}) == Plan.ApplyMove{} : Plan.Step}

# Applying a plan twice is harmless: a file that has its name is left alone.
law apply_twice_leaves_renamed_files_alone:
  {Plan.decide(Rollback.Missing{}, Rollback.Matching{}) == Plan.AlreadyDone{} : Plan.Step}

# A file changed or replaced since the dry run is never moved.
law apply_never_moves_a_changed_file:
  for planned: Rollback.PathState
  {Plan.decide(Rollback.Different{}, planned) == Plan.SourceChanged{} : Plan.Step}

# A planned name that another file took since the dry run is never overwritten.
# Both names matching means an interrupted link move left two links to one
# file. Apply leaves that alone; --rollback with the run ID cleans it up.
law apply_never_overwrites_a_taken_name:
  {Plan.decide(Rollback.Matching{}, Rollback.Different{}) == Plan.NameTaken{} : Plan.Step} &
  {Plan.decide(Rollback.Matching{}, Rollback.Matching{}) == Plan.NameTaken{} : Plan.Step}

law apply_policy_matches_host_order:
  {Plan.policy() == "cacmttccc" : String}

# A dry run reports what it would rename and leaves other reports alone.
law dry_run_reports_what_it_would_rename:
  {Plan.relabel(True{}, "🟢 Renamed: a.txt to b.txt") == "⚪ Would rename: a.txt to b.txt" : String} &
  {Plan.relabel(False{}, "🟢 Renamed: a.txt to b.txt") == "🟢 Renamed: a.txt to b.txt" : String} &
  {Plan.relabel(True{}, "🔴 Rename error: a.txt: x") == "🔴 Rename error: a.txt: x" : String}

# --watch never renames a file it already knows: one that was there when the
# watch started, or one it renamed itself.
law watch_leaves_known_files_alone:
  for previous: String
  for stamp: String
  {Watch.judge(True{}, previous, stamp) == Watch.Unwatched{} : Watch.Action}

# An empty file is a download that has only started.
law watch_waits_while_a_file_is_empty:
  for previous: String
  {Watch.judge(False{}, previous, "1:2:0:3:4") == Watch.Settling{} : Watch.Action}

# A new file is renamed only once two looks in a row see the same size and time.
law watch_waits_until_a_file_stops_changing:
  {Watch.judge(False{}, "", "1:2:5:3:4") == Watch.Settling{} : Watch.Action} &
  {Watch.judge(False{}, "1:2:5:3:4", "1:2:9:3:5") == Watch.Settling{} : Watch.Action}

law watch_renames_a_file_that_stopped_changing:
  {Watch.judge(False{}, "1:2:5:3:4", "1:2:5:3:4") == Watch.Settled{} : Watch.Action}

law watch_leaves_files_there_at_start_alone:
  {Watch.ready_paths(Watch.step(Watch.next(Watch.step(Watch.start([Watch.Found{"/d/a.jpg", "a.jpg", "1:2:5:3:4"}]),
      [Watch.Found{"/d/a.jpg", "a.jpg", "1:2:5:3:4"}])), [Watch.Found{"/d/b.jpg", "b.jpg", "1:2:5:3:4"}]))
    == [] : List<&2, String>}

# A new file is renamed once, and its new name is not renamed again.
law watch_renames_a_new_file_once:
  {Watch.ready_paths(Watch.step(Watch.start([]), [Watch.Found{"/d/a.jpg", "a.jpg", "1:2:5:3:4"}])) == [] : List<&2, String>} &
  {Watch.ready_paths(Watch.step(Watch.next(Watch.step(Watch.start([]), [Watch.Found{"/d/a.jpg", "a.jpg", "1:2:5:3:4"}])),
      [Watch.Found{"/d/a.jpg", "a.jpg", "1:2:5:3:4"}])) == ["/d/a.jpg"] : List<&2, String>} &
  {Watch.ready_paths(Watch.step(Watch.next(Watch.step(Watch.next(Watch.step(Watch.start([]), [Watch.Found{"/d/a.jpg", "a.jpg", "1:2:5:3:4"}])),
      [Watch.Found{"/d/a.jpg", "a.jpg", "1:2:5:3:4"}])), [Watch.Found{"/d/sunset.jpg", "sunset.jpg", "1:2:5:3:6"}]))
    == [] : List<&2, String>}

# An empty file there at the start is renamed once its content has come.
law watch_renames_a_download_once_its_content_comes:
  {Watch.ready_paths(Watch.step(Watch.next(Watch.step(Watch.start([Watch.Found{"/d/a.jpg", "a.jpg", "1:2:0:3:4"}]),
      [Watch.Found{"/d/a.jpg", "a.jpg", "1:2:5:3:5"}])), [Watch.Found{"/d/a.jpg", "a.jpg", "1:2:5:3:5"}]))
    == ["/d/a.jpg"] : List<&2, String>}

# Hidden files and files a run would not rename are not watched, so a
# download is new once it gets its real name.
law watch_skips_hidden_and_unsupported_files:
  {Watch.eligible("a.JPG") == True{} : Bool} &
  {Watch.eligible("photos/.a.jpg") == False{} : Bool} &
  {Watch.eligible("a.jpg.crdownload") == False{} : Bool} &
  {Watch.eligible("README") == False{} : Bool}

# A name nobody has, or the file's own name, is used without asking again.
law a_free_or_own_name_is_used:
  for asked: Nat
  for most: Nat
  {Retry.next(Retry.Fresh{}, asked, most) == Retry.RenameNow{} : Retry.Next} &
  {Retry.next(Retry.Kept{}, asked, most) == Retry.RenameNow{} : Retry.Next}

# A name another file has is asked again, three asks in all, then numbered.
law a_taken_name_is_asked_again:
  {Retry.next(Retry.Clash{}, 1n, Retry.asks(False{})) == Retry.AskAgain{} : Retry.Next} &
  {Retry.next(Retry.Clash{}, 2n, Retry.asks(False{})) == Retry.AskAgain{} : Retry.Next}

law asking_stops_after_three_answers:
  {Retry.next(Retry.Clash{}, 3n, Retry.asks(False{})) == Retry.RenameNow{} : Retry.Next}

# With --budget a file is held to the cost of one request.
law a_budget_allows_one_ask:
  {Retry.next(Retry.Clash{}, 1n, Retry.asks(True{})) == Retry.RenameNow{} : Retry.Next}

law the_check_reads_the_host_answer:
  {Retry.read_check("taken") == Retry.Clash{} : Retry.Check} &
  {Retry.read_check("same") == Retry.Kept{} : Retry.Check} &
  {Retry.read_check("free") == Retry.Fresh{} : Retry.Check}

# The next ask names every name that was taken.
law the_prompt_names_every_taken_name:
  {Retry.taken_line([]) == "" : String} &
  {Retry.taken_line(["beach", "sunset"]) == "\n\nThese names are taken, I want a different name than: \"beach\", \"sunset\"" : String}

# What every ask used is paid for.
law usage_adds_up_over_asks:
  for more: String
  {Retry.add_usage("", more) == more : String} &
  {Retry.add_usage("120 8", "130 6") == "250 14" : String} &
  {Retry.add_usage("120 8", "?") == "?" : String}

# --subfolders

# Without --subfolders, or with "off", files stay where they are.
law no_subfolders_unless_asked:
  for kind: Core.FileKind
  for date: String
  for field: String
  for style: String
  {Folder.folder(Folder.read_mode(""), kind, date, field, style) == "" : String} &
  {Folder.folder(Folder.read_mode("off"), kind, date, field, style) == "" : String}

law subfolders_reads_its_modes:
  {Folder.read_mode("file-type") == Folder.ByType{} : Folder.Mode} &
  {Folder.read_mode("date") == Folder.ByDate{} : Folder.Mode} &
  {Folder.read_mode("company") == Folder.ByField{"company"} : Folder.Mode}

law file_type_folders_follow_the_kind:
  for date: String
  for field: String
  {Folder.folder(Folder.ByType{}, Core.Image{}, date, field, "kebabCase") == "images" : String} &
  {Folder.folder(Folder.ByType{}, Core.Video{}, date, field, "pascalCase") == "Videos" : String} &
  {Folder.folder(Folder.ByType{}, Core.PDF{}, date, field, "kebabCase") == "documents" : String} &
  {Folder.folder(Folder.ByType{}, Core.TextFile{}, date, field, "kebabCase") == "text" : String}

# Documents Docling reads go with PDFs.
law documents_go_together:
  {Folder.kind_named("docling") == Core.PDF{} : Core.FileKind} &
  {Folder.kind_named("pdf") == Core.PDF{} : Core.FileKind} &
  {Folder.kind_named("image") == Core.Image{} : Core.FileKind}

# A year folder and a month folder; no date, no folder.
law date_folders_are_year_then_month:
  for kind: Core.FileKind
  for field: String
  for style: String
  {Folder.folder(Folder.ByDate{}, kind, "2026-12-17", field, style) == "2026/12" : String} &
  {Folder.folder(Folder.ByDate{}, kind, "", field, style) == "" : String} &
  {Folder.folder(Folder.ByDate{}, kind, "December", field, style) == "" : String}

# A field's value is one folder: slashes and dots cannot leave it.
law field_folders_stay_one_folder:
  for kind: Core.FileKind
  for date: String
  {Folder.folder(Folder.ByField{"company"}, kind, date, "Acme Corp", "kebabCase") == "acme-corp" : String} &
  {Folder.folder(Folder.ByField{"company"}, kind, date, "../Acme/Corp", "pathCase") == "acme-corp" : String} &
  {Folder.folder(Folder.ByField{"company"}, kind, date, "", "kebabCase") == "" : String}

# A file already in its folder stays there, so a second run moves nothing.
law a_file_in_its_folder_stays:
  {Folder.place("images", "a.png") == "images/" : String} &
  {Folder.place("images", "images/a.png") == "" : String} &
  {Folder.place("images", "trip/images/a.png") == "" : String} &
  {Folder.place("images", "my-images/a.png") == "images/" : String} &
  {Folder.place("2026/12", "2026/12/a.jpg") == "" : String} &
  {Folder.place("", "a.png") == "" : String}

# Photos

# gif, webp, avif, heic and heif are photos too.
law photo_formats_are_images:
  {Core.classify("gif") == Core.Image{} : Core.FileKind} &
  {Core.classify("WEBP") == Core.Image{} : Core.FileKind} &
  {Core.classify("avif") == Core.Image{} : Core.FileKind} &
  {Core.classify("HEIC") == Core.Image{} : Core.FileKind} &
  {Core.classify("heif") == Core.Image{} : Core.FileKind}

# A photo without details adds nothing to the prompt.
law no_details_without_metadata:
  for place: Bool
  {Photo.details([], place) == "" : String}

# --hide-location leaves out where a photo was taken and keeps the rest.
law a_hidden_place_is_left_out:
  {Photo.details(["2024-05-01 14:30", "Apple", "iPhone 15", "", "", "", "32.0853", "34.7818"], False{}) ==
    "\n\nPhoto details:\nTaken: 2024-05-01 14:30\nCamera: Apple iPhone 15" : String} &
  {Photo.details(["", "", "", "", "", "", "32.0853", "34.7818"], False{}) == "" : String}

law the_place_is_where_it_was_taken:
  {Photo.details(["", "", "", "", "", "", "32.0853", "-34.7818"], True{}) ==
    "\n\nPhoto details:\nPlace: latitude 32.0853, longitude -34.7818" : String} &
  {Photo.details(["", "", "", "", "", "", "32.0853", ""], True{}) == "" : String}

# Only a real day dates a photo.
law a_photo_is_dated_by_its_day:
  {Photo.taken_day(["2024-05-01 14:30"]) == "2024-05-01" : String} &
  {Photo.taken_day(["0000:00:00"]) == "" : String} &
  {Photo.taken_day([]) == "" : String}

# {date} is the date the model read, else the day the photo was taken, else the day the file changed.
law dates_fall_back_to_the_photo:
  {Template.value_of([Template.Value{"taken", "2024-05-01"}, Template.Value{"modified", "2026-12-17"}], "date") == "2024-05-01" : String} &
  {Template.value_of([Template.Value{"taken", ""}, Template.Value{"modified", "2026-12-17"}], "date") == "2026-12-17" : String} &
  {Template.value_of([Template.Value{"date", "2023-01-02"}, Template.Value{"taken", "2024-05-01"}], "date") == "2023-01-02" : String} &
  {Template.value_of([Template.Value{"modified", "2026-12-17"}], "taken") == "2026-12-17" : String}

# {taken} is the file's own value, written in the date format; the model never fills it in.
law taken_is_the_photo_date:
  {Template.model_keys(Template.keys("{taken}_{title}"), []) == ["title"] : List<&2, String>} &
  {Template.name("{taken}_{title}", [Template.Value{"title", "Beach"}, Template.Value{"taken", "2024-05-01"}], "kebabCase", 20n, "YYYY") ==
    "2024_beach" : String}

# Each preset knows where its server is, like upstream's provider table.
law presets_have_addresses:
  {Providers.url("openrouter") == "https://openrouter.ai/api" : String} &
  {Providers.url("google") == "https://generativelanguage.googleapis.com/v1beta/openai" : String} &
  {Providers.url("doubleword") == "https://api.doubleword.ai/v1" : String} &
  {Providers.url("openai") == "https://api.openai.com" : String} &
  {Providers.url("ollama") == "http://127.0.0.1:11434" : String}

# A cloud preset finds its key in the environment, in this order.
law presets_read_their_keys:
  {Providers.key_names("google") == "GEMINI_API_KEY GOOGLE_API_KEY" : String} &
  {Providers.key_names("openrouter") == "OPENROUTER_API_KEY" : String} &
  {Providers.key_names("doubleword") == "DOUBLEWORD_API_KEY" : String} &
  {Providers.key_names("ollama") == "" : String}

# A base that already ends in a version, like /v1 or /v1beta/openai, is not given a second /v1.
law versioned_bases_get_no_second_version:
  {Providers.endpoint("https://generativelanguage.googleapis.com/v1beta/openai", "/v1/chat/completions") ==
    "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions" : String} &
  {Providers.endpoint("https://openrouter.ai/api", "/v1/chat/completions") == "https://openrouter.ai/api/v1/chat/completions" : String} &
  {Providers.endpoint("https://api.doubleword.ai/v1/", "/v1/models") == "https://api.doubleword.ai/v1/models" : String} &
  {Providers.endpoint("http://127.0.0.1:11434", "/api/tags") == "http://127.0.0.1:11434/api/tags" : String}

# Without --model, OpenRouter and Google use their newest plain Gemini Flash.
law presets_pick_the_newest_flash:
  {Providers.choose("openrouter", ["meta-llama/llama-4", "google/gemini-2.5-flash", "google/gemini-3-flash",
    "google/gemini-3-flash-preview", "google/gemini-2.5-flash-lite"]) == "google/gemini-3-flash" : String} &
  {Providers.choose("google", ["models/gemini-2.5-flash", "models/gemini-3.1-flash", "models/gemini-3.1-pro"]) == "gemini-3.1-flash" : String} &
  {Providers.choose("google", ["gemini-3.9-flash", "gemini-3.10-flash"]) == "gemini-3.10-flash" : String} &
  {Providers.choose("google", ["gemini-pro"]) == "" : String}

# Other providers still prefer a model family that reads images.
law other_providers_keep_their_choice:
  {Providers.choose("ollama", ["qwen3:8b", "llava:7b"]) == "llava:7b" : String} &
  {Providers.choose("doubleword", ["Qwen/Qwen3-VL-30B"]) == "Qwen/Qwen3-VL-30B" : String}

# --batch sends OpenAI-style providers a file and OpenRouter an inline list; the others have no batch API here.
law batch_styles:
  {Batch.style("openrouter") == "inline" : String} &
  {Batch.style("openai") == "files" : String} &
  {Batch.style("doubleword") == "files" : String} &
  {Batch.style("local") == "files" : String} &
  {Batch.style("ollama") == "" : String} &
  {Batch.style("google") == "" : String}

# Only completed answers are used; a failed, expired or cancelled batch stops the run.
law batch_states:
  {Batch.state("completed") == Batch.Finished{} : Batch.State} &
  {Batch.state("expired") == Batch.Stopped{} : Batch.State} &
  {Batch.state("cancelled") == Batch.Stopped{} : Batch.State} &
  {Batch.state("in_progress") == Batch.Waiting{} : Batch.State} &
  {Batch.state("validating") == Batch.Waiting{} : Batch.State}

# The cheapest window is the default.
law batch_window_defaults:
  {Batch.window("") == "24h" : String} &
  {Batch.window("1h") == "1h" : String}

# Polling starts every 5 seconds and slows to once a minute.
law batch_polls_back_off:
  {Batch.next_wait(Batch.first_wait()) == 10000 : U32} &
  {Batch.next_wait(40000) == 60000 : U32} &
  {Batch.next_wait(60000) == 60000 : U32}

law batch_creates_a_files_batch:
  {Batch.create_body("file-abc", "24h") ==
    "{\"input_file_id\":\"file-abc\",\"endpoint\":\"/v1/chat/completions\",\"completion_window\":\"24h\"}" : String}
