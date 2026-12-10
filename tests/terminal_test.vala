using Parla.Terminal;

private void renderer_test () {
    var renderer = new Renderer ();
    var frame = new Frame (80, 24);
    var row = new Row (80);
    row.text (0, "Hello 日本語", Style.BOLD);
    frame.set_row (4, row);
    string first = renderer.render (frame);
    assert (first.contains ("\033[2J"));
    assert (renderer.render (frame) == "");
    row = new Row (80);
    row.text (0, "Hello 日本語", Style.BOLD);
    frame.set_row (4, row);
    assert (renderer.render (frame) == "");
    row = new Row (80);
    row.text (0, "Hallo 日本語", Style.BOLD);
    frame.set_row (4, row);
    string change = renderer.render (frame);
    assert (!change.contains ("\033[2J"));
    assert (change.contains ("\033[5;2H"));
    assert (change.length < 80); // Includes truecolor foreground/background escapes.
    frame.cursor_x = 3;
    assert (renderer.render (frame) == "\033[1;4H");
    renderer.invalidate ();
    assert (renderer.render (frame).contains ("\033[2J"));

    frame = new Frame (4, 1);
    row = new Row (4); row.text (0, "界x"); frame.set_row (0, row);
    renderer.render (frame);
    row = new Row (4); row.text (0, "axb"); frame.set_row (0, row);
    assert (renderer.render (frame).contains ("axb"));
    row = new Row (4); row.text (0, "界界"); row.text (1, "x");
    assert (row.plain_text () == " x界");
    row.text (1, "界");
    assert (row.plain_text () == " 界 ");
}

private void text_test () {
    var rows = new Text.markdown ("# Heading\n**bold** and *italic* `code`\n- item\n> quote\n[x](https://example.org)\n```\n**literal**\n```").wrap (60);
    assert (rows.get (0).plain_text ().strip () == "Heading");
    assert (rows.get (1).plain_text ().strip () == "bold and italic code");
    assert (rows.get (2).plain_text ().strip () == "• item");
    assert (rows.get (6).plain_text ().strip () == "**literal**");
    rows = new Text.plain ("A界e\u0301Z").wrap (3);
    assert (rows.length == 2);
    assert (rows.get (0).plain_text () == "A界");
    assert (rows.get (1).plain_text () == "e\u0301Z ");
    rows = new Text.plain ("a\033[2J\007\r" + ((unichar) 0x9b).to_string () + "b").wrap (20);
    assert (rows.get (0).plain_text ().strip () == "a[2Jb");
    rows = new Text.plain ("界").wrap (1);
    assert (rows.get (0).plain_text () == "?");
    var many = new Text.plain (string.nfill (16000, '\n') + "last");
    assert (many.line_count (1000) == 16001);
    rows = many.wrap (1000, 16000, 5);
    assert (rows.length == 1 && rows.get (0).plain_text ().strip () == "last");
    var notice = new Text.notice ("12:34", "Unread", "**literal**\033[2J\n日本語", Style.CODE);
    rows = notice.wrap (50);
    assert (rows.get (0).plain_text ().contains ("**literal**[2J"));
    assert (column_of (rows.get (1).plain_text (), "日本語") == 21);
    for (int width = 1; width < 60; width++)
        assert (notice.wrap (width).length == notice.line_count (width));
}

private void markdown_inline_test () {
    var text = new Text.markdown ("__bold__ _italic_ ***both*** snake_case_name \\*literal\\*\n" +
        "[**docs**](https://example.org/Page_(1)) and (https://example.org).\n" +
        "[local](file:///tmp/test) [bad](https://example.org/\033]8;;)\n" +
        "`_code_ https://example.net`");
    var frame = new Frame (100, 4);
    var rows = text.wrap (100);
    assert (rows[0].plain_text ().strip () == "bold italic both snake_case_name *literal*");
    assert (rows[1].plain_text ().strip () == "docs (https://example.org/Page_(1)) and (https://example.org).");
    for (int i = 0; i < rows.length; i++) frame.set_row (i, rows[i]);
    var renderer = new Renderer ();
    renderer.use_theme (new Theme ("mono"));
    string output = renderer.render (frame);
    assert (output.contains ("\033[0;1;39;49mbold"));
    assert (output.contains ("\033[0;3;39;49mitalic"));
    assert (output.contains ("\033[0;1;3;39;49mboth"));
    assert (output.contains ("\033]8;;https://example.org/Page_(1)\033\\\033[0;1;4;39;49mdocs"));
    assert (output.contains ("\033]8;;https://example.org\033\\"));
    assert (!output.contains ("\033]8;;file://"));
    assert (output.split ("\033]8;;http").length == 3);
    assert (!output.contains ("\033]8;;https://example.net"));
}

private void markdown_table_test () {
    string source = "| Name | Qty | Ref |\n| :--- | ---: | :---: |\n" +
        "| **猫** | 7 | [_guide_](https://example.org) |\n| A \\| B | 42 | `e\u0301` |";
    var text = new Text.message ("12:34", "Alice", source);
    var rows = text.wrap (40);
    assert (rows.length == 5);
    assert (rows[0].plain_text ().strip () == "12:34 <Alice>");
    assert (rows[1].plain_text ().strip () == "│ Name  │ Qty │  Ref  │");
    assert (rows[2].plain_text ().strip () == "├───────┼─────┼───────┤");
    assert (rows[3].plain_text ().strip () == "│ 猫    │   7 │ guide │");
    assert (rows[4].plain_text ().strip () == "│ A | B │  42 │   e\u0301   │");
    var frame = new Frame (40, 1);
    frame.set_row (0, rows[3]);
    assert (new Renderer ().render (frame).contains ("\033]8;;https://example.org\033\\"));

    // At 27 columns the grid still fits and the longer cells wrap inside it.
    rows = text.wrap (27);
    assert (rows.length == 7);
    for (int r = 1; r < rows.length; r++) {
        assert (rows[r].plain_text ().has_prefix (r == 2 ? "       ├" : "       │"));
        assert (rows[r].plain_text ().strip ().has_suffix (r == 2 ? "┤" : "│"));
    }
    for (int width = 1; width < 40; width++)
        assert (text.line_count (width) == text.wrap (width).length);
    var viewport = text.wrap (27, 3, 2);
    assert (viewport.length == 2 && viewport[0].plain_text () == rows[3].plain_text ());

    rows = new Text.message ("", "Alice", source, "", "", false, false).wrap (80);
    assert (rows[0].plain_text ().contains ("<Alice> | Name | Qty | Ref |"));
    assert (rows[2].plain_text ().contains ("**猫**"));
    rows = new Text.markdown ("~~~\n" + source + "\n~~~\nplain | pipe").wrap (80);
    assert (rows[2].plain_text ().strip () == "| :--- | ---: | :---: |");
    assert (rows[6].plain_text ().strip () == "plain | pipe");
}

private void markdown_code_test () {
    var code = new Text.message ("12:34", "Alice", "````c\n" +
        "  /* first line\n     return stays a comment */\n" +
        "  return call (\"// text\", 42, true);\n``` example\n````");
    const int columns = 80;
    var rows = code.wrap (columns);
    assert (rows[2].plain_text ().has_prefix ("            return stays a comment */"));
    assert (rows[4].plain_text ().strip () == "``` example");
    assert (rows[5].plain_text ().strip () == "└");

    var frame = new Frame (columns, (int) rows.length);
    for (int i = 0; i < rows.length; i++) frame.set_row (i, rows[i]);
    var renderer = new Renderer ();
    var theme = new Theme ("ansi");
    theme.set_color ("code", "yellow:blue");
    renderer.use_theme (theme);
    string output = renderer.render (frame);
    assert (output.contains ("\033[0;3;39;44m     return stays a comment */"));
    assert (output.contains ("\033[0;36;44mreturn"));
    assert (output.contains ("\033[0;34;44mcall"));
    assert (output.contains ("\033[0;32;44m\"// text\""));
    assert (output.contains ("\033[0;35;44m42"));
    assert (output.contains ("\033[0;35;44mtrue"));
}

private void markdown_diff_test () {
    string patch = "--- a/test\n+++ b/test\n@@ -1,2 +1,2 @@\n--- removed\n+++ added\n context\n" +
        "--- a/other\n+++ b/other\n@@ -0,0 +1 @@\n+new file";
    const int columns = 40;
    var rows = new Text.markdown ("```diff\n" + patch + "\n```").wrap (columns);
    var frame = new Frame (columns, (int) rows.length);
    for (int i = 0; i < rows.length; i++) frame.set_row (i, rows[i]);
    var renderer = new Renderer ();
    renderer.use_theme (new Theme ("ansi"));
    string output = renderer.render (frame);
    assert (output.contains ("\033[0;1;39;49m--- a/test"));
    assert (output.contains ("\033[0;1;39;49m+++ b/test"));
    assert (output.contains ("\033[0;1;36;49m@@ -1,2 +1,2 @@"));
    assert (output.contains ("\033[0;31;49m--- removed"));
    assert (output.contains ("\033[0;32;49m+++ added"));
    assert (output.contains ("\033[0;1;39;49m--- a/other"));
    assert (output.contains ("\033[0;32;49m+new file"));

    rows = new Text.markdown ("~~~\n" + patch + "\n~~~").wrap (columns);
    for (int i = 0; i < rows.length; i++) frame.set_row (i, rows[i]);
    assert (renderer.render (frame) == "");

    rows = new Text.markdown ("~~~text\n" + patch + "\n~~~").wrap (columns);
    for (int i = 0; i < rows.length; i++) frame.set_row (i, rows[i]);
    output = renderer.render (frame);
    assert (output.contains ("\033[0;33;49m+++ added"));
    assert (!output.contains ("\033[0;32;49m"));
}

private void input_test () {
    var input = new Input ();
    Key[] keys = {};
    string[] values = {};
    input.key.connect ((code, text) => { keys += code; values += text; });
    uint8[] utf8 = {0xc3}; input.feed (utf8);
    assert (keys.length == 0);
    utf8 = {0xa9}; input.feed (utf8);
    assert (values[0] == "é");
    input.feed ("\033".data);
    assert (input.waiting_escape);
    input.feed ("[5".data);
    input.feed ("~\033[1;3C\033\r".data);
    assert (keys[1] == Key.PAGE_UP && keys[2] == Key.NEXT_TAB && keys[3] == Key.NEWLINE);
    input.feed ("\033[200~one\r\ntwo\003\033[2".data);
    assert (keys.length == 4);
    input.feed ("01~\r".data);
    assert (keys.length == 6);
    assert (keys[4] == Key.TEXT && values[4] == "one\ntwo\003");
    assert (keys[5] == Key.ENTER);
    input.feed ("\033".data); input.flush_escape ();
    assert (keys[6] == Key.ESCAPE);
    input.feed ("\033[999~a".data);
    assert (values[7] == "a");
    var mouse = new GenericArray<MouseEvent> ();
    input.mouse.connect ((event) => mouse.add (event));
    input.feed ("\033[<0;12;".data);
    assert (mouse.length == 0);
    input.feed ("3M\033[<0;12;3m\033[<64;50;8M\033[<65;50;8M".data);
    assert (mouse.length == 4 && keys.length == 8);
    assert (mouse[0].button == MouseButton.LEFT && mouse[0].x == 11 && mouse[0].y == 2 && mouse[0].pressed);
    assert (!mouse[1].pressed);
    assert (mouse[2].button == MouseButton.WHEEL_UP && mouse[3].button == MouseButton.WHEEL_DOWN);
    input.feed ("\033[<0;0;1M\033[<999;2;3M\033[<0;no;3M".data);
    assert (mouse.length == 4);
    input.feed ("\033[<0;20;5M\033[<32;30;5M\033[<0;30;5m".data);
    assert (mouse.length == 7 && mouse[5].motion && mouse[5].x == 29 && !mouse[6].pressed);
    int count = keys.length;
    input.feed ("\033[<4;12;3M\033[1;2A\033[1;2B".data);
    assert (mouse.length == 8 && mouse[7].shift && !mouse[7].motion);
    assert (keys.length == count + 2 && keys[count] == Key.SHIFT_UP && keys[count + 1] == Key.SHIFT_DOWN);
    count = keys.length;
    input.feed ("\017\022\027".data);
    assert (keys.length == count + 1 && keys[count] == Key.DELETE_WORD);
    count = keys.length;
    input.feed ("\0332\033x\002\006\007\011\020\016\033[12~\033[13~\033OQ".data);
    assert (keys.length == count + 8); // No function-key bindings.
    assert (keys[count] == Key.SELECT_TAB && values[count] == "2");
    assert (keys[count + 1] == Key.CLOSE_TAB && keys[count + 2] == Key.PAGE_UP && keys[count + 3] == Key.PAGE_DOWN);
    assert (keys[count + 4] == Key.FOCUS && keys[count + 5] == Key.COMPLETE);
    assert (keys[count + 6] == Key.PREVIOUS_TAB && keys[count + 7] == Key.NEXT_TAB);
    count = keys.length;
    input.feed ("\033[13;".data);
    assert (keys.length == count);
    input.feed ("2u\033[27;2;13~\033[13u\033[13;2:3u\033[57414;130u".data);
    assert (keys.length == count + 4);
    assert (keys[count] == Key.NEWLINE && keys[count + 1] == Key.NEWLINE);
    assert (keys[count + 2] == Key.ENTER && keys[count + 3] == Key.NEWLINE);
    count = keys.length;
    input.feed ("\033[106;5u\033[112;5u\033[110;5u\033[50;3u\033[120;3u\033[27u\033[9;2u\033[1;129A\033[?1u".data);
    assert (keys.length == count + 8);
    assert (keys[count] == Key.NEWLINE && keys[count + 1] == Key.PREVIOUS_TAB && keys[count + 2] == Key.NEXT_TAB);
    assert (keys[count + 3] == Key.SELECT_TAB && values[count + 3] == "2" && keys[count + 4] == Key.CLOSE_TAB);
    assert (keys[count + 5] == Key.ESCAPE && keys[count + 6] == Key.COMPLETE_PREVIOUS && keys[count + 7] == Key.UP);
}

private void editor_test () {
    var editor = new Editor ();
    editor.insert ("e");
    editor.insert ("\u0301");
    assert (editor.text == "e\u0301");
    editor.handle (Key.BACKSPACE, 20);
    assert (editor.text == "");
    editor.insert ("a界e\u0301");
    editor.handle (Key.LEFT, 20);
    editor.handle (Key.BACKSPACE, 20);
    assert (editor.text == "ae\u0301" && editor.cursor == 1);
    editor.handle (Key.DELETE, 20);
    assert (editor.text == "a");
    editor.insert ("b\ncd");
    editor.handle (Key.UP, 20);
    assert (editor.cursor == 2);
    editor.handle (Key.DOWN, 20);
    assert (editor.cursor == 5);
    editor.handle (Key.HOME, 20);
    assert (editor.cursor == 3);
    editor.handle (Key.END, 20);
    assert (editor.cursor == 5);
    editor.clear ();
    editor.insert ("abcd");
    int x, y;
    var rows = editor.layout (4, out x, out y);
    assert (rows.length == 2 && x == 0 && y == 1);
    editor.clear ();
    editor.insert ("hello\033[2J\003\nworld");
    assert (editor.text == "hello[2J\nworld");
    var large = new StringBuilder ();
    for (int i = 0; i < 40000; i++) large.append ("界");
    editor.insert (large.str);
    assert (editor.text.length <= Editor.MAX_BYTES && editor.text.validate ());
    rows = editor.layout (1, out x, out y, 5);
    assert (rows.length <= 5 && y < 5);
    editor.clear ();
    editor.insert ("a界e\u0301\nsecond");
    editor.place_cursor (10, 2, 0);  // Either half of a wide glyph selects its base.
    assert (editor.cursor == 1);
    editor.place_cursor (10, 2, 1);
    assert (editor.text.substring (editor.cursor) == "cond");
    editor.clear (); editor.insert ("one 日本語 e\u0301  suffix");
    for (int i = 0; i < 6; i++) editor.handle (Key.LEFT, 80);
    editor.handle (Key.DELETE_WORD, 80);
    assert (editor.text == "one 日本語 suffix");
    editor.handle (Key.DELETE_WORD, 80);
    assert (editor.text == "one suffix");
    editor.handle (Key.DELETE_WORD, 80);
    assert (editor.text == "suffix" && editor.cursor == 0);
    editor.handle (Key.DELETE_WORD, 80);
    assert (editor.text == "suffix");
}

private void completion_test () {
    var completion = new Parla.Terminal.Completion ();
    var editor = new Editor ();
    string[] commands = { "/part", "/query", "/set", "/version" };
    editor.insert ("/"); completion.complete (editor, commands);
    assert (editor.text == "/" && completion.hint.contains ("/version"));
    completion.complete (editor, commands); assert (editor.text == "/part ");
    completion.complete (editor, commands, true); assert (editor.text == "/version ");
    editor.clear (); editor.insert ("/ver more");
    for (int i = 0; i < 5; i++) editor.handle (Key.LEFT, 80);
    completion.complete (editor, commands);
    assert (editor.text == "/version more");
    editor.clear (); editor.insert ("hello @Al");
    completion.complete (editor, { "hello @Alice", "hello @Alfred" });
    assert (editor.text == "hello @Al");
    completion.complete (editor, {}, true); assert (editor.text == "hello @Alfred ");
    editor.clear (); editor.insert ("user@example.org");
    completion.complete (editor, { "user@example.orgmore" });
    assert (editor.text == "user@example.org" && completion.hint == "");
    var view = new View ();
    view.add_tab ("home", "Parla"); view.add_tab ("chat", "Alice");
    view.handle_key (Key.COMPLETE);
    assert (view.active_buffer.id == "home");
}

private void shared_history_test () {
    var history = new InputHistory ();
    var first = new View (); first.input_history = history;
    var home = first.add_tab ("home", "Parla"); home.closable = false;
    first.add_tab ("a", "Alice");
    first.handle_key (Key.TEXT, "first command"); first.handle_key (Key.ENTER);
    first.handle_key (Key.SELECT_TAB, "2");
    first.handle_key (Key.TEXT, "second message"); first.handle_key (Key.ENTER);
    first.select_tab ("home"); first.handle_key (Key.TEXT, "draft");
    first.handle_key (Key.HISTORY_PREVIOUS); assert (home.editor.text == "second message");
    first.handle_key (Key.UP); assert (home.editor.text == "first command");
    first.handle_key (Key.DOWN); assert (home.editor.text == "second message");
    first.handle_key (Key.HISTORY_NEXT); assert (home.editor.text == "draft");
    var second = new View (); second.input_history = history;
    var other_account = second.add_tab ("home", "Parla");
    second.handle_key (Key.UP); assert (other_account.editor.text == "second message");
    first.handle_key (Key.ESCAPE); first.handle_key (Key.TEXT, "2");
    assert (first.active_buffer.id == "a");
    first.handle_key (Key.ESCAPE); first.handle_key (Key.TEXT, "x");
    assert (first.active_buffer == home && !first.close_tab ("home"));
}

private void contacts_tab_test () {
    var view = new View ();
    view.add_tab ("home", "Parla");
    view.set_contacts ({ new Contact ("a", "Alice"), new Contact ("b", "Bob", "", 2) });
    string selected = "";
    view.contact_activated.connect ((contact) => { selected = contact.id; view.add_tab (contact.id, contact.name); view.select_tab (contact.id); });
    view.handle_key (Key.SELECT_TAB, "2");
    var frame = view.draw (80, 24);
    assert (frame.get_row (0).plain_text ().contains ("1:Parla"));
    assert (frame.get_row (0).plain_text ().contains ("2:Contacts"));
    assert (frame.get_row (3).plain_text ().has_prefix ("●    Bob"));
    assert (!frame.get_row (3).plain_text ().contains ("│"));
    view.handle_key (Key.TEXT, "j"); view.handle_key (Key.ENTER);
    assert (selected == "b" && view.active_buffer.id == "b");
    view.handle_key (Key.SELECT_TAB, "2"); view.draw (80, 24);
    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 40, 2));
    assert (selected == "a");
    view.set_info_visible (true);
    view.set_info ("Chat information", "Members\nAlice\nBob\nDisappearing messages: 1 hour");
    frame = view.draw (100, 24);
    assert (frame.get_row (1).plain_text ().contains ("Chat information"));
    assert (frame.get_row (2).plain_text ().contains ("Members"));
    for (int width = 1; width < 120; width += 7) view.draw (width, 10);
    assert (view.close_tab (View.CONTACTS_TAB));
    view.set_contacts ({ new Contact ("c", "Carol", "", 3) });
    assert (!view.draw (100, 24).get_row (0).plain_text ().contains ("Contacts"));
    view.handle_key (Key.FOCUS);
    frame = view.draw (100, 24);
    assert (view.active_buffer.id == View.CONTACTS_TAB && !frame.cursor_visible);
    assert (frame.get_row (0).plain_text ().contains ("Contacts (3)"));
    assert (frame.get_row (2).plain_text ().contains ("Carol"));
    assert (!frame.get_row (1).plain_text ().contains ("Chat information"));
}

private void message_format_test () {
    var message = new Text.message ("12:34", "Alice", "one\n \ttwo and a longer message", "", "Alice");
    var rows = message.wrap (25);
    assert (rows.get (0).plain_text ().strip () == "12:34 <Alice> one");
    assert (rows.get (1).plain_text () == "       two and a longer m");
    assert (rows.get (2).plain_text ().has_prefix ("       essage"));
    for (int width = 1; width < 60; width++) assert (message.wrap (width).length == message.line_count (width));
    rows = new Text.message ("", "猫", "abcdef").wrap (9);
    assert (rows.get (0).plain_text () == "<猫> abcd");
    assert (rows.get (1).plain_text ().has_prefix (" ef"));
    var wrapped = new Text.message ("", "me", "1234   5678    \n    last           ");
    rows = wrapped.wrap (9);
    assert (rows.length == 3 && rows.get (1).plain_text ().has_prefix (" 5678"));
    assert (rows.get (2).plain_text ().has_prefix (" last"));
    for (int width = 1; width < 24; width++) assert (wrapped.wrap (width).length == wrapped.line_count (width));
    rows = new Text.message ("", "me", "```\n  indented\n```").wrap (24);
    assert (rows.get (1).plain_text ().has_prefix ("   indented"));
    var action = new Text.message ("12:34", "Alice", "waves **hello**",
        "", "Alice", false, true, true, false, "", "", true);
    var action_frame = new Frame (32, 1);
    var action_row = action.wrap (32).get (0);
    assert (action_row.plain_text ().strip () == "12:34 * Alice waves hello");
    action_frame.set_row (0, action_row);
    assert (new Renderer ().render (action_frame).contains ("\033[0;3"));
    var block = new Text.block ("▄▄\n▀▀", 2, Style.QR);
    assert (block.wrap (1).get (0).plain_text () == "[");
    assert (block.wrap (3).get (0).plain_text ().has_prefix ("▄▄"));
    foreach (var preset in Theme.PRESETS) {
        var theme = new Theme (preset);
        foreach (var role in Theme.ROLES) assert (Theme.valid_color (theme.get_color (role)));
        if (preset == "mono") {
            assert (theme.codes (Style.OWN_NICK) == theme.codes (Style.NICK1));
            continue;
        }
        foreach (Style remote in new Style[] { Style.NICK1, Style.NICK2, Style.NICK3, Style.NICK4 })
            assert (theme.codes (Style.OWN_NICK) != theme.codes (remote));
        theme.set_color ("nick1", theme.get_color ("own_nick"));
        assert (theme.codes (Style.OWN_NICK) != theme.codes (Style.NICK1));
    }
    assert (Theme.valid_color ("#123ABC:blue"));
    assert (!Theme.valid_color ("#123:blue") && !Theme.valid_color ("red:blue:green"));
    var ocean = new Theme ("ocean");
    assert (ocean.codes (Style.INPUT) == ";38;2;203;213;225;48;2;16;21;33");
    ocean.set_color ("text", "white:#abcdef");
    assert (ocean.codes (Style.INPUT) == ";38;2;203;213;225;48;2;171;205;239");
    assert (ocean.codes (Style.OWN_NICK) == ";38;2;74;222;128;48;2;171;205;239");
}

private void separator_test () {
    var view = new View ();
    var buffer = view.add_tab ("chat", "Chat");
    buffer.append_separator ("3 June 2023");
    buffer.append_message ("12:34", "Alice", "Hello", "", "", false, true, true, true, "42");
    var frame = view.draw (24, 10);
    assert (frame.get_row (1).plain_text () == "───── 3 June 2023 ──────");
    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 5, 1));
    assert (buffer.selected_message_count == 0);
    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 5, 2));
    assert (buffer.selected_message_id == "42");
    frame = view.draw (11, 10);
    assert (frame.get_row (1).plain_text () == "3 June 2023");
    assert (frame.get_row (2).plain_text ().has_prefix ("12:34"));
}

private void theme_test () {
    var shipped = new Theme ();
    foreach (var preset in Theme.PRESETS) {
        var theme = new Theme (preset);
        bool basic = preset == "ansi" || preset == "mono";
        foreach (var role in Theme.ROLES) {
            string[] pair = theme.get_color (role).split (":");
            if (basic) assert (!theme.get_color (role).contains ("#") && pair.length == 1);
            else {
                string[] original = shipped.get_color (role).split (":");
                assert (pair.length == original.length);
                if (pair.length == 2) assert (pair[1] == original[1]);
            }
        }
        if (basic) {
            foreach (Style style in new Style[] { Style.NORMAL, Style.OWN_NICK, Style.NICK1, Style.INPUT, Style.QR }) {
                assert (!theme.codes (style).contains (";38;") && !theme.codes (style).contains (";48;"));
                if (preset == "mono" && style != Style.QR) assert (theme.codes (style) == ";39;49");
            }
            foreach (Style style in new Style[] { Style.ACTIVE_TAB, Style.SELECTED | Style.CONTACT, Style.SELECTED | Style.MESSAGE })
                assert (theme.codes (style).has_suffix (";7"));
            assert (!theme.codes (Style.MESSAGE).contains (";7"));
        }
    }
}

private void navigation_test () {
    var view = new View ();
    var alice = view.add_tab ("a", "Alice");
    view.add_tab ("b", "Bob");
    view.set_contacts ({ new Contact ("a", "Alice"), new Contact ("b", "Bob"), new Contact ("c", "Carol") });
    string activated = "";
    view.contact_activated.connect ((contact) => { activated = contact.id; view.select_tab (contact.id); });
    view.handle_key (Key.FOCUS);
    view.handle_key (Key.TEXT, "j");
    view.handle_key (Key.ENTER);
    assert (activated == "b");
    view.handle_key (Key.FOCUS);
    view.handle_key (Key.TEXT, "k");
    view.handle_key (Key.ENTER);
    assert (activated == "a");
    view.handle_key (Key.TEXT, "jk");
    assert (alice.editor.text == "jk");
    view.handle_key (Key.FOCUS);
    view.draw (80, 24);
    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 2, 3));
    assert (activated == "b" && view.active_buffer.id == "b");
    view.draw (80, 24);
    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 2, 0));
    assert (view.active_buffer.id == "a");
    view.draw (80, 24);
    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 3, 23));
    view.handle_key (Key.TEXT, "X");
    assert (alice.editor.text == "jXk");
    for (int i = 0; i < 80; i++) alice.append_text ("line");
    view.draw (80, 24);
    view.handle_mouse (new MouseEvent (MouseButton.WHEEL_UP, 40, 8));
    assert (alice.scroll_offset == 1);
    view.handle_mouse (new MouseEvent (MouseButton.WHEEL_DOWN, 40, 8));
    assert (alice.scroll_offset == 0);
    view.handle_key (Key.FOCUS);
    view.draw (80, 24);
    view.handle_mouse (new MouseEvent (MouseButton.WHEEL_DOWN, 2, 8));
    view.handle_key (Key.ENTER);
    assert (activated == "c");
    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 0, 0, false));
    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 800, 240));
    assert (activated == "c");
}

private void view_test () {
    var view = new View ();
    var tab = view.add_tab ("a", "Alice");
    var other = view.add_tab ("b", "Bob");
    view.set_contacts ({ new Contact ("a", "Alice", "online") });
    for (int i = 0; i < 100; i++) tab.append_text ("message %03d".printf (i));
    var renderer = new Renderer ();
    var frame = view.draw (80, 24);
    renderer.render (frame);
    assert (renderer.render (view.draw (80, 24)) == "");
    Row history = frame.get_row (5);
    view.handle_key (Key.TEXT, "hello");
    frame = view.draw (80, 24);
    assert (frame.get_row (5) == history);
    string edit = renderer.render (frame);
    assert (edit.length < 100 && edit.contains ("hello"));
    other.append_text ("background");
    assert (renderer.render (view.draw (80, 24)) == "");
    view.set_contacts ({ new Contact ("a", "Alice", "online", 0, ContactKind.DIRECT, false, 1, "12:00", "new preview") });
    assert (view.draw (80, 24).get_row (5) == history);
    assert (renderer.render (view.draw (80, 24)) == "");
    view.scroll (20);
    string anchored = view.draw (80, 24).get_row (1).plain_text ();
    tab.append_text ("new arrival");
    assert (view.draw (80, 24).get_row (1).plain_text () == anchored);
    view.select_tab ("b");
    view.handle_key (Key.TEXT, "draft two");
    view.select_tab ("a");
    assert (view.active_buffer.editor.text == "hello");
    view.scroll (-int.MAX);
    assert (view.draw (80, 24).get_row (21).plain_text ().contains ("new arrival"));
    // The history bound must not leave expired rows visible.
    for (int i = 0; i < 400; i++) tab.append_text ("extra %03d".printf (i));
    view.scroll (int.MAX);
    assert (view.draw (80, 24).get_row (1).plain_text ().contains ("extra 100"));
    for (int width = 1; width <= 100; width += 3) {
        for (int height = 1; height < 30; height += 3) {
            frame = view.draw (width, height);
            assert (frame.cursor_x >= 0 && frame.cursor_x < width);
            assert (frame.cursor_y >= 0 && frame.cursor_y < height);
            renderer.render (frame);
        }
    }
    view.set_contacts ({});
    view.handle_key (Key.FOCUS);
    view.handle_key (Key.DOWN);
    view.set_contacts ({ new Contact ("a", "Alice") });
    view.handle_key (Key.ENTER);
}

private void irc_layout_test () {
    var view = new View ();
    var alice = view.add_tab ("a", "Alice");
    var bob = view.add_tab ("b", "Bob");
    alice.append_message ("14:05", "Alice", "Hello **world**");
    view.set_contacts ({ new Contact ("a", "Alice", "", 2), new Contact ("b", "Bob") });
    var renderer = new Renderer ();
    var frame = view.draw (80, 24);
    assert (frame.get_row (1).plain_text ().has_prefix ("14:05 <Alice> Hello world"));
    string ansi = renderer.render (frame);
    var theme = new Theme ();
    assert (ansi.contains ("mAlice"));
    assert (theme.codes (Style.ACTIVE_TAB | Style.UNREAD_TAB) == theme.codes (Style.ACTIVE_TAB));
    assert (ansi.contains ("\033[0;1" + theme.codes (Style.ACTIVE_TAB) + "m 1:Alice (2) "));
    Row history = frame.get_row (1);
    bob.set_unread (3);
    frame = view.draw (80, 24);
    assert (frame.get_row (1) == history);
    assert (renderer.render (frame).contains ("\033[0;1" + theme.codes (Style.UNREAD_TAB) + "m 2:Bob (3) "));
    bob.set_unread (0);
    alice.editor.insert ("saved draft");
    view.handle_key (Key.FOCUS);
    frame = view.draw (80, 24);
    assert (!frame.cursor_visible && !frame.get_row (1).plain_text ().contains ("[focus]"));
    assert (frame.get_row (2).plain_text ().has_prefix ("●    Alice"));
    view.select_tab ("a");
    assert (view.close_tab ("a"));
    assert (view.add_tab ("a", "Alice") == alice);
    view.select_tab ("a");
    assert (view.active_buffer.editor.text == "saved draft");
}

private void contacts_order_test () {
    var view = new View ();
    view.add_tab ("home", "Parla");
    Contact[] people = {
        new Contact ("g", "#Zebra", "", 3, ContactKind.GROUP, false, 30, "12:30", "Grey preview"),
        new Contact ("a", "@alice", "", 2, ContactKind.DIRECT, false, 20, "12:20", "hello\nworld"),
        new Contact ("b", "@Bob", "", 4, ContactKind.DIRECT, true, 10)
    };
    view.set_contacts (people);
    var frame = view.draw (100, 24);
    assert (frame.get_row (0).plain_text ().contains ("Contacts (9)"));
    view.add_tab ("g", "#Zebra");
    assert (view.draw (100, 24).get_row (0).plain_text ().contains ("Contacts (6)"));
    view.close_tab ("g");
    assert (view.draw (100, 24).get_row (0).plain_text ().contains ("Contacts (9)"));
    view.select_tab (View.CONTACTS_TAB);
    frame = view.draw (100, 24);
    assert (frame.get_row (2).plain_text ().contains ("📌 @Bob"));
    assert (column_of (frame.get_row (2).plain_text (), "@Bob") == 5);
    assert (column_of (frame.get_row (3).plain_text (), "#Zebra") == 5);
    assert (column_of (frame.get_row (4).plain_text (), "@alice") == 5);
    assert (frame.get_row (3).plain_text ().contains ("#Zebra"));
    assert (frame.get_row (4).plain_text ().contains ("12:20") && frame.get_row (4).plain_text ().contains ("hello world"));
    string pinned_id = "";
    view.contact_pin_requested.connect ((contact, pinned) => { pinned_id = contact.id; assert (!pinned); });
    view.handle_key (Key.TEXT, "a");
    frame = view.draw (100, 24);
    assert (frame.get_row (3).plain_text ().contains ("@alice"));
    view.handle_key (Key.TEXT, "g");
    frame = view.draw (100, 24);
    assert (frame.get_row (2).plain_text ().strip () == "Pinned");
    assert (frame.get_row (4).plain_text ().strip () == "Private chats");
    assert (frame.get_row (6).plain_text ().strip () == "Group chats");
    view.handle_key (Key.TEXT, "p"); assert (pinned_id == "b");
    string activated = "";
    view.contact_activated.connect ((contact) => activated = contact.id);
    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 2, 4)); // Header has no contact hit.
    assert (activated == "");
    view.handle_key (Key.DOWN); view.handle_key (Key.ENTER);
    assert (activated == "a");
    var renderer = new Renderer ();
    assert (renderer.render (view.draw (100, 24)).contains ("38;2;142;155;176"));
    assert (renderer.render (view.draw (100, 24)) == "");
    view.set_contacts_grouped (false);
    view.set_contacts ({
        new Contact ("a", "@Pinned unread", "", 1, ContactKind.DIRECT, true),
        new Contact ("b", "@Pinned read", "", 0, ContactKind.DIRECT, true),
        new Contact ("c", "@Unpinned unread", "", 2, ContactKind.DIRECT),
        new Contact ("d", "@Unpinned read")
    });
    frame = view.draw (100, 24);
    for (int y = 2; y <= 5; y++) assert (column_of (frame.get_row (y).plain_text (), "@") == 5);
}

private void contacts_filter_test () {
    var view = new View ();
    view.add_tab ("home", "Parla");
    view.set_contacts_grouped (true);
    view.set_contacts ({
        new Contact ("alice", "@Alice", "", 2, ContactKind.DIRECT),
        new Contact ("alicia", "@Alicia", "", 1, ContactKind.DIRECT),
        new Contact ("close", "@Close", "", 3, ContactKind.DIRECT, true),
        new Contact ("group", "#Other", "", 1, ContactKind.GROUP)
    });
    view.focus_contacts ();
    var buffer = view.active_buffer;
    buffer.editor.insert ("/version");
    string activated = "";
    view.contact_activated.connect ((contact) => activated = contact.id);
    view.handle_key (Key.TEXT, "/");
    view.handle_key (Key.TEXT, "ALi");
    var frame = view.draw (80, 16);
    assert (frame.cursor_visible && frame.get_row (15).plain_text ().strip () == "filter› ALi");
    assert (frame.get_row (0).plain_text ().contains ("Contacts (7)"));
    assert (frame.get_row (2).plain_text ().strip () == "Private chats");
    assert (frame.get_row (3).plain_text ().contains ("@Alice"));
    assert (frame.get_row (4).plain_text ().contains ("@Alicia"));
    assert (frame.get_row (5).plain_text ().strip () == "");

    view.handle_key (Key.TEXT, "x");
    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 5, 3));
    view.handle_key (Key.ENTER);
    assert (activated == "");
    assert (view.draw (80, 16).get_row (3).plain_text ().contains ("No matching conversations"));
    view.handle_key (Key.BACKSPACE);
    view.handle_key (Key.DOWN);
    view.handle_key (Key.ENTER);
    assert (activated == "alicia" && buffer.editor.text == "/version");
    assert (view.draw (80, 16).get_row (3).plain_text ().contains ("@Close"));

    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 12, 0));
    view.handle_key (Key.TEXT, "/CLOSE");
    assert (view.draw (80, 16).get_row (14).plain_text ().contains ("Enter closes this tab"));
    view.handle_key (Key.ENTER);
    assert (view.active_buffer.id == "home" && activated == "alicia");
    assert (!view.draw (80, 16).get_row (0).plain_text ().contains ("Contacts"));
}

private void tab_overflow_test () {
    var view = new View ();
    view.add_tab ("home", "Parla");
    view.add_tab ("a", "Alice");
    view.add_tab ("b", "朋友");
    view.add_tab ("c", "Carol");

    string strip = view.draw (11, 12).get_row (0).plain_text ();
    assert (strip.contains ("1:Parla") && !strip.has_prefix ("«") && strip.has_suffix ("»"));
    view.handle_key (Key.NEXT_TAB);
    strip = view.draw (11, 12).get_row (0).plain_text ();
    assert (strip == "« 2:Alice »");
    assert (view.draw (2, 12).get_row (0).plain_text () == "«»");

    view.handle_key (Key.PREVIOUS_TAB);
    view.handle_key (Key.PREVIOUS_TAB);
    strip = view.draw (11, 12).get_row (0).plain_text ();
    assert (strip.contains ("4:Carol") && strip.has_prefix ("«") && !strip.has_suffix ("»"));
    strip = view.draw (38, 12).get_row (0).plain_text ();
    assert (strip.contains ("3:朋友") && !strip.contains ("«") && !strip.contains ("»"));

    var wide = new View ();
    wide.add_tab ("a", "猫");
    wide.add_tab ("b", "X");
    assert (wide.draw (11, 12).get_row (0).plain_text ().has_suffix ("»"));
    assert (wide.draw (12, 12).get_row (0).plain_text ().has_suffix (" 2:X "));
}

private int column_of (string line, string text) {
    int end = line.index_of (text), offset = 0, columns = 0;
    assert (end >= 0);
    unichar c = 0;
    while (offset < end && line.get_next_char (ref offset, out c)) columns += character_width (c);
    return columns;
}

private void message_selection_test () {
    var view = new View ();
    var chat = view.add_tab ("chat", "Chat");
    for (int i = 1; i <= 25; i++) chat.append_message ("12:00", "Alice", "first\nsecond", "", "", false, true, true, true, i.to_string ());
    view.draw (50, 12);
    assert (view.begin_message_selection ("/reply"));
    var picker = view.draw (50, 12);
    assert (!picker.cursor_visible && picker.get_row (11).plain_text ().has_prefix ("reply› j/k move"));
    assert (chat.selected_message_id == "25");
    for (int i = 0; i < 6; i++) view.handle_key (Key.TEXT, "k");
    assert (chat.selected_message_id == "19" && chat.scroll_offset > 0);
    string confirmed = "";
    view.message_selection_confirmed.connect ((buffer, action) => confirmed = action + buffer.selected_message_id);
    view.handle_key (Key.ENTER); assert (confirmed == "/reply19" && !view.selecting_messages);
    view.scroll (-int.MAX);
    view.draw (50, 12);
    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 20, 9));
    assert (chat.selected_message_id == "25");
    view.handle_key (Key.ESCAPE); assert (chat.selected_message_id == "");
    view.begin_message_selection ("/reply"); view.handle_key (Key.UP); view.handle_key (Key.ESCAPE);
    assert (!view.selecting_messages && chat.selected_message_id == "");

    view.scroll (-int.MAX);
    view.draw (50, 12);
    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 20, 9));
    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 20, 5, true, true));
    assert (string.joinv (",", chat.get_selected_message_ids ()) == "23,24,25");
    var frame = view.draw (50, 12);
    var renderer = new Renderer ();
    var theme = new Theme ("mono");
    renderer.use_theme (theme);
    var row_frame = new Frame (50, 1);
    for (int y = 3; y <= 9; y++) {
        row_frame.set_row (0, frame.get_row (y));
        renderer.invalidate ();
        assert (renderer.render (row_frame).contains (";7m") == (y >= 4));
    }
    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 20, 7, false));
    assert (string.joinv (",", chat.get_selected_message_ids ()) == "24,25");
    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 20, 3, true, true));
    assert (chat.selected_message_count == 2);
    view.handle_mouse (new MouseEvent (MouseButton.LEFT, 20, 3, true, false, true));
    assert (string.joinv (",", chat.get_selected_message_ids ()) == "22,23,24,25");

    assert (view.begin_message_selection ("/select", true));
    view.handle_key (Key.TEXT, "k");
    assert (chat.selected_message_id == "21" && chat.selected_message_count == 1);
    view.handle_key (Key.TEXT, "J");
    view.handle_key (Key.SHIFT_DOWN);
    assert (string.joinv (",", chat.get_selected_message_ids ()) == "21,22,23");
    view.handle_key (Key.ESCAPE);
    assert (string.joinv (",", chat.get_selected_message_ids ()) == "22,23,24,25");
    assert (chat.selected_message_id == "22");
    assert (view.begin_message_selection ("/select", true));
    view.handle_key (Key.TEXT, "K");
    view.handle_key (Key.ENTER);
    assert (confirmed == "/select21" && !view.selecting_messages);

    var selection = chat.message_selection;
    chat.clear ();
    for (int i = 24; i <= 26; i++)
        chat.append_message ("12:00", "Alice", "replacement", "", "", false, true, true, true, i.to_string ());
    chat.restore_message_selection (selection);
    assert (string.joinv (",", chat.get_selected_message_ids ()) == "24,25");
    assert (chat.selected_message_id == "25");
}

private void chat_prompt_test () {
    var view = new View ();
    var chat = view.add_tab ("chat", "#漢字 Forum", true);
    chat.editor.insert ("hello");
    var frame = view.draw (40, 8);
    assert (frame.get_row (7).plain_text ().strip () == "#漢字 Forum› hello");
    assert (frame.cursor_x == 18);

    frame = view.draw (18, 8);
    assert (frame.get_row (7).plain_text ().strip () == "#漢字 …› hello");
    assert (frame.cursor_x == 14);

    view.set_contacts ({ new Contact ("chat", "#Renamed", "", 0, ContactKind.GROUP) });
    frame = view.draw (40, 8);
    assert (frame.get_row (7).plain_text ().strip () == "#Renamed› hello");
}

private void hyperlink_test () {
    var text = new Text.link ("image.png", "file:///tmp/image%20one.png");
    var frame = new Frame (30, 2);
    frame.set_row (0, text.wrap (30).get (0));
    var renderer = new Renderer ();
    string output = renderer.render (frame);
    assert (output.contains ("\033]8;;file:///tmp/image%20one.png\033\\"));
    assert (output.contains ("image.png\033]8;;\033\\"));
    assert (renderer.render (frame) == "");
    frame.set_row (0, new Text.link ("image.png", "file:///tmp/changed.png").wrap (30).get (0));
    assert (renderer.render (frame).contains ("file:///tmp/changed.png"));
    frame.set_row (0, new Text.link ("bad", "file:///tmp/evil\033]title").wrap (30).get (0));
    assert (!renderer.render (frame).contains ("\033]8;;file"));
}

int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/terminal/renderer", renderer_test);
    Test.add_func ("/terminal/text", text_test);
    Test.add_func ("/terminal/markdown-inline", markdown_inline_test);
    Test.add_func ("/terminal/markdown-table", markdown_table_test);
    Test.add_func ("/terminal/markdown-code", markdown_code_test);
    Test.add_func ("/terminal/markdown-diff", markdown_diff_test);
    Test.add_func ("/terminal/input", input_test);
    Test.add_func ("/terminal/editor", editor_test);
    Test.add_func ("/terminal/view", view_test);
    Test.add_func ("/terminal/navigation", navigation_test);
    Test.add_func ("/terminal/irc-layout", irc_layout_test);
    Test.add_func ("/terminal/tab-overflow", tab_overflow_test);
    Test.add_func ("/terminal/completion", completion_test);
    Test.add_func ("/terminal/shared-history", shared_history_test);
    Test.add_func ("/terminal/contacts-tab", contacts_tab_test);
    Test.add_func ("/terminal/contacts-filter", contacts_filter_test);
    Test.add_func ("/terminal/message-format", message_format_test);
    Test.add_func ("/terminal/separator", separator_test);
    Test.add_func ("/terminal/themes", theme_test);
    Test.add_func ("/terminal/contact-order", contacts_order_test);
    Test.add_func ("/terminal/message-selection", message_selection_test);
    Test.add_func ("/terminal/chat-prompt", chat_prompt_test);
    Test.add_func ("/terminal/hyperlinks", hyperlink_test);
    return Test.run ();
}
