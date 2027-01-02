package livingsurvivors;

import me.zed_0xff.zombie_buddy.Patch;

@Patch(className = "viewpoint.world.ChunkCache", methodName = "update")
public final class MapChunkPreparationPatch {
    @Patch.OnEnter
    public static void enter(@Patch.Argument(0) Object frame) {
        TopDownRenderer.beginChunkPreparation(frame);
    }

    @Patch.OnExit(onThrowable = Throwable.class)
    public static void exit(@Patch.Argument(0) Object frame, @Patch.Thrown Throwable error) {
        TopDownRenderer.endChunkPreparation(frame, error == null);
    }
}
