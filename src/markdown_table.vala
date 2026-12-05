namespace Dc {
    internal enum MarkdownAlignment {
        LEFT, CENTER, RIGHT;

        public int leading_padding (int padding) {
            if (this == RIGHT) return padding;
            return this == CENTER ? padding / 2 : 0;
        }
    }

    internal class MarkdownTable {
        internal class Row {
            public string[] cells;

            public Row (owned string[] cells) {
                this.cells = (owned) cells;
            }
        }

        public GenericArray<Row> rows = new GenericArray<Row> ();
        public MarkdownAlignment[] alignments;

        public static MarkdownTable? parse (string[] lines, int start, out int end) {
            end = start;
            if (start + 1 >= lines.length || !lines[start + 1].contains ("-")) return null;

            var header = split_row (lines[start]);
            var separator = split_row (lines[start + 1]);
            if (header == null || separator == null || header.length != separator.length) return null;

            var table = new MarkdownTable ();
            table.alignments = new MarkdownAlignment[header.length];
            for (int c = 0; c < separator.length; c++) {
                string cell = separator[c];
                bool left = cell.has_prefix (":");
                bool right = cell.has_suffix (":");
                int first = left ? 1 : 0;
                int last = right ? cell.length - 1 : cell.length;
                if (last - first < 3) return null;
                for (int i = first; i < last; i++)
                    if (cell[i] != '-') return null;
                table.alignments[c] = right ? (left ? MarkdownAlignment.CENTER : MarkdownAlignment.RIGHT)
                    : MarkdownAlignment.LEFT;
            }

            table.rows.add (new Row ((owned) header));
            for (end = start + 2; end < lines.length; end++) {
                var cells = split_row (lines[end]);
                if (cells == null || cells.length != table.alignments.length) break;
                table.rows.add (new Row ((owned) cells));
            }
            return table;
        }

        private static string[]? split_row (string line) {
            if (!line.contains ("|")) return null;
            string text = line.strip ();
            string[] cells = {};
            var cell = new StringBuilder ();
            for (int i = text.has_prefix ("|") ? 1 : 0; i < text.length; i++) {
                char c = text[i];
                if (c == '|') {
                    cells += cell.str.strip ();
                    cell.truncate ();
                    if (i == text.length - 1) break;
                } else {
                    // A backslash can protect a pipe even inside inline code.
                    if (c == '\\' && i + 1 < text.length) {
                        if (text[i + 1] == '\\') cell.append_c (c);
                        if (text[i + 1] == '|' || text[i + 1] == '\\') c = text[++i];
                    }
                    cell.append_c (c);
                }
                if (i == text.length - 1) cells += cell.str.strip ();
            }
            return cells.length >= 2 ? (owned) cells : null;
        }
    }
}
