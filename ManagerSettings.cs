using System;
using System.IO;
using System.Web.Script.Serialization;

namespace S2HIisExpressManager
{
    // SE 12-08-26 - Keep the desktop labels and remote folder links aligned with the PowerShell transport.
    public sealed class ManagerProfile
    {
        public string TargetHost { get; set; }
        public string ServerDirectory { get; set; }
        public string AccessDirectory { get; set; }
    }

    public static class ManagerSettings
    {
        public static string TargetHost { get; private set; } = Environment.MachineName;
        public static string ServerDirectory { get; private set; } = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
        public static string AccessDirectory { get; private set; } = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
        public static bool IsLocal { get; private set; } = true;

        public static void Initialize(string directory)
        {
            var profile = new ManagerProfile();
            string file = Path.Combine(directory, "manager.json");
            if (File.Exists(file)) {
                if (new FileInfo(file).Length > 65536) throw new InvalidDataException("Manager settings are too large.");
                profile = new JavaScriptSerializer().Deserialize<ManagerProfile>(File.ReadAllText(file)) ?? profile;
            }
            TargetHost = string.IsNullOrWhiteSpace(profile.TargetHost) ? Environment.MachineName : profile.TargetHost.Trim();
            if (!System.Text.RegularExpressions.Regex.IsMatch(TargetHost, @"\A[a-zA-Z0-9][a-zA-Z0-9._-]{0,252}\z")) throw new InvalidDataException("Invalid target hostname.");
            IsLocal = string.Equals(TargetHost, Environment.MachineName, StringComparison.OrdinalIgnoreCase) ||
                string.Equals(TargetHost, "localhost", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(TargetHost, Environment.MachineName + "." + Environment.GetEnvironmentVariable("USERDNSDOMAIN"), StringComparison.OrdinalIgnoreCase);
            ServerDirectory = string.IsNullOrWhiteSpace(profile.ServerDirectory) ? Path.GetFullPath(directory).TrimEnd('\\') : profile.ServerDirectory.Trim().TrimEnd('\\');
            if (!System.Text.RegularExpressions.Regex.IsMatch(ServerDirectory, @"\A[a-zA-Z]:\\") || ServerDirectory.Substring(2).Contains(":")) throw new InvalidDataException("Invalid server directory.");
            AccessDirectory = IsLocal ? ServerDirectory : string.IsNullOrWhiteSpace(profile.AccessDirectory) ?
                "\\\\" + TargetHost + "\\" + ServerDirectory[0] + "$" + ServerDirectory.Substring(2) : profile.AccessDirectory.Trim().TrimEnd('\\');
        }
    }
}
