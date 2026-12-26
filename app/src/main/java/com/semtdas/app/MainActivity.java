package com.semtdas.app;

import android.annotation.SuppressLint;
import android.Manifest;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.res.Configuration;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.CalendarContract;
import android.provider.Settings;
import android.util.TypedValue;
import android.view.Gravity;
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
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import androidx.activity.ComponentActivity;
import androidx.activity.EdgeToEdge;
import androidx.activity.OnBackPressedCallback;
import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.PickVisualMediaRequest;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.core.content.FileProvider;
import androidx.core.content.pm.PackageInfoCompat;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import androidx.webkit.WebViewAssetLoader;

import org.json.JSONException;
import org.json.JSONObject;

import java.io.File;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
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
    private ConnectivityManager network;

    private final ActivityResultLauncher<PickVisualMediaRequest> pickOne =
            registerForActivityResult(new ActivityResultContracts.PickVisualMedia(), uri -> picked(uri == null ? null : new Uri[]{uri}));
    private final ActivityResultLauncher<PickVisualMediaRequest> pickMany =
            registerForActivityResult(new ActivityResultContracts.PickMultipleVisualMedia(6), this::pickedMany);
    private final ActivityResultLauncher<Uri> takePhoto =
            registerForActivityResult(new ActivityResultContracts.TakePicture(), ok -> picked(ok && cameraFile != null ? new Uri[]{cameraFile} : null));
    private final ActivityResultLauncher<String> createFile =
            registerForActivityResult(new ActivityResultContracts.CreateDocument("application/json"), this::write);
    private final ActivityResultLauncher<String[]> askLocation =
            registerForActivityResult(new ActivityResultContracts.RequestMultiplePermissions(), result -> { if (location != null) location.onPermissionResult(); });

    private final ActivityResultLauncher<String> askNotice =
            registerForActivityResult(new ActivityResultContracts.RequestPermission(), ok -> noticeChanged());

    /** Arayüzün kullandığı özellikler için gereken en eski sistem tarayıcısı. */
    private static final int MIN_WEBVIEW = 105;

    private final ConnectivityManager.NetworkCallback networkWatcher = new ConnectivityManager.NetworkCallback() {
        @Override
        public void onAvailable(Network n) {
            connected(true);
        }

        @Override
        public void onLost(Network n) {
            connected(false);
        }
    };

    /** Sayfadaki navigator.onLine değerini ve "online" olayını besler; WebView bunu kendisi izlemez. */
    private void connected(boolean on) {
        runOnUiThread(() -> { if (web != null) web.setNetworkAvailable(on); });
    }

    @SuppressLint({"SetJavaScriptEnabled", "AddJavascriptInterface"})
    @Override
    protected void onCreate(Bundle state) {
        EdgeToEdge.enable(this);
        super.onCreate(state);
        // Üç tuşlu gezinmede sistemin çizdiği gri şerit yerine sayfanın kendi rengi görünsün.
        if (Build.VERSION.SDK_INT >= 29) getWindow().setNavigationBarContrastEnforced(false);

        if (!webViewReady()) {
            askForUpdate();
            return;
        }

        location = new LocationSource(this, askLocation, json -> js("window.__semtdasLocation(" + json + ")"));

        try {
            web = new WebView(this);
        } catch (RuntimeException e) {
            // Sistem tarayıcısı o an güncelleniyorsa WebView oluşturulamaz.
            askForUpdate();
            return;
        }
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

    private static boolean webViewReady() {
        PackageInfo p = WebView.getCurrentWebViewPackage();
        if (p == null || p.versionName == null) return false;
        try {
            return Integer.parseInt(p.versionName.split("\\.")[0]) >= MIN_WEBVIEW;
        } catch (NumberFormatException e) {
            return true;    // Sürüm adı alışılmadık; engellemektense dene.
        }
    }

    /** Sistem tarayıcısı çok eskiyse boş ekran yerine ne yapılacağını söyler. Güncelleyip dönünce uygulama açılır. */
    private void askForUpdate() {
        PackageInfo p = WebView.getCurrentWebViewPackage();
        String id = p != null ? p.packageName : "com.google.android.webview";
        int gap = Math.round(24 * getResources().getDisplayMetrics().density);
        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setGravity(Gravity.CENTER);
        page.setPadding(gap, gap, gap, gap);
        page.setBackgroundColor(Color.rgb(0x14, 0x32, 0x7f));
        TextView text = new TextView(this);
        text.setText(R.string.webview_eski);
        text.setTextColor(Color.WHITE);
        text.setGravity(Gravity.CENTER);
        text.setTextSize(TypedValue.COMPLEX_UNIT_SP, 18);
        text.setPadding(0, 0, 0, gap);
        Button button = new Button(this);
        button.setText(R.string.webview_guncelle);
        button.setOnClickListener(v -> open(new Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=" + id))));
        page.addView(text);
        page.addView(button, new LinearLayout.LayoutParams(-2, -2));
        setContentView(page);
    }

    @Override
    protected void onStart() {
        super.onStart();
        NoticeJob.seen(this, true);
        if (web == null) return;
        network = getSystemService(ConnectivityManager.class);
        try {
            // Hiç ağ yokken dinleyici haber vermez; ilk durumu elle söyle.
            connected(network.getActiveNetwork() != null);
            network.registerDefaultNetworkCallback(networkWatcher);
        } catch (RuntimeException e) {
            network = null;     // Bazı telefonlar dinleyici sınırına takılır; sayfa yine istek sonucundan anlar.
        }
    }

    @Override
    protected void onStop() {
        NoticeJob.seen(this, false);
        if (network != null) network.unregisterNetworkCallback(networkWatcher);
        network = null;
        super.onStop();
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

    /** Bildirim ayarı ya da izni değişti: arayüze güncel durumu bildirir. */
    private void noticeChanged() {
        js("window.__semtdasNotice&&window.__semtdasNotice('" + NoticeJob.state(this) + "')");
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
        if (picking == null) {
            // Kamera ya da galeri açıkken telefon bellek için uygulamayı kapattı: sayfa yeniden yüklendi.
            if (uris != null) Toast.makeText(this, R.string.foto_yeniden, Toast.LENGTH_LONG).show();
            return;
        }
        picking.onReceiveValue(uris);
        picking = null;
    }

    /** Kişi nereye kaydedeceğini kendisi seçer; depolama izni gerekmez. */
    private void write(Uri target) {
        File from = exportFile();
        if (target != null) {
            try (OutputStream out = getContentResolver().openOutputStream(target, "wt")) {
                if (out == null) throw new IOException();
                Files.copy(from.toPath(), out);
                Toast.makeText(this, R.string.dosya_kaydedildi, Toast.LENGTH_SHORT).show();
            } catch (IOException | SecurityException e) {
                Toast.makeText(this, R.string.dosya_kaydedilemedi, Toast.LENGTH_LONG).show();
            }
        }
        from.delete();
    }

    /** Kayıt yeri seçilirken uygulama yeniden başlasa da veri dursun diye geçici dosyada bekler, sonra silinir. */
    private File exportFile() {
        return new File(getCacheDir(), "verilerim.json");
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
        if (web != null) web.onPause();
        super.onPause();
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (web != null) web.onResume();
        noticeChanged();    // Telefon ayarlarından izin açılıp dönülmüş olabilir.
    }

    @Override
    protected void onRestart() {
        super.onRestart();
        if (web == null && webViewReady()) recreate();    // Sistem tarayıcısı güncellenip dönüldü.
    }

    @Override
    protected void onDestroy() {
        if (web != null) {
            location.stop();
            ((FrameLayout) web.getParent()).removeView(web);
            web.destroy();
            web = null;
        }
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

        /** Sürüm numarası ve telefon bilgisi: "güncelle" ekranı ve kişinin gönderdiği sorun bildirimi için. */
        @JavascriptInterface
        public String about() {
            try {
                PackageInfo app = getPackageManager().getPackageInfo(getPackageName(), 0), view = WebView.getCurrentWebViewPackage();
                return new JSONObject().put("code", PackageInfoCompat.getLongVersionCode(app)).put("version", app.versionName)
                        .put("device", "Android " + Build.VERSION.RELEASE + ", " + Build.MANUFACTURER + " " + Build.MODEL + ", WebView " + (view == null ? "?" : view.versionName)).toString();
            } catch (PackageManager.NameNotFoundException | JSONException e) {
                return "{}";
            }
        }

        /** "kapali", "acik" ya da "engelli" (telefon ayarlarından kapatılmış). */
        @JavascriptInterface
        public String noticeState() {
            return NoticeJob.state(MainActivity.this);
        }

        @JavascriptInterface
        public void noticeOn(String url, String key, String token) {
            NoticeJob.start(MainActivity.this, url, key, token);
            runOnUiThread(() -> {
                if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) askNotice.launch(Manifest.permission.POST_NOTIFICATIONS);
                else noticeChanged();
            });
        }

        @JavascriptInterface
        public void noticeOff() {
            NoticeJob.stop(MainActivity.this);
            runOnUiThread(MainActivity.this::noticeChanged);
        }

        @JavascriptInterface
        public void noticeTest() {
            NoticeJob.test(MainActivity.this);
        }

        @JavascriptInterface
        public void openNoticeSettings() {
            runOnUiThread(() -> open(new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, getPackageName())));
        }

        @JavascriptInterface
        public void saveFile(String name, String text) {
            runOnUiThread(() -> {
                try {
                    Files.write(exportFile().toPath(), text.getBytes(StandardCharsets.UTF_8));
                    createFile.launch(name);
                } catch (IOException | ActivityNotFoundException e) {
                    exportFile().delete();
                    Toast.makeText(MainActivity.this, R.string.dosya_kaydedilemedi, Toast.LENGTH_LONG).show();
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
