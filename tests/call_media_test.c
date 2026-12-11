#include "call_media.h"

#include <string.h>

static void
test_loopback (void)
{
	const gchar *servers = "[]";
	const gchar *capture = "audiotestsrc is-live=true ! audioconvert ! audioresample";
	ParlaCallMedia *peers[] = { parla_gst_call_media_open (capture, NULL, servers), NULL };
	g_assert_nonnull (peers[0]);

	guint connected = 0;
	gint64 stop = 0;
	gint64 deadline = g_get_monotonic_time () + 12 * G_TIME_SPAN_SECOND;
	while (g_get_monotonic_time () < deadline) {
		for (guint i = 0; i < G_N_ELEMENTS (peers) && peers[i] != NULL; i++) {
			g_autofree gchar *sdp = NULL;
			ParlaCallMediaEvent event = parla_call_media_poll (peers[i], &sdp);
			g_assert_cmpint (event, !=, PARLA_CALL_MEDIA_FAILED);
			if (event == PARLA_CALL_MEDIA_LOCAL_SDP) {
				g_assert_nonnull (strstr (sdp, "a=candidate:"));
				if (i == 0) {
					peers[1] = parla_gst_call_media_open (capture, sdp, servers);
					g_assert_nonnull (peers[1]);
				} else {
					g_assert_true (parla_call_media_set_answer (peers[0], sdp));
				}
			} else if (event == PARLA_CALL_MEDIA_CONNECTED) {
				connected |= 1 << i;
				parla_call_media_set_muted (peers[i], FALSE);
			} else if (event == PARLA_CALL_MEDIA_DISCONNECTED) {
				connected &= ~(1 << i);
				stop = 0;
			}
		}
		if (connected == 3 && stop == 0)
			stop = g_get_monotonic_time () + G_TIME_SPAN_SECOND;
		if (stop != 0 && g_get_monotonic_time () >= stop)
			break;
		g_usleep (20000);
	}
	g_assert_cmpint (stop, >, 0);
	g_assert_cmpint (stop, <=, g_get_monotonic_time ());
	parla_call_media_free (peers[1]);
	parla_call_media_free (peers[0]);

	g_assert_null (parla_gst_call_media_open (capture, "not SDP", servers));
}

int
main (int argc, char **argv)
{
	g_test_init (&argc, &argv, NULL);
	if (!parla_call_media_supported ())
		return 77;
	g_test_add_func ("/calls/loopback", test_loopback);
	return g_test_run ();
}
