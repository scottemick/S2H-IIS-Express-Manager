using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Linq;
using System.Web.Script.Serialization;

namespace S2HIisExpressManager
{
    // SE 12-08-26 - Branding belongs to an installation. It never changes host permissions, the site catalog or author/license attribution.
    public sealed class BrandProfile
    {
        public string DisplayName { get; set; } = "S2H IIS Express Manager";
        public string BrandName { get; set; } = "S2H";
        public string AuthorLine { get; set; } = "by Scott Emick";
        public string AccentColor { get; set; } = "#006C74";
        public string SplashAccentColor { get; set; } = "#FFAE3C";
        public string IconFile { get; set; } = "";
        public string SplashFile { get; set; } = "";
        public string FallbackImage { get; set; } = "";
        public bool UseBuiltInArtwork { get; set; } = true;
        public bool UseBuiltInIcon { get; set; } = true;
    }

    public static partial class Branding
    {
        private static readonly string[] Images = { ".png", ".jpg", ".jpeg", ".bmp" };
        private static readonly string[] Videos = { ".mp4", ".m4v", ".wmv" };
        public static BrandProfile Current { get; private set; } = new BrandProfile();
        public static string MediaDirectory { get; private set; }
        public static string IconPath { get; private set; }
        public static string MediaPath { get; private set; }
        public static string FallbackPath { get; private set; }
        public static string Warning { get; private set; }
        public static bool HasVideo { get { return !string.IsNullOrEmpty(MediaPath) && Videos.Contains(Path.GetExtension(MediaPath).ToLowerInvariant()); } }
        public static Color Accent { get { return ParseColor(Current.AccentColor, Color.FromArgb(0, 108, 116)); } }
        public static Color SplashAccent { get { return ParseColor(Current.SplashAccentColor, Color.FromArgb(255, 174, 60)); } }
        public static string Subtitle { get { string prefix = Current.BrandName + " "; return Current.DisplayName.StartsWith(prefix, StringComparison.OrdinalIgnoreCase) ? Current.DisplayName.Substring(prefix.Length) : Current.DisplayName; } }

        public static void Initialize(string baseDirectory)
        {
            Warning = ""; Current = new BrandProfile();
            MediaDirectory = Path.Combine(Path.GetFullPath(baseDirectory), "Branding");
            string config = Path.Combine(baseDirectory, "branding.json");
            try {
                if (File.Exists(config)) {
                    if (new FileInfo(config).Length > 65536) throw new InvalidDataException("The branding settings file is too large.");
                    Current = new JavaScriptSerializer().Deserialize<BrandProfile>(File.ReadAllText(config)) ?? new BrandProfile();
                }
            } catch (Exception) { Warning = "Branding settings could not be read. The built-in S2H profile is being used."; }
            Current.DisplayName = Clean(Current.DisplayName, "S2H IIS Express Manager", 80);
            Current.BrandName = Clean(Current.BrandName, "S2H", 32);
            Current.AuthorLine = Clean(Current.AuthorLine, "", 100);
            IconPath = Resolve(Current.IconFile, new[] { ".ico" }, 10 * 1024 * 1024);
            if (string.IsNullOrEmpty(IconPath)) IconPath = Resolve("app.ico", new[] { ".ico" }, 10 * 1024 * 1024);
            MediaPath = Resolve(Current.SplashFile, Images.Concat(Videos).ToArray(), 128 * 1024 * 1024);
            if (string.IsNullOrEmpty(MediaPath)) MediaPath = FindMedia(Videos) ?? FindMedia(Images);
            FallbackPath = Resolve(Current.FallbackImage, Images, 20 * 1024 * 1024) ?? FindMedia(Images);
        }

        private static string FindMedia(string[] extensions)
        {
            try {
            foreach (string extension in extensions) {
                string preferred = Resolve("splash" + extension, extensions, 128 * 1024 * 1024);
                if (preferred != null) return preferred;
            }
            if (!Directory.Exists(MediaDirectory) || (new DirectoryInfo(MediaDirectory).Attributes & FileAttributes.ReparsePoint) != 0) return null;
            foreach (string file in Directory.GetFiles(MediaDirectory).OrderBy(p => p, StringComparer.OrdinalIgnoreCase)) {
                string resolved = Resolve(Path.GetFileName(file), extensions, 128 * 1024 * 1024);
                if (resolved != null) return resolved;
            }
            return null;
            } catch { NoteWarning("The branding media folder is unavailable. Default artwork is being used."); return null; }
        }

        public static string Resolve(string filename, string[] extensions, long sizeLimit)
        {
            if (string.IsNullOrWhiteSpace(filename)) return null;
            try {
                // SE 12-08-26 - Accept a local filename only. Profiles cannot load URLs, shares, scripts or paths outside their Branding folder.
                if (Path.IsPathRooted(filename) || filename != Path.GetFileName(filename) || filename.IndexOfAny(new[] { '/', '\\', ':' }) >= 0) return null;
                if (Directory.Exists(MediaDirectory) && (new DirectoryInfo(MediaDirectory).Attributes & FileAttributes.ReparsePoint) != 0) return null;
                if (!extensions.Contains(Path.GetExtension(filename).ToLowerInvariant())) return null;
                if (Images.Contains(Path.GetExtension(filename).ToLowerInvariant())) sizeLimit = Math.Min(sizeLimit, 20 * 1024 * 1024);
                string path = Path.Combine(MediaDirectory, filename);
                var file = new FileInfo(path);
                if (!file.Exists || file.Length == 0 || file.Length > sizeLimit || (file.Attributes & FileAttributes.ReparsePoint) != 0) return null;
                return path;
            } catch (Exception) { return null; }
        }

        public static string Tooltip(string suffix)
        {
            string value = Current.DisplayName + suffix;
            return value.Length <= 63 ? value : value.Substring(0, 60) + "…";
        }

        public static void NoteWarning(string message) { Warning = message; }
        private static string Clean(string value, string fallback, int maximum)
        {
            value = string.IsNullOrWhiteSpace(value) ? fallback : new string(value.Where(c => !char.IsControl(c)).ToArray()).Trim();
            return value.Length > maximum ? value.Substring(0, maximum) : value;
        }
        private static Color ParseColor(string value, Color fallback) { try { var color = ColorTranslator.FromHtml(value); return color.IsEmpty || color.A == 0 ? fallback : color; } catch { return fallback; } }
        public static Bitmap OpenImage(string path)
        {
            if (string.IsNullOrEmpty(path)) return null;
            try {
                using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                using (var image = Image.FromStream(stream)) {
                    if ((long)image.Width * image.Height > 50000000) return null;
                    return new Bitmap(image);
                }
            } catch { NoteWarning("Custom splash image could not be opened. A fallback image is being used."); return null; }
        }
        public static Bitmap NeutralBackground()
        {
            var image = new Bitmap(960, 540);
            using (var g = Graphics.FromImage(image))
            using (var background = new LinearGradientBrush(new Rectangle(0, 0, 960, 540), Color.FromArgb(13, 24, 42), Color.FromArgb(25, 60, 82), 25F))
            using (var pen = new Pen(Color.FromArgb(90, SplashAccent), 2F)) {
                g.FillRectangle(background, 0, 0, 960, 540);
                for (int i = 0; i < 3; i++) g.DrawEllipse(pen, -170 + i * 70, 90 + i * 35, 510, 510);
            }
            return image;
        }
    }
}
