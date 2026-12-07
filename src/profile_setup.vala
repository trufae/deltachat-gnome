namespace Dc {
    public const string DEFAULT_CHATMAIL_RELAY = "nine.testrun.org";

    public static string build_chatmail_qr (string domain) {
        return "DCACCOUNT:https://%s/new".printf (domain);
    }

    public static bool is_contact_or_chat_invite (string? kind) {
        return kind == "askVerifyContact" || kind == "askVerifyGroup" || kind == "askJoinBroadcast";
    }

    /* Core 2.61 added automatic relay selection. Keep the existing fallback
       for installations that use an older, separately installed core. */
    public static async void initialize_profile_transports (
            RpcClient rpc, int account_id, string? qr) throws Error {
        try {
            yield rpc.init_transports (account_id, qr);
            return;
        } catch (Error e) {
            string message = e.message.down ();
            if (!("method not found" in message || "procedure not found" in message
                  || "unknown method" in message)) throw e;
        }
        if (qr != null) {
            var code = yield rpc.check_qr (account_id, qr);
            string? kind = code != null ? json_str (code, "kind") : null;
            if (kind == "account" || kind == "login") {
                yield rpc.add_transport_from_qr (account_id, qr);
                return;
            }
            if (!is_contact_or_chat_invite (kind))
                throw new IOError.INVALID_ARGUMENT (_("This code cannot create a profile"));
        }
        yield rpc.add_transport_from_qr (account_id, build_chatmail_qr (DEFAULT_CHATMAIL_RELAY));
    }
}
