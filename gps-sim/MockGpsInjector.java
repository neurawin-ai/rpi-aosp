import android.location.Location;
import android.os.IBinder;
import android.os.SystemClock;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.lang.reflect.Method;

public class MockGpsInjector {
    public static void main(String[] args) throws Exception {
        Class<?> sm = Class.forName("android.os.ServiceManager");
        IBinder binder = (IBinder) sm.getMethod("getService", String.class).invoke(null, "location");
        Class<?> stub = Class.forName("android.location.ILocationManager$Stub");
        Object lm = stub.getMethod("asInterface", IBinder.class).invoke(null, binder);

        Method setLoc = null;
        for (Method m : lm.getClass().getMethods()) {
            if ("setTestProviderLocation".equals(m.getName())) {
                setLoc = m;
                break;
            }
        }
        if (setLoc == null) {
            throw new IllegalStateException("setTestProviderLocation not found");
        }
        int nParams = setLoc.getParameterTypes().length;
        String pkg = "com.android.shell";

        BufferedReader br = new BufferedReader(new InputStreamReader(System.in));
        String line;
        while ((line = br.readLine()) != null) {
            line = line.trim();
            if (line.isEmpty()) continue;
            if ("quit".equals(line)) break;
            // Format: lat lon bearing_deg speed_mps accuracy_m
            String[] p = line.split("\\s+");
            if (p.length < 4) continue;
            double lat = Double.parseDouble(p[0]);
            double lon = Double.parseDouble(p[1]);
            float bearing = Float.parseFloat(p[2]);
            float speed = Float.parseFloat(p[3]);
            float acc = p.length >= 5 ? Float.parseFloat(p[4]) : 3.0f;

            long nowMs = System.currentTimeMillis();
            long elapsedNs = SystemClock.elapsedRealtimeNanos();

            for (String provider : new String[] {"gps", "fused"}) {
                Location loc = new Location(provider);
                loc.setLatitude(lat);
                loc.setLongitude(lon);
                loc.setAltitude(45.0);
                loc.setAccuracy(acc);
                loc.setBearing(bearing);
                loc.setBearingAccuracyDegrees(2.0f);
                loc.setSpeed(speed);
                loc.setSpeedAccuracyMetersPerSecond(0.5f);
                loc.setTime(nowMs);
                loc.setElapsedRealtimeNanos(elapsedNs);

                if (nParams == 4) {
                    setLoc.invoke(lm, provider, loc, pkg, null);
                } else if (nParams == 3) {
                    setLoc.invoke(lm, provider, loc, pkg);
                } else {
                    throw new IllegalStateException("Unexpected param count: " + nParams);
                }
            }
        }
    }
}
