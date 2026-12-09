namespace Dc.HtmlEntities {
    // HTML numeric references in this range use the Windows-1252 mapping.
    private const unichar[] C1_REFERENCES = {
        0x20ac, 0x81, 0x201a, 0x192, 0x201e, 0x2026, 0x2020, 0x2021,
        0x2c6, 0x2030, 0x160, 0x2039, 0x152, 0x8d, 0x17d, 0x8f,
        0x90, 0x2018, 0x2019, 0x201c, 0x201d, 0x2022, 0x2013, 0x2014,
        0x2dc, 0x2122, 0x161, 0x203a, 0x153, 0x9d, 0x17e, 0x178
    };

    private string numeric_reference (string name) {
        bool hex = name.has_prefix ("#x") || name.has_prefix ("#X");
        uint64 value;
        if (!uint64.try_parse (name.substring (hex ? 2 : 1), out value, null, hex ? 16 : 10)
            || value == 0 || value > 0x10ffff || (value >= 0xd800 && value <= 0xdfff))
            return "�";
        if (value >= 0x80 && value <= 0x9f)
            value = C1_REFERENCES[value - 0x80];
        return ((unichar) value).to_string ();
    }

    internal string decode (string text) {
        if (text.index_of_char ('&') < 0) return text;
        try {
            var references = new Regex ("&(#(?:[xX][0-9A-Fa-f]+|[0-9]+)|[A-Za-z][A-Za-z0-9]*);");
            return references.replace_eval (text, -1, 0, 0, (match, output) => {
                string name = match.fetch (1);
                if (name[0] == '#') {
                    output.append (numeric_reference (name));
                } else {
                    string? replacement = named_reference (name);
                    output.append (replacement ?? match.fetch (0));
                }
                return false;
            });
        } catch (RegexError e) {
            return text;
        }
    }
}
