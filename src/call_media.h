#pragma once

#include <glib.h>

G_BEGIN_DECLS

#define PARLA_GST_AUDIO_CAPTURE "autoaudiosrc ! audioconvert ! audioresample"

typedef struct ParlaCallMedia ParlaCallMedia;

typedef enum {
	PARLA_CALL_MEDIA_WAITING,
	PARLA_CALL_MEDIA_LOCAL_SDP,
	PARLA_CALL_MEDIA_CONNECTED,
	PARLA_CALL_MEDIA_DISCONNECTED,
	PARLA_CALL_MEDIA_FAILED
} ParlaCallMediaEvent;

gboolean parla_call_media_supported (void);
ParlaCallMedia *parla_call_media_open (gpointer window, const gchar *offer, const gchar *ice_json);
#ifdef VOICE_CALLS
ParlaCallMedia *parla_gst_call_media_open (const gchar *capture, const gchar *offer,
                                         const gchar *ice_json);
#endif
gboolean parla_call_media_set_answer (ParlaCallMedia *call, const gchar *sdp);
void parla_call_media_set_muted (ParlaCallMedia *call, gboolean muted);
ParlaCallMediaEvent parla_call_media_poll (ParlaCallMedia *call, gchar **sdp);
void parla_call_media_free (ParlaCallMedia *call);

G_END_DECLS
