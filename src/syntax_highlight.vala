namespace Dc {

    /** Renders code tokens as Pango markup using the selected GTK palette. */
    public class SyntaxHighlight {

        public static CodeTheme theme = CodeTheme.ADAPTIVE;
        public static bool dark_mode = false;

        private struct Palette {
            public string keyword;
            public string type;
            public string func;
            public string str;
            public string num;
            public string comment;
            public string constant;
        }

        /** Highlight raw code, escaping each span for Pango. */
        public static string highlight (string code) {
            if (theme == CodeTheme.NONE) return Markup.escape_text (code);
            Palette pal = current_palette ();
            var sb = new StringBuilder ();
            CodeSyntax.scan (code, (text, token) => {
                string? color = token_color (pal, token);
                if (color == null) sb.append (Markup.escape_text (text));
                else append_span (sb, text, color, token == CodeToken.COMMENT);
            });
            return sb.str;
        }

        private static string? token_color (Palette pal, CodeToken token) {
            switch (token) {
            case CodeToken.KEYWORD: return pal.keyword;
            case CodeToken.TYPE: return pal.type;
            case CodeToken.CALL: return pal.func;
            case CodeToken.STRING: return pal.str;
            case CodeToken.NUMBER: return pal.num;
            case CodeToken.COMMENT: return pal.comment;
            case CodeToken.CONSTANT: return pal.constant;
            default: return null;
            }
        }

        private static Palette current_palette () {
            switch (theme) {
            case CodeTheme.SOLARIZED:
                return dark_mode
                    ? Palette () {
                        keyword = "#859900", type = "#b58900",
                        func = "#268bd2", str = "#2aa198",
                        num = "#d33682", comment = "#586e75",
                        constant = "#cb4b16" }
                    : Palette () {
                        keyword = "#859900", type = "#b58900",
                        func = "#268bd2", str = "#2aa198",
                        num = "#d33682", comment = "#93a1a1",
                        constant = "#cb4b16" };
            case CodeTheme.MONOKAI:
                return dark_mode
                    ? Palette () {
                        keyword = "#f92672", type = "#66d9ef",
                        func = "#a6e22e", str = "#e6db74",
                        num = "#ae81ff", comment = "#75715e",
                        constant = "#ae81ff" }
                    : Palette () {
                        keyword = "#d81b60", type = "#0277bd",
                        func = "#558b2e", str = "#b26500",
                        num = "#6f42c1", comment = "#8d8574",
                        constant = "#6f42c1" };
            case CodeTheme.NORD:
                return dark_mode
                    ? Palette () {
                        keyword = "#81a1c1", type = "#8fbcbb",
                        func = "#88c0d0", str = "#a3be8c",
                        num = "#b48ead", comment = "#7b88a1",
                        constant = "#d08770" }
                    : Palette () {
                        keyword = "#4f6d9c", type = "#3f7d7b",
                        func = "#3a7f96", str = "#61803f",
                        num = "#8a5f88", comment = "#8b95a7",
                        constant = "#ad5f2b" };
            default:
                return dark_mode
                    ? Palette () {
                        keyword = "#ff7b72", type = "#ffa657",
                        func = "#d2a8ff", str = "#a5d6ff",
                        num = "#79c0ff", comment = "#8b949e",
                        constant = "#79c0ff" }
                    : Palette () {
                        keyword = "#cf222e", type = "#953800",
                        func = "#8250df", str = "#0a3069",
                        num = "#0550ae", comment = "#6e7781",
                        constant = "#0550ae" };
            }
        }

        private static void append_span (StringBuilder sb, string text,
                                         string? color, bool italic) {
            sb.append ("<span foreground=\"");
            sb.append (color);
            sb.append_c ('"');
            if (italic) sb.append (" style=\"italic\"");
            sb.append_c ('>');
            sb.append (Markup.escape_text (text));
            sb.append ("</span>");
        }

    }
}
