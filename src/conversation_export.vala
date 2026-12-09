namespace Dc {
    [Flags]
    internal enum ExportFormat {
        JSON, CSV, MARKDOWN, HTML, TEXT;

        public string extension () {
            switch (this) {
            case JSON: return "json";
            case CSV: return "csv";
            case MARKDOWN: return "md";
            case HTML: return "html";
            default: return "txt";
            }
        }
    }

    internal class ConversationExport : Object {
        private const uint BATCH_SIZE = 100;
        public const ExportFormat[] FORMATS = {
            ExportFormat.JSON, ExportFormat.CSV, ExportFormat.MARKDOWN,
            ExportFormat.HTML, ExportFormat.TEXT
        };

        private RpcClient rpc;
        private int account_id;
        private int chat_id;
        private int[]? selected_ids;
        public uint message_count { get; private set; }
        public uint missing_messages { get; private set; }
        public uint missing_full_bodies { get; private set; }
        public uint missing_attachments { get; private set; }
        public signal void messages_loaded ();

        private class Entry {
            public Message message;
            public string sender;
            public string timestamp;
            public string attachment_name;
            public string attachment_path = "";

            public Entry (Message message) {
                this.message = message;
                sender = message.override_sender_name ?? message.sender_name ?? "";
                if (sender == "") sender = message.sender_address ?? "";
                var date = new DateTime.from_unix_utc (message.timestamp);
                timestamp = date != null && message.timestamp != 0
                    ? date.format_iso8601 () : "";
                attachment_name = message.has_file
                    ? message.display_file_name (SaveFolder.attachment_name (message.file_path ?? "")) : "";
            }
        }

        public ConversationExport (RpcClient rpc, int account_id, int chat_id,
                                   int[]? selected_ids) {
            this.rpc = rpc;
            this.account_id = account_id;
            this.chat_id = chat_id;
            this.selected_ids = selected_ids;
        }

        public string suggested_name () {
            return "parla-chat-%d-%s".printf (chat_id,
                new DateTime.now_local ().format ("%Y%m%d-%H%M%S"));
        }

        public static bool uses_folder (ExportFormat formats, bool attachments) {
            return attachments || (formats & (formats - 1)) != 0;
        }

        public async File save (File destination, ExportFormat formats,
                                bool attachments, Cancellable cancel) throws Error {
            cancel.set_error_if_cancelled ();
            message_count = missing_messages = missing_full_bodies = missing_attachments = 0;
            var chat = yield rpc.get_full_chat_by_id_for (account_id, chat_id);
            cancel.set_error_if_cancelled ();
            if (chat == null) throw new IOError.NOT_FOUND (_("Chat is no longer available"));
            string name = json_str (chat, "name") ?? _("Chat");
            var entries = yield read_messages (cancel);
            if (entries.length == 0)
                throw new IOError.NOT_FOUND (_("No messages available to export"));
            message_count = entries.length;
            messages_loaded ();

            File? folder = null;
            var created = new GenericArray<File> ();
            try {
                if (uses_folder (formats, attachments)) {
                    folder = yield create_folder (destination, suggested_name (), cancel);
                    created.add (folder);
                    if (attachments)
                        yield copy_attachments (entries, folder, created, cancel);
                }

                foreach (var format in FORMATS) {
                    if ((formats & format) == 0) continue;
                    cancel.set_error_if_cancelled ();
                    var target = folder == null ? destination
                        : folder.get_child ("conversation." + format.extension ());
                    if (folder != null) created.add (target);
                    string contents = yield render (format, name, entries, cancel);
                    yield target.replace_contents_async (contents.data, null, false,
                        FileCreateFlags.PRIVATE | FileCreateFlags.REPLACE_DESTINATION,
                        cancel, null);
                }
                return folder ?? destination;
            } catch (Error e) {
                // Remove only the files and directories owned by this export.
                for (uint i = created.length; i > 0; i--) {
                    try {
                        yield created[i - 1].delete_async ();
                    } catch (Error cleanup_error) {
                        if (!(cleanup_error is IOError.NOT_FOUND))
                            debug ("Export cleanup: %s", cleanup_error.message);
                    }
                }
                throw e;
            }
        }

        private async GenericArray<Entry> read_messages (Cancellable cancel) throws Error {
            var entries = new GenericArray<Entry> ();
            Json.Array? history = null;
            uint count;
            if (selected_ids == null) {
                history = yield rpc.get_message_ids_for (account_id, chat_id);
                cancel.set_error_if_cancelled ();
                if (history == null) throw new IOError.FAILED (_("Could not read the chat history"));
                count = history.get_length ();
            } else {
                count = selected_ids.length;
            }

            for (uint offset = 0; offset < count; offset += BATCH_SIZE) {
                uint size = uint.min (BATCH_SIZE, count - offset);
                var ids = new int[size];
                for (uint i = 0; i < size; i++) {
                    ids[i] = history != null ? (int) history.get_int_element (offset + i)
                        : selected_ids[offset + i];
                }
                var batch = yield rpc.get_messages_for (account_id, ids);
                cancel.set_error_if_cancelled ();
                if (batch == null) throw new IOError.FAILED (_("Could not read the chat history"));
                foreach (int id in ids) {
                    var obj = json_obj (batch, id.to_string ());
                    if (obj == null || (obj.has_member ("kind") && json_str (obj, "kind") != "message")) {
                        missing_messages++;
                        continue;
                    }
                    var msg = RpcParsers.parse_message (obj);
                    if (msg.id != id || msg.chat_id != chat_id || msg.state == MessageState.OUT_DRAFT) {
                        missing_messages++;
                        continue;
                    }
                    if (msg.has_html) {
                        string? html = yield read_full_body (id, cancel);
                        if (html == null || html == "") {
                            missing_full_bodies++;
                        } else {
                            string full_text = message_html_to_text (html);
                            if (full_text != "") msg.text = full_text;
                        }
                    }
                    entries.add (new Entry (msg));
                }
            }
            return entries;
        }

        private async string? read_full_body (int id, Cancellable cancel) throws Error {
            string? html;
            try {
                html = yield rpc.get_message_html_for (account_id, id);
            } catch (IOError.FAILED e) {
                cancel.set_error_if_cancelled ();
                if (!rpc.is_connected) throw e;
                // Core can no longer resolve this body, but the batch text is usable.
                return null;
            }
            cancel.set_error_if_cancelled ();
            return html;
        }

        private static async File create_folder (File parent, string name,
                                                 Cancellable cancel) throws Error {
            for (int i = 1; ; i++) {
                var folder = parent.get_child (i == 1 ? name : "%s (%d)".printf (name, i));
                try {
                    cancel.set_error_if_cancelled ();
                    yield folder.make_directory_async ();
                    return folder;
                } catch (IOError.EXISTS e) {
                    continue;
                }
            }
        }

        private async void copy_attachments (GenericArray<Entry> entries, File folder,
                                             GenericArray<File> created,
                                             Cancellable cancel) throws Error {
            File? files = null;
            foreach (var entry in entries) {
                var msg = entry.message;
                if (!msg.has_file) continue;
                cancel.set_error_if_cancelled ();
                if (msg.file_path == null || !FileUtils.test (msg.file_path, FileTest.IS_REGULAR)) {
                    missing_attachments++;
                    continue;
                }
                if (files == null) {
                    files = folder.get_child ("attachments");
                    yield files.make_directory_async ();
                    created.add (files);
                }
                string leaf = SaveFolder.attachment_name (entry.attachment_name);
                // These characters can appear in names received on Unix.
                leaf = leaf.delimit ("<>:\"/\\|?*\t\r\n", '_');
                if (leaf.length > 200) {
                    int dot = leaf.last_index_of_char ('.');
                    string extension = dot > 0 && leaf.length - dot <= 20 ? leaf.substring (dot) : "";
                    leaf = SaveFolder.attachment_name (leaf.substring (0, 200 - extension.length)
                        .make_valid () + extension);
                }
                string filename = "%d-%s".printf (msg.id, leaf);
                var target = files.get_child (filename);
                created.add (target);
                var source = File.new_for_path (msg.file_path);
                try {
                    yield source.copy_async (target, FileCopyFlags.NONE, Priority.DEFAULT, cancel, null);
                    entry.attachment_path = "attachments/" + filename;
                } catch (IOError.NOT_FOUND e) {
                    if (target.query_exists ()) yield target.delete_async ();
                    missing_attachments++;
                }
            }
        }

        private async string render (ExportFormat format, string name, GenericArray<Entry> entries,
                                     Cancellable cancel) throws Error {
            var output = new StringBuilder ();
            switch (format) {
            case ExportFormat.JSON:
                output.append_printf ("{\n  \"chat_id\": %d,\n  \"chat_name\": %s,\n  \"messages\": [\n",
                    chat_id, json_string (name));
                break;
            case ExportFormat.CSV:
                output.append ("id,timestamp,sender,sender_address,type,text,attachment_name,attachment_path\r\n");
                break;
            case ExportFormat.MARKDOWN:
                output.append_printf ("# %s\n", markdown_inline (name));
                break;
            case ExportFormat.HTML:
                string title = Markup.escape_text (name);
                output.append_printf ("""<!doctype html>
<html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
<title>%s</title>
<style>
:root { color-scheme: light dark; }
body { max-width: 48rem; margin: 2rem auto; padding: 0 1rem; font: 1rem/1.5 system-ui, sans-serif; }
article { border-top: 1px solid GrayText; padding: 1rem 0; overflow-wrap: anywhere; }
article p { margin: .5rem 0; white-space: pre-wrap; }
time { color: GrayText; }
</style></head><body><main><h1>%s</h1>
""", title, title);
                break;
            default:
                output.append_printf ("%s\n", name);
                break;
            }

            for (uint i = 0; i < entries.length; i++) {
                if (i % BATCH_SIZE == 0) {
                    Idle.add (render.callback);
                    yield;
                    cancel.set_error_if_cancelled ();
                }
                var entry = entries[i];
                string body = entry.message.text ?? "";
                switch (format) {
                case ExportFormat.JSON:
                    if (i > 0) output.append (",\n");
                    output.append ("    ").append (entry_json (entry));
                    break;
                case ExportFormat.CSV:
                    output.append_printf ("%d", entry.message.id);
                    foreach (string field in new string[] {
                        entry.timestamp, entry.sender, entry.message.sender_address ?? "",
                        entry.message.view_type ?? "", body, entry.attachment_name, entry.attachment_path
                    }) output.append_c (',').append (csv_field (field));
                    output.append ("\r\n");
                    break;
                case ExportFormat.MARKDOWN:
                    output.append_printf ("\n### %s · %s\n\n",
                        markdown_inline (entry.sender), entry.timestamp);
                    if (body != "") {
                        foreach (string line in body.replace ("\r\n", "\n").replace ("\r", "\n").split ("\n"))
                            output.append ("> ").append (markdown_inline (line)).append_c ('\n');
                    }
                    append_attachment (output, entry, format);
                    break;
                case ExportFormat.HTML:
                    output.append_printf ("<article><header><strong>%s</strong> <time>%s</time></header>\n",
                        Markup.escape_text (entry.sender), entry.timestamp);
                    if (body != "") output.append_printf ("<p>%s</p>\n", Markup.escape_text (body));
                    append_attachment (output, entry, format);
                    output.append ("</article>\n");
                    break;
                default:
                    output.append_printf ("\n%s  %s\n%s\n", entry.timestamp, entry.sender, body);
                    append_attachment (output, entry, format);
                    break;
                }
            }
            if (format == ExportFormat.JSON) output.append ("\n  ]\n}\n");
            if (format == ExportFormat.HTML) output.append ("</main></body></html>\n");
            return output.str;
        }

        private static string json_string (string value) {
            var node = new Json.Node (Json.NodeType.VALUE);
            node.set_string (value);
            return Json.to_string (node, false);
        }

        private static string entry_json (Entry entry) {
            var msg = entry.message;
            var obj = new Json.Object ();
            obj.set_int_member ("id", msg.id);
            obj.set_string_member ("timestamp", entry.timestamp);
            obj.set_string_member ("sender", entry.sender);
            obj.set_string_member ("sender_address", msg.sender_address ?? "");
            obj.set_string_member ("type", msg.view_type ?? "");
            obj.set_string_member ("text", msg.text ?? "");
            if (entry.attachment_name != "") {
                var attachment = new Json.Object ();
                attachment.set_string_member ("name", entry.attachment_name);
                if (msg.file_mime != null) attachment.set_string_member ("mime_type", msg.file_mime);
                if (entry.attachment_path != "") attachment.set_string_member ("path", entry.attachment_path);
                obj.set_object_member ("attachment", attachment);
            }
            var node = new Json.Node (Json.NodeType.OBJECT);
            node.set_object (obj);
            return Json.to_string (node, false);
        }

        private static string csv_field (string value) {
            // Spreadsheet apps may evaluate formulas even in quoted fields.
            string stripped = value.chug ();
            bool formula = (stripped != "" && "=+-@".index_of_char (stripped[0]) >= 0)
                || (value != "" && "\t\r\n".index_of_char (value[0]) >= 0);
            return (formula ? "\"'" : "\"") + value.replace ("\"", "\"\"") + "\"";
        }

        private static string markdown_inline (string value) {
            var escaped = new StringBuilder ();
            int offset = 0;
            unichar c;
            while (value.get_next_char (ref offset, out c)) {
                if (c == '\n' || c == '\r') c = ' ';
                if ("\\&<>`*_{}[]()#+-.!|~=".index_of_char (c) >= 0)
                    escaped.append_c ('\\');
                escaped.append_unichar (c);
            }
            return escaped.str;
        }

        private static void append_attachment (StringBuilder output, Entry entry, ExportFormat format) {
            if (entry.attachment_name == "") return;
            string name = entry.attachment_name;
            string path = entry.attachment_path;
            switch (format) {
            case ExportFormat.MARKDOWN:
                output.append_c ('\n');
                if (path == "") output.append_printf ("%s\n", markdown_inline (name));
                else output.append_printf ("[%s](%s)\n", markdown_inline (name),
                    Uri.escape_string (path, "/", false));
                break;
            case ExportFormat.HTML:
                if (path == "") output.append_printf ("<p>%s</p>\n", Markup.escape_text (name));
                else output.append_printf ("<p><a download href=\"%s\">%s</a></p>\n",
                    Uri.escape_string (path, "/", false), Markup.escape_text (name));
                break;
            default:
                output.append_printf ("%s\n", path == "" ? name : path);
                break;
            }
        }
    }
}
