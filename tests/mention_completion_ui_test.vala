/* Display test using the offline retry fixture:
 * python3 tests/message_retry_ui_test.py builddir/core-compat-test --mention-completion-ui
 */
using Dc;

private async void check_mention_completion_ui (Dc.Application app, Dc.Window window) {
    try {
        for (int i = 0; i < 100 && app.rpc.account_id == 0; i++) yield nap (50);
        var rpc = app.rpc;
        assert (rpc.account_id == 1);
        yield nap (100);
        yield rpc.call ("test_chats", Params.begin ().build ());
        yield rpc.add_contact_to_chat (10, 42);
        yield window.open_chat_from_notification (1, 10);
        var view = window.current_view ();
        assert (view != null);
        var compose = search_widget (view, typeof (ComposeBar));
        var entry = search_widget (compose, typeof (Gtk.TextView));
        var popup = search_widget (entry, typeof (Gtk.Popover));
        assert (popup != null && popup.has_css_class ("mention-popover"));

        view.focus_entry ();
        view.type_into_entry ("@");
        for (int i = 0; i < 100 && !popup.get_mapped (); i++) yield nap (10);
        assert (popup.get_mapped ());
        assert (search_widget (popup, typeof (Gtk.Label), "Alice") != null);
        assert (search_widget (popup, typeof (Gtk.Label), "Bob") == null);

        // Core sends only ChatModified. Keep the existing @ query open.
        yield rpc.add_contact_to_chat (10, 43);
        for (int i = 0; i < 100 && search_widget (popup, typeof (Gtk.Label), "Bob") == null; i++)
            yield nap (10);
        assert (popup.get_mapped ());
        assert (search_widget (popup, typeof (Gtk.Label), "Bob") != null);

        yield rpc.remove_contact_from_chat (10, 43);
        for (int i = 0; i < 100 && search_widget (popup, typeof (Gtk.Label), "Bob") != null; i++)
            yield nap (10);
        assert (popup.get_mapped ());
        assert (search_widget (popup, typeof (Gtk.Label), "Bob") == null);
        assert (search_widget (popup, typeof (Gtk.Label), "Alice") != null);
        window.destroy ();
        rpc.stop ();
        stdout.printf ("Mention completion follows group membership events: PASS\n");
    } catch (Error e) { error ("Mention completion UI: %s", e.message); }
}

public int run_mention_completion_ui_test () {
    Adw.init ();
    var app = new Dc.Application ();
    app.flags |= ApplicationFlags.NON_UNIQUE;
    try { app.register (null); }
    catch (Error e) { error ("Register mention completion test: %s", e.message); }
    var window = new Dc.Window (app);
    window.present ();
    var loop = new MainLoop ();
    check_mention_completion_ui.begin (app, window, () => { loop.quit (); });
    loop.run ();
    return 0;
}
