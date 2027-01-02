package livingsurvivors;

import java.awt.image.BufferedImage;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Base64;
import java.util.concurrent.TimeUnit;
import javax.imageio.ImageIO;
import org.lwjgl.opengl.GL11;
import zombie.core.opengl.RenderThread;
import zombie.core.textures.Texture;

/** Copies only the explicitly requested map texture, without reading the game screen. */
final class MapTextureClipboard {
    private MapTextureClipboard() {
    }

    static String copy(Texture texture) {
        if (texture == null) return "Textura do mapa indisponível.";
        if (!System.getProperty("os.name", "").toLowerCase(java.util.Locale.ROOT).contains("windows")) {
            return "Clipboard de imagem disponível apenas no Windows.";
        }
        try {
            BufferedImage[] result = new BufferedImage[1];
            RenderThread.invokeOnRenderContext(() -> result[0] = readTexture(texture));
            if (result[0] == null) return "Não foi possível ler a textura do mapa.";
            copyOnWindows(result[0]);
            return "";
        } catch (InterruptedException error) {
            Thread.currentThread().interrupt();
            return "Cópia interrompida.";
        } catch (Exception | LinkageError error) {
            Main.error("Falha ao copiar a textura do mapa", error);
            return "Falha ao copiar a textura. Consulte o console do jogo.";
        }
    }

    private static void copyOnWindows(BufferedImage image) throws IOException, InterruptedException {
        // PZ starts with java.awt.headless=true. Windows Forms runs in a separate STA process.
        Path png = Files.createTempFile("living-map-", ".png");
        try {
            if (!ImageIO.write(image, "png", png.toFile())) throw new IOException("PNG encoder unavailable");
            String script = "$ErrorActionPreference='Stop'; try { "
                    + "Add-Type -AssemblyName System.Windows.Forms; Add-Type -AssemblyName System.Drawing; "
                    + "$img=[System.Drawing.Image]::FromFile($env:LIVING_MAP_TEXTURE_PNG); "
                    + "try { [System.Windows.Forms.Clipboard]::SetDataObject($img, $true, 10, 100) } "
                    + "finally { $img.Dispose() } } catch { exit 1 }; exit 0";
            String encoded = Base64.getEncoder().encodeToString(script.getBytes(StandardCharsets.UTF_16LE));
            ProcessBuilder builder = new ProcessBuilder("powershell.exe", "-NoProfile", "-NonInteractive",
                    "-WindowStyle", "Hidden", "-STA", "-EncodedCommand", encoded);
            builder.environment().put("LIVING_MAP_TEXTURE_PNG", png.toAbsolutePath().toString());
            builder.redirectOutput(ProcessBuilder.Redirect.DISCARD);
            builder.redirectError(ProcessBuilder.Redirect.DISCARD);
            Process process = builder.start();
            try {
                if (!process.waitFor(10, TimeUnit.SECONDS)) throw new IOException("Clipboard helper timed out");
                if (process.exitValue() != 0) throw new IOException("Clipboard helper failed: " + process.exitValue());
            } finally {
                if (process.isAlive()) process.destroyForcibly();
            }
        } finally {
            Files.deleteIfExists(png);
        }
    }

    private static BufferedImage readTexture(Texture texture) {
        int width = texture.getWidth();
        int height = texture.getHeight();
        int hardwareWidth = texture.getWidthHW();
        int hardwareHeight = texture.getHeightHW();
        int id = texture.getID();
        if (id <= 0 || width <= 0 || height <= 0 || hardwareWidth < width || hardwareHeight < height
                || hardwareWidth > 4096 || hardwareHeight > 4096) return null;

        ByteBuffer pixels = ByteBuffer.allocateDirect(hardwareWidth * hardwareHeight * 4);
        int previousBinding = GL11.glGetInteger(GL11.GL_TEXTURE_BINDING_2D);
        int previousAlignment = GL11.glGetInteger(GL11.GL_PACK_ALIGNMENT);
        int previousRowLength = GL11.glGetInteger(GL11.GL_PACK_ROW_LENGTH);
        int previousSkipRows = GL11.glGetInteger(GL11.GL_PACK_SKIP_ROWS);
        int previousSkipPixels = GL11.glGetInteger(GL11.GL_PACK_SKIP_PIXELS);
        try {
            GL11.glPixelStorei(GL11.GL_PACK_ALIGNMENT, 1);
            GL11.glPixelStorei(GL11.GL_PACK_ROW_LENGTH, 0);
            GL11.glPixelStorei(GL11.GL_PACK_SKIP_ROWS, 0);
            GL11.glPixelStorei(GL11.GL_PACK_SKIP_PIXELS, 0);
            GL11.glBindTexture(GL11.GL_TEXTURE_2D, id);
            GL11.glGetTexImage(GL11.GL_TEXTURE_2D, 0, GL11.GL_RGBA, GL11.GL_UNSIGNED_BYTE, pixels);
        } finally {
            GL11.glBindTexture(GL11.GL_TEXTURE_2D, previousBinding);
            GL11.glPixelStorei(GL11.GL_PACK_ALIGNMENT, previousAlignment);
            GL11.glPixelStorei(GL11.GL_PACK_ROW_LENGTH, previousRowLength);
            GL11.glPixelStorei(GL11.GL_PACK_SKIP_ROWS, previousSkipRows);
            GL11.glPixelStorei(GL11.GL_PACK_SKIP_PIXELS, previousSkipPixels);
        }
        // TopDownRenderer blits the top of the map into the first texture row.
        return fromMapPixels(pixels, width, height, hardwareWidth);
    }

    static BufferedImage fromMapPixels(ByteBuffer pixels, int width, int height, int stride) {
        BufferedImage image = new BufferedImage(width, height, BufferedImage.TYPE_INT_ARGB);
        for (int y = 0; y < height; y++) {
            for (int x = 0; x < width; x++) {
                int offset = (y * stride + x) * 4;
                int r = pixels.get(offset) & 255;
                int g = pixels.get(offset + 1) & 255;
                int b = pixels.get(offset + 2) & 255;
                int a = pixels.get(offset + 3) & 255;
                image.setRGB(x, y, (a << 24) | (r << 16) | (g << 8) | b);
            }
        }
        return image;
    }
}
