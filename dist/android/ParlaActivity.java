package io.github.trufae.parla;

import android.content.Intent;
import android.net.Uri;
import org.gtk.android.GlibContext;
import org.gtk.android.ToplevelActivity;

/** Route file opens to the existing GTK window when Parla is running. */
public final class ParlaActivity extends ToplevelActivity {
    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        Uri file = intent.getData();
        if (Intent.ACTION_VIEW.equals(intent.getAction()) && file != null) {
            GlibContext.runOnMain(() -> GdkContext.open(file, "view"));
        }
    }
}
