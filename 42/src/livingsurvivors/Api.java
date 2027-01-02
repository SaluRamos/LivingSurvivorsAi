package livingsurvivors;

import me.zed_0xff.zombie_buddy.Exposer;
import zombie.core.textures.Texture;

@Exposer.LuaClass(name = "LivingViewpointTopDown")
public final class Api {
    public static final int DEFAULT_RESOLUTION = 1024;
    public static final int MIN_RESOLUTION = 128;
    public static final int MAX_RESOLUTION = 1920;
    public static final double MIN_RADIUS = 4.0;
    public static final double MAX_RADIUS = 40.0;

    static final class Request {
        final double worldX;
        final double worldY;
        final int floorZ;
        final double radiusBlocks;
        final int resPx;

        Request(double worldX, double worldY, int floorZ, double radiusBlocks, int resPx) {
            this.worldX = worldX;
            this.worldY = worldY;
            this.floorZ = floorZ;
            this.radiusBlocks = radiusBlocks;
            this.resPx = resPx;
        }
    }

    static final class Result {
        final Texture texture;
        final double worldX;
        final double worldY;
        final int floorZ;
        final double radiusBlocks;
        final int resPx;

        Result(Texture texture, double worldX, double worldY, int floorZ, double radiusBlocks, int resPx) {
            this.texture = texture;
            this.worldX = worldX;
            this.worldY = worldY;
            this.floorZ = floorZ;
            this.radiusBlocks = radiusBlocks;
            this.resPx = resPx;
        }
    }

    private static final Object LOCK = new Object();
    private static Request pendingRequest;
    private static Request renderingRequest;
    private static Result completedResult;
    private static volatile String lastError = "";

    private static double lastWorldX;
    private static double lastWorldY;
    private static int lastFloorZ;
    private static double lastRadius;
    private static int lastResolution;

    private Api() {
    }

    public static boolean isAvailable() {
        return TopDownRenderer.isAvailable();
    }

    public static boolean isBusy() {
        synchronized (LOCK) {
            return pendingRequest != null || renderingRequest != null;
        }
    }

    public static boolean requestCapture(double worldX, double worldY, int floorZ, double radiusBlocks, int resPx) {
        if (!TopDownRenderer.isAvailable()) {
            lastError = TopDownRenderer.getUnavailableReason();
            return false;
        }
        double clampedRadius = Math.max(MIN_RADIUS, Math.min(MAX_RADIUS, radiusBlocks));
        int clampedRes = Math.max(MIN_RESOLUTION, Math.min(MAX_RESOLUTION, resPx));
        if (clampedRes <= 0) {
            clampedRes = DEFAULT_RESOLUTION;
        }
        Result discarded;
        synchronized (LOCK) {
            pendingRequest = new Request(worldX, worldY, floorZ, clampedRadius, clampedRes);
            discarded = completedResult;
            completedResult = null;
            lastError = "";
        }
        if (discarded != null && discarded.texture != null) {
            TopDownRenderer.queueDestroy(discarded.texture);
        }
        return true;
    }

    public static void cancelCapture() {
        Result discarded;
        synchronized (LOCK) {
            pendingRequest = null;
            discarded = completedResult;
            completedResult = null;
        }
        if (discarded != null && discarded.texture != null) {
            TopDownRenderer.queueDestroy(discarded.texture);
        }
    }

    public static boolean hasCapture() {
        synchronized (LOCK) {
            return completedResult != null && completedResult.texture != null;
        }
    }

    public static Texture consumeCapture() {
        Result res;
        synchronized (LOCK) {
            res = completedResult;
            completedResult = null;
            if (res == null || res.texture == null) {
                return null;
            }
            lastWorldX = res.worldX;
            lastWorldY = res.worldY;
            lastFloorZ = res.floorZ;
            lastRadius = res.radiusBlocks;
            lastResolution = res.resPx;
        }
        return res.texture;
    }

    public static double getCaptureWorldX() {
        synchronized (LOCK) {
            return lastWorldX;
        }
    }

    public static double getCaptureWorldY() {
        synchronized (LOCK) {
            return lastWorldY;
        }
    }

    public static int getCaptureFloorZ() {
        synchronized (LOCK) {
            return lastFloorZ;
        }
    }

    public static double getCaptureRadius() {
        synchronized (LOCK) {
            return lastRadius;
        }
    }

    public static int getCaptureResolution() {
        synchronized (LOCK) {
            return lastResolution;
        }
    }

    public static void releaseTexture(Texture tex) {
        if (tex != null) {
            TopDownRenderer.queueDestroy(tex);
        }
    }

    public static String copyMapTextureToClipboard(Texture tex) {
        return MapTextureClipboard.copy(tex);
    }

    public static String getLastError() {
        return lastError != null ? lastError : "";
    }

    public static String getOverrideSecondaryHandModel(zombie.characters.IsoGameCharacter chr) {
        if (chr == null) {
            return "";
        }
        return chr.overrideSecondaryHandModel != null ? chr.overrideSecondaryHandModel : "";
    }

    public static String getOverridePrimaryHandModel(zombie.characters.IsoGameCharacter chr) {
        if (chr == null) {
            return "";
        }
        return chr.overridePrimaryHandModel != null ? chr.overridePrimaryHandModel : "";
    }

    public static boolean setOverridePrimaryHandModel(zombie.characters.IsoGameCharacter chr, String model) {
        if (chr == null) {
            return false;
        }
        chr.overridePrimaryHandModel = (model != null && !model.isEmpty()) ? model : null;
        return true;
    }

    public static boolean setOverrideSecondaryHandModel(zombie.characters.IsoGameCharacter chr, String model) {
        if (chr == null) {
            return false;
        }
        chr.overrideSecondaryHandModel = (model != null && !model.isEmpty()) ? model : null;
        return true;
    }

    static boolean hasPendingRequest() {
        synchronized (LOCK) {
            return pendingRequest != null;
        }
    }

    static Request peekRequest() {
        synchronized (LOCK) {
            return pendingRequest;
        }
    }

    static boolean claimRequest(Request prepared) {
        synchronized (LOCK) {
            if (prepared == null || pendingRequest != prepared || renderingRequest != null) return false;
            renderingRequest = prepared;
            pendingRequest = null;
            return true;
        }
    }

    static void finishRequest(Request request) {
        synchronized (LOCK) {
            if (renderingRequest == request) renderingRequest = null;
        }
    }

    static void publishSuccess(Request req, Texture tex) {
        Result discarded;
        synchronized (LOCK) {
            discarded = completedResult;
            completedResult = new Result(tex, req.worldX, req.worldY, req.floorZ, req.radiusBlocks, req.resPx);
            lastError = "";
        }
        if (discarded != null && discarded.texture != null) {
            TopDownRenderer.queueDestroy(discarded.texture);
        }
    }

    static void publishFailure(String message) {
        lastError = message != null ? message : "unknown error";
    }
}
