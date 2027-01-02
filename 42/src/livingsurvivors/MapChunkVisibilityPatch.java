package livingsurvivors;

import me.zed_0xff.zombie_buddy.Patch;

@Patch(className = "viewpoint.world.ChunkWalk", methodName = "inView")
public final class MapChunkVisibilityPatch {
    @Patch.OnExit
    public static void exit(@Patch.Argument(0) float x, @Patch.Argument(1) float y,
                            @Patch.Return(readOnly = false) boolean visible) {
        if (!visible && TopDownRenderer.includesMapChunk(x, y)) {
            visible = true;
        }
    }
}
