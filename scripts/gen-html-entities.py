#!/usr/bin/env python3
"""Generate the named HTML character references without a runtime dependency."""

import html.entities
import json
import sys
from pathlib import Path


def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: gen-html-entities.py OUTPUT.vala")

    with Path(sys.argv[1]).open("w", encoding="utf-8") as output:
        output.write("""namespace Dc.HtmlEntities {
    private struct Reference {
        unowned string name;
        unowned string text;
    }

    private const Reference[] NAMED_REFERENCES = {
""")
        references = {name[:-1]: value for name, value in html.entities.html5.items()
                      if name.endswith(";")}
        for name, value in sorted(references.items()):
            name_literal = json.dumps(name)
            value_literal = json.dumps(value, ensure_ascii=False)
            # Keep direction marks escaped in the C emitted by valac for GCC's bidi check.
            value_literal = value_literal.replace("\u200e", r"\u200e").replace("\u200f", r"\u200f")
            output.write(f"        {{ {name_literal}, {value_literal} }},\n")
        output.write("""    };

    private unowned string? named_reference (string name) {
        int start = 0;
        int end = NAMED_REFERENCES.length;
        while (start < end) {
            int middle = start + (end - start) / 2;
            int order = strcmp (name, NAMED_REFERENCES[middle].name);
            if (order == 0) return NAMED_REFERENCES[middle].text;
            if (order < 0) end = middle;
            else start = middle + 1;
        }
        return null;
    }
}
""")


if __name__ == "__main__":
    main()
