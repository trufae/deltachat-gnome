namespace Dc {

    /** One sticker file in the store, decoded from its file name. */
    public class Sticker : Object {
        public string file_name;    /* full name inside the stickers dir */
        public string pack;
        public string emoji;        /* "" when not set */
        public string display_name; /* original file name */

        public Sticker (string file_name, string pack, string emoji,
                        string display_name) {
            this.file_name = file_name;
            this.pack = pack;
            this.emoji = emoji;
            this.display_name = display_name;
        }
    }

    /**
     * Flat on-disk sticker storage: a single <parla data dir>/stickers
     * directory where each sticker file, regardless of media format, is named
     * "<pack>__<emoji>__<original name>", so the pack and the associated
     * emoji live in the file name and changing either is a rename. A pack
     * exists exactly while at least one file carries its prefix.
     */
    public class StickerStore : Object {

        private const string SEP = "__";

        public static string get_stickers_dir () {
            return Path.build_filename (
                AccountFinder.get_parla_data_dir (), "stickers");
        }

        public static string sticker_path (string file_name) {
            return Path.build_filename (get_stickers_dir (), file_name);
        }

        public static bool is_sticker_filename (string name) {
            string[] parts = name.split (SEP, 3);
            return parts.length == 3 && parts[0].length > 0
                && parts[2].length > 0;
        }

        /** Decode "<pack>__<emoji>__<name>"; null for foreign files. */
        public static Sticker? parse (string file_name) {
            if (!is_sticker_filename (file_name)) return null;
            string[] parts = file_name.split (SEP, 3);
            if (parts.length != 3 || parts[0].length == 0 ||
                parts[2].length == 0) {
                return null;
            }
            return new Sticker (file_name, parts[0], parts[1], parts[2]);
        }

        /** Alphabetical list of the packs named by the sticker files. */
        public static string[] list_packs () {
            var found = new GLib.GenericArray<string> ();
            foreach (Sticker sticker in list_all ()) {
                if (!contains (found, sticker.pack)) found.add (sticker.pack);
            }
            found.sort ((a, b) => strcmp (a, b));
            string[] result = {};
            foreach (string pack in found) result += pack;
            return result;
        }

        /** Stickers of one pack, sorted by display name. */
        public static Sticker[] list_stickers (string pack) {
            Sticker[] result = {};
            foreach (Sticker sticker in list_all ()) {
                if (sticker.pack == pack) result += sticker;
            }
            return result;
        }

        /** Pack name stripped and made safe for the file-name encoding
            (no path separators, no "__"); null when nothing remains. */
        public static string? sanitize_pack_name (string name) {
            string clean = name.strip ()
                .replace ("/", "-").replace ("\\", "-").replace ("_", "-");
            return clean.length > 0 && clean != "." && clean != ".."
                ? clean : null;
        }

        /** Rename a pack, merging its stickers if the destination exists. */
        public static void rename_pack (string pack,
                                        string new_pack) throws Error {
            if (pack == new_pack) return;
            foreach (Sticker sticker in list_stickers (pack)) {
                if (!move_sticker (sticker, new_pack)) {
                    delete_sticker (sticker);
                }
            }
        }

        /** Deleting every sticker of a pack deletes the pack itself. */
        public static void delete_pack (string pack) {
            foreach (Sticker sticker in list_stickers (pack)) {
                delete_sticker (sticker);
            }
        }

        /** Copy a file into a pack. Returns false for an existing copy. */
        public static bool add_sticker (string pack, string source_path,
                                        string? source_name = null) throws Error {
            var src = File.new_for_path (source_path);
            if (src.query_file_type (FileQueryInfoFlags.NOFOLLOW_SYMLINKS)
                    != FileType.REGULAR)
                throw new IOError.INVALID_ARGUMENT (_("Select a regular sticker file"));
            string display = Path.get_basename (source_name ?? source_path);
            string? available = available_name (pack, display, src);
            if (available == null) return false;
            DirUtils.create_with_parents (get_stickers_dir (), 0755);
            var dst = File.new_for_path (
                sticker_path (build_file_name (pack, "", available)));
            src.copy (dst, FileCopyFlags.NOFOLLOW_SYMLINKS);
            return true;
        }

        /** Rename a sticker into another pack, keeping its emoji. Returns
            false when the destination already holds this sticker. */
        public static bool move_sticker (Sticker sticker,
                                         string dest_pack) throws Error {
            if (dest_pack == sticker.pack) return false;
            var src = File.new_for_path (sticker_path (sticker.file_name));
            string? available = available_name (dest_pack, sticker.display_name, src);
            if (available == null) return false;
            string new_name = build_file_name (dest_pack, sticker.emoji,
                                               available);
            src.move (File.new_for_path (sticker_path (new_name)),
                      FileCopyFlags.NOFOLLOW_SYMLINKS);
            sticker.pack = dest_pack;
            sticker.file_name = new_name;
            sticker.display_name = available;
            return true;
        }

        /** Re-encode the sticker file name with a new emoji. */
        public static void set_emoji (Sticker sticker,
                                      string emoji) throws Error {
            string new_name = build_file_name (sticker.pack, emoji,
                                               sticker.display_name);
            rename (sticker.file_name, new_name);
            sticker.emoji = emoji;
            sticker.file_name = new_name;
        }

        public static void delete_sticker (Sticker sticker) {
            FileUtils.unlink (sticker_path (sticker.file_name));
        }

        private static GLib.GenericArray<Sticker> list_all () {
            var found = new GLib.GenericArray<Sticker> ();
            try {
                var dir = File.new_for_path (get_stickers_dir ());
                var files = dir.enumerate_children (
                    FileAttribute.STANDARD_NAME + "," + FileAttribute.STANDARD_TYPE,
                    FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
                FileInfo? info;
                while ((info = files.next_file ()) != null) {
                    if (info.get_file_type () != FileType.REGULAR) continue;
                    var sticker = parse (info.get_name ());
                    if (sticker != null) found.add (sticker);
                }
            } catch (Error e) { /* no stickers dir yet */ }
            found.sort ((a, b) => strcmp (a.display_name, b.display_name));
            return found;
        }

        private static string build_file_name (string pack, string emoji,
                                               string display) {
            return pack + SEP + emoji + SEP + display;
        }

        private static void rename (string from, string to) throws Error {
            if (from == to) return;
            if (FileUtils.rename (sticker_path (from),
                                  sticker_path (to)) != 0) {
                throw new IOError.FAILED (
                    _("Could not rename %s").printf (from));
            }
        }

        private static string? available_name (string pack, string display,
                                               File source) throws Error {
            var stickers = list_stickers (pack);
            int dot = display.last_index_of_char ('.');
            string stem = dot > 0 ? display.substring (0, dot) : display;
            string ext = dot > 0 ? display.substring (dot) : "";
            string candidate = display;
            for (int suffix = 2; ; suffix++) {
                bool taken = false;
                foreach (Sticker sticker in stickers) {
                    if (sticker.display_name != candidate) continue;
                    var existing = File.new_for_path (sticker_path (sticker.file_name));
                    if (same_contents (source, existing)) return null;
                    taken = true;
                }
                if (!taken) return candidate;
                candidate = "%s (%d)%s".printf (stem, suffix, ext);
            }
        }

        private static bool same_contents (File source, File existing) throws Error {
            var a = source.read ();
            var b = existing.read ();
            uint8[] a_buf = new uint8[8192];
            uint8[] b_buf = new uint8[8192];
            while (true) {
                size_t a_size, b_size;
                a.read_all (a_buf, out a_size);
                b.read_all (b_buf, out b_size);
                if (a_size != b_size || Memory.cmp (a_buf, b_buf, a_size) != 0)
                    return false;
                if (a_size < a_buf.length) return true;
            }
        }

        private static bool contains (GLib.GenericArray<string> items,
                                      string value) {
            foreach (string item in items) {
                if (item == value) return true;
            }
            return false;
        }
    }
}
