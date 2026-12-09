using Dc;

public int run_fake_export_core (string attachment) {
    string? line;
    while ((line = stdin.read_line ()) != null) {
        var request = object_from_json (line);
        var args = request.get_array_member ("params");
        string method = request.get_string_member ("method");
        if (method != "get_system_info") assert (args.get_int_element (0) == 1);
        var result = new Json.Node (Json.NodeType.NULL);
        switch (method) {
        case "get_system_info":
            result.init_object (new Json.Object ());
            break;
        case "get_full_chat_by_id":
            result.init_object (object_from_json ("""{"name":"Team <3"}"""));
            break;
        case "get_message_ids":
            var history = new Json.Array ();
            for (int id = 10; id <= 111; id++) history.add_int_element (id);
            result.init_array (history);
            break;
        case "get_messages":
            var ids = args.get_array_element (1);
            assert (ids.get_length () <= 100);
            var messages = new Json.Object ();
            for (uint i = 0; i < ids.get_length (); i++) {
                int id = (int) ids.get_int_element (i);
                if (id == 50) continue;
                var msg = object_from_json ("""{"kind":"message","chatId":10,"timestamp":1700000000,
                    "sender":{"id":2,"displayName":"Alice & Bob"}}""");
                msg.set_int_member ("id", id);
                msg.set_string_member ("text", id == 10 ? "=1+2, \"quoted\"\nping <script>"
                    : "Message %d".printf (id));
                if (id == 11) {
                    msg.set_boolean_member ("hasHtml", true);
                    msg.set_string_member ("viewType", "Sticker");
                    msg.set_string_member ("file", attachment);
                    msg.set_string_member ("fileName", "../sticker #1.png");
                } else if (id == 12) {
                    msg.set_string_member ("fileName", "missing.jpg");
                }
                if (id == 12 || id == 13) msg.set_boolean_member ("hasHtml", true);
                messages.set_object_member (id.to_string (), msg);
            }
            result.init_object (messages);
            break;
        case "get_message_html":
            int id = (int) args.get_int_element (1);
            if (id == 12) {
                stdout.printf ("""{"jsonrpc":"2.0","id":%s,"error":{"code":-32000,"message":"Message removed"}}""" + "\n",
                    request.get_int_member ("id").to_string ());
                stdout.flush ();
                continue;
            }
            assert (id == 11 || id == 13);
            if (id == 11) result.init_string ("<!DOCTYPE html><html><head><title>Hidden</title></head>" +
                "<body>\n&nbsp; Full message<br/>\n<br/>\nSecond line &eacute; &#x1F642; &#233; &amp;eacute;" +
                "<br>\r\n<a title=\"x > y\">Third line</a> &sup; &sup2; &NotEqualTilde;" +
                "<pre>  Fourth\n    Fifth</pre></body></html>");
            break;
        default:
            assert_not_reached ();
        }
        stdout.printf ("{\"jsonrpc\":\"2.0\",\"id\":%s,\"result\":%s}\n",
            request.get_int_member ("id").to_string (), Json.to_string (result, false));
        stdout.flush ();
    }
    return 0;
}

private string export_contents (File file) throws Error {
    string contents;
    FileUtils.get_contents (file.get_path (), out contents);
    return contents;
}

private async void check_export (string executable) throws Error {
    var parent = File.new_for_path (DirUtils.make_tmp ("parla-export-test-XXXXXX"));
    var source = parent.get_child ("sticker.png");
    FileUtils.set_contents (source.get_path (), "attachment bytes");
    var rpc = new RpcClient ();
    yield rpc.start ({ executable, "--fake-export-core", source.get_path () });
    rpc.account_id = 2;
    var cancel = new Cancellable ();

    var selected = new ConversationExport (rpc, 1, 10, { 11, 12, 111 });
    var single = parent.get_child ("selected.txt");
    var saved = yield selected.save (single, ExportFormat.TEXT, false, cancel);
    assert (saved.equal (single) && selected.message_count == 3 && selected.missing_full_bodies == 1);
    string text = export_contents (single);
    string full_text = "  Full message\n\nSecond line é 🙂 é &eacute;\n" +
        "Third line ⊃ ² ≂̸\n  Fourth\n    Fifth";
    assert (full_text in text && "Message 111" in text && !("Hidden" in text));
    assert ("Message 12\n" in text);
    assert (!("Message 110" in text) && !("ping" in text) && !("attachments/" in text));

    var full = new ConversationExport (rpc, 1, 10, null);
    var folder = yield full.save (parent, ExportFormat.JSON | ExportFormat.CSV |
        ExportFormat.MARKDOWN | ExportFormat.HTML | ExportFormat.TEXT, true, cancel);
    assert (full.message_count == 101 && full.missing_messages == 1 && full.missing_attachments == 1);
    assert (full.missing_full_bodies == 2);
    var json = object_from_json (export_contents (folder.get_child ("conversation.json")));
    var messages = json.get_array_member ("messages");
    assert (messages.get_length () == 101);
    assert (messages.get_object_element (0).get_int_member ("id") == 10);
    assert (messages.get_object_element (100).get_int_member ("id") == 111);
    assert (messages.get_object_element (1).get_string_member ("text") == full_text);
    assert (messages.get_object_element (2).get_string_member ("text") == "Message 12");
    assert (messages.get_object_element (3).get_string_member ("text") == "Message 13");
    var attachment = messages.get_object_element (1).get_object_member ("attachment");
    string path = attachment.get_string_member ("path");
    assert (path == "attachments/11-sticker #1.png");
    var copied = folder.resolve_relative_path (path);
    assert (export_contents (copied) == "attachment bytes");
    assert (!messages.get_object_element (2).get_object_member ("attachment").has_member ("path"));

    string csv = export_contents (folder.get_child ("conversation.csv"));
    assert ("\"'=1+2, \"\"quoted\"\"\nping <script>\"" in csv);
    string html = export_contents (folder.get_child ("conversation.html"));
    assert ("ping &lt;script&gt;" in html && !("<script>" in html));
    assert ("href=\"attachments/11-sticker%20%231.png\"" in html);
    assert ("](attachments/11-sticker%20%231.png)" in export_contents (folder.get_child ("conversation.md")));

    copied.delete ();
    copied.get_parent ().delete ();
    foreach (var format in ConversationExport.FORMATS)
        folder.get_child ("conversation." + format.extension ()).delete ();
    folder.delete ();
    single.delete ();
    source.delete ();
    parent.delete ();
    rpc.stop ();
}

public void test_conversation_export (string executable) {
    var loop = new MainLoop ();
    check_export.begin (executable, (obj, result) => {
        try {
            check_export.end (result);
        } catch (Error e) {
            error ("Conversation export: %s", e.message);
        }
        loop.quit ();
    });
    loop.run ();
}
