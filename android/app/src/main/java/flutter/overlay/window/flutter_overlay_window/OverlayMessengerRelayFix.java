package flutter.overlay.window.flutter_overlay_window;

import android.animation.ValueAnimator;
import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Point;
import android.graphics.Rect;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.util.DisplayMetrics;
import android.util.TypedValue;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.WindowManager;
import android.view.animation.DecelerateInterpolator;

import java.lang.reflect.Field;
import java.util.HashMap;
import java.util.Map;
import java.util.Timer;
import java.util.TimerTask;

import io.flutter.embedding.android.FlutterView;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.FlutterEngineCache;
import io.flutter.plugin.common.BasicMessageChannel;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.JSONMessageCodec;
import io.flutter.plugin.common.MethodChannel;

public final class OverlayMessengerRelayFix {
    private static final String CONTROL_CHANNEL = "ceila/overlay_control";
    private static final String FLUTTER_PREFS = "FlutterSharedPreferences";
    private static final String OVERLAY_ENABLED_KEY = "flutter.overlay_enabled";
    private static final long IDLE_TUCK_DELAY_MS = 10_000L;
    private static final long ANIM_DURATION_MS = 220L;
    private static final double DISMISS_ZONE_RATIO = 0.85;

    private static final Handler mainHandler = new Handler(Looper.getMainLooper());
    private static MethodChannel controlChannel;
    private static ValueAnimator activeAnimator;
    private static boolean isTucked = false;
    private static boolean dockedLeft = false;
    private static boolean isExpanded = false;

    private static final Runnable idleTuckRunnable = OverlayMessengerRelayFix::tuckToEdge;

    private OverlayMessengerRelayFix() {}

    public static void restore(BinaryMessenger binaryMessenger) {
        WindowSetup.messenger = new BasicMessageChannel<>(
                binaryMessenger,
                OverlayConstants.MESSENGER_TAG,
                JSONMessageCodec.INSTANCE);
        attachControlChannel();
        installTouchController();
    }

    public static void attachControlChannel() {
        FlutterEngine overlayEngine = FlutterEngineCache.getInstance()
                .get(OverlayConstants.CACHED_TAG);
        if (overlayEngine == null) return;

        controlChannel = new MethodChannel(overlayEngine.getDartExecutor(), CONTROL_CHANNEL);
        controlChannel.setMethodCallHandler((call, result) -> {
            switch (call.method) {
                case "expandFullScreen":
                    result.success(expandFullScreen());
                    break;
                case "collapseToBubble": {
                    Integer sizeDp = call.argument("sizeDp");
                    Integer x = call.argument("x");
                    Integer y = call.argument("y");
                    result.success(collapseToBubble(
                            sizeDp != null ? sizeDp : 80,
                            x != null ? x : 0,
                            y != null ? y : 0));
                    break;
                }
                case "wakeBubble":
                    result.success(wakeFromTuck());
                    break;
                case "stopSelf":
                    result.success(stopOverlayDirectly());
                    break;
                default:
                    result.notImplemented();
                    break;
            }
        });
    }

    public static void installTouchController() {
        OverlayService service = getServiceInstance();
        if (service == null) return;

        FlutterView view = getField(service, "flutterView");
        if (view == null) return;

        cancelAllAnimationsOn(service);
        isExpanded = false;
        isTucked = false;

        WindowManager wm = getField(service, "windowManager");
        if (wm != null) {
            Point screen = getScreenSizePx(service, wm);
            WindowManager.LayoutParams params =
                    (WindowManager.LayoutParams) view.getLayoutParams();
            int width = params.width > 0 ? params.width : dpToPx(service, 80);
            dockedLeft = (params.x + width / 2) <= screen.x / 2;
        }

        // Disable the plugin's built-in snap timer; SmartTouchListener handles
        // smooth snapping, 10s idle auto-tuck, and drag-down dismiss.
        WindowSetup.positionGravity = "none";
        WindowSetup.enableDrag = true;
        view.setOnTouchListener(new SmartTouchListener(service));
        notifyDartState("tuck_changed", "tucked", false);
        notifyDartState("dismiss_zone", "inZone", false);
        scheduleIdleTuck();
    }

    public static void cancelSnapAnimation() {
        OverlayService service = getServiceInstance();
        if (service != null) {
            cancelAllAnimationsOn(service);
        }
    }

    private static boolean stopOverlayDirectly() {
        OverlayService service = getServiceInstance();
        if (service == null) return false;

        cancelAllAnimationsOn(service);
        isExpanded = false;
        isTucked = false;
        WindowSetup.positionGravity = "none";
        WindowSetup.enableDrag = true;

        SharedPreferences prefs = service.getApplicationContext()
                .getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE);
        prefs.edit().putBoolean(OVERLAY_ENABLED_KEY, false).apply();

        try {
            if (WindowSetup.messenger != null) {
                Map<String, Object> msg = new HashMap<>();
                msg.put("action", "overlay_stopped");
                WindowSetup.messenger.send(msg);
            }
        } catch (RuntimeException ignored) {
            // Host engine may be detached; service shutdown still proceeds.
        }

        service.stopSelf();
        return true;
    }

    private static Map<String, Double> expandFullScreen() {
        OverlayService service = getServiceInstance();
        if (service == null) return null;

        cancelAllAnimationsOn(service);
        isExpanded = true;
        if (isTucked) {
            isTucked = false;
            notifyDartState("tuck_changed", "tucked", false);
        }
        WindowSetup.positionGravity = "none";
        WindowSetup.enableDrag = false;

        WindowManager wm = getField(service, "windowManager");
        FlutterView view = getField(service, "flutterView");
        if (wm == null || view == null) return null;

        WindowManager.LayoutParams params =
                (WindowManager.LayoutParams) view.getLayoutParams();
        DisplayMetrics metrics = service.getResources().getDisplayMetrics();
        Point screen = getScreenSizePx(service, wm);
        int width = params.width > 0 ? params.width : dpToPx(service, 80);
        int awakeX = dockedLeft ? 0 : Math.max(0, screen.x - width);

        double oldX = awakeX / metrics.density;
        double oldY = params.y / metrics.density;

        params.x = 0;
        params.y = 0;
        params.width = WindowManager.LayoutParams.MATCH_PARENT;
        params.height = WindowManager.LayoutParams.MATCH_PARENT;
        try {
            wm.updateViewLayout(view, params);
        } catch (IllegalArgumentException ignored) {
            return null;
        }

        Map<String, Double> position = new HashMap<>();
        position.put("x", oldX);
        position.put("y", oldY);
        return position;
    }

    private static boolean collapseToBubble(int sizeDp, int xDp, int yDp) {
        OverlayService service = getServiceInstance();
        if (service == null) return false;

        cancelAllAnimationsOn(service);
        isExpanded = false;
        isTucked = false;
        WindowSetup.positionGravity = "none";
        WindowSetup.enableDrag = true;

        WindowManager wm = getField(service, "windowManager");
        FlutterView view = getField(service, "flutterView");
        if (wm == null || view == null) return false;

        int sizePx = dpToPx(service, sizeDp);
        Point screen = getScreenSizePx(service, wm);
        int xPx = dpToPx(service, xDp);
        dockedLeft = (xPx + sizePx / 2) <= screen.x / 2;
        int snappedX = dockedLeft ? 0 : Math.max(0, screen.x - sizePx);
        int clampedY = clampY(service, screen.y, sizePx, dpToPx(service, yDp));

        WindowManager.LayoutParams params =
                (WindowManager.LayoutParams) view.getLayoutParams();
        params.width = sizePx;
        params.height = sizePx;
        params.x = snappedX;
        params.y = clampedY;
        try {
            wm.updateViewLayout(view, params);
        } catch (IllegalArgumentException ignored) {
            return false;
        }

        view.setOnTouchListener(new SmartTouchListener(service));
        notifyDartState("tuck_changed", "tucked", false);
        notifyDartState("dismiss_zone", "inZone", false);
        scheduleIdleTuck();
        return true;
    }

    private static boolean wakeFromTuck() {
        OverlayService service = getServiceInstance();
        if (service == null || isExpanded) return false;

        cancelIdleTuck();
        if (!isTucked) {
            scheduleIdleTuck();
            return true;
        }

        WindowManager wm = getField(service, "windowManager");
        FlutterView view = getField(service, "flutterView");
        if (wm == null || view == null) return false;

        isTucked = false;
        notifyDartState("tuck_changed", "tucked", false);

        WindowManager.LayoutParams params =
                (WindowManager.LayoutParams) view.getLayoutParams();
        Point screen = getScreenSizePx(service, wm);
        int width = params.width > 0 ? params.width : dpToPx(service, 80);
        int targetX = dockedLeft ? 0 : Math.max(0, screen.x - width);
        animatePosition(service, wm, view, params.x, targetX, params.y, params.y);
        scheduleIdleTuck();
        return true;
    }

    private static void tuckToEdge() {
        OverlayService service = getServiceInstance();
        if (service == null || isExpanded || isTucked) return;

        WindowManager wm = getField(service, "windowManager");
        FlutterView view = getField(service, "flutterView");
        if (wm == null || view == null) return;

        WindowManager.LayoutParams params =
                (WindowManager.LayoutParams) view.getLayoutParams();
        Point screen = getScreenSizePx(service, wm);
        int width = params.width > 0 ? params.width : dpToPx(service, 80);
        int halfWidth = width / 2;

        // Window is 80dp with a 52dp bubble centered inside (14dp padding).
        // Shifting by halfWidth (40dp) hides exactly half of the 52dp circle.
        dockedLeft = (params.x + halfWidth) <= screen.x / 2;
        int targetX = dockedLeft ? -halfWidth : (screen.x - halfWidth);

        isTucked = true;
        notifyDartState("tuck_changed", "tucked", true);
        animatePosition(service, wm, view, params.x, targetX, params.y, params.y);
    }

    private static void scheduleIdleTuck() {
        mainHandler.removeCallbacks(idleTuckRunnable);
        if (!isExpanded) {
            mainHandler.postDelayed(idleTuckRunnable, IDLE_TUCK_DELAY_MS);
        }
    }

    private static void cancelIdleTuck() {
        mainHandler.removeCallbacks(idleTuckRunnable);
    }

    private static void animatePosition(
            OverlayService service,
            WindowManager wm,
            FlutterView view,
            int fromX,
            int toX,
            int fromY,
            int toY) {
        if (activeAnimator != null) {
            activeAnimator.cancel();
            activeAnimator = null;
        }
        if (fromX == toX && fromY == toY) return;

        ValueAnimator animator = ValueAnimator.ofFloat(0f, 1f);
        animator.setDuration(ANIM_DURATION_MS);
        animator.setInterpolator(new DecelerateInterpolator());
        animator.addUpdateListener(anim -> {
            if (getServiceInstance() != service) {
                anim.cancel();
                return;
            }
            WindowManager currentWm = getField(service, "windowManager");
            FlutterView currentView = getField(service, "flutterView");
            if (currentWm == null || currentView == null || currentView != view) {
                anim.cancel();
                return;
            }
            float f = (float) anim.getAnimatedValue();
            WindowManager.LayoutParams lp =
                    (WindowManager.LayoutParams) currentView.getLayoutParams();
            lp.x = Math.round(fromX + (toX - fromX) * f);
            lp.y = Math.round(fromY + (toY - fromY) * f);
            try {
                currentWm.updateViewLayout(currentView, lp);
            } catch (IllegalArgumentException ignored) {
                anim.cancel();
            }
        });
        activeAnimator = animator;
        animator.start();
    }

    private static void notifyDartState(String method, String key, boolean value) {
        MethodChannel channel = controlChannel;
        if (channel == null) return;
        Map<String, Object> args = new HashMap<>();
        args.put(key, value);
        mainHandler.post(() -> {
            try {
                channel.invokeMethod(method, args);
            } catch (RuntimeException ignored) {
                // Overlay engine may not be listening yet.
            }
        });
    }

    private static void cancelAllAnimationsOn(OverlayService service) {
        cancelIdleTuck();
        if (activeAnimator != null) {
            activeAnimator.cancel();
            activeAnimator = null;
        }
        TimerTask task = getField(service, "mTrayTimerTask");
        if (task != null) {
            task.cancel();
            setField(service, "mTrayTimerTask", null);
        }
        Timer timer = getField(service, "mTrayAnimationTimer");
        if (timer != null) {
            timer.cancel();
            timer.purge();
            setField(service, "mTrayAnimationTimer", null);
        }
        Handler handler = getField(service, "mAnimationHandler");
        if (handler != null) {
            handler.removeCallbacksAndMessages(null);
        }
    }

    private static Point getScreenSizePx(OverlayService service, WindowManager wm) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Rect bounds = wm.getCurrentWindowMetrics().getBounds();
            return new Point(bounds.width(), bounds.height());
        }
        DisplayMetrics metrics = service.getResources().getDisplayMetrics();
        return new Point(metrics.widthPixels, metrics.heightPixels);
    }

    private static int clampY(OverlayService service, int screenHeight, int bubbleHeight, int y) {
        int topInset = dpToPx(service, 28);
        int bottomInset = dpToPx(service, 48);
        int maxY = Math.max(topInset, screenHeight - bubbleHeight - bottomInset);
        return Math.max(topInset, Math.min(y, maxY));
    }

    private static int dpToPx(OverlayService service, int dp) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP,
                dp,
                service.getResources().getDisplayMetrics()));
    }

    private static OverlayService getServiceInstance() {
        try {
            Field field = OverlayService.class.getDeclaredField("instance");
            field.setAccessible(true);
            return (OverlayService) field.get(null);
        } catch (ReflectiveOperationException ignored) {
            return null;
        }
    }

    @SuppressWarnings("unchecked")
    private static <T> T getField(OverlayService service, String name) {
        try {
            Field field = OverlayService.class.getDeclaredField(name);
            field.setAccessible(true);
            return (T) field.get(service);
        } catch (ReflectiveOperationException ignored) {
            return null;
        }
    }

    private static void setField(OverlayService service, String name, Object value) {
        try {
            Field field = OverlayService.class.getDeclaredField(name);
            field.setAccessible(true);
            field.set(service, value);
        } catch (ReflectiveOperationException ignored) {
            // Best-effort cleanup.
        }
    }

    private static final class SmartTouchListener implements View.OnTouchListener {
        private final OverlayService service;
        private final int touchSlop;
        private float downRawX;
        private float downRawY;
        private int startParamX;
        private int startParamY;
        private boolean dragging;
        private boolean inDismissZone;

        SmartTouchListener(OverlayService service) {
            this.service = service;
            this.touchSlop = ViewConfiguration.get(service).getScaledTouchSlop();
        }

        @Override
        public boolean onTouch(View view, MotionEvent event) {
            if (isExpanded || !WindowSetup.enableDrag) {
                return false;
            }
            WindowManager wm = getField(service, "windowManager");
            FlutterView flutterView = getField(service, "flutterView");
            if (wm == null || flutterView == null) {
                return false;
            }
            WindowManager.LayoutParams params =
                    (WindowManager.LayoutParams) flutterView.getLayoutParams();

            switch (event.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                    cancelIdleTuck();
                    if (activeAnimator != null) {
                        activeAnimator.cancel();
                        activeAnimator = null;
                    }
                    dragging = false;
                    inDismissZone = false;
                    downRawX = event.getRawX();
                    downRawY = event.getRawY();
                    startParamX = params.x;
                    startParamY = params.y;
                    return false;

                case MotionEvent.ACTION_MOVE: {
                    float dx = event.getRawX() - downRawX;
                    float dy = event.getRawY() - downRawY;
                    if (!dragging) {
                        if (dx * dx + dy * dy < touchSlop * touchSlop) {
                            return false;
                        }
                        dragging = true;
                        if (isTucked) {
                            isTucked = false;
                            notifyDartState("tuck_changed", "tucked", false);
                        }
                        // Cancel Flutter's pending tap/ripple cleanly so dragging
                        // never triggers onTap on release.
                        MotionEvent cancelEvent = MotionEvent.obtain(event);
                        cancelEvent.setAction(MotionEvent.ACTION_CANCEL);
                        view.onTouchEvent(cancelEvent);
                        cancelEvent.recycle();
                    }

                    params.x = Math.round(startParamX + dx);
                    params.y = Math.round(startParamY + dy);
                    try {
                        wm.updateViewLayout(flutterView, params);
                    } catch (IllegalArgumentException ignored) {
                        return true;
                    }

                    Point screen = getScreenSizePx(service, wm);
                    int height = params.height > 0 ? params.height : dpToPx(service, 80);
                    int centerY = params.y + height / 2;
                    boolean nowInZone = centerY >= Math.round(screen.y * DISMISS_ZONE_RATIO);
                    if (nowInZone != inDismissZone) {
                        inDismissZone = nowInZone;
                        notifyDartState("dismiss_zone", "inZone", inDismissZone);
                    }
                    return true;
                }

                case MotionEvent.ACTION_UP:
                case MotionEvent.ACTION_CANCEL:
                    if (!dragging) {
                        // Simple tap: let Flutter handle onTap (wake or open menu).
                        if (!isTucked) {
                            scheduleIdleTuck();
                        }
                        return false;
                    }
                    dragging = false;
                    if (inDismissZone) {
                        inDismissZone = false;
                        notifyDartState("dismiss_zone", "inZone", false);
                        stopOverlayDirectly();
                        return true;
                    }

                    Point screen = getScreenSizePx(service, wm);
                    int width = params.width > 0 ? params.width : dpToPx(service, 80);
                    int height = params.height > 0 ? params.height : dpToPx(service, 80);
                    dockedLeft = (params.x + width / 2) <= screen.x / 2;
                    int targetX = dockedLeft ? 0 : Math.max(0, screen.x - width);
                    int targetY = clampY(service, screen.y, height, params.y);
                    animatePosition(service, wm, flutterView, params.x, targetX, params.y, targetY);
                    scheduleIdleTuck();
                    return true;

                default:
                    return false;
            }
        }
    }
}
