using Dc;

namespace Parla.Terminal {
    internal class MarkdownDiff {
        public static bool matches (string code) {
            string[] lines = code.split ("\n");
            for (int i = 0; i < lines.length; i++) {
                string line = lines[i];
                if (line.has_prefix ("diff --git ") || line.has_prefix ("@@ -")) return true;
                if (line.has_prefix ("--- ") && i + 1 < lines.length &&
                    lines[i + 1].has_prefix ("+++ ")) return true;
            }
            return false;
        }

        public static void scan (string code, CodeSpan emit) {
            int old_remaining = 0, new_remaining = 0;
            string[] lines = code.split ("\n");
            for (int i = 0; i < lines.length; i++) {
                string line = lines[i];
                CodeToken token = CodeToken.TEXT;
                MatchInfo hunk;
                if (/^@@ -[0-9]+(?:,([0-9]+))? \+[0-9]+(?:,([0-9]+))? @@/.match (line, 0, out hunk)) {
                    // Track hunk lengths so a removed line starting with "--- " stays a removal.
                    old_remaining = hunk_length (hunk.fetch (1));
                    new_remaining = hunk_length (hunk.fetch (2));
                    token = CodeToken.DIFF_HUNK;
                } else if (line.has_prefix ("diff ")) {
                    old_remaining = new_remaining = 0;
                    token = CodeToken.DIFF_HEADER;
                } else if (line.has_prefix ("\\ No newline at end of file") ||
                           (old_remaining <= 0 && new_remaining <= 0 && is_diff_header (line))) {
                    token = CodeToken.DIFF_HEADER;
                } else if (line.has_prefix ("+")) {
                    new_remaining--;
                    token = CodeToken.DIFF_ADD;
                } else if (line.has_prefix ("-")) {
                    old_remaining--;
                    token = CodeToken.DIFF_REMOVE;
                } else if (line.has_prefix (" ")) {
                    old_remaining--;
                    new_remaining--;
                }
                if (line != "") emit (line, token);
                if (i + 1 < lines.length) emit ("\n", CodeToken.TEXT);
            }
        }

        private static int hunk_length (string length) {
            if (length == "") return 1;
            int count;
            return int.try_parse (length, out count) ? count : int.MAX;
        }

        private static bool is_diff_header (string line) {
            return /^(?:--- |\+\+\+ |Index: |index |(?:new|deleted) file mode |(?:old|new) mode |(?:dis)?similarity index |(?:rename|copy) (?:from|to) |Binary files )/.match (line);
        }
    }

    internal class MarkdownInline {
        public static void append (Text text, string value, Style style, bool show_urls = true,
                                   string? link = null, int depth = 0) {
            if (depth >= 16) {
                text.append (value, style, link);
                return;
            }

            int start = 0;
            for (int i = 0; i < value.length;) {
                char marker = value[i];
                if (escaped_at (value, i)) {
                    text.append (value.substring (start, i - start), style, link);
                    text.append (value.substring (i + 1, 1), style, link);
                    start = i += 2;
                    continue;
                }

                if (marker == '*' || marker == '_' || marker == '`') {
                    int count = marker_run (value, i);
                    int first = i + count;
                    bool code = marker == '`';
                    bool opens = code || (count <= 3 && first < value.length &&
                        !value.get_char (first).isspace () && (marker != '_' || !word_before (value, i)));
                    int close = opens ? closing_marker (value, first, count) : -1;
                    if (close > first) {
                        text.append (value.substring (start, i - start), style, link);
                        string inner = value.substring (first, close - first);
                        if (code) {
                            text.append (inner, style | Style.CODE, link);
                        } else {
                            Style emphasis = count == 2 ? Style.BOLD : Style.ITALIC;
                            if (count == 3) emphasis |= Style.BOLD;
                            append (text, inner, style | emphasis, show_urls, link, depth + 1);
                        }
                        start = i = close + count;
                        continue;
                    }
                    i = first;
                    continue;
                }

                if (link == null) {
                    string label, uri;
                    int end = parse_link (value, i, out label, out uri);
                    if (end > i) {
                        text.append (value.substring (start, i - start), style);
                        string? target = Text.safe_link (uri, false);
                        if (label == "") label = uri;
                        Style link_style = style | Style.UNDERLINE;
                        if (label == uri) text.append (label, link_style, target);
                        else append (text, label, link_style, show_urls, target, depth + 1);
                        if (label != uri && (show_urls || target == null))
                            text.append (" (" + uri + ")", style | Style.DIM);
                        start = i = end;
                        continue;
                    }
                }
                i++;
            }
            text.append (value.substring (start), style, link);
        }

        private static bool escaped_at (string value, int i) {
            return value[i] == '\\' && i + 1 < value.length && value[i + 1].ispunct ();
        }

        private static bool word_before (string value, int index) {
            unichar c;
            return value.get_prev_char (ref index, out c) && c.isalnum ();
        }

        private static int marker_run (string value, int start) {
            int end = start + 1;
            while (end < value.length && value[end] == value[start]) end++;
            return end - start;
        }

        // A closing run can also finish a nested emphasis span before closing this one.
        private static int closing_marker (string value, int start, int count) {
            char marker = value[start - 1];
            for (int i = start; i < value.length;) {
                if (marker != '`' && escaped_at (value, i)) {
                    i += 2;
                    continue;
                }
                if (marker != '`' && value[i] == '`') {
                    int ticks = marker_run (value, i);
                    int close = closing_marker (value, i + ticks, ticks);
                    i = close >= 0 ? close + ticks : i + ticks;
                    continue;
                }
                if (value[i] != marker) {
                    i++;
                    continue;
                }
                int run = marker_run (value, i);
                int end = i + run;
                if (marker == '`') {
                    if (run == count && i > start) return i;
                } else if (i > start && run >= count && (count != 1 || run != 2)) {
                    int previous = i;
                    unichar c;
                    value.get_prev_char (ref previous, out c);
                    if (!c.isspace () && (marker != '_' || end == value.length ||
                                         !value.get_char (end).isalnum ()))
                        return end - count;
                }
                i = end;
            }
            return -1;
        }

        private static int parse_link (string value, int start, out string label, out string uri) {
            label = uri = "";
            MatchInfo? match = null;
            int end;
            try {
                if (value[start] == '[' && /\[([^\[\]]*)\]\([ \t]*(?:<([^<> \t]+)>|((?:[^()\s<>]|\([^()\s<>]*\))+))(?:[ \t]+(?:"[^"]*"|'[^']*'))?[ \t]*\)/
                        .match_full (value, -1, start, RegexMatchFlags.ANCHORED, out match)) {
                    label = match.fetch (1);
                    uri = match.fetch (2);
                    if (uri == "") uri = match.fetch (3);
                    match.fetch_pos (0, null, out end);
                    return end;
                }
                if (value[start] == '<' && /<((?:https?:\/\/|mailto:)[^\s<>]+)>/i
                        .match_full (value, -1, start, RegexMatchFlags.ANCHORED, out match)) {
                    label = uri = match.fetch (1);
                    match.fetch_pos (0, null, out end);
                    return end;
                }
                if ((value[start] == 'h' || value[start] == 'H') && !word_before (value, start) &&
                        /https?:\/\/[^\s<>"\x00-\x1f\x7f]+/i
                        .match_full (value, -1, start, RegexMatchFlags.ANCHORED, out match)) {
                    uri = match.fetch (0);
                    int length = uri.length;
                    int parentheses = 0;
                    foreach (uint8 c in uri.data) {
                        if (c == '(') parentheses++;
                        if (c == ')') parentheses--;
                    }
                    while (length > 0) {
                        char tail = uri[length - 1];
                        if (".,;:!?]}".index_of_char (tail) < 0 && !(tail == ')' && parentheses < 0)) break;
                        if (tail == ')') parentheses++;
                        length--;
                    }
                    label = uri = uri.substring (0, length);
                    return start + length;
                }
            } catch (RegexError e) {
                // Leave malformed or unsupported syntax visible.
            }
            return -1;
        }

    }

    internal class MarkdownGrid {
        private class Row {
            public Text[] cells;
            public Row (int columns) { cells = new Text[columns]; }
        }

        public int position;
        private Style body_style;
        private Style border_style;
        private MarkdownAlignment[] alignments;
        private int[] natural_widths;
        private GenericArray<Row> rows = new GenericArray<Row> ();

        public MarkdownGrid (MarkdownTable table, int position, Style style) {
            this.position = position;
            body_style = style;
            border_style = style | Style.DIM;
            alignments = table.alignments;
            natural_widths = new int[alignments.length];
            for (int c = 0; c < alignments.length; c++) natural_widths[c] = 3;
            foreach (var source in table.rows) {
                Style cell_style = rows.length == 0 ? style | Style.BOLD : style;
                var row = new Row (alignments.length);
                for (int c = 0; c < alignments.length; c++) {
                    var cell = new Text.plain ("");
                    MarkdownInline.append (cell, source.cells[c], cell_style, false);
                    int width = 0;
                    foreach (var glyph in cell.glyphs) width += glyph.width;
                    natural_widths[c] = int.max (natural_widths[c], width);
                    row.cells[c] = cell;
                }
                rows.add (row);
            }
        }

        private int capped_width (int cap) {
            int width = 0;
            foreach (int natural in natural_widths) width += int.min (natural, cap);
            return width;
        }

        public void render (Text output, int columns) {
            int cell_budget = columns - (3 * natural_widths.length + 1);
            if (cell_budget < 3 * natural_widths.length) {
                // Keep all cells readable when there is too little space for a grid.
                for (int r = 0; r < rows.length; r++) {
                    if (r > 0) output.append ("\n");
                    foreach (var cell in rows[r].cells) {
                        output.append ("│ ", border_style);
                        foreach (var glyph in cell.glyphs) output.add_glyph (glyph);
                        output.append (" ", body_style);
                    }
                    output.append ("│", border_style);
                }
                return;
            }

            // Share the available space among wide columns, preserving short ones.
            int low = 3, high = cell_budget;
            while (low < high) {
                int mid = low + (high - low + 1) / 2;
                if (capped_width (mid) <= cell_budget) low = mid;
                else high = mid - 1;
            }
            int remaining = cell_budget - capped_width (low);
            int[] widths = new int[natural_widths.length];
            for (int c = 0; c < widths.length; c++) {
                widths[c] = int.min (natural_widths[c], low);
                if (natural_widths[c] > low && remaining > 0) {
                    widths[c]++;
                    remaining--;
                }
            }

            for (int r = 0; r < rows.length; r++) {
                if (r > 0) output.append ("\n");
                render_row (output, rows[r], widths);
                if (r == 0) {
                    var separator = new StringBuilder ("\n├");
                    for (int c = 0; c < widths.length; c++) {
                        for (int x = 0; x < widths[c] + 2; x++) separator.append ("─");
                        separator.append (c + 1 < widths.length ? "┼" : "┤");
                    }
                    output.append (separator.str, border_style);
                }
            }
        }

        private void render_row (Text output, Row row, int[] widths) {
            int[] offsets = new int[widths.length];
            bool more = false;
            do {
                if (more) output.append ("\n");
                more = false;
                output.append ("│", border_style);
                for (int c = 0; c < widths.length; c++) {
                    unowned Cell[] glyphs = row.cells[c].glyphs;
                    int first = offsets[c], end = first, width = 0;
                    while (end < glyphs.length && width + glyphs[end].width <= widths[c]) {
                        width += glyphs[end].width;
                        end++;
                    }
                    int padding = widths[c] - width;
                    int left = alignments[c].leading_padding (padding);
                    output.append (string.nfill (1 + left, ' '), body_style);
                    for (int i = first; i < end; i++) output.add_glyph (glyphs[i]);
                    output.append (string.nfill (1 + padding - left, ' '), body_style);
                    output.append ("│", border_style);
                    offsets[c] = end;
                    if (end < glyphs.length) more = true;
                }
            } while (more);
        }
    }
}
