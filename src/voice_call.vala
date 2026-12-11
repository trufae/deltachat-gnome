namespace Dc {

    public class VoiceCall : Adw.Window {
        private enum State { INCOMING, PREPARING, RINGING, CONNECTING, CONNECTED, ENDED }
        private const string NOTIFICATION_ID = "incoming-voice-call";

        private RpcClient rpc;
        private int account_id;
        private int chat_id;
        private int msg_id;
        private bool incoming;
        private State state = State.PREPARING;
        private CallMedia? media;
        private Cancellable setup = new Cancellable ();
        private uint timer;
        private int64 deadline;
        private bool placing;
        private bool signal_late_end;
        private bool sending_end;
        private Json.Object? early_event;
        private Gtk.Label peer;
        private Gtk.Label status;
        private Gtk.Button answer;
        private Gtk.ToggleButton mute;
        private Gtk.Button hangup;

        public bool active { get { return state != State.ENDED; } }

        public static bool supported () { return CallMedia.supported (); }

        public VoiceCall (Gtk.Application app, RpcClient rpc, int account_id,
                          int chat_id, string? name, int msg_id, bool notify_incoming) {
            Object (application: app, title: _("Voice call"), default_width: 360,
                    resizable: false);
            this.rpc = rpc;
            this.account_id = account_id;
            this.chat_id = chat_id;
            this.msg_id = msg_id;
            incoming = msg_id != 0;

            var layout = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            layout.append (new Adw.HeaderBar ());
            var body = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            body.set_margin_start (24);
            body.set_margin_end (24);
            body.set_margin_top (16);
            body.set_margin_bottom (24);
            peer = new Gtk.Label (name ?? _("Incoming voice call"));
            peer.add_css_class ("title-2");
            peer.wrap = true;
            peer.max_width_chars = 28;
            body.append (peer);
            status = new Gtk.Label (null);
            status.wrap = true;
            status.justify = Gtk.Justification.CENTER;
            body.append (status);

            var controls = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            controls.halign = Gtk.Align.CENTER;
            answer = new Gtk.Button.with_label (_("Answer"));
            answer.add_css_class ("suggested-action");
            answer.clicked.connect (() => { prepare.begin (); });
            controls.append (answer);
            mute = new Gtk.ToggleButton.with_label (_("Mute microphone"));
            mute.toggled.connect (sync_mute);
            controls.append (mute);
            hangup = new Gtk.Button ();
            hangup.clicked.connect (() => { close (); });
            controls.append (hangup);
            body.append (controls);
            layout.append (body);
            content = layout;

            close_request.connect (() => {
                if (active) finish (_("Call ended"), true);
                return false;
            });
            timer = Timeout.add (100, tick);
            if (incoming) {
                update (State.INCOMING, _("Ringing"), 125);
                load_peer.begin ();
                if (notify_incoming) {
                    var notification = new Notification (_("Incoming voice call"));
                    notification.set_priority (NotificationPriority.URGENT);
                    notification.set_default_action ("app.show-voice-call");
                    app.send_notification (NOTIFICATION_ID, notification);
                }
            } else {
                prepare.begin ();
            }
        }

        private async void load_peer () {
            try {
                var chat = yield rpc.get_full_chat_by_id_for (account_id, chat_id, setup);
                if (chat != null && active)
                    peer.label = json_str (chat, "name") ?? peer.label;
            } catch (Error e) {}
        }

        private void update (State next, string message, int seconds = 0) {
            if (state == State.INCOMING && next != State.INCOMING)
                application?.withdraw_notification (NOTIFICATION_ID);
            state = next;
            deadline = seconds == 0 ? 0 : get_monotonic_time () + seconds * TimeSpan.SECOND;
            status.label = message;
            answer.visible = next == State.INCOMING;
            mute.visible = next == State.CONNECTING || next == State.CONNECTED;
            hangup.label = next == State.INCOMING ? _("Decline")
                : next == State.ENDED ? _("Close") : _("Hang up");
            if (next == State.ENDED) hangup.remove_css_class ("destructive-action");
            else hangup.add_css_class ("destructive-action");
            sync_mute ();
        }

        private void sync_mute () {
            if (media != null) media.set_muted (state != State.CONNECTED || mute.active);
        }

        private async string? ringing_offer () throws Error {
            var info = yield rpc.get_call_info (account_id, msg_id, setup);
            var call_state = info?.get_member ("state");
            if (call_state == null || call_state.get_node_type () != Json.NodeType.OBJECT ||
                json_str (call_state.get_object (), "kind") != "Alerting") {
                if (active) finish (_("This call is no longer ringing"), false);
                return null;
            }
            return json_str (info, "sdpOffer") ?? "";
        }

        private async void prepare () {
            update (State.PREPARING, _("Preparing call…"), 30);
            try {
                var chat = yield rpc.get_full_chat_by_id_for (account_id, chat_id, setup);
                if (!active) return;
                if (chat == null || !json_bool (chat, "isEncrypted") ||
                    RpcParsers.parse_chat_kind (chat) != ChatKind.DIRECT) {
                    finish (_("Voice calls require an encrypted one-to-one chat"), false);
                    return;
                }
                var ice = yield rpc.get_ice_servers (account_id, setup);
                string? offer = incoming ? (yield ringing_offer ()) : null;
                if (!active || (incoming && offer == null)) return;
                media = CallMedia.open (GSTREAMER_AUDIO_CAPTURE, offer, ice_uris (ice));
                if (media == null)
                    finish (_("Could not start call audio. Check the microphone and speakers."), true);
            } catch (Error e) {
                if (active) finish (_("Could not prepare the voice call"), true);
            }
        }

        private static string[] ice_uris (string json) throws Error {
            var root = Json.from_string (json);
            if (root.get_node_type () != Json.NodeType.ARRAY)
                throw new IOError.INVALID_DATA ("Expected an ICE server list");
            string[] result = {};
            foreach (var node in root.get_array ().get_elements ()) {
                var server = node.get_object ();
                var urls = server.get_array_member ("urls");
                foreach (var url_node in urls.get_elements ()) {
                    string url = url_node.get_string ();
                    int colon = url.index_of_char (':');
                    if (colon < 0) continue;
                    string scheme = url.substring (0, colon);
                    string address = url.substring (colon + 1);
                    if (scheme == "stun") result += "stun://" + address;
                    if (scheme != "turn" && scheme != "turns") continue;
                    string user = Uri.escape_string (json_str (server, "username") ?? "");
                    string password = Uri.escape_string (json_str (server, "credential") ?? "");
                    result += "%s://%s:%s@%s".printf (scheme, user, password, address);
                }
            }
            return result;
        }

        private bool tick () {
            if (deadline != 0 && get_monotonic_time () >= deadline) {
                timer = 0;
                bool ringing = state == State.INCOMING || state == State.RINGING;
                finish (ringing ? _("No answer") : _("The voice call timed out"), !ringing);
                return Source.REMOVE;
            }
            if (media == null) return Source.CONTINUE;
            string? sdp;
            switch (media.poll (out sdp)) {
            case CallMediaEvent.WAITING:
                break;
            case CallMediaEvent.LOCAL_SDP:
                send_description.begin (sdp);
                break;
            case CallMediaEvent.CONNECTED:
                update (State.CONNECTED, _("Connected"));
                break;
            case CallMediaEvent.DISCONNECTED:
                update (State.CONNECTING, _("Reconnecting…"), 12);
                break;
            case CallMediaEvent.FAILED:
                timer = 0;
                finish (_("The voice call lost its audio connection"), true);
                return Source.REMOVE;
            }
            return active ? Source.CONTINUE : Source.REMOVE;
        }

        private async void send_description (string sdp) {
            try {
                if (incoming) {
                    if ((yield ringing_offer ()) == null || !active) return;
                    update (State.CONNECTING, _("Connecting…"), 35);
                    yield rpc.accept_incoming_call (account_id, msg_id, sdp);
                } else {
                    placing = true;
                    msg_id = yield rpc.place_outgoing_call (account_id, chat_id, sdp);
                    placing = false;
                    if (!active) {
                        if (signal_late_end) end_remote.begin ();
                        return;
                    }
                    update (State.RINGING, _("Calling…"), 125);
                    if (early_event != null) handle_event (account_id, early_event);
                    early_event = null;
                }
            } catch (Error e) {
                placing = false;
                if (active) finish (_("Could not send call signaling"), true);
            }
        }

        public void handle_event (int account, Json.Object event) {
            if (!active || account != account_id) return;
            string? kind = json_str (event, "kind");
            // Core's call events use snake_case, unlike MsgFailed.
            bool failed = kind == "MsgFailed";
            int id = (int) json_int (event, failed ? "msgId" : "msg_id");
            if (id <= 0) return;
            if (placing && msg_id == 0 &&
                json_int (event, failed ? "chatId" : "chat_id") == chat_id) {
                early_event = event;
                return;
            }
            if (id != msg_id) return;

            switch (kind) {
            case "IncomingCallAccepted":
                if (!json_bool (event, "from_this_device"))
                    finish (_("Answered on another device"), false);
                break;
            case "OutgoingCallAccepted":
                if (!incoming && state == State.RINGING) {
                    if (media != null && media.set_answer (json_str (event, "accept_call_info") ?? ""))
                        update (State.CONNECTING, _("Connecting…"), 35);
                    else
                        finish (_("The other device sent an incompatible answer"), true);
                }
                break;
            case "MsgFailed":
                if (!incoming && state == State.RINGING)
                    finish (_("Could not deliver the call"), true);
                break;
            case "CallEnded":
                finish (_("Call ended"), false);
                break;
            }
        }

        public void finish (string message, bool notify_peer) {
            if (!active) return;
            if (timer != 0) Source.remove (timer);
            timer = 0;
            update (State.ENDED, message);
            media = null;
            setup.cancel ();
            if (notify_peer) {
                signal_late_end = placing;
                if (msg_id > 0) end_remote.begin ();
            }
        }

        private async void end_remote () {
            sending_end = true;
            var cancel = new Cancellable ();
            uint timeout = 0;
            timeout = Timeout.add (3000, () => {
                timeout = 0;
                cancel.cancel ();
                return Source.REMOVE;
            });
            try {
                if (rpc.is_connected) yield rpc.end_call (account_id, msg_id, cancel);
            } catch (Error e) {
                if (!cancel.is_cancelled ()) warning ("Could not end voice call: %s", e.message);
            } finally {
                if (timeout != 0) Source.remove (timeout);
                sending_end = false;
            }
        }

        public async void shutdown () {
            finish (_("Call ended"), true);
            int64 until = get_monotonic_time () + 3 * TimeSpan.SECOND;
            if (sending_end || placing) {
                Timeout.add (25, () => {
                    if ((sending_end || placing) && get_monotonic_time () < until)
                        return Source.CONTINUE;
                    shutdown.callback ();
                    return Source.REMOVE;
                });
                yield;
            }
            destroy ();
        }
    }
}
