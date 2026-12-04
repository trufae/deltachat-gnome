using Dc;

namespace Dc {
    public class AccountFinder : Object {
        public static string test_dir;
        public static string get_parla_data_dir () {
            return test_dir;
        }
    }
}

private void test_format_independent_names () {
    Sticker? png = StickerStore.parse ("cats__😺__wave.png");
    assert (png != null);
    assert (png.pack == "cats");
    assert (png.emoji == "😺");
    assert (png.display_name == "wave.png");

    Sticker? extensionless = StickerStore.parse ("cats____blob");
    assert (extensionless != null);
    assert (extensionless.display_name == "blob");
}

private void test_foreign_names_are_ignored () {
    assert (!StickerStore.is_sticker_filename ("orphan.webp"));
    assert (!StickerStore.is_sticker_filename ("__😺__wave.png"));
    assert (!StickerStore.is_sticker_filename ("cats__😺__"));
}

private void test_only_regular_files () {
    try {
        AccountFinder.test_dir = DirUtils.make_tmp ("parla-sticker-store-XXXXXX");
        string dir = StickerStore.get_stickers_dir ();
        string source = Path.build_filename (AccountFinder.test_dir, "source.png");
        string folder = StickerStore.sticker_path ("cats____directory.png");
        string link = StickerStore.sticker_path ("cats____link.png");
        FileUtils.set_contents (source, "sticker data");
        assert (StickerStore.add_sticker ("cats", source));
        assert (DirUtils.create (folder, 0700) == 0);
        bool has_link = true;
        try {
            File.new_for_path (link).make_symbolic_link (source);
        } catch (Error e) {
#if WINDOWS
            has_link = false;
#else
            throw e;
#endif
        }
        try {
            var stickers = StickerStore.list_stickers ("cats");
            assert (stickers.length == 1 && stickers[0].display_name == "source.png");
            bool rejected = false;
            try {
                StickerStore.add_sticker ("cats", has_link ? link : folder);
            } catch (IOError.INVALID_ARGUMENT e) {
                rejected = true;
            }
            assert (rejected);
        } finally {
            if (has_link) FileUtils.unlink (link);
            DirUtils.remove (folder);
            FileUtils.unlink (StickerStore.sticker_path ("cats____source.png"));
            DirUtils.remove (dir);
            FileUtils.unlink (source);
            DirUtils.remove (AccountFinder.test_dir);
        }
    } catch (Error e) {
        error ("%s", e.message);
    }
}

public int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/sticker-store/format-independent-names",
        test_format_independent_names);
    Test.add_func ("/sticker-store/foreign-names",
        test_foreign_names_are_ignored);
    Test.add_func ("/sticker-store/only-regular-files", test_only_regular_files);
    return Test.run ();
}
