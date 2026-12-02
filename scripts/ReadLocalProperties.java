import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Properties;

public final class ReadLocalProperties {
    public static void main(String[] args) throws IOException {
        if (args.length != 1) {
            throw new IllegalArgumentException("Pass a local.properties file.");
        }
        Properties properties = new Properties();
        try (InputStream input = Files.newInputStream(Path.of(args[0]))) {
            properties.load(input);
        }
        boolean hasSdkDir = properties.containsKey("sdk.dir");
        System.out.print(hasSdkDir ? "1\t" : "0\t");
        if (hasSdkDir) {
            System.out.print(properties.getProperty("sdk.dir"));
        }
    }
}
