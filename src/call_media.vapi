namespace Dc {
    [CCode (cheader_filename = "call_media.h", cname = "ParlaCallMediaEvent",
            cprefix = "PARLA_CALL_MEDIA_", has_type_id = false)]
    internal enum CallMediaEvent { WAITING, LOCAL_SDP, CONNECTED, DISCONNECTED, FAILED }

    [Compact]
    [CCode (cheader_filename = "call_media.h", cname = "ParlaCallMedia",
            cprefix = "parla_call_media_", free_function = "parla_call_media_free")]
    internal class CallMedia {
        public static bool supported ();
        [CCode (cname = "parla_call_media_open")]
        public static CallMedia? open (string capture, string? offer,
            [CCode (array_length = false, array_null_terminated = true)] string[] ice_servers);
        public bool set_answer (string sdp);
        public void set_muted (bool muted);
        public CallMediaEvent poll (out string? sdp);
    }
}
