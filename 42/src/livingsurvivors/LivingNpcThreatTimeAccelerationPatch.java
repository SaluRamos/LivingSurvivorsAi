package livingsurvivors;

import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicBoolean;

import me.zed_0xff.zombie_buddy.Patch;

/**
 * Removes Living Survivor zombie shells from the two close-zombie checks in
 * IsoPlayer.updateLOS() that affect sleep/combat state and single-player time
 * acceleration. Real zombies continue to block fast-forward.
 */
@Patch(className = "zombie.characters.IsoPlayer", methodName = "updateLOS", isAdvice = true)
public final class LivingNpcThreatTimeAccelerationPatch {
    private static final ThreadLocal<Integer> SPEED_BEFORE_LOS = new ThreadLocal<>();
    private static final Map<String, Method> NO_ARG_METHODS = new ConcurrentHashMap<>();
    private static final AtomicBoolean FAILURE_LOGGED = new AtomicBoolean();

    private LivingNpcThreatTimeAccelerationPatch() {
    }

    @Patch.OnEnter
    public static void beforeUpdateLos(@Patch.This Object player) {
        runBeforeUpdateLos(player);
    }

    /**
     * Public bridge for ZombieBuddy's inlined Advice. Keep private state and helpers
     * behind this method because the advice bytecode executes from IsoPlayer.
     */
    public static void runBeforeUpdateLos(Object player) {
        try {
            int speed = getCurrentSpeed(player);
            if (speed > 1) {
                SPEED_BEFORE_LOS.set(speed);
            } else {
                SPEED_BEFORE_LOS.remove();
            }
        } catch (Throwable error) {
            SPEED_BEFORE_LOS.remove();
            logFailure("Could not read game speed before IsoPlayer.updateLOS", error);
        }
    }

    @Patch.OnExit
    public static void afterUpdateLos(@Patch.This Object player) {
        runAfterUpdateLos(player);
    }

    /**
     * Public bridge for ZombieBuddy's inlined Advice. Keep private state and helpers
     * behind this method because the advice bytecode executes from IsoPlayer.
     */
    public static void runAfterUpdateLos(Object player) {
        Integer previousSpeed = SPEED_BEFORE_LOS.get();
        SPEED_BEFORE_LOS.remove();

        try {
            ThreatCounts counts = inspectNearbyZombies(player);
            if (counts.hasShellWithinVeryCloseRange) {
                setVeryCloseZombieCount(player, counts.realVeryCloseZombies);
            }

            int currentSpeed = getCurrentSpeed(player);
            if (!shouldRestoreGameSpeed(previousSpeed == null ? 0 : previousSpeed,
                    currentSpeed, counts.hasShellSpeedBlocker, counts.hasRealSpeedBlocker)) {
                return;
            }

            restoreGameSpeed(player, previousSpeed);
        } catch (Throwable error) {
            logFailure("Could not filter Living Survivor shells in IsoPlayer.updateLOS", error);
        }
    }

    static boolean shouldRestoreGameSpeed(int previousSpeed, int currentSpeed,
            boolean hasShellSpeedBlocker, boolean hasRealSpeedBlocker) {
        return previousSpeed > 1 && currentSpeed == 1
                && hasShellSpeedBlocker && !hasRealSpeedBlocker;
    }

    private static ThreatCounts inspectNearbyZombies(Object player) throws Exception {
        ThreatCounts counts = new ThreatCounts();
        Object cell = invokeNoArgs(player, "getCell");
        Object objects = invokeNoArgs(cell, "getObjectList");
        if (objects == null) {
            return counts;
        }

        double playerX = number(invokeNoArgs(player, "getX"));
        double playerY = number(invokeNoArgs(player, "getY"));
        double playerZ = number(invokeNoArgs(player, "getZ"));
        int playerIndex = (int) number(invokeNoArgs(player, "getPlayerNum"));
        boolean ghostMode = Boolean.TRUE.equals(invokeNoArgs(player, "isGhostMode"));
        Object stats = invokeNoArgs(player, "getStats");
        int visibleZombieCount = readVisibleZombieCount(stats);
        double speedLimitDistance = visibleZombieCount > 4 ? 7.0 : 4.0;

        for (Object object : asIterable(objects)) {
            if (!isZombie(object) || !isVisibleToPlayer(object, playerIndex)) {
                continue;
            }

            double objectX = number(invokeNoArgs(object, "getX"));
            double objectY = number(invokeNoArgs(object, "getY"));
            double objectZ = number(invokeNoArgs(object, "getZ"));
            double dx = objectX - playerX;
            double dy = objectY - playerY;
            double distance = Math.sqrt(dx * dx + dy * dy);
            boolean livingShell = isLivingSurvivorShell(object);

            // B42 updateLOS increments lastVeryCloseZombies for visible zombies
            // under 3 tiles when their Z is no more than one floor below the player.
            if (objectZ >= playerZ - 1.0 && distance < 3.0) {
                if (livingShell) {
                    counts.hasShellWithinVeryCloseRange = true;
                } else {
                    counts.realVeryCloseZombies++;
                }
            }

            // Match B42's direct speed reset gate, including same-floor and ghost checks.
            if (distance < speedLimitDistance && sameFloor(objectZ, playerZ) && !ghostMode) {
                if (livingShell) {
                    counts.hasShellSpeedBlocker = true;
                } else {
                    counts.hasRealSpeedBlocker = true;
                }
            }
        }

        return counts;
    }

    private static Iterable<?> asIterable(Object value) throws Exception {
        if (value instanceof Iterable<?>) {
            return (Iterable<?>) value;
        }

        int size = (int) number(invokeNoArgs(value, "size"));
        return () -> new java.util.Iterator<Object>() {
            private int index;

            @Override
            public boolean hasNext() {
                return index < size;
            }

            @Override
            public Object next() {
                try {
                    Method get = value.getClass().getMethod("get", int.class);
                    return get.invoke(value, index++);
                } catch (ReflectiveOperationException error) {
                    throw new IllegalStateException(error);
                }
            }
        };
    }

    private static boolean isZombie(Object object) {
        for (Class<?> type = object == null ? null : object.getClass(); type != null; type = type.getSuperclass()) {
            if ("zombie.characters.IsoZombie".equals(type.getName())) {
                return true;
            }
        }
        return false;
    }

    private static boolean isLivingSurvivorShell(Object object) throws Exception {
        Object modData = invokeNoArgs(object, "getModData");
        if (modData == null) {
            return false;
        }
        Method rawGet = modData.getClass().getMethod("rawget", Object.class);
        boolean livingSurvivor = Boolean.TRUE.equals(rawGet.invoke(modData, "isLivingSurvivor"));
        boolean hostileToPlayer = Boolean.TRUE.equals(rawGet.invoke(modData, "livingSurvivorHostile"));
        return livingSurvivor && !hostileToPlayer;
    }

    private static boolean isVisibleToPlayer(Object object, int playerIndex) throws Exception {
        Field visibleField = object.getClass().getField("isVisibleToPlayer");
        Object raw = visibleField.get(object);
        if (!(raw instanceof boolean[])) {
            return false;
        }
        boolean[] visibility = (boolean[]) raw;
        return playerIndex >= 0 && playerIndex < visibility.length && visibility[playerIndex];
    }

    private static int readVisibleZombieCount(Object stats) throws Exception {
        if (stats == null) {
            return 0;
        }
        try {
            return (int) number(invokeNoArgs(stats, "getNumVisibleZombies"));
        } catch (NoSuchMethodException missingGetter) {
            Field field = stats.getClass().getField("numVisibleZombies");
            return field.getInt(stats);
        }
    }

    private static void setVeryCloseZombieCount(Object player, int count) throws Exception {
        Object stats = invokeNoArgs(player, "getStats");
        if (stats == null) {
            return;
        }
        Field field = stats.getClass().getField("lastVeryCloseZombies");
        field.setInt(stats, Math.max(0, count));
    }

    private static void restoreGameSpeed(Object player, int speed) throws Exception {
        Class<?> uiManager = Class.forName("zombie.ui.UIManager", true, player.getClass().getClassLoader());
        Method getSpeedControls = uiManager.getMethod("getSpeedControls");
        Object controls = getSpeedControls.invoke(null);
        if (controls == null) {
            return;
        }

        controls.getClass().getMethod("SetCurrentGameSpeed", int.class).invoke(controls, speed);
        Class<?> gameTimeClass = Class.forName("zombie.GameTime", true, player.getClass().getClassLoader());
        Object gameTime = gameTimeClass.getMethod("getInstance").invoke(null);
        float multiplier = speed == 2 ? 5.0F : speed == 3 ? 20.0F : 40.0F;
        gameTimeClass.getMethod("setMultiplier", float.class).invoke(gameTime, multiplier);
    }

    private static int getCurrentSpeed(Object player) throws Exception {
        Class<?> uiManager = Class.forName("zombie.ui.UIManager", true, player.getClass().getClassLoader());
        Object controls = uiManager.getMethod("getSpeedControls").invoke(null);
        if (controls == null) {
            return 1;
        }
        return ((Number) controls.getClass().getMethod("getCurrentGameSpeed").invoke(controls)).intValue();
    }

    private static Object invokeNoArgs(Object target, String methodName) throws Exception {
        if (target == null) {
            return null;
        }
        String key = target.getClass().getName() + "#" + methodName;
        Method method;
        try {
            method = NO_ARG_METHODS.computeIfAbsent(key, ignored -> {
                try {
                    return target.getClass().getMethod(methodName);
                } catch (NoSuchMethodException error) {
                    throw new MethodLookupFailure(error);
                }
            });
        } catch (MethodLookupFailure error) {
            throw (NoSuchMethodException) error.getCause();
        }
        return method.invoke(target);
    }

    private static double number(Object value) {
        return value instanceof Number ? ((Number) value).doubleValue() : 0.0;
    }

    private static boolean sameFloor(double firstZ, double secondZ) {
        return Math.floor(firstZ) == Math.floor(secondZ);
    }

    private static void logFailure(String message, Throwable error) {
        if (FAILURE_LOGGED.compareAndSet(false, true)) {
            System.err.println("[LivingSurvivors] " + message);
            error.printStackTrace(System.err);
        }
    }

    private static final class ThreatCounts {
        private int realVeryCloseZombies;
        private boolean hasShellWithinVeryCloseRange;
        private boolean hasShellSpeedBlocker;
        private boolean hasRealSpeedBlocker;
    }

    private static final class MethodLookupFailure extends RuntimeException {
        private static final long serialVersionUID = 1L;

        private MethodLookupFailure(Throwable cause) {
            super(cause);
        }
    }
}
