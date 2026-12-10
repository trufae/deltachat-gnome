using Dc;

public int run_realtime_settings_test () {
    assert (Environment.get_variable ("PARLA_TEST_CONFIG") == Environment.get_user_config_dir ());
    var settings = new SettingsManager ();
    settings.load ();
    assert (settings.webxdc_realtime);
    assert (!settings.webxdc_allow_internet);
    settings.save_webxdc_realtime (false);
    var restored = new SettingsManager ();
    restored.load ();
    assert (!restored.webxdc_realtime && !restored.webxdc_allow_internet);
    restored.save_webxdc_realtime (true);
    settings.load ();
    assert (settings.webxdc_realtime && !settings.webxdc_allow_internet);
    stdout.printf ("Realtime enabled by default, persisted opt-out, separate internet policy: PASS\n");
    return 0;
}

#if WEBXDC
// The page drives its own JS. Tests observe the public broker/core boundary,
// so the same contract runs with every real sandbox and native web engine.
private async void wait_status (RpcClient rpc, int account, string payload) throws Error {
    for (int i = 0; i < 1000; i++) {
        var result = yield rpc.call ("test_calls", Params.begin ().build ());
        foreach (var node in result.get_array ().get_elements ()) {
            var call = node.get_object ();
            if (call.get_string_member ("method") != "send_webxdc_status_update") continue;
            var args = call.get_array_member ("params");
            if (args.get_int_element (0) == account && args.get_string_element (2).contains (payload)) return;
        }
        yield nap (20);
    }
    error ("Missing sandboxed app status %s for profile %d", payload, account);
}

private async uint wait_webxdc_call (RpcClient rpc, string method, int param, int value,
                                    uint after = 0) throws Error {
    for (int i = 0; i < 200; i++) {
        var result = yield rpc.call ("test_calls", Params.begin ().build ());
        var calls = result.get_array ();
        for (uint j = after; j < calls.get_length (); j++) {
            var call = calls.get_object_element (j);
            if (call.get_string_member ("method") == method
                    && call.get_array_member ("params").get_int_element (param) == value) return j + 1;
        }
        yield nap (20);
    }
    error ("Missing %s with argument %d set to %d", method, param, value);
}

private async void check_realtime_ui () {
    var rpc = new RpcClient ();
    var settings = new SettingsManager ();
    settings.load ();
    try {
        yield rpc.start ({ test_executable, "--fake-realtime" });
        rpc.account_id = 1;
        Webxdc.setup (rpc, settings);
        var handler = new EventHandler (rpc);
        handler.start.begin ();
        yield rpc.call ("test_link", Params.begin ().build ());
        string page = """<!doctype html><script src='webxdc.js'></script><script>
const reportLocation = () => {
  if (location.hash) webxdc.sendUpdate({payload: location.pathname + location.search + location.hash}, '');
};
reportLocation();
addEventListener('hashchange', reportLocation);
if (location.hash === '#first') {
  webxdc.setUpdateListener(update => webxdc.sendUpdate({payload: 'old:' + update.payload}, ''), 0);
}
if (webxdc.joinRealtimeChannel) {
  const c = webxdc.joinRealtimeChannel();
  let received = false;
  const timer = setInterval(() => c.send(new Uint8Array([0,127,128,255])), 100);
  c.setListener(data => {
    if (data.length === 128000 && data.every(byte => byte === 255)) {
      webxdc.sendUpdate({payload: 'maximum-packet'}, '');
      return;
    }
    if (received) return;
    received = true;
    clearInterval(timer);
    c.send(new Uint8Array([0,127,128,255]));
    c.send(new Uint8Array(128000).fill(255));
    webxdc.sendUpdate({payload: {received: Array.from(data)}}, '');
  });
  webxdc.sendUpdate({payload: 'ready'}, '');
} else {
  webxdc.sendUpdate({payload: 'disabled'}, '');
  window.webkit.messageHandlers.webxdc.postMessage(JSON.stringify({type:'realtime-join',channel:'bypass'}));
}
</script>""";
        foreach (string filename in new string[] { "index.html", "pages/board.html" })
            yield rpc.call ("test_page", Params.begin ().add_string (filename).add_string (page).build ());
        yield rpc.call ("test_page", Params.begin ().add_string ("pages/Team Board.html").add_string ("""
<!doctype html><script src='webxdc.js'></script><script>
webxdc.setUpdateListener(update => webxdc.sendUpdate({payload: 'new:' + update.payload}, ''), 0);
webxdc.sendUpdate({payload: 'new-listener:' + location.pathname + location.search + location.hash}, '');
</script>""").build ());
        yield rpc.call ("test_add_update", Params.begin ().add_string ("history").build ());
        var msg = new Message ();
        msg.id = 100; msg.chat_id = 10; msg.file_name = "realtime.xdc";
        Webxdc.open (null, rpc, msg, "pages/board.html?mode=chat#first");
        rpc.account_id = 2;
        Webxdc.open (null, rpc, msg);
        yield wait_status (rpc, 1, "ready");
        yield wait_status (rpc, 2, "ready");
        yield wait_status (rpc, 1, "[0,127,128,255]");
        yield wait_status (rpc, 2, "[0,127,128,255]");
        yield wait_status (rpc, 1, "maximum-packet");
        yield wait_status (rpc, 2, "maximum-packet");
        yield wait_status (rpc, 1, "/pages/board.html?mode=chat#first");
        rpc.account_id = 1;
        Webxdc.open (null, rpc, msg, "pages/board.html?mode=chat#second");
        yield wait_status (rpc, 1, "/pages/board.html?mode=chat#second");
        yield wait_status (rpc, 1, "old:history");

        // Hold the old listener's reply until the new page asks for history from zero.
        yield rpc.call ("test_add_update", Params.begin ().add_string ("recent").build ());
        yield rpc.call ("test_hold", Params.begin ().add_string ("get_webxdc_status_updates").build ());
        Webxdc.handle_event (rpc, 1, "WebxdcStatusUpdate", object_from_json ("{\"msgId\":100}"));
        yield wait_webxdc_call (rpc, "get_webxdc_status_updates", 2, 1);
        uint before_navigation = (yield rpc.call ("test_calls", Params.begin ().build ()))
            .get_array ().get_length ();
        Webxdc.open (null, rpc, msg, "pages/Team%20Board.html?mode=team#new");
        yield wait_status (rpc, 1, "new-listener:/pages/Team%20Board.html?mode=team#new");
        yield rpc.call ("test_release", Params.begin ().build ());
        yield wait_webxdc_call (rpc, "get_webxdc_status_updates", 2, 0, before_navigation);
        yield wait_status (rpc, 1, "new:history");
        yield wait_status (rpc, 1, "new:recent");
        rpc.account_id = 2;
        Webxdc.handle_event (rpc, 1, "WebxdcInstanceDeleted", object_from_json ("{\"msgId\":100}"));
        assert (Webxdc.running_apps (1, 10).length == 0);
        assert (Webxdc.is_running (100));
        settings.save_webxdc_realtime (false);
        for (int i = 0; i < 100 && Webxdc.is_running (100); i++) yield nap (10);
        assert (!Webxdc.is_running (100));
        var previous = yield rpc.call ("test_calls", Params.begin ().build ());
        uint before = previous.get_array ().get_length ();
        Webxdc.open (null, rpc, msg);
        yield wait_status (rpc, 2, "disabled");
        yield nap (100);
        var after = yield rpc.call ("test_calls", Params.begin ().build ());
        for (uint i = before; i < after.get_array ().get_length (); i++) {
            assert (after.get_array ().get_object_element (i).get_string_member ("method")
                != "send_webxdc_realtime_advertisement");
        }
        settings.save_webxdc_apps (false);
        for (int i = 0; i < 100 && Webxdc.is_running (100); i++) yield nap (10);
        assert (!Webxdc.is_running (100));
        stdout.printf ("Sandboxed apps exchange binary data; profile isolation and policy revocation: PASS\n");
    } catch (Error e) { error ("Realtime UI: %s", e.message); }
    rpc.stop ();
}

public int run_realtime_ui_test () {
    Adw.init ();
    var loop = new MainLoop ();
    check_realtime_ui.begin (() => { loop.quit (); });
    loop.run ();
    return 0;
}

private async Gtk.Button? wait_info_button (ConversationView view, string text) {
    for (int i = 0; i < 100; i++) {
        var label = search_widget (view, typeof (Gtk.Label), text);
        var button = label != null ? label.get_parent () as Gtk.Button : null;
        if (button != null && button.get_mapped () && button.has_css_class ("webxdc-info"))
            return button;
        yield nap (20);
    }
    return null;
}

private async void check_webxdc_info_rows (Dc.Application app, Dc.Window window) {
    var rpc = app.rpc;
    try {
        for (int i = 0; i < 100 && window.chat_store.get_n_items () != 2; i++) yield nap (20);
        assert (window.select_chat_by_id (10));
        var view = window.current_view ();
        var deleted = yield wait_info_button (view, "Deleted app");
        assert (deleted != null);
        deleted.clicked ();
        yield wait_webxdc_call (rpc, "get_message", 1, 99);
        string fallback = _("Failed to load app: ")
            + "RPC get_message: Message 99 does not exist for account 1";
        for (int i = 0; i < 100 && search_widget (window, typeof (Gtk.Label), fallback) == null; i++)
            yield nap (20);
        assert (search_widget (window, typeof (Gtk.Label), fallback) != null);
        assert (Webxdc.running_apps (1, 10).length == 0);

        yield rpc.call ("test_page", Params.begin ().add_string ("index.html").add_string ("""
<!doctype html><script src='webxdc.js'></script><script>
webxdc.sendUpdate({payload: 'info-row:' + location.pathname + location.search + location.hash}, '');
</script>""").build ());
        var start = yield wait_info_button (view, "Open default page");
        assert (start != null);
        start.clicked ();
        uint after_download = yield wait_webxdc_call (rpc, "download_full_message", 1, 100);
        yield wait_webxdc_call (rpc, "get_message", 1, 100, after_download);
        assert (window.select_chat_by_id (20));
        assert (window.select_chat_by_id (10));
        yield rpc.call ("test_finish_download", Params.begin ().add_string (test_executable).build ());
        yield nap (300);
        var previous = yield rpc.call ("test_calls", Params.begin ().build ());
        foreach (var call in previous.get_array ().get_elements ()) {
            assert (call.get_object ().get_string_member ("method") != "send_webxdc_status_update");
        }
        assert (Webxdc.running_apps (1, 10).length == 0);

        yield rpc.call ("test_reset_download", Params.begin ().build ());
        start = yield wait_info_button (window.current_view (), "Open default page");
        assert (start != null);
        start.clicked ();
        after_download = yield wait_webxdc_call (rpc, "download_full_message", 1, 100,
                                                  previous.get_array ().get_length ());
        yield wait_webxdc_call (rpc, "get_message", 1, 100, after_download);
        assert (Webxdc.running_apps (1, 10).length == 0);
        yield rpc.call ("test_finish_download", Params.begin ().add_string (test_executable).build ());
        yield wait_status (rpc, 1, "\"info-row:/index.html\"");
        assert (Webxdc.is_running (100));
        Webxdc.close_all ();
    } catch (Error e) { error ("Webxdc info row UI: %s", e.message); }
}

public int run_webxdc_info_ui_test () {
    Environment.set_variable ("PARLA_TEST_WEBXDC_CORE", "1", true);
    Environment.set_variable ("PARLA_RPC_SERVER", test_executable, true);
    Platform.setup_macos_bundle_environment ();
    var app = new Dc.Application ();
    app.flags = ApplicationFlags.NON_UNIQUE;
    app.activate.connect_after (() => {
        var window = (Dc.Window) app.get_windows ().data;
        check_webxdc_info_rows.begin (app, window, () => {
            stdout.printf ("Webxdc info rows handle a deleted parent and open the default page after download: PASS\n");
            app.quit ();
        });
    });
    int status = app.run ({ test_executable });
    app.rpc.stop ();
    return status;
}
#endif
