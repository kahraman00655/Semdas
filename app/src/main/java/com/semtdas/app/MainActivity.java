package com.semtdas.app;

import android.annotation.SuppressLint;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.res.Configuration;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.CalendarContract;
import android.provider.Settings;
import android.view.HapticFeedbackConstants;
import android.webkit.JavascriptInterface;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.Toast;

import androidx.activity.ComponentActivity;
import androidx.activity.EdgeToEdge;
import androidx.activity.OnBackPressedCallback;
import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.PickVisualMediaRequest;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.core.content.FileProvider;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import androidx.webkit.WebViewAssetLoader;

import java.io.File;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Locale;

/** Arayüzü (assets/www) gösterir; konum, fotoğraf ve geri tuşunu telefona bağlar. */
public final class MainActivity extends ComponentActivity {
    private static final String HOST = "appassets.androidplatform.net";
    private static final String HOME = "https://" + HOST + "/assets/www/index.html";

    private WebView web;
    private LocationSource location;
    private ValueCallback<Uri[]> picking;
    private Uri cameraFile;
    private String insetsJs = "";
    private String saving;

    private final ActivityResultLauncher<PickVisualMediaRequest> pickOne =
            registerForActivityResult(new ActivityResultContracts.PickVisualMedia(), uri -> picked(uri == null ? null : new Uri[]{uri}));
    private final ActivityResultLauncher<PickVisualMediaRequest> pickMany =
            registerForActivityResult(new ActivityResultContracts.PickMultipleVisualMedia(6), this::pickedMany);
    private final ActivityResultLauncher<Uri> takePhoto =
            registerForActivityResult(new ActivityResultContracts.TakePicture(), ok -> picked(ok && cameraFile != null ? new Uri[]{cameraFile} : null));
    private final ActivityResultLauncher<String> createFile =
            registerForActivityResult(new ActivityResultContracts.CreateDocument("application/json"), this::write);
    private final ActivityResultLauncher<String[]> askLocation =
            registerForActivityResult(new ActivityResultContracts.RequestMultiplePermissions(), result -> location.onPermissionResult());

    @SuppressLint({"SetJavaScriptEnabled", "AddJavascriptInterface"})
    @Override
    protected void onCreate(Bundle state) {
        EdgeToEdge.enable(this);
        super.onCreate(state);
        // Üç tuşlu gezinmede sistemin çizdiği gri şerit yerine sayfanın kendi rengi görünsün.
        if (Build.VERSION.SDK_INT >= 29) getWindow().setNavigationBarContrastEnforced(false);

        location = new LocationSource(this, askLocation, json -> js("window.__semtdasLocation(" + json + ")"));

        web = new WebView(this);
        web.setBackgroundColor(Color.rgb(0x14, 0x32, 0x7f));
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(false);
        s.setGeolocationEnabled(false);
        // Telefonun yazı boyutu ayarı uygulanır; düzen bozulmasın diye en çok %150. Dev tabela yazısı bundan muaf (--yazi).
        s.setTextZoom(Math.min(s.getTextZoom(), 150));

        WebViewAssetLoader assets = new WebViewAssetLoader.Builder()
                .setDomain(HOST).addPathHandler("/assets/", new WebViewAssetLoader.AssetsPathHandler(this)).build();
        web.setWebViewClient(new WebViewClient() {
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest r) {
                return assets.shouldInterceptRequest(r.getUrl());
            }

            @Override
            public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
                if (HOST.equals(r.getUrl().getHost())) return false;
                open(new Intent(Intent.ACTION_VIEW, r.getUrl()));
                return true;
            }

            @Override
            public void onPageFinished(WebView v, String url) {
                js(insetsJs);
            }

            @Override
            public boolean onRenderProcessGone(WebView v, RenderProcessGoneDetail d) {
                recreate();
                return true;
            }
        });
        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> callback, FileChooserParams params) {
                picked(null);
                picking = callback;
                if (params.isCaptureEnabled()) return camera();
                PickVisualMediaRequest images = new PickVisualMediaRequest.Builder()
                        .setMediaType(ActivityResultContracts.PickVisualMedia.ImageOnly.INSTANCE).build();
                (params.getMode() == FileChooserParams.MODE_OPEN_MULTIPLE ? pickMany : pickOne).launch(images);
                return true;
            }
        });
        web.addJavascriptInterface(new Bridge(), "SemtdasNative");

        FrameLayout root = new FrameLayout(this);
        root.addView(web, new FrameLayout.LayoutParams(-1, -1));
        setContentView(root);

        // Android 15+ uygulamayı kenardan kenara çizer: çubuk boşluklarını sayfaya, klavyeyi görünüme uygula.
        ViewCompat.setOnApplyWindowInsetsListener(root, (view, insets) -> {
            Insets bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() | WindowInsetsCompat.Type.displayCutout());
            int keyboard = insets.getInsets(WindowInsetsCompat.Type.ime()).bottom;
            float d = getResources().getDisplayMetrics().density;
            view.setPadding(bars.left, 0, bars.right, keyboard);
            insetsJs = String.format(Locale.US,
                    "document.documentElement.style.setProperty('--ust','%.1fpx');document.documentElement.style.setProperty('--alt','%.1fpx');document.documentElement.style.setProperty('--yazi','%.2f')",
                    bars.top / d, keyboard > 0 ? 0f : bars.bottom / d, web.getSettings().getTextZoom() / 100f);
            js(insetsJs);
            return WindowInsetsCompat.CONSUMED;
        });

        getOnBackPressedDispatcher().addCallback(this, new OnBackPressedCallback(true) {
            @Override
            public void handleOnBackPressed() {
                web.evaluateJavascript("window.__semtdasBack?window.__semtdasBack():'0'", used -> {
                    if (!"\"1\"".equals(used)) moveTaskToBack(true);
                });
            }
        });

        web.loadUrl(HOME + tab(getIntent()));
    }

    /** Simge kısayolu hangi sekmeyi istiyorsa "#sekme"; yoksa boş. */
    private static String tab(Intent intent) {
        String name = intent == null ? null : intent.getStringExtra("sekme");
        return name != null && name.matches("[a-z]{1,12}") ? "#" + name : "";
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        String name = tab(intent);
        if (!name.isEmpty()) js("window.__semtdasTab&&window.__semtdasTab('" + name.substring(1) + "')");
    }

    private void js(String code) {
        if (web != null && !code.isEmpty()) web.evaluateJavascript(code, null);
    }

    private void open(Intent intent) {
        try {
            startActivity(intent);
        } catch (ActivityNotFoundException ignored) {
            // Bu bağlantıyı açacak uygulama yok.
        }
    }

    private boolean camera() {
        try {
            File dir = new File(getCacheDir(), "kamera");
            File[] old = dir.listFiles();
            if (old != null) for (File f : old) f.delete();
            dir.mkdirs();
            cameraFile = FileProvider.getUriForFile(this, getPackageName() + ".dosya", new File(dir, System.currentTimeMillis() + ".jpg"));
            takePhoto.launch(cameraFile);
        } catch (ActivityNotFoundException e) {
            picked(null);
        }
        return true;
    }

    private void pickedMany(List<Uri> uris) {
        picked(uris.isEmpty() ? null : uris.toArray(new Uri[0]));
    }

    private void picked(Uri[] uris) {
        if (picking == null) return;
        picking.onReceiveValue(uris);
        picking = null;
    }

    /** Kişi nereye kaydedeceğini kendisi seçer; depolama izni gerekmez. */
    private void write(Uri target) {
        String text = saving;
        saving = null;
        if (target == null || text == null) return;
        try (OutputStream out = getContentResolver().openOutputStream(target)) {
            if (out == null) throw new IOException();
            out.write(text.getBytes(StandardCharsets.UTF_8));
            Toast.makeText(this, "Dosya kaydedildi.", Toast.LENGTH_SHORT).show();
        } catch (IOException e) {
            Toast.makeText(this, "Dosya kaydedilemedi.", Toast.LENGTH_LONG).show();
        }
    }

    private static boolean night(Configuration c) {
        return (c.uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
    }

    @Override
    public void onConfigurationChanged(Configuration c) {
        super.onConfigurationChanged(c);
        js("window.__semtdasNight&&window.__semtdasNight(" + night(c) + ")");
    }

    @Override
    protected void onPause() {
        web.onPause();
        super.onPause();
    }

    @Override
    protected void onResume() {
        super.onResume();
        web.onResume();
    }

    @Override
    protected void onDestroy() {
        location.stop();
        ((FrameLayout) web.getParent()).removeView(web);
        web.destroy();
        web = null;
        super.onDestroy();
    }

    /** Arayüzün çağırabildiği tek şeyler bunlar. Çağrılar arka plan iş parçacığından gelir. */
    private final class Bridge {
        @JavascriptInterface
        public void locate(String id) {
            runOnUiThread(() -> location.request(id));
        }

        @JavascriptInterface
        public void openAppSettings() {
            runOnUiThread(() -> open(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", getPackageName(), null))));
        }

        @JavascriptInterface
        public void openLocationSettings() {
            runOnUiThread(() -> open(new Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)));
        }

        @JavascriptInterface
        public boolean isNight() {
            return night(getResources().getConfiguration());
        }

        @JavascriptInterface
        public void share(String text) {
            Intent send = new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text);
            runOnUiThread(() -> open(Intent.createChooser(send, null)));
        }

        /** Titreşim izni gerektirmez; telefonun dokunma titreşimi kapalıysa hiçbir şey yapmaz. */
        @JavascriptInterface
        public void buzz(String kind) {
            int modern = "tik".equals(kind) ? HapticFeedbackConstants.CLOCK_TICK : Build.VERSION.SDK_INT >= 30 ? HapticFeedbackConstants.CONFIRM : HapticFeedbackConstants.LONG_PRESS;
            runOnUiThread(() -> {
                if (web == null) return;
                web.performHapticFeedback(modern);
                if ("kutla".equals(kind)) web.postDelayed(() -> { if (web != null) web.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS); }, 160);
            });
        }

        /** Takvim izni istemez: takvim uygulaması dolu bir taslakla açılır, kaydetmek kişinin elindedir. */
        @JavascriptInterface
        public void calendar(String title, String place, String start) {
            long from = Long.parseLong(start);
            Intent add = new Intent(Intent.ACTION_INSERT, CalendarContract.Events.CONTENT_URI)
                    .putExtra(CalendarContract.Events.TITLE, title)
                    .putExtra(CalendarContract.Events.EVENT_LOCATION, place)
                    .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, from)
                    .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, from + 2 * 3_600_000L);
            runOnUiThread(() -> open(add));
        }

        @JavascriptInterface
        public void saveFile(String name, String text) {
            runOnUiThread(() -> {
                saving = text;
                try {
                    createFile.launch(name);
                } catch (ActivityNotFoundException e) {
                    saving = null;
                    Toast.makeText(MainActivity.this, "Dosya kaydedilemedi.", Toast.LENGTH_LONG).show();
                }
            });
        }

        @JavascriptInterface
        public void bars(boolean darkStatus, boolean darkNav) {
            runOnUiThread(() -> {
                WindowInsetsControllerCompat bars = WindowCompat.getInsetsController(getWindow(), getWindow().getDecorView());
                bars.setAppearanceLightStatusBars(darkStatus);
                bars.setAppearanceLightNavigationBars(darkNav);
            });
        }
    }
}
