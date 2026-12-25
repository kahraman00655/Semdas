package com.semtdas.app;

import android.Manifest;
import android.annotation.SuppressLint;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.location.Location;
import android.location.LocationListener;
import android.location.LocationManager;
import android.os.Build;
import android.os.Bundle;
import android.os.CancellationSignal;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;

import androidx.activity.ComponentActivity;
import androidx.activity.result.ActivityResultLauncher;

import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.List;
import java.util.function.Consumer;

/** Tek seferlik, taze konum alır ve sahte konumu işaretler. Arka planda çalışmaz. */
final class LocationSource {
    private static final float GOOD_ENOUGH_M = 60f;
    private static final long MAX_AGE_NS = 30_000_000_000L;
    private static final long PER_PROVIDER_MS = 20_000;

    private final ComponentActivity activity;
    private final LocationManager manager;
    private final ActivityResultLauncher<String[]> askPermission;
    private final Consumer<String> reply;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final List<String> waiting = new ArrayList<>();
    private CancellationSignal running;
    private boolean askedForPrecise;

    LocationSource(ComponentActivity activity, ActivityResultLauncher<String[]> askPermission, Consumer<String> reply) {
        this.activity = activity;
        this.askPermission = askPermission;
        this.reply = reply;
        this.manager = (LocationManager) activity.getSystemService(Context.LOCATION_SERVICE);
    }

    void request(String id) {
        waiting.add(id);
        if (waiting.size() > 1) return;               // Süren istek hepsini yanıtlar.
        boolean fine = granted(Manifest.permission.ACCESS_FINE_LOCATION);
        boolean coarse = granted(Manifest.permission.ACCESS_COARSE_LOCATION);
        if (!fine && !(coarse && askedForPrecise)) {
            askedForPrecise = true;
            askPermission.launch(new String[]{Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION});
            return;
        }
        start();
    }

    void onPermissionResult() {
        if (waiting.isEmpty()) return;
        if (granted(Manifest.permission.ACCESS_COARSE_LOCATION) || granted(Manifest.permission.ACCESS_FINE_LOCATION)) {
            start();
            return;
        }
        // Sistem artık izin penceresi göstermiyorsa kullanıcıyı ayarlara yönlendirmek gerekir.
        SharedPreferences prefs = activity.getSharedPreferences("konum", Context.MODE_PRIVATE);
        boolean canAskAgain = activity.shouldShowRequestPermissionRationale(Manifest.permission.ACCESS_FINE_LOCATION);
        boolean deniedBefore = prefs.getBoolean("reddedildi", false);
        prefs.edit().putBoolean("reddedildi", true).apply();
        fail(!canAskAgain && deniedBefore ? "denied_forever" : "denied");
    }

    void stop() {
        if (running != null) running.cancel();
        running = null;
        waiting.clear();
        main.removeCallbacksAndMessages(null);
    }

    private boolean granted(String permission) {
        return activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED;
    }

    private void start() {
        ArrayDeque<String> providers = new ArrayDeque<>();
        if (Build.VERSION.SDK_INT >= 31 && enabled(LocationManager.FUSED_PROVIDER)) providers.add(LocationManager.FUSED_PROVIDER);
        if (enabled(LocationManager.GPS_PROVIDER) && granted(Manifest.permission.ACCESS_FINE_LOCATION)) providers.add(LocationManager.GPS_PROVIDER);
        if (enabled(LocationManager.NETWORK_PROVIDER)) providers.add(LocationManager.NETWORK_PROVIDER);
        if (providers.isEmpty()) fail("off");
        else next(providers, null);
    }

    private boolean enabled(String provider) {
        try {
            return manager.isProviderEnabled(provider);
        } catch (IllegalArgumentException e) {
            return false;
        }
    }

    /** Kaynakları sırayla dener; yeterince kesin bir konum bulunca durur, bulamazsa en iyisini verir. */
    private void next(ArrayDeque<String> providers, Location best) {
        String provider = providers.poll();
        if (provider == null || (best != null && best.getAccuracy() <= GOOD_ENOUGH_M)) {
            if (best == null) fail("timeout");
            else succeed(best);
            return;
        }
        read(provider, found -> next(providers, better(best, found)));
    }

    private static Location better(Location a, Location b) {
        if (b == null || !b.hasAccuracy() || SystemClock.elapsedRealtimeNanos() - b.getElapsedRealtimeNanos() > MAX_AGE_NS) return a;
        // Sahte konum gerçek olanla gizlenmesin: bir kaynak bile sahteyse o bildirilir.
        if (a != null && mocked(a)) return a;
        return a == null || mocked(b) || b.getAccuracy() < a.getAccuracy() ? b : a;
    }

    @SuppressLint("MissingPermission")
    private void read(String provider, Consumer<Location> done) {
        CancellationSignal signal = new CancellationSignal();
        running = signal;
        boolean[] finished = {false};
        Consumer<Location> once = found -> {
            if (finished[0] || running != signal) return;
            finished[0] = true;
            main.removeCallbacksAndMessages(signal);
            done.accept(found);
        };
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                manager.getCurrentLocation(provider, signal, activity.getMainExecutor(), once);
                main.postAtTime(() -> { signal.cancel(); once.accept(null); }, signal, SystemClock.uptimeMillis() + PER_PROVIDER_MS);
            } else {
                readOld(provider, signal, once);
            }
        } catch (SecurityException e) {
            once.accept(null);
        }
    }

    /** Android 8-10. */
    @SuppressLint("MissingPermission")
    @SuppressWarnings("deprecation")
    private void readOld(String provider, CancellationSignal signal, Consumer<Location> once) {
        LocationListener listener = new LocationListener() {
            @Override public void onLocationChanged(Location found) { manager.removeUpdates(this); once.accept(found); }
            @Override public void onStatusChanged(String p, int status, Bundle extras) { }
            @Override public void onProviderEnabled(String p) { }
            @Override public void onProviderDisabled(String p) { }
        };
        signal.setOnCancelListener(() -> manager.removeUpdates(listener));
        manager.requestLocationUpdates(provider, 0, 0, listener, Looper.getMainLooper());
        main.postAtTime(() -> { signal.cancel(); once.accept(null); }, signal, SystemClock.uptimeMillis() + PER_PROVIDER_MS);
    }

    @SuppressWarnings("deprecation")
    private static boolean mocked(Location l) {
        return Build.VERSION.SDK_INT >= 31 ? l.isMock() : l.isFromMockProvider();
    }

    private void succeed(Location l) {
        answer(o -> o.put("lat", l.getLatitude()).put("lon", l.getLongitude()).put("accuracy", (double) l.getAccuracy()).put("mocked", mocked(l)));
    }

    private void fail(String code) {
        answer(o -> o.put("error", code));
    }

    private interface Fill { void into(JSONObject o) throws JSONException; }

    private void answer(Fill fill) {
        List<String> ids = new ArrayList<>(waiting);
        waiting.clear();
        for (String id : ids) {
            try {
                JSONObject o = new JSONObject().put("id", id);
                fill.into(o);
                reply.accept(o.toString());
            } catch (JSONException e) {
                throw new IllegalStateException(e);
            }
        }
    }
}
