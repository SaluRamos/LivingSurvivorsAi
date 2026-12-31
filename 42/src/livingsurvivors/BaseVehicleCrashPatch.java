package livingsurvivors;

import me.zed_0xff.zombie_buddy.Patch;
import zombie.characters.IsoGameCharacter;

@Patch(className = "zombie.vehicles.BaseVehicle", methodName = "addRandomDamageFromCrash")
public final class BaseVehicleCrashPatch {
    private BaseVehicleCrashPatch() {
    }

    @Patch.OnEnter(skipOn = true)
    public static boolean onEnter(@Patch.Argument(0) IsoGameCharacter chr) {
        return chr == null || chr.getBodyDamage() == null;
    }
}
