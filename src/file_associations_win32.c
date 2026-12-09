#include "platform.h"

#include <windows.h>
#include <shlobj.h>

#define WEBXDC_PROG_ID L"io.github.trufae.Parla.Webxdc"
#define WEBXDC_CLASS L"Software\\Classes\\" WEBXDC_PROG_ID
#define WEBXDC_OPEN_WITH L"Software\\Classes\\.xdc\\OpenWithProgids"

static LSTATUS
set_registry_string (const wchar_t *key, const wchar_t *name, const wchar_t *value)
{
	return RegSetKeyValueW (HKEY_CURRENT_USER, key, name, REG_SZ,
	                       value, (wcslen (value) + 1) * sizeof (*value));
}

gboolean
parla_win32_set_webxdc_association (gboolean install, GError **error)
{
	LSTATUS status;
	if (install) {
		g_autofree gchar *exe = parla_get_executable_path ();
		if (!exe) {
			g_set_error_literal (error, G_IO_ERROR, G_IO_ERROR_FAILED,
			                     "Cannot locate parla.exe");
			return FALSE;
		}
		g_autofree gchar *command = g_strdup_printf ("\"%s\" -- \"%%1\"", exe);
		g_autofree gunichar2 *wide_command = g_utf8_to_utf16 (command, -1, NULL, NULL, error);
		if (!wide_command) {
			return FALSE;
		}
		status = set_registry_string (WEBXDC_CLASS, NULL, L"Parla Webxdc app");
		if (status == ERROR_SUCCESS) {
			status = set_registry_string (WEBXDC_CLASS L"\\shell\\open\\command",
			                              NULL, (const wchar_t *) wide_command);
		}
		if (status == ERROR_SUCCESS) {
			status = set_registry_string (WEBXDC_OPEN_WITH, WEBXDC_PROG_ID, L"");
		}
	} else {
		status = RegDeleteKeyValueW (HKEY_CURRENT_USER, WEBXDC_OPEN_WITH, WEBXDC_PROG_ID);
		if (status == ERROR_SUCCESS || status == ERROR_FILE_NOT_FOUND) {
			status = RegDeleteTreeW (HKEY_CURRENT_USER, WEBXDC_CLASS);
		}
		if (status == ERROR_FILE_NOT_FOUND) {
			status = ERROR_SUCCESS;
		}
	}
	if (status != ERROR_SUCCESS) {
		g_autofree gchar *message = g_win32_error_message (status);
		g_set_error_literal (error, G_IO_ERROR, G_IO_ERROR_FAILED, message);
		return FALSE;
	}

	SHChangeNotify (SHCNE_ASSOCCHANGED, SHCNF_IDLIST, NULL, NULL);
	return TRUE;
}
