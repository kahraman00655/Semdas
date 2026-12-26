package com.semtdas.app;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;

import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Locale;

/**
 * Uygulama kapalıyken yaklaşık 15 dakikada bir "yeni bir şey var mı" diye sorar. Yalnızca kişi bildirimleri açtıysa çalışır.
 * Sunucudan ad ya da mesaj metni gelmez; bildirimde de yazmaz.
 */
public final class NoticeJob extends JobService {
    private static final String CHANNEL = "haber";
    private static final int JOB = 1;
    private static final int NEWS = 1;
    private static final int MEETUP = 2;

    /** Uygulama ekrandayken sorulmaz: haberler zaten içeride görünür. */
    static volatile boolean visible;

    private static SharedPreferences box(Context c) {
        return c.getSharedPreferences("bildirim", MODE_PRIVATE);
    }

    private static NotificationManager manager(Context c) {
        return c.getSystemService(NotificationManager.class);
    }

    private static long now() {
        return System.currentTimeMillis() / 1000;
    }

    /** Sunucu adresi yoksa (deneme modu) sorgu kurulmaz, yalnızca deneme bildirimi çalışır. */
    static void start(Context c, String url, String key, String token) {
        box(c).edit().putBoolean("acik", true).putString("adres", url).putString("anahtar", key).putString("belirtec", token).putLong("goruldu", now()).apply();
        plan(c);
    }

    /** Uygulama ayarlardan zorla durdurulursa Android sorguyu siler; her açılışta eksikse yeniden kurulur. */
    private static void plan(Context c) {
        JobScheduler jobs = c.getSystemService(JobScheduler.class);
        if (!box(c).getString("adres", "").startsWith("https://") || jobs.getPendingJob(JOB) != null) return;
        jobs.schedule(new JobInfo.Builder(JOB, new ComponentName(c, NoticeJob.class))
                .setPeriodic(JobInfo.getMinPeriodMillis()).setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setPersisted(true).build());
    }

    static void stop(Context c) {
        c.getSystemService(JobScheduler.class).cancel(JOB);
        box(c).edit().clear().apply();
        manager(c).cancelAll();
    }

    static String state(Context c) {
        if (!box(c).getBoolean("acik", false)) return "kapali";
        return manager(c).areNotificationsEnabled() ? "acik" : "engelli";
    }

    /** Uygulama öne geldi: duran haber bildirimi kalkar. Arkaya gitti: o ana kadarki her şey görülmüş sayılır. */
    static void seen(Context c, boolean onScreen) {
        visible = onScreen;
        if (!box(c).getBoolean("acik", false)) return;
        if (onScreen) {
            manager(c).cancel(NEWS);
            plan(c);
        } else box(c).edit().putLong("goruldu", now()).apply();
    }

    static void test(Context c) {
        show(c, NEWS, c.getString(R.string.bildirim_deneme), c.getString(R.string.bildirim_deneme_alt));
    }

    @Override
    public boolean onStartJob(JobParameters params) {
        Context c = getApplicationContext();
        if (visible || !"acik".equals(state(c))) return false;
        new Thread(() -> {
            try {
                check(c);
            } catch (IOException | JSONException | RuntimeException e) {
                // Ağ gitti ya da yanıt okunamadı; bir sonraki sefer yeniden sorulur.
            }
            jobFinished(params, false);
        }).start();
        return true;
    }

    @Override
    public boolean onStopJob(JobParameters params) {
        return false;
    }

    private static void check(Context c) throws IOException, JSONException {
        SharedPreferences box = box(c);
        HttpURLConnection http = (HttpURLConnection) new URL(box.getString("adres", "") + "/rest/v1/rpc/notify_check").openConnection();
        long skew;
        String body;
        try {
            http.setConnectTimeout(15_000);
            http.setReadTimeout(15_000);
            http.setRequestMethod("POST");
            http.setDoOutput(true);
            http.setRequestProperty("apikey", box.getString("anahtar", ""));
            http.setRequestProperty("Content-Type", "application/json");
            try (OutputStream out = http.getOutputStream()) {
                out.write(new JSONObject().put("p_key", box.getString("belirtec", "")).toString().getBytes(StandardCharsets.UTF_8));
            }
            if (http.getResponseCode() != 200) return;
            // Telefonun saati yanlışsa haber kaçmasın ya da yinelenmesin.
            skew = http.getDate() > 0 ? http.getDate() / 1000 - now() : 0;
            body = read(http.getInputStream());
        } finally {
            http.disconnect();
        }
        if ("null".equals(body.trim())) {
            stop(c);    // Çıkış yapılmış ya da anahtar silinmiş.
            return;
        }
        JSONObject r = new JSONObject(body);
        if (visible) return;
        long since = box.getLong("goruldu", 0) + skew;
        List<String> news = new ArrayList<>();
        int unread = r.optInt("mesaj");
        if (unread > 0 && r.optLong("mesaj_at") > since) news.add(c.getResources().getQuantityString(R.plurals.bildirim_mesaj, unread, unread));
        if (r.optLong("esles_at") > since) news.add(c.getString(R.string.bildirim_esles));
        if (r.optLong("etiket_at") > since) news.add(c.getString(R.string.bildirim_etiket));
        if (!news.isEmpty()) show(c, NEWS, news.get(0), news.size() > 1 ? String.join(" ", news.subList(1, news.size())) : c.getString(R.string.bildirim_ac));
        long meetup = r.optLong("bulusma_at");
        if (meetup > 0 && meetup != box.getLong("bulusma", 0)) {
            show(c, MEETUP, c.getString(R.string.bildirim_bulusma), c.getString(R.string.bildirim_bulusma_alt, new SimpleDateFormat("HH.mm", Locale.ROOT).format(new Date((meetup - skew) * 1000))));
            box.edit().putLong("bulusma", meetup).apply();
        }
        box.edit().putLong("goruldu", now()).apply();
    }

    private static String read(InputStream in) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] part = new byte[2048];
        for (int n; (n = in.read(part)) > 0 && out.size() < 65_536; ) out.write(part, 0, n);
        return out.toString("UTF-8");
    }

    private static void show(Context c, int id, String title, String text) {
        NotificationManager m = manager(c);
        m.createNotificationChannel(new NotificationChannel(CHANNEL, c.getString(R.string.bildirim_kanal), NotificationManager.IMPORTANCE_DEFAULT));
        Intent open = new Intent(c, MainActivity.class).putExtra("sekme", "sohbet").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        m.notify(id, new Notification.Builder(c, CHANNEL)
                .setSmallIcon(R.drawable.ic_bildirim).setColor(0xFF14327F)
                .setContentTitle(title).setContentText(text).setStyle(new Notification.BigTextStyle().bigText(text))
                .setAutoCancel(true)
                .setContentIntent(PendingIntent.getActivity(c, id, open, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT)).build());
    }
}
