namespace Dc {
    public enum CodeToken {
        TEXT, KEYWORD, TYPE, CALL, STRING, NUMBER, COMMENT, CONSTANT,
        DIFF_HEADER, DIFF_HUNK, DIFF_ADD, DIFF_REMOVE
    }

    internal delegate void CodeSpan (string text, CodeToken token);

    /** GLib-only tokenizer for fenced code blocks. */
    internal class CodeSyntax {
        /* Keep these lists NULL-terminated for strv_contains(). */
        private const string[] KEYWORDS = {
            "if", "else", "elif", "for", "while", "do", "switch", "case",
            "default", "break", "continue", "return", "goto", "new", "delete",
            "try", "catch", "finally", "throw", "throws", "class", "struct",
            "enum", "union", "interface", "protocol", "extension", "impl",
            "trait", "func", "function", "def", "fn", "var", "let", "const",
            "static", "public", "private", "protected", "internal", "open",
            "import", "export", "from", "package", "namespace", "using",
            "typedef", "sizeof", "typeof", "instanceof", "in", "of", "is",
            "as", "not", "and", "or", "async", "await", "yield", "lambda",
            "pass", "raise", "with", "except", "match", "guard", "defer",
            "init", "deinit", "override", "virtual", "abstract", "final",
            "extends", "implements", "module", "require", "global",
            "nonlocal", "assert", "del", "inline", "extern", "volatile",
            "register", "constexpr", "auto", "operator", "template",
            "ref", "out", "weak", "owned", "unowned", "construct",
            "mut", "pub", "unsafe", "where", "go", "chan", null
        };

        private const string[] TYPES = {
            "void", "bool", "boolean", "char", "short", "int", "long",
            "float", "double", "byte", "unsigned", "signed", "string", "str",
            "object", "size_t", "ssize_t", "wchar_t", "uint",
            "int8", "int16", "int32", "int64",
            "uint8", "uint16", "uint32", "uint64",
            "int8_t", "int16_t", "int32_t", "int64_t",
            "uint8_t", "uint16_t", "uint32_t", "uint64_t",
            "i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64",
            "f32", "f64", "usize", "isize",
            "number", "bigint", "any", "never", "unknown", null
        };

        private const string[] CONSTANTS = {
            "true", "false", "True", "False", "null", "nullptr", "nil",
            "None", "NULL", "undefined", "NaN", "self", "this", "super",
            "Self", null
        };

        public static void scan (string code, CodeSpan emit) {
            int plain_start = 0;
            int i = 0;
            while (i < code.length) {
                char c = code[i];
                int end = i + 1;
                CodeToken token = CodeToken.TEXT;

                if (c == '/' && end < code.length && code[end] == '/') {
                    end = line_end (code, i);
                    token = CodeToken.COMMENT;
                } else if (c == '/' && end < code.length && code[end] == '*') {
                    int close = code.index_of ("*/", end + 1);
                    end = close < 0 ? code.length : close + 2;
                    token = CodeToken.COMMENT;
                } else if (c == '#') {
                    end = line_end (code, i);
                    token = CodeToken.COMMENT;
                } else if (c == '"' || c == '\'' || c == '`') {
                    end = scan_string (code, i);
                    token = CodeToken.STRING;
                } else if (is_digit (c) && !is_ident_char_at (code, i - 1)) {
                    end = scan_number (code, i);
                    token = CodeToken.NUMBER;
                } else if (is_ident_start (c)) {
                    while (end < code.length && is_ident_char (code[end])) end++;
                    token = classify (code.substring (i, end - i), code, end);
                }

                if (token != CodeToken.TEXT) {
                    if (plain_start < i) emit (code.substring (plain_start, i - plain_start), CodeToken.TEXT);
                    emit (code.substring (i, end - i), token);
                    plain_start = end;
                }
                i = end;
            }
            if (plain_start < code.length) emit (code.substring (plain_start), CodeToken.TEXT);
        }

        private static CodeToken classify (string word, string code, int end) {
            if (strv_contains (KEYWORDS, word)) return CodeToken.KEYWORD;
            if (strv_contains (TYPES, word)) return CodeToken.TYPE;
            if (strv_contains (CONSTANTS, word)) return CodeToken.CONSTANT;

            char first = word[0];
            if (first >= 'A' && first <= 'Z') {
                /* CamelCase reads as a type name, ALL_CAPS as a constant. */
                for (int i = 1; i < word.length; i++) {
                    char c = word[i];
                    if (c >= 'a' && c <= 'z') return CodeToken.TYPE;
                }
                return word.length > 1 ? CodeToken.CONSTANT : CodeToken.TEXT;
            }
            /* Call site: identifier before "(", allowing GNU-style spacing. */
            while (end < code.length && (code[end] == ' ' || code[end] == '\t')) end++;
            return end < code.length && code[end] == '(' ? CodeToken.CALL : CodeToken.TEXT;
        }

        private static int line_end (string code, int start) {
            int nl = code.index_of_char ('\n', start);
            return nl < 0 ? code.length : nl;
        }

        private static int scan_string (string code, int start) {
            char quote = code[start];
            int len = code.length;

            /* Triple-quoted strings ("""/''') span lines, as do backtick
               template literals. */
            if (quote != '`' && start + 2 < len
                && code[start + 1] == quote && code[start + 2] == quote) {
                string fence = code.substring (start, 3);
                int close = code.index_of (fence, start + 3);
                return close < 0 ? len : close + 3;
            }

            int i = start + 1;
            while (i < len) {
                char c = code[i];
                if (c == '\\') { i += 2; continue; }
                if (c == quote) return i + 1;
                /* An unterminated quote (say, an apostrophe in prose) must
                   not swallow the rest of the block. */
                if (c == '\n' && quote != '`') return i;
                i++;
            }
            return len;
        }

        private static int scan_number (string code, int start) {
            int len = code.length;
            int i = start;
            while (i < len) {
                char c = code[i];
                if (is_alnum (c) || c == '_' || c == '.') { i++; continue; }
                if ((c == '+' || c == '-') && i > start) {
                    char prev = code[i - 1];
                    if (prev == 'e' || prev == 'E'
                        || prev == 'p' || prev == 'P') { i++; continue; }
                }
                break;
            }
            return i;
        }

        private static bool is_digit (char c) {
            return c >= '0' && c <= '9';
        }

        private static bool is_alnum (char c) {
            return is_digit (c) || (c >= 'a' && c <= 'z')
                || (c >= 'A' && c <= 'Z');
        }

        private static bool is_ident_start (char c) {
            return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
                || c == '_';
        }

        private static bool is_ident_char (char c) {
            return is_ident_start (c) || is_digit (c);
        }

        private static bool is_ident_char_at (string code, int index) {
            return index >= 0 && is_ident_char (code[index]);
        }
    }
}
