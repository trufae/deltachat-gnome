using Dc;

namespace Parla.Terminal {
    [Flags]
    public enum Style {
        NORMAL = 0, BOLD = 1, ITALIC = 2, UNDERLINE = 4, CODE = 8,
        DIM = 16, ACCENT = 32, SELECTED = 64, ERROR = 128,
        GREEN = 256, BLUE = 512, MAGENTA = 1024,
        STATUS = 2048, TAB = 4096, ACTIVE_TAB = 8192, UNREAD_TAB = 16384,
        CONTACT = 32768, ACTIVE_CONTACT = 65536, OPEN_CONTACT = 131072,
        INPUT = 262144, SEPARATOR = 524288, INFO = 1048576, OWN_NICK = 2097152,
        TIME = 4194304, MESSAGE = 8388608, COMPLETION = 16777216,
        NICK1 = 33554432, NICK2 = 67108864, NICK3 = 134217728, NICK4 = 268435456,
        QR = 536870912, PREVIEW = 1073741824
    }

    public struct Cell {
        public string text;
        public Style style;
        public CodeToken code_token;
        public int width;
        public string? link;
    }

    /** Terminal column widths, independent of the process locale. */
    public int character_width (unichar c) {
        if (c.iszerowidth ()) return 0;
        return c.iswide () ? 2 : 1;
    }

    /** A row of terminal cells. A Frame owns rows once they are installed. */
    public class Row : Object {
        public string message_id { get; internal set; default = ""; }
        internal Cell[] cells;
        public int width { get { return cells.length; } }

        public Row (int width, Style style = Style.NORMAL) {
            cells = new Cell[int.max (1, width)];
            for (int i = 0; i < cells.length; i++)
                cells[i] = Cell () { text = " ", style = style, width = 1 };
        }

        internal void put (int x, Cell cell) {
            if (x < 0 || x + cell.width > width || cell.width <= 0) return;
            // Overwriting either half of an old wide glyph must erase it all.
            if (cells[x].width == 0 && x > 0)
                cells[x - 1] = blank_like (cells[x - 1]);
            int last = x + cell.width - 1;
            if (cells[last].width == 2 && last + 1 < width)
                cells[last + 1] = blank_like (cells[last + 1]);
            cells[x] = cell;
            if (cell.width == 2)
                cells[x + 1] = Cell () { text = "", style = cell.style, width = 0, code_token = cell.code_token };
        }

        private static Cell blank_like (Cell cell) {
            return Cell () { text = " ", style = cell.style, width = 1, code_token = cell.code_token };
        }

        public void text (int x, string value, Style style = Style.NORMAL, int limit = -1) {
            var clean = new Text.plain (value, style);
            int end = limit < 0 ? width : int.min (width, x + limit);
            foreach (var cell in clean.glyphs) {
                if (cell.text == "\n" || x + cell.width > end) break;
                put (x, cell);
                x += cell.width;
            }
        }

        public string plain_text () {
            var result = new StringBuilder ();
            foreach (var cell in cells) result.append (cell.text);
            return result.str;
        }
    }

    /** Sanitized, styled text. Neither remote text nor Markdown emits escapes. */
    public class Text : Object {
        internal Cell[] glyphs = {};
        private int body_start = int.MAX;
        private int continuation_indent = 0;
        private bool trim_continuations = false;
        private int minimum_columns = 0;
        private bool is_separator = false;
        private GenericArray<MarkdownGrid>? grids;
        private Cell[] grid_layout = {};
        private int grid_layout_columns = 0;

        /** Preserve diagrams such as QR codes instead of wrapping their rows. */
        public Text.block (string value, int minimum_columns, Style style = Style.NORMAL) {
            this.minimum_columns = minimum_columns;
            append (value, style);
        }

        private Text narrow_notice () {
            return new Text.plain ("[Widen the chat area to %d columns to display this block]".printf (minimum_columns));
        }

        public Text.plain (string value, Style style = Style.NORMAL) {
            append (value, style);
        }

        internal Text.separator (string label) {
            is_separator = true;
            append (label.replace ("\n", " "), Style.TIME | Style.DIM);
        }

        private Row separator_row (int columns) {
            var row = new Row (columns);
            int label_width = 0;
            foreach (var cell in glyphs) label_width += cell.width;
            int start = int.max (0, (columns - label_width) / 2);
            if (columns >= label_width + 4) {
                var line = Cell () { text = "─", style = Style.SEPARATOR, width = 1 };
                for (int x = 0; x < start - 1; x++) row.put (x, line);
                for (int x = start + label_width + 1; x < columns; x++) row.put (x, line);
            }
            foreach (var cell in glyphs) {
                if (start + cell.width > columns) break;
                row.put (start, cell);
                start += cell.width;
            }
            return row;
        }

        public Text.link (string label, string uri, Style style = Style.UNDERLINE) {
            append (label, style, safe_link (uri));
        }

        /** A plain-text activity entry with a colored label and aligned wraps. */
        public Text.notice (string time, string label, string value, Style style = Style.INFO) {
            append ("  " + time.replace ("\n", " ") + "  ", Style.TIME);
            int label_start = glyphs.length, label_width = 0;
            append (label.replace ("\n", " "), style | Style.BOLD);
            for (int i = label_start; i < glyphs.length; i++) label_width += glyphs[i].width;
            append (string.nfill (int.max (2, 12 - label_width), ' '));
            body_start = glyphs.length;
            foreach (var cell in glyphs) continuation_indent += cell.width;
            append (value);
        }

        internal static string? safe_link (string uri, bool allow_file = true) {
            if (uri.length > 8192 || !uri.validate ()) return null;
            string scheme = uri.down ();
            if (!(scheme.has_prefix ("https://") || scheme.has_prefix ("http://") ||
                  scheme.has_prefix ("mailto:") || (allow_file && scheme.has_prefix ("file://")))) return null;
            int index = 0;
            unichar c;
            while (uri.get_next_char (ref index, out c))
                if (c.iscntrl () || c.isspace ()) return null;
            return uri;
        }

        public Text.message (string time, string nick, string markdown,
                             string state = "", string color_key = "", bool outgoing = false,
                             bool render_markdown = true, bool nick_colors = true, bool compact = true,
                             string attachment_label = "", string attachment_uri = "",
                             bool action = false) {
            // Green is reserved for the local user; remote hashes cannot use it.
            Style[] colors = { Style.NICK1, Style.NICK2, Style.NICK3, Style.NICK4 };
            Style color = outgoing ? Style.OWN_NICK : nick_colors ?
                colors[str_hash (color_key == "" ? nick : color_key) % colors.length] : Style.NICK1;
            append ((time == "" ? "" : time.replace ("\n", " ") + " ")
                + (action ? "* " : "<"), Style.DIM | Style.TIME);
            if (compact) foreach (var cell in glyphs) continuation_indent += cell.width;
            Style action_style = action ? Style.ITALIC : Style.NORMAL;
            append (nick.replace ("\n", " "), color | Style.BOLD | action_style);
            append (action ? " " : (compact ? "> " : ">\n"), Style.DIM | Style.TIME);
            body_start = glyphs.length;
            trim_continuations = compact;
            bool ends_with_grid = false;
            if (render_markdown) ends_with_grid = append_markdown (markdown, Style.MESSAGE | action_style);
            else append (markdown, Style.MESSAGE | action_style);
            if (attachment_label != "") {
                if (markdown != "") append ("\n");
                append (attachment_label, Style.MESSAGE | Style.UNDERLINE | Style.ACCENT, safe_link (attachment_uri));
            }
            if (state != "") append ((ends_with_grid && attachment_label == "" ? "\n" : " ") + state, Style.DIM);
        }

        public Text.markdown (string value) {
            append_markdown (value, Style.NORMAL);
        }

        private bool append_markdown (string value, Style body_style) {
            string[] lines = value.make_valid ().split ("\n");
            for (int i = 0; i < lines.length; i++) {
                string line = lines[i];
                string trimmed = line.strip ();
                if (trimmed.has_prefix ("```") || trimmed.has_prefix ("~~~")) {
                    i = append_fenced_code (lines, i, trimmed, body_style);
                } else {
                    int end;
                    var table = MarkdownTable.parse (lines, i, out end);
                    if (table != null) {
                        if (glyphs.length > 0 && glyphs[glyphs.length - 1].text != "\n") append ("\n");
                        if (grids == null) grids = new GenericArray<MarkdownGrid> ();
                        grids.add (new MarkdownGrid (table, glyphs.length, body_style));
                        if (end == lines.length) return true;
                        append ("\n");
                        i = end - 1;
                        continue;
                    }

                    Style style = body_style;
                    int heading = 0;
                    while (heading < line.length && line[heading] == '#') heading++;
                    if (heading > 0 && heading <= 6 && heading < line.length && line[heading] == ' ') {
                        line = line.substring (heading + 1);
                        style |= Style.BOLD | Style.ACCENT;
                    } else if (line.has_prefix ("> ")) {
                        append ("│ ", style | Style.DIM);
                        line = line.substring (2);
                        style |= Style.DIM;
                    } else if (line.has_prefix ("- ") || line.has_prefix ("* ")) {
                        append ("• ", style);
                        line = line.substring (2);
                    }
                    MarkdownInline.append (this, line, style);
                }
                if (i + 1 < lines.length) append ("\n");
            }
            return false;
        }

        private int append_fenced_code (string[] lines, int start, string opening, Style body_style) {
            char marker = opening[0];
            int fence_length = 3;
            while (opening[fence_length] == marker) fence_length++;
            string fence = opening.substring (0, fence_length);
            string info = opening.substring (fence_length).strip ();
            string language = info == "" ? "" : info.split_set (" \t", 2)[0].down ();

            var code = new StringBuilder ();
            int end = start + 1;
            for (; end < lines.length; end++) {
                string candidate = lines[end].strip ();
                if (candidate.has_prefix (fence)) {
                    int count = fence_length;
                    while (candidate[count] == marker) count++;
                    if (count == candidate.length) break;
                }
                if (end > start + 1) code.append_c ('\n');
                code.append (lines[end]);
            }

            Style fence_style = body_style | Style.DIM;
            append ("┌ code", fence_style);
            if (end > start + 1) {
                append ("\n");
                Style code_style = body_style | Style.CODE;
                if (language == "diff" || language == "patch" ||
                    (language == "" && MarkdownDiff.matches (code.str))) {
                    MarkdownDiff.scan (code.str, (span, token) => append_code_span (span, token, code_style));
                } else if (language == "text" || language == "plain" || language == "plaintext") {
                    append (code.str, code_style);
                } else {
                    CodeSyntax.scan (code.str, (span, token) => append_code_span (span, token, code_style));
                }
            }
            if (end == lines.length) return end - 1;
            append ("\n└", fence_style);
            return end;
        }

        private void append_code_span (string span, CodeToken token, Style style) {
            if (token == CodeToken.COMMENT) style |= Style.ITALIC;
            if (token == CodeToken.DIFF_HUNK || token == CodeToken.DIFF_HEADER) style |= Style.BOLD;
            append (span, style, null, token);
        }

        internal void add_glyph (Cell cell) {
            glyphs += cell;
        }

        internal void append (string value, Style style = Style.NORMAL, string? link = null,
                              CodeToken code_token = CodeToken.TEXT) {
            string valid = value.make_valid ();
            int index = 0;
            unichar c;
            while (valid.get_next_char (ref index, out c)) {
                if (c == '\t') {
                    for (int j = 0; j < 4; j++)
                        glyphs += Cell () { text = " ", style = style, width = 1, link = link, code_token = code_token };
                    continue;
                }
                if (c != '\n' && (c.iscntrl () || c == 0x7f)) continue;
                int width = c == '\n' ? 0 : character_width (c);
                // Keep combining marks with their base, never on a continuation cell.
                if (width == 0 && c != '\n') {
                    if (glyphs.length > 0 && glyphs[glyphs.length - 1].text != "\n")
                        glyphs[glyphs.length - 1].text += c.to_string ();
                    continue;
                }
                glyphs += Cell () { text = c.to_string (), style = style, width = width, link = link, code_token = code_token };
            }
        }

        private void layout_grids (int columns) {
            if (grid_layout_columns == columns) return;
            int indent = int.min (continuation_indent, int.max (0, columns - 2));
            var layout = new Text.plain ("");
            int i = 0;
            foreach (var grid in grids) {
                for (; i < grid.position; i++) layout.add_glyph (glyphs[i]);
                grid.render (layout, columns - indent);
            }
            for (; i < glyphs.length; i++) layout.add_glyph (glyphs[i]);
            grid_layout = (owned) layout.glyphs;
            grid_layout_columns = columns;
        }

        private int skip_continuation_space (Cell[] content, int index) {
            if (!trim_continuations || index < body_start) return index;
            // Explicit line breaks and code indentation carry meaning.
            while (index < content.length && content[index].text != "\n" &&
                   !(Style.CODE in content[index].style) && content[index].text.get_char ().isspace ())
                index++;
            return index;
        }

        public int line_count (int columns) {
            if (is_separator) return 1;
            if (columns < minimum_columns) return narrow_notice ().line_count (columns);
            columns = int.max (1, columns);
            if (grids != null) layout_grids (columns);
            unowned Cell[] content = grids == null ? glyphs : grid_layout;
            int lines = 1, x = 0;
            for (int i = 0; i < content.length; i++) {
                if (content[i].text == "\n" || x + int.min (content[i].width, columns) > columns) {
                    i = skip_continuation_space (content, i);
                    if (i == content.length) break;
                    lines++;
                    x = i >= body_start ? int.min (continuation_indent, int.max (0, columns - 2)) : 0;
                    if (content[i].text == "\n") {
                        i = skip_continuation_space (content, i + 1) - 1;
                        continue;
                    }
                }
                x += int.min (content[i].width, columns);
            }
            return lines;
        }

        /** Wrap at terminal columns, allocating only the requested row window.
         * Combining marks stay attached to their base. */
        public GenericArray<Row> wrap (int columns, int first_row = 0, int max_rows = int.MAX) {
            if (columns < minimum_columns) return narrow_notice ().wrap (columns, first_row, max_rows);
            columns = int.max (1, columns);
            first_row = int.max (0, first_row);
            max_rows = int.max (1, max_rows);
            var rows = new GenericArray<Row> ();
            if (is_separator) {
                if (first_row == 0) rows.add (separator_row (columns));
                return rows;
            }
            Cell[] layout = {};
            if (grids != null) {
                layout_grids (columns);
                layout = (owned) grid_layout;
                grid_layout_columns = 0;
            }
            unowned Cell[] content = grids == null ? glyphs : layout;
            Row? row = first_row == 0 ? new Row (columns) : null;
            int x = 0, y = 0;
            for (int i = 0; i < content.length; i++) {
                if (content[i].text == "\n" || x + int.min (content[i].width, columns) > columns) {
                    i = skip_continuation_space (content, i);
                    if (i == content.length) break;
                    if (row != null) rows.add (row);
                    if (rows.length >= max_rows) return rows;
                    y++;
                    row = y >= first_row ? new Row (columns) : null;
                    x = i >= body_start ? int.min (continuation_indent, int.max (0, columns - 2)) : 0;
                    if (content[i].text == "\n") {
                        i = skip_continuation_space (content, i + 1) - 1;
                        continue;
                    }
                }
                var cell = content[i];
                if (cell.width > columns) { cell.text = "?"; cell.width = 1; }
                if (row != null) row.put (x, cell);
                x += cell.width;
            }
            if (row != null) rows.add (row);
            return rows;
        }
    }
}
