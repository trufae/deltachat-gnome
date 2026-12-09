namespace Dc {
    internal class ConversationExportDialog : Adw.Dialog {
        private unowned Window window;
        private ConversationExport exporter;
        private Gtk.CheckButton[] format_buttons = {};
        private Gtk.CheckButton attachments;
        private Gtk.Box options;
        private Gtk.Label destination_hint;
        private Gtk.Label status;
        private Gtk.Spinner spinner;
        private Gtk.Button save_button;
        private Gtk.Button cancel_button;
        private Cancellable? cancel;
        private bool dialog_closed;

        public ConversationExportDialog (Window window, RpcClient rpc, int account_id,
                                         int chat_id, int[]? selected_ids = null) {
            this.window = window;
            exporter = new ConversationExport (rpc, account_id, chat_id, selected_ids);
            title = selected_ids == null ? _("Export Conversation") : _("Export Selected Messages");
            content_width = 390;

            var toolbar = new Adw.ToolbarView ();
            toolbar.add_top_bar (new Adw.HeaderBar ());
            child = toolbar;

            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
            box.margin_start = box.margin_end = 20;
            box.margin_top = 12;
            box.margin_bottom = 20;
            var scroll = new Gtk.ScrolledWindow ();
            scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
            scroll.propagate_natural_height = true;
            scroll.child = box;
            toolbar.content = scroll;

            options = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            box.append (options);
            if (selected_ids != null) {
                var scope = left_label (ngettext ("%d selected message", "%d selected messages",
                    selected_ids.length).printf (selected_ids.length));
                scope.add_css_class ("dim-label");
                options.append (scope);
            }

            var formats = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
            var heading = left_label (_("Choose one or more formats"));
            heading.add_css_class ("heading");
            formats.append (heading);
            string[] labels = { _("JSON"), _("CSV"), _("Markdown"), _("HTML"), _("Plain Text") };
            foreach (string label in labels) {
                var check = new Gtk.CheckButton.with_label (label);
                format_buttons += check;
                formats.append (check);
                check.toggled.connect (update_options);
            }
            options.append (formats);

            attachments = new Gtk.CheckButton.with_label (_("Include downloaded attachments"));
            attachments.toggled.connect (update_options);
            options.append (attachments);

            destination_hint = left_label ("");
            destination_hint.add_css_class ("dim-label");
            options.append (destination_hint);

            var feedback = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            spinner = new Gtk.Spinner ();
            spinner.visible = false;
            feedback.append (spinner);
            status = left_label ("");
            status.selectable = true;
            status.hexpand = true;
            status.visible = false;
            feedback.append (status);
            box.append (feedback);

            var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            buttons.halign = Gtk.Align.END;
            cancel_button = new Gtk.Button.with_label (_("Cancel"));
            cancel_button.clicked.connect (() => {
                if (cancel != null) cancel.cancel ();
                else close ();
            });
            buttons.append (cancel_button);
            save_button = new Gtk.Button.with_label (_("Export…"));
            save_button.add_css_class ("suggested-action");
            save_button.clicked.connect (() => save.begin ());
            buttons.append (save_button);
            box.append (buttons);
            default_widget = save_button;
            format_buttons[format_buttons.length - 1].active = true;

            exporter.messages_loaded.connect (() => status.label = _("Saving export…"));
            close_attempt.connect (() => cancel?.cancel ());
            closed.connect (() => {
                dialog_closed = true;
                cancel?.cancel ();
            });
        }

        private static Gtk.Label left_label (string text) {
            var label = new Gtk.Label (text);
            label.wrap = true;
            label.wrap_mode = Pango.WrapMode.WORD_CHAR;
            label.xalign = 0;
            return label;
        }

        private ExportFormat selected_formats () {
            ExportFormat formats = 0;
            for (int i = 0; i < format_buttons.length; i++) {
                if (format_buttons[i].active) formats |= ConversationExport.FORMATS[i];
            }
            return formats;
        }

        private void update_options () {
            var formats = selected_formats ();
            save_button.sensitive = formats != 0 && cancel == null;
            destination_hint.visible = formats != 0;
            destination_hint.label = ConversationExport.uses_folder (formats, attachments.active)
                ? _("Save together in a new folder.") : _("Save as a single file.");
        }

        private async void save () {
            var formats = selected_formats ();
            if (formats == 0 || cancel != null) return;
            bool include_attachments = attachments.active;
            bool folder = ConversationExport.uses_folder (formats, include_attachments);
            var picker = new Gtk.FileDialog ();
            picker.title = folder ? _("Choose Where to Create the Export Folder") : _("Save Conversation Export");
            if (!folder)
                picker.initial_name = exporter.suggested_name () + "." + formats.extension ();

            cancel = new Cancellable ();
            can_close = false;
            options.sensitive = false;
            status.visible = false;
            update_options ();
            try {
                var destination = folder
                    ? yield picker.select_folder (window, cancel)
                    : yield picker.save (window, cancel);
                cancel.set_error_if_cancelled ();
                spinner.visible = spinner.spinning = true;
                status.visible = true;
                status.label = _("Reading messages…");
                var saved = yield exporter.save (destination, formats, include_attachments, cancel);
                if (dialog_closed) return;

                uint count = exporter.message_count;
                string summary = ngettext ("%u message exported", "%u messages exported", count).printf (count);
                if (exporter.missing_messages > 0) {
                    count = exporter.missing_messages;
                    summary += "\n" + ngettext ("%u message unavailable", "%u messages unavailable", count).printf (count);
                }
                if (exporter.missing_full_bodies > 0) {
                    count = exporter.missing_full_bodies;
                    summary += "\n" + ngettext ("Full text unavailable for %u message",
                        "Full text unavailable for %u messages", count).printf (count);
                }
                if (exporter.missing_attachments > 0) {
                    count = exporter.missing_attachments;
                    summary += "\n" + ngettext ("%u attachment unavailable", "%u attachments unavailable", count).printf (count);
                }
                status.label = summary + "\n\n" + saved.get_parse_name ();
                options.visible = false;
                save_button.visible = false;
                cancel_button.label = _("Done");
                default_widget = cancel_button;
                cancel_button.grab_focus ();
            } catch (Error e) {
                if (dialog_closed) return;
                status.visible = !is_dialog_dismissal (e);
                if (status.visible) status.label = _("Export failed: ") + e.message;
            } finally {
                cancel = null;
                can_close = true;
                spinner.visible = spinner.spinning = false;
                options.sensitive = true;
                update_options ();
            }
        }
    }
}
