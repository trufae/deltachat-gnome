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

private void test_same_named_imports () {
    try {
        AccountFinder.test_dir = DirUtils.make_tmp ("parla-sticker-store-XXXXXX");
        string first = Path.build_filename (AccountFinder.test_dir, "first.png");
        string second = Path.build_filename (AccountFinder.test_dir, "second.png");
        string third = Path.build_filename (AccountFinder.test_dir, "third.png");
        string dir = StickerStore.get_stickers_dir ();
        try {
            FileUtils.set_contents (first, "first image");
            FileUtils.set_contents (second, "second image");
            FileUtils.set_contents (third, "third image");
            assert (StickerStore.add_sticker ("cats", first, "image.png"));
            assert (StickerStore.add_sticker ("cats", second, "image.png"));
            assert (!StickerStore.add_sticker ("cats", second, "image.png"));
            assert (StickerStore.add_sticker ("dogs", third, "image.png"));
            var sticker = StickerStore.list_stickers ("dogs")[0];
            StickerStore.set_emoji (sticker, "🐶");
            assert (StickerStore.move_sticker (sticker, "cats"));
            assert (sticker.display_name == "image (3).png");
            assert (sticker.emoji == "🐶");
            string data;
            FileUtils.get_contents (StickerStore.sticker_path (sticker.file_name), out data);
            assert (data == "third image");
            assert (StickerStore.add_sticker ("dogs", first, "image.png"));
            StickerStore.rename_pack ("dogs", "cats");
            assert (StickerStore.list_stickers ("dogs").length == 0);
            assert (StickerStore.list_stickers ("cats").length == 3);
        } finally {
            foreach (string pack in StickerStore.list_packs ()) {
                StickerStore.delete_pack (pack);
            }
            DirUtils.remove (dir);
            FileUtils.unlink (first);
            FileUtils.unlink (second);
            FileUtils.unlink (third);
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
    Test.add_func ("/sticker-store/same-named-imports", test_same_named_imports);
    return Test.run ();
}
