#include "call_media.h"

#ifdef VOICE_CALLS
#define GST_USE_UNSTABLE_API
#include <gst/gst.h>
#include <gst/webrtc/webrtc.h>
#include <json-glib/json-glib.h>

typedef enum {
	WAIT_CAPS, REMOTE_OFFER, CREATE_OFFER, CREATE_ANSWER,
	SET_LOCAL, GATHER_ICE, REMOTE_ANSWER, ESTABLISHED
} Negotiation;

struct ParlaCallMedia {
	GstElement *pipeline, *rtc, *volume;
	GstPad *send_pad;
	GstBus *bus;
	GstPromise *promise;
	gint *promise_done;
	Negotiation step;
	gint64 ice_deadline;
	gboolean connected;
};

gboolean
parla_call_media_supported (void)
{
	static gsize available;
	if (g_once_init_enter (&available)) {
		const gchar *plugins[] = {
			"webrtcbin", "nicesrc", "dtlssrtpenc", "srtpenc",
			"autoaudiosrc", "autoaudiosink", "opusenc", "opusdec",
			"rtpopuspay", "rtpopusdepay", "audioconvert", "audioresample",
			"volume", "queue"
		};
		gboolean supported = gst_init_check (NULL, NULL, NULL);
		for (guint i = 0; supported && i < G_N_ELEMENTS (plugins); i++) {
			g_autoptr(GstElementFactory) factory = gst_element_factory_find (plugins[i]);
			supported = factory != NULL;
		}
		g_once_init_leave (&available, supported ? 1 : 2);
	}
	return available == 1;
}

/* Promise callbacks run on GStreamer threads. Only the GLib main loop
 * advances negotiation or owns the call. The promise owns the flag. */
static void
promise_changed (GstPromise *promise, gpointer done)
{
	(void) promise;
	g_atomic_int_set ((gint *) done, TRUE);
}

static void
negotiate (ParlaCallMedia *call, Negotiation step, const gchar *action,
           GstWebRTCSessionDescription *description)
{
	call->step = step;
	call->promise_done = g_new0 (gint, 1);
	call->promise = gst_promise_new_with_change_func (promise_changed,
		call->promise_done, g_free);
	g_signal_emit_by_name (call->rtc, action, description, call->promise);
}

static GstWebRTCSessionDescription *
read_sdp (const gchar *text, GstWebRTCSDPType type, guint *index, guint *payload)
{
	if (!g_str_has_prefix (text, "v=0") || strlen (text) > 65536)
		return NULL;

	g_autoptr(GstSDPMessage) sdp = NULL;
	if (gst_sdp_message_new_from_text (text, &sdp) != GST_SDP_OK)
		return NULL;

	/* Browser voice offers can include video before audio. Keep the
	 * offered m-line index and Opus payload type when attaching our mic. */
	for (*index = 0; *index < gst_sdp_message_medias_len (sdp); (*index)++) {
		const GstSDPMedia *media = gst_sdp_message_get_media (sdp, *index);
		if (g_strcmp0 (gst_sdp_media_get_media (media), "audio") != 0 ||
		    gst_sdp_media_get_port (media) == 0)
			continue;
		for (guint i = 0; i < gst_sdp_media_formats_len (media); i++) {
			const gchar *format = gst_sdp_media_get_format (media, i);
			guint64 pt;
			if (!g_ascii_string_to_unsigned (format, 10, 96, 127, &pt, NULL))
				continue;
			g_autoptr(GstCaps) caps = gst_sdp_media_get_caps_from_media (media, pt);
			const gchar *codec = caps == NULL ? NULL :
				gst_structure_get_string (gst_caps_get_structure (caps, 0), "encoding-name");
			if (codec != NULL && g_ascii_strcasecmp (codec, "OPUS") == 0) {
				*payload = pt;
				return gst_webrtc_session_description_new (type, g_steal_pointer (&sdp));
			}
		}
	}
	return NULL;
}

static gboolean
configure_ice (GstElement *rtc, const gchar *ice_json)
{
	g_autoptr(JsonParser) parser = json_parser_new ();
	if (!json_parser_load_from_data (parser, ice_json, -1, NULL))
		return FALSE;
	JsonNode *root = json_parser_get_root (parser);
	if (root == NULL || !JSON_NODE_HOLDS_ARRAY (root))
		return FALSE;

	JsonArray *servers = json_node_get_array (root);
	for (guint i = 0; i < json_array_get_length (servers); i++) {
		JsonNode *server_node = json_array_get_element (servers, i);
		if (!JSON_NODE_HOLDS_OBJECT (server_node))
			continue;
		JsonObject *server = json_node_get_object (server_node);
		JsonNode *urls_node = json_object_get_member (server, "urls");
		if (urls_node == NULL || !JSON_NODE_HOLDS_ARRAY (urls_node))
			continue;
		JsonArray *urls = json_node_get_array (urls_node);
		g_autofree gchar *user = g_uri_escape_string (
			json_object_get_string_member_with_default (server, "username", ""), NULL, FALSE);
		g_autofree gchar *password = g_uri_escape_string (
			json_object_get_string_member_with_default (server, "credential", ""), NULL, FALSE);
		for (guint j = 0; j < json_array_get_length (urls); j++) {
			const gchar *url = json_node_get_string (json_array_get_element (urls, j));
			const gchar *address = url == NULL ? NULL : strchr (url, ':');
			if (address == NULL)
				continue;
			if (g_str_has_prefix (url, "stun:")) {
				g_autofree gchar *uri = g_strdup_printf ("stun://%s", address + 1);
				g_object_set (rtc, "stun-server", uri, NULL);
			} else if (g_str_has_prefix (url, "turn:") || g_str_has_prefix (url, "turns:")) {
				g_autofree gchar *uri = g_strdup_printf ("%.*s://%s:%s@%s",
					(int) (address - url), url, user, password, address + 1);
				gboolean added;
				g_signal_emit_by_name (rtc, "add-turn-server", uri, &added);
			}
		}
	}
	return TRUE;
}

ParlaCallMedia *
parla_call_media_open (gpointer window, const gchar *offer, const gchar *ice_json)
{
	(void) window;
	return parla_gst_call_media_open (PARLA_GST_AUDIO_CAPTURE, offer, ice_json);
}

ParlaCallMedia *
parla_gst_call_media_open (const gchar *capture, const gchar *offer, const gchar *ice_json)
{
	if (!parla_call_media_supported ())
		return NULL;

	guint index = 0, payload = 111;
	g_autoptr(GstWebRTCSessionDescription) remote = NULL;
	if (offer != NULL) {
		remote = read_sdp (offer, GST_WEBRTC_SDP_TYPE_OFFER, &index, &payload);
		if (remote == NULL)
			return NULL;
	}
	g_autofree gchar *pipeline = g_strdup_printf (
		"webrtcbin name=rtc bundle-policy=max-bundle "
		"%s ! audio/x-raw,rate=48000,channels=1 ! volume name=mic mute=true "
		"! opusenc ! rtpopuspay name=pay pt=%u ! rtc.sink_%u "
		"rtc. ! application/x-rtp,media=audio,encoding-name=OPUS ! queue "
		"! rtpopusdepay ! opusdec ! audioconvert ! audioresample ! autoaudiosink",
		capture, payload, index);
	g_autoptr(GError) error = NULL;
	g_autoptr(GstElement) bin = gst_parse_launch (pipeline, &error);
	if (bin == NULL || error != NULL) {
		g_warning ("Voice call pipeline: %s", error ? error->message : "unavailable");
		return NULL;
	}

	ParlaCallMedia *call = g_new0 (ParlaCallMedia, 1);
	call->pipeline = g_steal_pointer (&bin);
	call->rtc = gst_bin_get_by_name (GST_BIN (call->pipeline), "rtc");
	call->volume = gst_bin_get_by_name (GST_BIN (call->pipeline), "mic");
	call->bus = gst_element_get_bus (call->pipeline);
	g_autoptr(GstElement) pay = gst_bin_get_by_name (GST_BIN (call->pipeline), "pay");
	call->send_pad = gst_element_get_static_pad (pay, "src");
	if (!configure_ice (call->rtc, ice_json) ||
	    gst_element_set_state (call->pipeline, GST_STATE_PLAYING) == GST_STATE_CHANGE_FAILURE) {
		parla_call_media_free (call);
		return NULL;
	}
	if (remote != NULL)
		negotiate (call, REMOTE_OFFER, "set-remote-description", remote);
	return call;
}

gboolean
parla_call_media_set_answer (ParlaCallMedia *call, const gchar *text)
{
	guint index, payload;
	g_autoptr(GstWebRTCSessionDescription) answer =
		read_sdp (text, GST_WEBRTC_SDP_TYPE_ANSWER, &index, &payload);
	if (answer == NULL)
		return FALSE;
	negotiate (call, REMOTE_ANSWER, "set-remote-description", answer);
	return TRUE;
}

void
parla_call_media_set_muted (ParlaCallMedia *call, gboolean muted)
{
	g_object_set (call->volume, "mute", muted, NULL);
}

static void
disable_video (GstElement *rtc)
{
	g_autoptr(GArray) transceivers = NULL;
	g_signal_emit_by_name (rtc, "get-transceivers", &transceivers);
	for (guint i = 0; i < transceivers->len; i++) {
		GstWebRTCRTPTransceiver *transceiver =
			g_array_index (transceivers, GstWebRTCRTPTransceiver *, i);
		GstWebRTCKind kind;
		g_object_get (transceiver, "kind", &kind, NULL);
		if (kind == GST_WEBRTC_KIND_VIDEO)
			g_object_set (transceiver, "direction",
				GST_WEBRTC_RTP_TRANSCEIVER_DIRECTION_INACTIVE, NULL);
	}
}

static gboolean
advance_negotiation (ParlaCallMedia *call)
{
	if (call->step == WAIT_CAPS) {
		if (gst_pad_has_current_caps (call->send_pad))
			negotiate (call, CREATE_OFFER, "create-offer", NULL);
		return TRUE;
	}
	if (!call->promise || !g_atomic_int_get (call->promise_done))
		return TRUE;

	g_autoptr(GstPromise) promise = g_steal_pointer (&call->promise);
	if (gst_promise_wait (promise) != GST_PROMISE_RESULT_REPLIED)
		return FALSE;
	const GstStructure *reply = gst_promise_get_reply (promise);
	if (reply != NULL && gst_structure_has_field (reply, "error"))
		return FALSE;

	switch (call->step) {
	case REMOTE_OFFER:
		disable_video (call->rtc);
		negotiate (call, CREATE_ANSWER, "create-answer", NULL);
		break;
	case CREATE_OFFER:
	case CREATE_ANSWER: {
		g_autoptr(GstWebRTCSessionDescription) local = NULL;
		if (reply == NULL || !gst_structure_get (reply,
		    call->step == CREATE_OFFER ? "offer" : "answer",
		    GST_TYPE_WEBRTC_SESSION_DESCRIPTION, &local, NULL))
			return FALSE;
		negotiate (call, SET_LOCAL, "set-local-description", local);
		break;
	}
	case SET_LOCAL:
		call->step = GATHER_ICE;
		call->ice_deadline = g_get_monotonic_time () + 8 * G_TIME_SPAN_SECOND;
		break;
	case REMOTE_ANSWER:
		call->step = ESTABLISHED;
		break;
	default:
		g_assert_not_reached ();
	}
	return TRUE;
}

ParlaCallMediaEvent
parla_call_media_poll (ParlaCallMedia *call, gchar **sdp)
{
	*sdp = NULL;
	GstMessage *message;
	while ((message = gst_bus_pop (call->bus)) != NULL) {
		g_autoptr(GstMessage) owned_message = message;
		if (GST_MESSAGE_TYPE (message) == GST_MESSAGE_LATENCY)
			gst_bin_recalculate_latency (GST_BIN (call->pipeline));
		if (GST_MESSAGE_TYPE (message) == GST_MESSAGE_ERROR ||
		    GST_MESSAGE_TYPE (message) == GST_MESSAGE_EOS) {
			g_warning ("Voice call media stopped at %s", GST_MESSAGE_SRC_NAME (message));
			return PARLA_CALL_MEDIA_FAILED;
		}
	}
	if (!advance_negotiation (call))
		return PARLA_CALL_MEDIA_FAILED;

	if (call->step == GATHER_ICE) {
		GstWebRTCICEGatheringState gathering;
		g_object_get (call->rtc, "ice-gathering-state", &gathering, NULL);
		if (gathering == GST_WEBRTC_ICE_GATHERING_STATE_COMPLETE ||
		    g_get_monotonic_time () >= call->ice_deadline) {
			g_autoptr(GstWebRTCSessionDescription) local = NULL;
			g_object_get (call->rtc, "local-description", &local, NULL);
			if (local == NULL)
				return PARLA_CALL_MEDIA_FAILED;
			*sdp = gst_sdp_message_as_text (local->sdp);
			call->step = ESTABLISHED;
			return PARLA_CALL_MEDIA_LOCAL_SDP;
		}
	}
	GstWebRTCPeerConnectionState state;
	g_object_get (call->rtc, "connection-state", &state, NULL);
	if (state == GST_WEBRTC_PEER_CONNECTION_STATE_FAILED ||
	    state == GST_WEBRTC_PEER_CONNECTION_STATE_CLOSED)
		return PARLA_CALL_MEDIA_FAILED;
	gboolean connected = state == GST_WEBRTC_PEER_CONNECTION_STATE_CONNECTED;
	if (connected != call->connected) {
		call->connected = connected;
		return connected ? PARLA_CALL_MEDIA_CONNECTED : PARLA_CALL_MEDIA_DISCONNECTED;
	}
	return PARLA_CALL_MEDIA_WAITING;
}

void
parla_call_media_free (ParlaCallMedia *call)
{
	gst_element_set_state (call->pipeline, GST_STATE_NULL);
	g_clear_pointer (&call->promise, gst_promise_unref);
	gst_object_unref (call->send_pad);
	gst_object_unref (call->bus);
	gst_object_unref (call->volume);
	gst_object_unref (call->rtc);
	gst_object_unref (call->pipeline);
	g_free (call);
}

#else
gboolean parla_call_media_supported (void) { return FALSE; }
ParlaCallMedia *parla_call_media_open (gpointer window, const gchar *offer, const gchar *ice_json) { return NULL; }
gboolean parla_call_media_set_answer (ParlaCallMedia *call, const gchar *sdp) { return FALSE; }
void parla_call_media_set_muted (ParlaCallMedia *call, gboolean muted) {}
ParlaCallMediaEvent parla_call_media_poll (ParlaCallMedia *call, gchar **sdp)
{
	*sdp = NULL;
	return PARLA_CALL_MEDIA_FAILED;
}
void parla_call_media_free (ParlaCallMedia *call) {}
#endif
