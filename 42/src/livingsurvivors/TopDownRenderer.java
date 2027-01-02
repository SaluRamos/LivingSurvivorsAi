package livingsurvivors;

import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.nio.ByteBuffer;
import java.util.Arrays;
import java.util.Collections;
import java.util.Map;
import java.util.WeakHashMap;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.TimeUnit;
import org.joml.Matrix4f;
import org.lwjgl.opengl.GL11;
import org.lwjgl.opengl.GL12;
import org.lwjgl.opengl.GL30;
import zombie.core.textures.Texture;
import zombie.core.textures.TextureFBO;

public final class TopDownRenderer {
    private static final float LEVEL_SCALE = 2.4494896f;
    private static final byte MESH_FLAG_VISIBLE = 1;
    private static final byte MESH_FLAG_CASTS_SHADOW = 2;
    private static final int MODEL_FLAG_COLOUR = 1;
    private static final int MODEL_FLOATS_STRIDE = 68;
    private static final int MODEL_SPHERE_OFFSET = 24;

    private static final ConcurrentLinkedQueue<Texture> DESTROY_QUEUE = new ConcurrentLinkedQueue<>();
    private static final long CHUNK_WARMUP_NANOS = TimeUnit.MILLISECONDS.toNanos(300);
    private record ChunkPreparation(Api.Request request, double x, double y, long startedAt) {}
    private static final ThreadLocal<ChunkPreparation> CHUNK_PREPARATION = new ThreadLocal<>();
    private static final Map<Object, Api.Request> PREPARED_FRAMES = Collections.synchronizedMap(new WeakHashMap<>());
    private static Api.Request warmingRequest;
    private static long warmupStartedAt;

    private static boolean reflectInitialized = false;
    private static boolean reflectAvailable = false;
    private static String unavailableReason = "";
    private static boolean inCapture = false;

    private static Field fSceneDrawerFrame;
    private static Field fFrameScene;
    private static Field fFrameNumber;
    private static Field fFrameCamX;
    private static Field fFrameCamY;
    private static Field fFrameCamZ;

    private static Field fSceneProjection;
    private static Field fScenePanini;
    private static Field fSceneCameraCut;
    private static Field fSceneFogStart;
    private static Field fSceneFogEnd;
    private static Field fSceneMist;
    private static Field fSceneMeshes;
    private static Field fSceneMeshFlags;
    private static Field fSceneMeshCount;
    private static Field fSceneMeshPlan;
    private static Field fSceneShellCount;
    private static Field fSceneModels;

    private static Field fChunkLevel;

    private static Field fModelFlags;
    private static Field fModelValues;
    private static Field fModelCount;

    private static Field fWrCullFromPlayer;
    private static Field fWrFreeCamera;
    private static Field fWrHandFromPlayer;
    private static Field fWrViewTurned;
    private static Field fWrHidden;
    private static Field fWrCullView;
    private static Field fWrHandView;

    private static Method mWrStarted;
    private static Method mWrBegin;
    private static Method mWrDrawTranslucent;
    private static Method mWrDrawWeather;
    private static Method mWrFinish;
    private static Method mWrRestoreOutput;
    private static Method mCameraClearFrame;

    private static int scratchFbo = 0;
    private static int scratchColorTex = 0;
    private static int scratchW = 0;
    private static int scratchH = 0;

    private static final Matrix4f TOPDOWN_VIEW = new Matrix4f();
    private static final float[] EMPTY_EYE = new float[] { 0.0f, 0.0f, 0.0f };

    private TopDownRenderer() {
    }

    static boolean isAvailable() {
        ensureReflect();
        if (!reflectAvailable) {
            return false;
        }
        try {
            Object ok = mWrStarted.invoke(null);
            return Boolean.TRUE.equals(ok);
        } catch (Throwable t) {
            unavailableReason = t.toString();
            return false;
        }
    }

    static String getUnavailableReason() {
        ensureReflect();
        if (!reflectAvailable) {
            return unavailableReason != null ? unavailableReason : "Viewpoint reflection unavailable";
        }
        return isAvailable() ? "" : "Viewpoint WorldRenderer not started";
    }

    static void queueDestroy(Texture tex) {
        if (tex != null) {
            DESTROY_QUEUE.add(tex);
        }
    }

    public static void beginChunkPreparation(Object frame) {
        if (frame == null) return;
        PREPARED_FRAMES.remove(frame);
        Api.Request request = Api.peekRequest();
        if (request == null) {
            warmingRequest = null;
            return;
        }
        try {
            if (warmingRequest != request) {
                warmingRequest = request;
                warmupStartedAt = System.nanoTime();
            }
            CHUNK_PREPARATION.set(new ChunkPreparation(request,
                    request.worldX - fFrameCamX.getFloat(frame),
                    request.worldY - fFrameCamY.getFloat(frame), warmupStartedAt));
        } catch (ReflectiveOperationException error) {
            Main.error("Map chunk preparation failed", error);
        }
    }

    public static void endChunkPreparation(Object frame, boolean success) {
        ChunkPreparation preparation = CHUNK_PREPARATION.get();
        CHUNK_PREPARATION.remove();
        // The chunk cache queues missing meshes and installs them on later frames.
        if (success && preparation != null
                && System.nanoTime() - preparation.startedAt() >= CHUNK_WARMUP_NANOS) {
            PREPARED_FRAMES.put(frame, preparation.request());
        }
    }

    public static boolean includesMapChunk(float x, float y) {
        ChunkPreparation preparation = CHUNK_PREPARATION.get();
        if (preparation == null) return false;
        // Viewpoint measures the eight-tile chunks from their centres.
        double extent = preparation.request().radiusBlocks + 4.5;
        return Math.abs(x - preparation.x()) <= extent && Math.abs(y - preparation.y()) <= extent;
    }

    public static void onSceneDrawerFrameExit(Object sceneDrawer) {
        drainDestroyQueue();
        if (inCapture || sceneDrawer == null || !Api.hasPendingRequest()) {
            return;
        }
        Api.Request req = null;
        try {
            Object frame = fSceneDrawerFrame.get(sceneDrawer);
            Api.Request prepared = PREPARED_FRAMES.remove(frame);
            if (!Api.claimRequest(prepared)) return;
            req = prepared;
            inCapture = true;
            Texture captured = renderTopDown(sceneDrawer, req);
            if (captured != null) {
                Api.publishSuccess(req, captured);
            }
        } catch (Throwable t) {
            Main.error("Top-down capture failed", t);
            Api.publishFailure(t.getClass().getSimpleName() + ": " + String.valueOf(t.getMessage()));
        } finally {
            if (req != null) Api.finishRequest(req);
            inCapture = false;
        }
    }

    private static void drainDestroyQueue() {
        Texture tex;
        while ((tex = DESTROY_QUEUE.poll()) != null) {
            try {
                if (!tex.isDestroyed()) {
                    tex.destroy();
                }
            } catch (Throwable ignored) {
            }
        }
    }

    private static synchronized void ensureReflect() {
        if (reflectInitialized) {
            return;
        }
        reflectInitialized = true;
        try {
            ClassLoader cl = Thread.currentThread().getContextClassLoader();
            if (cl == null) {
                cl = TopDownRenderer.class.getClassLoader();
            }

            Class<?> cSceneDrawer = Class.forName("viewpoint.SceneDrawer", true, cl);
            Class<?> cFrame = Class.forName("viewpoint.core.Frame", true, cl);
            Class<?> cSceneData = Class.forName("viewpoint.render.SceneData", true, cl);
            Class<?> cChunkMesh = Class.forName("viewpoint.render.ChunkMeshData", true, cl);
            Class<?> cModelDraws = Class.forName("viewpoint.render.ModelDraws", true, cl);
            Class<?> cWorldRenderer = Class.forName("viewpoint.render.WorldRenderer", true, cl);
            Class<?> cCameraClear = Class.forName("viewpoint.render.CameraClear", true, cl);

            fSceneDrawerFrame = field(cSceneDrawer, "frame");
            fFrameScene = field(cFrame, "scene");
            fFrameNumber = field(cFrame, "number");
            fFrameCamX = field(cFrame, "camX");
            fFrameCamY = field(cFrame, "camY");
            fFrameCamZ = field(cFrame, "camZ");

            fSceneProjection = field(cSceneData, "projection");
            fScenePanini = field(cSceneData, "panini");
            fSceneCameraCut = field(cSceneData, "cameraCut");
            fSceneFogStart = field(cSceneData, "fogStart");
            fSceneFogEnd = field(cSceneData, "fogEnd");
            fSceneMist = field(cSceneData, "mist");
            fSceneMeshes = field(cSceneData, "meshes");
            fSceneMeshFlags = field(cSceneData, "meshFlags");
            fSceneMeshCount = field(cSceneData, "meshCount");
            fSceneMeshPlan = field(cSceneData, "meshPlan");
            fSceneShellCount = field(cSceneData, "shellCount");
            fSceneModels = field(cSceneData, "models");

            fChunkLevel = field(cChunkMesh, "level");

            fModelFlags = field(cModelDraws, "flags");
            fModelValues = field(cModelDraws, "values");
            fModelCount = field(cModelDraws, "count");

            fWrCullFromPlayer = field(cWorldRenderer, "cullFromPlayer");
            fWrFreeCamera = field(cWorldRenderer, "freeCamera");
            fWrHandFromPlayer = field(cWorldRenderer, "handFromPlayer");
            fWrViewTurned = field(cWorldRenderer, "viewTurned");
            fWrHidden = field(cWorldRenderer, "hidden");
            fWrCullView = field(cWorldRenderer, "cullView");
            fWrHandView = field(cWorldRenderer, "handView");

            mWrStarted = method(cWorldRenderer, "started");
            mWrBegin = method(cWorldRenderer, "begin", cSceneData, long.class, float.class, Matrix4f.class, float.class, float.class, float.class);
            mWrDrawTranslucent = method(cWorldRenderer, "drawTranslucent", cSceneData);
            mWrDrawWeather = method(cWorldRenderer, "drawWeather", cSceneData, float.class, float.class, float.class);
            mWrFinish = method(cWorldRenderer, "finish", cSceneData);
            mWrRestoreOutput = method(cWorldRenderer, "restoreOutput");
            mCameraClearFrame = method(cCameraClear, "frame", boolean.class, boolean.class, boolean.class, float[].class, float.class, float.class, float.class);

            reflectAvailable = true;
            unavailableReason = "";
            Main.log("Reflection bindings initialized successfully.");
        } catch (Throwable t) {
            reflectAvailable = false;
            unavailableReason = "Viewpoint init error: " + t.getClass().getSimpleName() + ": " + t.getMessage();
            Main.error(unavailableReason, t);
        }
    }

    private static Field field(Class<?> cls, String name) throws NoSuchFieldException {
        Field f = cls.getDeclaredField(name);
        f.setAccessible(true);
        return f;
    }

    private static Method method(Class<?> cls, String name, Class<?>... params) throws NoSuchMethodException {
        Method m = cls.getDeclaredMethod(name, params);
        m.setAccessible(true);
        return m;
    }

    private static boolean ensureScratchFbo(int width, int height) {
        if (width <= 0 || height <= 0) {
            return false;
        }
        if (scratchFbo != 0 && scratchW == width && scratchH == height) {
            return true;
        }
        if (scratchFbo != 0) {
            GL30.glDeleteFramebuffers(scratchFbo);
            scratchFbo = 0;
        }
        if (scratchColorTex != 0) {
            GL11.glDeleteTextures(scratchColorTex);
            scratchColorTex = 0;
        }

        scratchColorTex = GL11.glGenTextures();
        GL11.glBindTexture(GL11.GL_TEXTURE_2D, scratchColorTex);
        GL11.glTexImage2D(GL11.GL_TEXTURE_2D, 0, GL11.GL_RGBA8, width, height, 0, GL11.GL_RGBA, GL11.GL_UNSIGNED_BYTE, (ByteBuffer) null);
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_MIN_FILTER, GL11.GL_LINEAR);
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_MAG_FILTER, GL11.GL_LINEAR);
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_WRAP_S, GL12.GL_CLAMP_TO_EDGE);
        GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_WRAP_T, GL12.GL_CLAMP_TO_EDGE);
        GL11.glBindTexture(GL11.GL_TEXTURE_2D, 0);

        scratchFbo = GL30.glGenFramebuffers();
        GL30.glBindFramebuffer(GL30.GL_FRAMEBUFFER, scratchFbo);
        GL30.glFramebufferTexture2D(GL30.GL_FRAMEBUFFER, GL30.GL_COLOR_ATTACHMENT0, GL11.GL_TEXTURE_2D, scratchColorTex, 0);
        GL11.glDrawBuffer(GL30.GL_COLOR_ATTACHMENT0);
        int status = GL30.glCheckFramebufferStatus(GL30.GL_FRAMEBUFFER);
        GL30.glBindFramebuffer(GL30.GL_FRAMEBUFFER, 0);

        if (status != GL30.GL_FRAMEBUFFER_COMPLETE) {
            Main.log("Scratch FBO incomplete: " + status);
            GL30.glDeleteFramebuffers(scratchFbo);
            scratchFbo = 0;
            GL11.glDeleteTextures(scratchColorTex);
            scratchColorTex = 0;
            scratchW = 0;
            scratchH = 0;
            return false;
        }
        scratchW = width;
        scratchH = height;
        return true;
    }

    private static Texture renderTopDown(Object sceneDrawer, Api.Request req) throws Exception {
        if (!Boolean.TRUE.equals(mWrStarted.invoke(null))) {
            Api.publishFailure("Viewpoint renderer not started");
            return null;
        }

        Object frame = fSceneDrawerFrame.get(sceneDrawer);
        if (frame == null) {
            Api.publishFailure("SceneDrawer frame is null");
            return null;
        }
        Object scene = fFrameScene.get(frame);
        if (scene == null) {
            Api.publishFailure("SceneData is null");
            return null;
        }

        int prevDrawFbo = GL11.glGetInteger(GL30.GL_DRAW_FRAMEBUFFER_BINDING);
        int prevReadFbo = GL11.glGetInteger(GL30.GL_READ_FRAMEBUFFER_BINDING);
        int prevFboLastId = TextureFBO.lastID;
        int[] prevViewport = new int[4];
        GL11.glGetIntegerv(GL11.GL_VIEWPORT, prevViewport);
        boolean prevScissor = GL11.glIsEnabled(GL11.GL_SCISSOR_TEST);
        int[] prevScissorBox = new int[4];
        GL11.glGetIntegerv(GL11.GL_SCISSOR_BOX, prevScissorBox);

        int gameW = prevViewport[2];
        int gameH = prevViewport[3];
        if (gameW <= 0 || gameH <= 0) {
            Api.publishFailure("Invalid viewport dimensions: " + gameW + "x" + gameH);
            return null;
        }
        if (!ensureScratchFbo(gameW, gameH)) {
            Api.publishFailure("Failed to allocate scratch FBO");
            return null;
        }

        Matrix4f sceneProj = (Matrix4f) fSceneProjection.get(scene);
        Matrix4f savedProj = new Matrix4f().set(sceneProj);
        float savedPanini = fScenePanini.getFloat(scene);
        boolean savedCameraCut = fSceneCameraCut.getBoolean(scene);
        float savedFogStart = fSceneFogStart.getFloat(scene);
        float savedFogEnd = fSceneFogEnd.getFloat(scene);
        float savedMist = fSceneMist.getFloat(scene);
        int savedShellCount = fSceneShellCount.getInt(scene);

        boolean savedCullFromPlayer = fWrCullFromPlayer.getBoolean(null);
        boolean savedFreeCamera = fWrFreeCamera.getBoolean(null);
        boolean savedHandFromPlayer = fWrHandFromPlayer.getBoolean(null);
        boolean savedViewTurned = fWrViewTurned.getBoolean(null);
        boolean savedHidden = fWrHidden.getBoolean(null);
        Matrix4f wrCullView = (Matrix4f) fWrCullView.get(null);
        Matrix4f wrHandView = (Matrix4f) fWrHandView.get(null);
        Matrix4f savedCullView = new Matrix4f().set(wrCullView);
        Matrix4f savedHandView = new Matrix4f().set(wrHandView);

        byte[] meshFlags = (byte[]) fSceneMeshFlags.get(scene);
        Object[] meshes = (Object[]) fSceneMeshes.get(scene);
        int meshCount = Math.min(fSceneMeshCount.getInt(scene), Math.min(meshFlags != null ? meshFlags.length : 0, meshes != null ? meshes.length : 0));
        byte[] savedMeshFlags = null;
        int[] meshPlan = (int[]) fSceneMeshPlan.get(scene);
        int[] savedMeshPlan = null;

        Object modelDraws = fSceneModels.get(scene);
        int[] modelFlags = modelDraws != null ? (int[]) fModelFlags.get(modelDraws) : null;
        float[] modelValues = modelDraws != null ? (float[]) fModelValues.get(modelDraws) : null;
        int modelCount = modelDraws != null ? fModelCount.getInt(modelDraws) : 0;
        int[] savedModelFlags = null;

        boolean renderedOk = false;
        Texture outTex = null;
        TextureFBO destFbo = null;

        try {
            float camX = fFrameCamX.getFloat(frame);
            float camY = fFrameCamY.getFloat(frame);
            float camZ = fFrameCamZ.getFloat(frame);
            long frameNum = fFrameNumber.getLong(frame);

            float targetX = camX - (float) req.worldX;
            float targetY = (req.floorZ - camZ) * LEVEL_SCALE;
            float targetZ = camY - (float) req.worldY;

            // Tall telephoto vertical camera (>= 160m above target floor):
            // - Preserves linearDepth / viewPos / ASSAO / lighting shaders cleanly (m33 = 0)
            // - Maintains perpendicular < 5 deg edge angle so top-down blocks match 90-degree map grid
            float halfSpan = (float) (req.radiusBlocks + 0.5);
            float cameraHeight = Math.max(160.0f, halfSpan * 8.0f);
            float eyeX = targetX;
            float eyeY = targetY + cameraHeight;
            float eyeZ = targetZ;

            float aspect = (float) gameW / (float) gameH;
            float halfHeightInWorld = gameW >= gameH ? halfSpan : (halfSpan / aspect);
            float fovY = (float) (2.0 * Math.atan(halfHeightInWorld / cameraHeight));
            float zNear = Math.max(10.0f, cameraHeight - 40.0f);
            float zFar = Math.min(395.0f, cameraHeight + 60.0f);

            // Up = (0, 0, +1) = PZ North (-wy), Right = f x up = (-1, 0, 0) = PZ East (+wx)
            TOPDOWN_VIEW.setLookAt(eyeX, eyeY, eyeZ, targetX, targetY, targetZ, 0.0f, 0.0f, 1.0f);
            sceneProj.setPerspective(fovY, aspect, zNear, zFar);

            fScenePanini.setFloat(scene, 0.0f);
            fSceneCameraCut.setBoolean(scene, true);
            fSceneFogStart.setFloat(scene, cameraHeight + 250.0f);
            fSceneFogEnd.setFloat(scene, cameraHeight + 450.0f);
            fSceneMist.setFloat(scene, 0.0f);
            fSceneShellCount.setInt(scene, 0);

            // Player-relative room/portal plans omit geometry that this camera can see.
            int planCount = Math.min(meshCount, meshPlan.length);
            savedMeshPlan = Arrays.copyOf(meshPlan, planCount);
            Arrays.fill(meshPlan, 0, planCount, -1);

            if (meshCount > 0) {
                savedMeshFlags = new byte[meshCount];
                for (int i = 0; i < meshCount; i++) {
                    byte fl = meshFlags[i];
                    savedMeshFlags[i] = fl;
                    Object mesh = meshes[i];
                    if (mesh != null) {
                        int level = fChunkLevel.getInt(mesh);
                        if (level > req.floorZ) {
                            meshFlags[i] = (byte) (fl & ~(MESH_FLAG_VISIBLE | MESH_FLAG_CASTS_SHADOW));
                        }
                    }
                }
            }

            if (modelCount > 0 && modelFlags != null && modelValues != null) {
                int safeCount = Math.min(modelCount, modelFlags.length);
                int maxValCount = modelValues.length / MODEL_FLOATS_STRIDE;
                safeCount = Math.min(safeCount, maxValCount);
                savedModelFlags = new int[safeCount];
                float roofCutoffY = ((req.floorZ + 0.88f) - camZ) * LEVEL_SCALE;
                for (int i = 0; i < safeCount; i++) {
                    int fl = modelFlags[i];
                    savedModelFlags[i] = fl;
                    int base = i * MODEL_FLOATS_STRIDE + MODEL_SPHERE_OFFSET;
                    float cy = modelValues[base + 1];
                    float r = modelValues[base + 3];
                    if ((cy - r) > roofCutoffY) {
                        modelFlags[i] = fl & ~MODEL_FLAG_COLOUR;
                    }
                }
            }

            fWrCullFromPlayer.setBoolean(null, false);
            fWrFreeCamera.setBoolean(null, true);
            fWrHandFromPlayer.setBoolean(null, false);
            fWrViewTurned.setBoolean(null, false);
            fWrHidden.setBoolean(null, false);
            wrCullView.set(TOPDOWN_VIEW);
            wrHandView.set(TOPDOWN_VIEW);
            mCameraClearFrame.invoke(null, false, false, false, EMPTY_EYE, 0.0f, 0.0f, 0.0f);

            GL11.glDisable(GL11.GL_SCISSOR_TEST);
            GL30.glBindFramebuffer(GL30.GL_FRAMEBUFFER, scratchFbo);
            GL11.glViewport(0, 0, gameW, gameH);
            GL11.glClearColor(0.08f, 0.09f, 0.10f, 1.0f);
            GL11.glClear(GL11.GL_COLOR_BUFFER_BIT | GL11.GL_DEPTH_BUFFER_BIT);

            boolean started = Boolean.TRUE.equals(mWrBegin.invoke(null, scene, frameNum, 0.0f, TOPDOWN_VIEW, eyeX, eyeY, eyeZ));
            if (!started) {
                try {
                    mWrRestoreOutput.invoke(null);
                } catch (Throwable ignored) {
                }
                Api.publishFailure("WorldRenderer.begin returned false");
                return null;
            }

            try {
                mWrDrawTranslucent.invoke(null, scene);
                mWrDrawWeather.invoke(null, scene, eyeX, eyeY, eyeZ);
            } finally {
                mWrFinish.invoke(null, scene);
                renderedOk = true;
            }

            if (renderedOk) {
                int res = req.resPx;
                outTex = new Texture(res, res, 16);
                destFbo = new TextureFBO(outTex, false);
                outTex.flip = false;

                int texId = outTex.getID();
                if (texId > 0) {
                    GL11.glBindTexture(GL11.GL_TEXTURE_2D, texId);
                    GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_MIN_FILTER, GL11.GL_LINEAR);
                    GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_MAG_FILTER, GL11.GL_LINEAR);
                    GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_WRAP_S, GL12.GL_CLAMP_TO_EDGE);
                    GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_WRAP_T, GL12.GL_CLAMP_TO_EDGE);
                    GL11.glBindTexture(GL11.GL_TEXTURE_2D, 0);
                }

                int minSide = Math.min(gameW, gameH);
                int srcX0 = (gameW - minSide) / 2;
                int srcY0 = (gameH - minSide) / 2;
                int srcX1 = srcX0 + minSide;
                int srcY1 = srcY0 + minSide;

                GL11.glDisable(GL11.GL_SCISSOR_TEST);
                GL30.glBindFramebuffer(GL30.GL_READ_FRAMEBUFFER, scratchFbo);
                GL30.glBindFramebuffer(GL30.GL_DRAW_FRAMEBUFFER, destFbo.getBufferId());
                // OpenGL FBO top row (srcY1) maps to UI top row (dstY1 = 0)
                GL30.glBlitFramebuffer(srcX0, srcY0, srcX1, srcY1, 0, res, res, 0, GL11.GL_COLOR_BUFFER_BIT, GL11.GL_LINEAR);
                GL30.glBindFramebuffer(GL30.GL_FRAMEBUFFER, 0);

                destFbo.destroyLeaveTexture();
                destFbo = null;
            }
            return outTex;
        } catch (Throwable t) {
            if (destFbo != null) {
                try {
                    destFbo.destroy();
                } catch (Throwable ignored) {
                }
            } else if (outTex != null) {
                try {
                    outTex.destroy();
                } catch (Throwable ignored) {
                }
            }
            throw t;
        } finally {
            if (savedMeshPlan != null) {
                System.arraycopy(savedMeshPlan, 0, meshPlan, 0, savedMeshPlan.length);
            }
            if (savedMeshFlags != null && meshFlags != null) {
                System.arraycopy(savedMeshFlags, 0, meshFlags, 0, savedMeshFlags.length);
            }
            if (savedModelFlags != null && modelFlags != null) {
                System.arraycopy(savedModelFlags, 0, modelFlags, 0, savedModelFlags.length);
            }

            sceneProj.set(savedProj);
            fScenePanini.setFloat(scene, savedPanini);
            fSceneCameraCut.setBoolean(scene, savedCameraCut);
            fSceneFogStart.setFloat(scene, savedFogStart);
            fSceneFogEnd.setFloat(scene, savedFogEnd);
            fSceneMist.setFloat(scene, savedMist);
            fSceneShellCount.setInt(scene, savedShellCount);

            fWrCullFromPlayer.setBoolean(null, savedCullFromPlayer);
            fWrFreeCamera.setBoolean(null, savedFreeCamera);
            fWrHandFromPlayer.setBoolean(null, savedHandFromPlayer);
            fWrViewTurned.setBoolean(null, savedViewTurned);
            fWrHidden.setBoolean(null, savedHidden);
            wrCullView.set(savedCullView);
            wrHandView.set(savedHandView);

            GL30.glBindFramebuffer(GL30.GL_DRAW_FRAMEBUFFER, prevDrawFbo);
            GL30.glBindFramebuffer(GL30.GL_READ_FRAMEBUFFER, prevReadFbo);
            TextureFBO.lastID = prevFboLastId;
            GL11.glViewport(prevViewport[0], prevViewport[1], prevViewport[2], prevViewport[3]);
            if (prevScissor) {
                GL11.glEnable(GL11.GL_SCISSOR_TEST);
                GL11.glScissor(prevScissorBox[0], prevScissorBox[1], prevScissorBox[2], prevScissorBox[3]);
            } else {
                GL11.glDisable(GL11.GL_SCISSOR_TEST);
            }
        }
    }
}
