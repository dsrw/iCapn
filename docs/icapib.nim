## The docs' theme: enu's (github.com/dsrw/enu, docs/enuib.nim), adapted from nimibook's own
## (pietroppeter/nimibook, src/nimibook/themes.nim): the page template, the book's settings
## and its table of contents. `md` makes a page of a Markdown file beside the page's .nim.

import std/[sugar, strutils, os, enumerate, pathnorm, tables]
import pkg/[nimibook, nimib, nimib/themes]
import pkg/nimibook/[types, entries, toc_render]

const document* = hl_html static_read("./book/template.html.mustache")

proc use_icapn*(doc: var NbDoc) =
  doc.context["path_to_root"] = doc.src_dir_rel.string & "/"
  doc.partials["document"] = document
  doc.template_dirs = @[doc.src_dir.string / "templates"]

  var book = load(doc.home_dir.string / "book.json")   # (the book's, written by `book.nim init`)
  doc.context["language"] = book.language
  doc.context["default_theme"] = book.default_theme
  doc.context["description"] = book.description
  doc.context["favicon_escaped"] = book.favicon_escaped
  doc.context["preferred_dark_theme"] = book.preferred_dark_theme
  doc.context["theme_option"] = {"dark": "Dark", "light": "Light"}.to_table
  doc.context["book_title"] = book.title
  doc.context["git_repository_url"] = book.git_repository_url
  doc.context["git_repository_icon"] = book.git_repository_icon
  doc.context["plausible_analytics_url"] = book.plausible_analytics_url
  doc.context["highlightJs"] = highlight_js_tags

  var this_entry: Entry
  for i, entry in enumerate(book.toc.entries.mitems):
    if normalize_path(entry.url) == normalize_path(doc.filename.replace('\\', '/')):
      this_entry = entry
      entry.is_active = true
      let
        prev_url = book.prev_entry_url i
        next_url = book.next_entry_url i
      if prev_url.len > 0: doc.context["previous"] = prev_url
      if next_url.len > 0: doc.context["next"] = next_url
      break
  doc.partials["toc"] = render book.toc
  doc.context["title"] = this_entry.title & " - " & book.title

template caller_path(): string =
  instantiation_info(0, true).filename

proc root_dir(): string =
  caller_path().split_file.dir

template md*(file: string) =
  ## The page: `file` (Markdown, beside the calling .nim) in the theme.
  let base_path = root_dir() / "book"
  let caller_dir = instantiation_info(-1, true).filename.split_file.dir
  let diff = caller_dir.replace(base_path, "").dup(remove_prefix("/"))
  nb_init(theme = use_icapn, this_file_rel = diff / file)
  nb_text(read_file(caller_dir / file))
  nb_save
