package livingsurvivors;

import me.zed_0xff.zombie_buddy.Patch;

@Patch(className = "viewpoint.SceneDrawer", methodName = "drawFrame")
public final class Patches {
    private Patches() {
    }

    @Patch.OnExit
    public static void exit(@Patch.This Object sceneDrawer) {
        TopDownRenderer.onSceneDrawerFrameExit(sceneDrawer);
    }
}
