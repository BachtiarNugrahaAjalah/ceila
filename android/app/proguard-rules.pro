# Keep fields accessed via reflection by OverlayMessengerRelayFix so R8
# release builds can cleanly cancel snap timers and resize/reposition the window.
-keepclassmembers class flutter.overlay.window.flutter_overlay_window.OverlayService {
    private static flutter.overlay.window.flutter_overlay_window.OverlayService instance;
    private android.view.WindowManager windowManager;
    private io.flutter.embedding.android.FlutterView flutterView;
    private android.os.Handler mAnimationHandler;
    private java.util.Timer mTrayAnimationTimer;
    private flutter.overlay.window.flutter_overlay_window.OverlayService$TrayAnimationTimerTask mTrayTimerTask;
}
