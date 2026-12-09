using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;

// SE 12-08-26 - Personal S2H branding is separate from the connected server's identity.
[assembly: System.Reflection.AssemblyTitle("S2H IIS Express Manager")]
[assembly: System.Reflection.AssemblyProduct("S2H IIS Express Manager")]
[assembly: System.Reflection.AssemblyCompany("S2H")]
[assembly: System.Reflection.AssemblyCopyright("Copyright © 2026 Scott Emick (S2H)")]
[assembly: System.Reflection.AssemblyVersion(S2HIisExpressManager.ProductInfo.Version + ".0")]
[assembly: System.Reflection.AssemblyFileVersion(S2HIisExpressManager.ProductInfo.Version + ".0")]
[assembly: System.Reflection.AssemblyInformationalVersion(S2HIisExpressManager.ProductInfo.Version)]

namespace S2HIisExpressManager
{
    // SE 12-08-26 - One version supplies the main window, About, both splash formats and Windows file details.
    public static class ProductInfo
    {
        public const string Version = "0.2.1";
        public const string Author = "Scott Emick";
        public static string VersionAndAuthor { get { return "Version " + Version + "  •  " + Author; } }
    }
    // SE 12-08-26 - Keep the desktop utility independent of application DLLs and database configuration.
    public sealed class Site
    {
        public string Id { get; set; }
        public string Name { get; set; }
        public bool CanControl { get; set; }
        public string Process { get; set; }
        public string Web { get; set; }
        public string Pid { get; set; }
        public string Root { get; set; }
        public string Config { get; set; }
        public string Url { get; set; }
        public string Logs { get; set; }
        public string Task { get; set; }
        public string TaskState { get; set; }
        public string Bindings { get; set; }
        public string Detail { get; set; }
        public string Architecture { get; set; }
        public string Mode { get { return CanControl ? "Managed" : "Observe"; } }
    }

    public sealed class Reply
    {
        public bool Ok { get; set; }
        public bool Complete { get; set; }
        public string Message { get; set; }
        public string Host { get; set; }
        public string Identity { get; set; }
        public string CheckedUtc { get; set; }
        public List<Site> Sites { get; set; }
        public List<SiteDefinition> Catalog { get; set; }
        public string CatalogRevision { get; set; }
        public bool CatalogChanged { get; set; }
        public string Action { get; set; }
        public bool Reconciled { get; set; }
    }

    public static class Program
    {
        [STAThread]
        public static void Main(string[] args)
        {
            try { ManagerSettings.Initialize(AppDomain.CurrentDomain.BaseDirectory); }
            catch (Exception ex) { MessageBox.Show(ex.Message, "Cannot read manager settings"); return; }
            Branding.Initialize(AppDomain.CurrentDomain.BaseDirectory);
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            bool demo = args.Contains("--demo");
            string capture = args.FirstOrDefault(a => a.StartsWith("--capture="));
            string splashCapture = args.FirstOrDefault(a => a.StartsWith("--capture-splash="));
            string aboutCapture = args.FirstOrDefault(a => a.StartsWith("--capture-about="));
            string videoProbe = args.FirstOrDefault(a => a.StartsWith("--probe-video="));
            string editorCapture = args.FirstOrDefault(a => a.StartsWith("--capture-editor="));
            if (editorCapture != null) {
                using (var editor = new SiteEditor(null, (site, action) => Task.FromResult(false))) {
                    editor.Shown += (s, e) => { using (var bitmap = new Bitmap(editor.Width, editor.Height)) { editor.DrawToBitmap(bitmap, new Rectangle(0, 0, editor.Width, editor.Height)); bitmap.Save(editorCapture.Substring(17)); } editor.Close(); };
                    Application.Run(editor);
                }
                return;
            }
            if (videoProbe != null) {
                using (var splash = new SplashForm()) {
                    splash.Shown += async (s, e) => { await Task.Delay(4000); bool ok = splash.VideoOpened && splash.VideoPositionSeconds > 0.1; File.WriteAllText(videoProbe.Substring(14), new JavaScriptSerializer().Serialize(new { Complete = true, Ok = ok, Opened = splash.VideoOpened, PositionSeconds = splash.VideoPositionSeconds, Error = splash.VideoError, Muted = true })); Environment.ExitCode = ok ? 0 : 1; splash.Close(); };
                    Application.Run(splash);
                }
                return;
            }
            if (aboutCapture != null) {
                using (var window = new ManagerForm(true, null)) {
                    window.Shown += (s, e) => { window.ShowAbout(aboutCapture.Substring(16)); window.Close(); };
                    Application.Run(window);
                }
                return;
            }
            if (splashCapture != null) {
                using (var splash = new SplashForm()) {
                    splash.Shown += (s, e) => { using (var bitmap = new Bitmap(splash.Width, splash.Height)) { splash.DrawToBitmap(bitmap, new Rectangle(0, 0, splash.Width, splash.Height)); bitmap.Save(splashCapture.Substring(17)); } splash.Close(); };
                    Application.Run(splash);
                }
                return;
            }
            if (demo || capture != null) { Application.Run(new ManagerForm(demo, capture == null ? null : capture.Substring(10))); return; }
            bool firstInstance;
            using (var instance = new System.Threading.Mutex(true, "Local\\S2HIisExpressManagerWindow", out firstInstance))
            using (var show = new System.Threading.EventWaitHandle(false, System.Threading.EventResetMode.AutoReset, "Local\\S2HIisExpressManagerShow")) {
                if (!firstInstance) { show.Set(); return; }
                var window = new ManagerForm(false, null);
                using (var activation = new Timer { Interval = 500 }) {
                    activation.Tick += (s, e) => { if (show.WaitOne(0)) window.RestoreWindow(); };
                    activation.Start(); Application.Run(window);
                }
            }
        }
    }

    // SE 12-08-26 - The approved Foldspace identity is embedded; no artwork paths or network access are needed at startup.
    public static partial class Branding
    {
        public static Icon LoadIcon(int size)
        {
            if (!string.IsNullOrEmpty(IconPath)) {
                try { using (var icon = new Icon(IconPath, new Size(size, size))) return (Icon)icon.Clone(); }
                catch { NoteWarning("Custom icon could not be opened. The default icon is being used."); }
            }
            if (!Current.UseBuiltInIcon) return (Icon)SystemIcons.Application.Clone();
            using (var stream = typeof(Program).Assembly.GetManifestResourceStream("S2H.Icon")) {
                if (stream == null) return (Icon)SystemIcons.Application.Clone();
                using (var icon = new Icon(stream, new Size(size, size))) return (Icon)icon.Clone();
            }
        }
        public static Bitmap LoadSplash()
        {
            Bitmap custom = !HasVideo ? OpenImage(MediaPath) : null;
            if (custom == null) custom = OpenImage(FallbackPath);
            if (custom != null) return custom;
            if (!Current.UseBuiltInArtwork) return NeutralBackground();
            using (var stream = typeof(Program).Assembly.GetManifestResourceStream("S2H.Splash"))
            using (var image = Image.FromStream(stream)) return new Bitmap(image);
        }
    }

    public sealed class SplashForm : Form
    {
        private readonly Bitmap artwork = Branding.LoadSplash();
        private readonly Timer animation = new Timer { Interval = 40 };
        private float phase;
        private SplashVideo video;
        private bool videoOpened;
        private string videoError = "";
        public bool VideoOpened { get { return videoOpened || (video != null && video.Opened); } }
        public double VideoPositionSeconds { get { return video == null ? 0 : video.PositionSeconds; } }
        public string VideoError { get { return videoError; } }
        public SplashForm()
        {
            Text = "Starting " + Branding.Current.DisplayName;
            FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(960, 540); AutoScaleMode = AutoScaleMode.None; DoubleBuffered = true; Icon = Branding.LoadIcon(32);
            AccessibleName = Branding.Current.DisplayName + " startup"; KeyPreview = true;
            var dismiss = new Button { Text = "×", AccessibleName = "Dismiss splash screen", Size = new Size(30, 30), Location = new Point(918, 12), Anchor = AnchorStyles.Top | AnchorStyles.Right, FlatStyle = FlatStyle.Flat, BackColor = Color.FromArgb(25, 13, 35), ForeColor = Color.White, Font = new Font("Segoe UI", 22, FontStyle.Regular, GraphicsUnit.Pixel), TabStop = true };
            dismiss.FlatAppearance.BorderSize = 0; dismiss.Click += (s, e) => Close(); Controls.Add(dismiss);
            if (Branding.HasVideo) {
                try {
                    video = new SplashVideo(Branding.MediaPath, () => {
                        if (!IsDisposed && IsHandleCreated) BeginInvoke((Action)(() => { if (video != null) { videoError = video.Error; videoOpened = video.Opened; video.Dispose(); video = null; Branding.NoteWarning("Custom splash video could not play. The fallback background was used."); Invalidate(); } }));
                    }, () => Close());
                    Controls.Add(video.Host); dismiss.BringToFront();
                } catch (Exception ex) { videoError = ex.Message; Branding.NoteWarning("Custom splash video could not open. The fallback background was used."); }
            }
            KeyDown += (s, e) => { if (e.KeyCode == Keys.Escape) Close(); };
            animation.Tick += (s, e) => { phase = (phase + 0.015F) % 1F; Invalidate(); };
            Shown += (s, e) => animation.Start();
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            e.Graphics.DrawImage(artwork, ClientRectangle);
            e.Graphics.ScaleTransform(ClientSize.Width / 960F, ClientSize.Height / 540F);
            e.Graphics.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
            e.Graphics.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
            using (var shade = new System.Drawing.Drawing2D.LinearGradientBrush(new Rectangle(480, 0, 480, 540), Color.FromArgb(0, 0, 0, 0), Color.FromArgb(160, 0, 0, 0), 0F)) e.Graphics.FillRectangle(shade, 480, 0, 480, 540);
            using (var title = new Font("Segoe UI Semibold", 64, FontStyle.Regular, GraphicsUnit.Pixel))
            using (var subtitle = new Font("Segoe UI Semibold", 29, FontStyle.Regular, GraphicsUnit.Pixel))
            using (var author = new Font("Segoe UI", 20, FontStyle.Italic, GraphicsUnit.Pixel))
            using (var status = new Font("Segoe UI", 18, FontStyle.Regular, GraphicsUnit.Pixel))
            using (var small = new Font("Segoe UI", 13, FontStyle.Regular, GraphicsUnit.Pixel))
            using (var cream = new SolidBrush(Color.FromArgb(255, 239, 214)))
            using (var muted = new SolidBrush(Color.FromArgb(214, 204, 225)))
            using (var orange = new SolidBrush(Branding.SplashAccent))
            using (var track = new SolidBrush(Color.FromArgb(74, 48, 87))) {
                using (var format = new StringFormat { Trimming = StringTrimming.EllipsisCharacter }) {
                    e.Graphics.DrawString(Branding.Current.BrandName, title, cream, new RectangleF(555, 151, 345, 85), format);
                    e.Graphics.DrawString(Branding.Subtitle, subtitle, cream, new RectangleF(558, 238, 345, 76), format);
                    e.Graphics.DrawString(Branding.Current.AuthorLine, author, muted, new RectangleF(560, 316, 332, 38), format);
                }
                e.Graphics.DrawString("Connecting to your sites…", status, cream, 560, 382);
                e.Graphics.FillRectangle(track, 560, 422, 332, 3);
                // SE 12-08-26 - Indeterminate motion reflects an active connection request; it does not invent a percentage.
                float x = 560 + phase * 292;
                e.Graphics.FillRectangle(orange, x, 421, 40, 5);
                e.Graphics.DrawString(Branding.Current.BrandName + "  ·  Version " + ProductInfo.Version, small, muted, 560, 466);
            }
        }
        protected override void Dispose(bool disposing)
        {
            if (disposing) { if (video != null) { video.Dispose(); video = null; } animation.Stop(); animation.Dispose(); artwork.Dispose(); if (Icon != null) Icon.Dispose(); }
            base.Dispose(disposing);
        }
    }

    public sealed class ManagerForm : Form
    {
        private readonly bool demo;
        private readonly string capture;
        private readonly DataGridView grid = new DataGridView();
        private readonly Label connection = new Label();
        private readonly Label headline = new Label();
        private readonly Label summary = new Label();
        private readonly TextBox details = new TextBox();
        private readonly TextBox activity = new TextBox();
        private readonly Button refresh = new Button();
        private readonly Button start = new Button();
        private readonly Button stop = new Button();
        private readonly Button restart = new Button();
        private readonly Button openSite = new Button();
        private readonly Button openLogs = new Button();
        private readonly Button openRoot = new Button();
        private readonly Button addSite = new Button();
        private readonly Button editSite = new Button();
        private readonly Button removeSite = new Button();
        private readonly List<SiteDefinition> catalog = new List<SiteDefinition>();
        private string catalogRevision;
        private bool editorOpen;
        private readonly CheckBox automatic = new CheckBox();
        private readonly Timer timer = new Timer();
        private readonly NotifyIcon tray = new NotifyIcon();
        private readonly List<Site> sites = new List<Site>();
        private bool busy;
        private string activeAction;
        private bool hasFreshStatus;
        private DateTime checkedAt;
        private Site Selected { get { return grid.CurrentRow == null ? null : grid.CurrentRow.DataBoundItem as Site; } }
        private static readonly Color Ink = Color.FromArgb(27, 43, 62);
        private static Color Accent { get { return Branding.Accent; } }

        public ManagerForm(bool demoMode, string capturePath)
        {
            SuspendLayout();
            demo = demoMode; capture = capturePath;
            Text = Branding.Current.DisplayName + " — v" + ProductInfo.Version + (demo ? " — DEMO" : "");
            Font = new Font("Segoe UI", 10F);
            BackColor = Color.FromArgb(242, 245, 248); ForeColor = Ink;
            AutoScaleDimensions = new SizeF(96F, 96F);
            AutoScaleMode = AutoScaleMode.Dpi;
            MinimumSize = new Size(1100, 740); ClientSize = new Size(1280, 830);
            StartPosition = FormStartPosition.CenterScreen;
            Icon = Branding.LoadIcon(32);

            var layout = new TableLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(24), ColumnCount = 1, RowCount = 5 };
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 108));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 52));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 40));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 128));
            Controls.Add(layout);

            var heading = new Panel { Dock = DockStyle.Fill };
            heading.Controls.Add(new Label { Text = Branding.Current.DisplayName, Font = new Font("Segoe UI Semibold", 23), AutoEllipsis = true, Size = new Size(1170, 43), Location = new Point(0, 0) });
            heading.Controls.Add(new Label { Text = ProductInfo.VersionAndAuthor, Font = new Font("Segoe UI", 10), AutoEllipsis = true, Size = new Size(1170, 24), Location = new Point(1, 44) });
            connection.SetBounds(1, 70, 1150, 25); connection.Text = demo ? "DEMO • Sample data • Server commands disabled" : ManagerSettings.TargetHost + "  •  Connecting…";
            heading.Controls.Add(connection); layout.Controls.Add(heading, 0, 0);

            var toolbar = new FlowLayoutPanel { Dock = DockStyle.Fill, WrapContents = false, Padding = new Padding(0, 4, 0, 0) };
            SetupButton(refresh, "Refresh", 110); refresh.BackColor = Accent; refresh.ForeColor = Color.White;
            refresh.Click += async (s, e) => await ExecuteAsync("Refresh");
            automatic.Text = "Refresh every 30 seconds"; automatic.AutoSize = true; automatic.Margin = new Padding(16, 10, 0, 0); automatic.Checked = true;
            toolbar.Controls.Add(refresh); toolbar.Controls.Add(automatic);
            var minimize = new Button(); SetupButton(minimize, "Hide to tray", 124); minimize.Margin = new Padding(22, 0, 0, 0);
            minimize.Click += (s, e) => { Hide(); tray.Visible = true; };
            toolbar.Controls.Add(minimize); layout.Controls.Add(toolbar, 0, 1);
            var about = new Button(); SetupButton(about, "About", 90); about.Margin = new Padding(12, 0, 0, 0);
            about.Click += (s, e) => ShowAbout(); toolbar.Controls.Add(about);
            var customize = new Button(); SetupButton(customize, "Branding folder", 142); customize.Margin = new Padding(12, 0, 0, 0);
            customize.Click += (s, e) => { try { Directory.CreateDirectory(Branding.MediaDirectory); Process.Start(new ProcessStartInfo(Branding.MediaDirectory) { UseShellExecute = true }); } catch (Exception ex) { MessageBox.Show(this, ex.Message, "Cannot open branding folder"); } }; toolbar.Controls.Add(customize);

            var main = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, RowCount = 1, Margin = new Padding(0, 6, 0, 0) };
            main.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 61)); main.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 39));
            layout.Controls.Add(main, 0, 2);
            var sitePanel = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 2, Margin = Padding.Empty };
            sitePanel.RowStyles.Add(new RowStyle(SizeType.Absolute, 44)); sitePanel.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            var siteButtons = new FlowLayoutPanel { Dock = DockStyle.Fill, WrapContents = false };
            SetupButton(addSite, "Add site", 110); SetupButton(editSite, "Edit", 80); SetupButton(removeSite, "Remove", 100);
            siteButtons.Controls.AddRange(new Control[] { addSite, editSite, removeSite }); sitePanel.Controls.Add(siteButtons, 0, 0);
            addSite.Click += (s, e) => EditRegistration(true); editSite.Click += (s, e) => EditRegistration(false);
            removeSite.Click += async (s, e) => await RemoveRegistrationAsync();
            ConfigureGrid(); sitePanel.Controls.Add(grid, 0, 1); main.Controls.Add(sitePanel, 0, 0);
            var sidebar = new TableLayoutPanel { Dock = DockStyle.Fill, BackColor = Color.White, ColumnCount = 1, RowCount = 5, Padding = new Padding(18), Margin = new Padding(16, 0, 0, 0) };
            sidebar.RowStyles.Add(new RowStyle(SizeType.Absolute, 34)); sidebar.RowStyles.Add(new RowStyle(SizeType.Absolute, 44));
            sidebar.RowStyles.Add(new RowStyle(SizeType.Absolute, 44)); sidebar.RowStyles.Add(new RowStyle(SizeType.Percent, 100)); sidebar.RowStyles.Add(new RowStyle(SizeType.Absolute, 42));
            headline.Text = "Select a site"; headline.Font = new Font("Segoe UI Semibold", 14); headline.Dock = DockStyle.Fill;
            sidebar.Controls.Add(headline, 0, 0);
            var controls = new FlowLayoutPanel { Dock = DockStyle.Fill, WrapContents = false };
            SetupButton(start, "Start", 78); SetupButton(stop, "Stop", 78); SetupButton(restart, "Restart", 88);
            controls.Controls.AddRange(new Control[] { start, stop, restart }); sidebar.Controls.Add(controls, 0, 1);
            start.Click += async (s, e) => await ExecuteAsync("Start"); stop.Click += async (s, e) => await ExecuteAsync("Stop"); restart.Click += async (s, e) => await ExecuteAsync("Restart");
            var links = new FlowLayoutPanel { Dock = DockStyle.Fill, WrapContents = false };
            SetupButton(openSite, "Open site", 92); SetupButton(openLogs, "Logs", 64); SetupButton(openRoot, "Files", 64);
            openSite.Click += (s, e) => OpenSelected("site"); openLogs.Click += (s, e) => OpenSelected("logs"); openRoot.Click += (s, e) => OpenSelected("root");
            links.Controls.AddRange(new Control[] { openSite, openLogs, openRoot }); sidebar.Controls.Add(links, 0, 2);
            details.Multiline = true; details.ReadOnly = true; details.BorderStyle = BorderStyle.None; details.BackColor = Color.White; details.ScrollBars = ScrollBars.Vertical; details.Dock = DockStyle.Fill;
            sidebar.Controls.Add(details, 0, 3);
            sidebar.Controls.Add(new Label { Text = "Controls apply only to the selected host.\r\nClosing this app leaves sites running.", Dock = DockStyle.Fill, ForeColor = Color.DimGray, Font = new Font("Segoe UI", 9) }, 0, 4);
            main.Controls.Add(sidebar, 1, 0);
            summary.Text = "Waiting for the first status check…"; summary.Dock = DockStyle.Fill; summary.TextAlign = ContentAlignment.MiddleLeft;
            layout.Controls.Add(summary, 0, 3);
            activity.Multiline = true; activity.ReadOnly = true; activity.ScrollBars = ScrollBars.Vertical; activity.Dock = DockStyle.Fill;
            activity.BackColor = Color.FromArgb(230, 236, 242); activity.BorderStyle = BorderStyle.None; activity.Font = new Font("Consolas", 9);
            layout.Controls.Add(activity, 0, 4);

            tray.Icon = Icon; tray.Text = Branding.Tooltip(""); tray.DoubleClick += (s, e) => RestoreWindow();
            var menu = new ContextMenuStrip(); menu.Items.Add("Open manager", null, (s, e) => RestoreWindow()); menu.Items.Add("Exit manager", null, (s, e) => Close()); tray.ContextMenuStrip = menu;
            timer.Interval = 30000; timer.Tick += async (s, e) => { if (automatic.Checked && !busy && !editorOpen) await ExecuteAsync("Refresh"); };
            Shown += async (s, e) => {
                if (!demo && capture == null) {
                    using (var splash = new SplashForm()) { splash.Show(this); splash.Update(); await ExecuteAsync("Refresh"); if (!splash.IsDisposed) splash.Close(); }
                } else { await ExecuteAsync("Refresh"); }
                if (IsDisposed) return;
                if (!string.IsNullOrEmpty(Branding.Warning)) Log(Branding.Warning);
                timer.Start();
                if (capture != null) { using (var bitmap = new Bitmap(Width, Height)) { DrawToBitmap(bitmap, new Rectangle(0, 0, Width, Height)); bitmap.Save(capture); } Close(); }
            };
            FormClosing += (s, e) => {
                if (busy && activeAction != "Refresh" && MessageBox.Show(this, "A request is still running. Closing the manager does not cancel server work. Close anyway?", "Request in progress", MessageBoxButtons.YesNo, MessageBoxIcon.Information) != DialogResult.Yes) e.Cancel = true;
            };
            FormClosed += (s, e) => { timer.Stop(); timer.Dispose(); tray.Visible = false; tray.Dispose(); if (Icon != null) Icon.Dispose(); };
            AutoScaleDimensions = new SizeF(96F, 96F);
            AutoScaleMode = AutoScaleMode.Dpi;
            ResumeLayout(true);
            UpdateSelection();
        }

        private static void SetupButton(Button button, string text, int width)
        {
            button.Text = text; button.Size = new Size(width, 34); button.FlatStyle = FlatStyle.Flat;
            button.FlatAppearance.BorderColor = Color.FromArgb(202, 212, 222); button.BackColor = Color.White; button.ForeColor = Ink;
            button.Margin = new Padding(0, 0, 7, 0); button.Cursor = Cursors.Hand;
        }

        // SE 12-08-26 - Scott supplied this author background and chose MIT licensing for the future public release.
        public void ShowAbout(string capturePath = null)
        {
            using (var dialog = new Form()) {
                dialog.SuspendLayout();
                dialog.Text = "About " + Branding.Current.DisplayName; dialog.Font = Font; dialog.ForeColor = Ink; dialog.BackColor = Color.White;
                dialog.FormBorderStyle = FormBorderStyle.FixedDialog; dialog.MinimizeBox = false; dialog.MaximizeBox = false;
                dialog.StartPosition = FormStartPosition.CenterParent; dialog.ClientSize = new Size(620, 370); dialog.ShowInTaskbar = false; dialog.Icon = Icon;
                var panel = new TableLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(26), ColumnCount = 1, RowCount = 6 };
                panel.RowStyles.Add(new RowStyle(SizeType.Absolute, 46)); panel.RowStyles.Add(new RowStyle(SizeType.Absolute, 44));
                panel.RowStyles.Add(new RowStyle(SizeType.Absolute, 34)); panel.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
                panel.RowStyles.Add(new RowStyle(SizeType.Absolute, 30)); panel.RowStyles.Add(new RowStyle(SizeType.Absolute, 40));
                panel.Controls.Add(new Label { Text = Branding.Current.DisplayName, Font = new Font("Segoe UI Semibold", 20), AutoEllipsis = true, Dock = DockStyle.Fill }, 0, 0);
                panel.Controls.Add(new Label { Text = "Lightweight asynchronous management for IIS Express sites.\r\nVersion " + ProductInfo.Version, Dock = DockStyle.Fill }, 0, 1);
                panel.Controls.Add(new Label { Text = "Scott Emick  ·  S2H", Font = new Font("Segoe UI Semibold", 12), Dock = DockStyle.Fill }, 0, 2);
                panel.Controls.Add(new Label { Text = "Developer based in Cleveland, Ohio.\r\nAvid skier and crypto trader.\r\nNavy and Army Reserve veteran.", Dock = DockStyle.Fill }, 0, 3);
                panel.Controls.Add(new Label { Text = "MIT License  ·  Copyright © 2026 Scott Emick (S2H)", ForeColor = Color.DimGray, Dock = DockStyle.Fill }, 0, 4);
                var buttons = new FlowLayoutPanel { Dock = DockStyle.Fill, WrapContents = false };
                var license = new Button(); SetupButton(license, "View MIT license", 148); license.Click += (s, e) => ShowLicense(dialog);
                var close = new Button(); SetupButton(close, "Close", 84); close.DialogResult = DialogResult.OK;
                buttons.Controls.Add(license); buttons.Controls.Add(close); panel.Controls.Add(buttons, 0, 5);
                dialog.Controls.Add(panel); dialog.AcceptButton = close; dialog.CancelButton = close;
                dialog.AutoScaleDimensions = new SizeF(96F, 96F); dialog.AutoScaleMode = AutoScaleMode.Dpi; dialog.ResumeLayout(true);
                if (capturePath != null) dialog.Shown += (s, e) => { using (var bitmap = new Bitmap(dialog.Width, dialog.Height)) { dialog.DrawToBitmap(bitmap, new Rectangle(0, 0, dialog.Width, dialog.Height)); bitmap.Save(capturePath); } dialog.Close(); };
                dialog.ShowDialog(this);
            }
        }

        private static void ShowLicense(IWin32Window owner)
        {
            using (var stream = typeof(Program).Assembly.GetManifestResourceStream("S2H.LICENSE")) {
                if (stream == null) { MessageBox.Show(owner, "The license resource is unavailable.", "MIT License"); return; }
                using (var reader = new StreamReader(stream))
                using (var dialog = new Form { Text = "MIT License — S2H", StartPosition = FormStartPosition.CenterParent, Size = new Size(760, 520), MinimizeBox = false, ShowInTaskbar = false }) {
                    dialog.Controls.Add(new TextBox { Text = reader.ReadToEnd(), Multiline = true, ReadOnly = true, ScrollBars = ScrollBars.Both, WordWrap = false, Dock = DockStyle.Fill, Font = new Font("Consolas", 10), BackColor = Color.White });
                    dialog.ShowDialog(owner);
                }
            }
        }

        private void ConfigureGrid()
        {
            grid.Dock = DockStyle.Fill; grid.Margin = Padding.Empty; grid.AutoGenerateColumns = false; grid.ReadOnly = true;
            grid.AllowUserToAddRows = false; grid.AllowUserToDeleteRows = false; grid.AllowUserToResizeRows = false;
            grid.RowHeadersVisible = false; grid.MultiSelect = false; grid.SelectionMode = DataGridViewSelectionMode.FullRowSelect;
            grid.BackgroundColor = Color.White; grid.BorderStyle = BorderStyle.None; grid.CellBorderStyle = DataGridViewCellBorderStyle.SingleHorizontal;
            grid.GridColor = Color.FromArgb(232, 237, 241); grid.EnableHeadersVisualStyles = false;
            grid.ColumnHeadersDefaultCellStyle.BackColor = Color.FromArgb(226, 234, 240); grid.ColumnHeadersDefaultCellStyle.ForeColor = Ink;
            grid.ColumnHeadersDefaultCellStyle.Font = new Font("Segoe UI Semibold", 9); grid.ColumnHeadersHeight = 40;
            grid.RowTemplate.Height = 46; grid.DefaultCellStyle.SelectionBackColor = Color.FromArgb(215, 239, 239); grid.DefaultCellStyle.SelectionForeColor = Ink;
            grid.DefaultCellStyle.Padding = new Padding(7, 0, 0, 0);
            AddColumn("Name", "SITE", 190, 38); AddColumn("Process", "PROCESS", 96, 18); AddColumn("Web", "WEB RESPONSE", 115, 23); AddColumn("Pid", "PID", 60, 11); AddColumn("Mode", "MODE", 76, 14);
            grid.SelectionChanged += (s, e) => UpdateSelection();
            grid.CellFormatting += (s, e) => {
                if (e.RowIndex < 0) return;
                var site = grid.Rows[e.RowIndex].DataBoundItem as Site;
                if (site == null) return;
                grid.Rows[e.RowIndex].Cells[1].Style.ForeColor = site.Process == "Running" ? Color.FromArgb(0, 110, 83) : site.Process == "Stopped" ? Color.FromArgb(149, 66, 32) : Color.DimGray;
            };
        }

        private void AddColumn(string property, string label, int minimum, float weight)
        {
            grid.Columns.Add(new DataGridViewTextBoxColumn { DataPropertyName = property, HeaderText = label, MinimumWidth = minimum, AutoSizeMode = DataGridViewAutoSizeColumnMode.Fill, FillWeight = weight, SortMode = DataGridViewColumnSortMode.NotSortable });
        }

        private void UpdateSelection()
        {
            var site = Selected;
            bool canEdit = !demo && !busy && !editorOpen && hasFreshStatus && !string.IsNullOrEmpty(catalogRevision);
            addSite.Enabled = canEdit;
            editSite.Enabled = removeSite.Enabled = canEdit && site != null && catalog.Any(item => item.Id == site.Id);
            bool ready = site != null && !busy && hasFreshStatus && !demo && site.CanControl && (DateTime.UtcNow - checkedAt).TotalSeconds < 90;
            start.Enabled = ready && site.Process == "Stopped";
            stop.Enabled = ready && site.Process == "Running"; restart.Enabled = stop.Enabled;
            openSite.Enabled = !demo && site != null && !string.IsNullOrEmpty(site.Url);
            openLogs.Enabled = !demo && site != null && !string.IsNullOrEmpty(site.Logs);
            openRoot.Enabled = !demo && site != null && !string.IsNullOrEmpty(site.Root);
            if (site == null) { headline.Text = "Select a site"; details.Text = ""; return; }
            headline.Text = site.Name;
            details.Text = "HOST\r\n" + (demo ? "DEMO-PC" : ManagerSettings.TargetHost) + "  •  " + site.Architecture + "  •  " + site.Mode +
                "\r\n\r\nADDRESS\r\n" + Empty(site.Url) + "\r\n\r\nACTIVE FILES\r\n" + Empty(site.Root) +
                "\r\n\r\nHOST CONFIGURATION\r\n" + Empty(site.Config) + "\r\n\r\nSCHEDULED TASK\r\n" +
                (string.IsNullOrEmpty(site.Task) ? "Direct process" : site.Task + " — " + site.TaskState) +
                "\r\n\r\nBINDINGS\r\n" + Empty(site.Bindings) + (string.IsNullOrEmpty(site.Detail) ? "" : "\r\n\r\nNOTE\r\n" + site.Detail);
        }

        private static string Empty(string value) { return string.IsNullOrEmpty(value) ? "Not configured" : value; }

        private async Task ExecuteAsync(string action)
        {
            if (busy) return;
            var selected = Selected;
            if (action != "Refresh" && (selected == null || !selected.CanControl || !hasFreshStatus || demo)) return;
            if (action != "Refresh" && (DateTime.UtcNow - checkedAt).TotalSeconds >= 90) {
                hasFreshStatus = false; UpdateSelection(); Log("The selected status expired. Refreshing; no control command was sent.");
                await ExecuteAsync("Refresh"); return;
            }
            if (action == "Stop" || action == "Restart") {
                if (MessageBox.Show(this, action + " " + selected.Name + " on " + ManagerSettings.TargetHost + "? Active users may need to sign in again.", action + " selected site", MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
            }
            string keepId = selected == null ? null : selected.Id;
            busy = true; activeAction = action; refresh.Enabled = false; summary.Text = action == "Refresh" ? "Checking " + ManagerSettings.TargetHost + " processes and web responses…" : action + " in progress for " + selected.Name + "…";
            UpdateSelection();
            try {
                Reply reply = demo ? DemoReply() : await RunClientAsync(action, selected == null ? "" : selected.Id, action == "Refresh" ? null : new { ExpectedRevision = catalogRevision });
                if (IsDisposed) return;
                if (reply.Ok && reply.Sites != null) {
                    ApplyReply(reply, keepId);
                } else {
                    hasFreshStatus = false; summary.Text = "Status unavailable — controls disabled. Previous rows may be stale.";
                    Log(reply.Message);
                    if (action != "Refresh") MessageBox.Show(this, reply.Message, "Site operation needs attention", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    automatic.Checked = false;
                    tray.Text = Branding.Tooltip(" — status unavailable");
                }
            } catch (Exception ex) {
                if (IsDisposed) return;
                hasFreshStatus = false; automatic.Checked = false; summary.Text = "Connection failed — controls disabled. Previous rows may be stale."; Log(ex.Message);
            } finally {
                busy = false;
                if (!IsDisposed) { refresh.Enabled = true; UpdateSelection(); }
            }
        }

        private void ApplyReply(Reply reply, string keepId)
        {
            // Detach before changing the list: the selected last row may no longer exist.
            grid.DataSource = null; sites.Clear(); sites.AddRange(reply.Sites); grid.DataSource = sites;
            if (reply.Catalog != null) { catalog.Clear(); catalog.AddRange(reply.Catalog); }
            catalogRevision = reply.CatalogRevision;
            if (keepId != null) foreach (DataGridViewRow row in grid.Rows) if (((Site)row.DataBoundItem).Id == keepId) { grid.CurrentCell = row.Cells[0]; break; }
            DateTime parsed; checkedAt = DateTime.TryParse(reply.CheckedUtc, null, System.Globalization.DateTimeStyles.RoundtripKind, out parsed) ? parsed.ToUniversalTime() : DateTime.MinValue;
            hasFreshStatus = (DateTime.UtcNow - checkedAt).TotalSeconds < 90;
            connection.Text = demo ? "DEMO • Sample data • Server commands disabled" : reply.Host + "  •  " + reply.Identity;
            summary.Text = sites.Count(s => s.Process == "Running") + " running  •  " + sites.Count(s => s.CanControl) + " managed  •  Checked " + checkedAt.ToLocalTime().ToString("h:mm:ss tt") + (demo ? "  •  DEMO" : "");
            tray.Text = Branding.Tooltip(" — " + sites.Count(s => s.Process == "Running") + " running"); Log(reply.Message);
        }

        // SE 12-08-26 - A modal editor keeps its original catalog hash. Another client saving first causes a conflict instead of a lost update.
        private void EditRegistration(bool create)
        {
            if (busy || demo || editorOpen || string.IsNullOrEmpty(catalogRevision)) return;
            SiteDefinition previous = create || Selected == null ? null : catalog.FirstOrDefault(item => item.Id == Selected.Id);
            if (!create && previous == null) return;
            string expected = catalogRevision;
            editorOpen = true; UpdateSelection();
            try { using (var editor = new SiteEditor(previous, (definition, action) => SaveRegistrationAsync(action, definition, expected))) editor.ShowDialog(this); }
            finally { editorOpen = false; UpdateSelection(); }
        }

        private async Task RemoveRegistrationAsync()
        {
            if (busy || demo || editorOpen || Selected == null) return;
            var definition = catalog.FirstOrDefault(item => item.Id == Selected.Id); if (definition == null) return;
            if (MessageBox.Show(this, "Remove " + definition.Name + " from the manager?\r\n\r\nIts running host, project files, configuration and scheduled task will remain unchanged.", "Remove site registration", MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
            await SaveRegistrationAsync("RemoveSite", definition, catalogRevision);
        }

        private async Task<bool> SaveRegistrationAsync(string action, SiteDefinition definition, string expected)
        {
            if (busy) return false;
            busy = true; activeAction = action; refresh.Enabled = false; UpdateSelection(); summary.Text = "Saving site list…";
            try {
                var reply = await RunClientAsync(action, definition.Id, new { ExpectedRevision = expected, Site = definition });
                if (IsDisposed) return false;
                if (reply.Ok && reply.Sites != null) ApplyReply(reply, definition.Id);
                else { hasFreshStatus = false; automatic.Checked = false; summary.Text = "Site edit needs attention. Refresh before retrying."; Log(reply.Message); }
                bool saved = reply.CatalogChanged && reply.Action == action && !reply.Reconciled;
                if (!reply.Ok || reply.Reconciled || !saved) MessageBox.Show(this, reply.Message, saved ? "Site saved; refresh needed" : "Site was not saved", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return saved;
            } catch (Exception ex) {
                hasFreshStatus = false; automatic.Checked = false; Log(ex.Message);
                MessageBox.Show(this, ex.Message, "Site save needs attention", MessageBoxButtons.OK, MessageBoxIcon.Warning); return false;
            } finally { busy = false; if (!IsDisposed) { refresh.Enabled = true; UpdateSelection(); } }
        }

        private static async Task<Reply> RunClientAsync(string action, string siteId, object payload = null)
        {
            string script = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "Client.ps1");
            string powerShell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "Sysnative", "WindowsPowerShell", "v1.0", "powershell.exe");
            if (!File.Exists(powerShell)) powerShell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "System32", "WindowsPowerShell", "v1.0", "powershell.exe");
            string payloadPath = null;
            if (payload != null) {
                string drafts = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "S2HIisExpressManager", "Drafts");
                Directory.CreateDirectory(drafts); payloadPath = Path.Combine(drafts, Guid.NewGuid().ToString("N") + ".json");
                File.WriteAllText(payloadPath, new JavaScriptSerializer().Serialize(payload), new UTF8Encoding(false));
            }
            var info = new ProcessStartInfo(powerShell, "-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -WindowStyle Hidden -File \"" + script + "\" -Action " + action + (string.IsNullOrEmpty(siteId) ? "" : " -SiteId " + siteId) + (payloadPath == null ? "" : " -PayloadPath \"" + payloadPath + "\"")) {
                UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true, StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8
            };
            try { using (var process = new Process { StartInfo = info }) {
                if (!process.Start()) throw new InvalidOperationException("Could not start the manager client.");
                Task<string> stdout = process.StandardOutput.ReadToEndAsync(); Task<string> stderr = process.StandardError.ReadToEndAsync();
                var finished = Task.Run(() => process.WaitForExit());
                if (await Task.WhenAny(finished, Task.Delay(TimeSpan.FromSeconds(85))) != finished) throw new TimeoutException("The client has not finished. Server work may still be running. Refresh later to reconcile its completion receipt; no retry was sent.");
                string json = await stdout; string error = await stderr;
                if (string.IsNullOrWhiteSpace(json)) throw new InvalidOperationException("The manager client returned no receipt. " + error);
                var reply = new JavaScriptSerializer { MaxJsonLength = 2 * 1024 * 1024 }.Deserialize<Reply>(json.Trim());
                if (reply == null) throw new InvalidOperationException("The manager receipt could not be read.");
                return reply;
            } } finally { if (payloadPath != null) { try { File.Delete(payloadPath); } catch { } } }
        }

        private void OpenSelected(string target)
        {
            var site = Selected; if (site == null || demo) return;
            string path = target == "site" ? site.Url : target == "logs" ? site.Logs : site.Root;
            try {
                if (target == "site") {
                    Uri uri; if (!Uri.TryCreate(path, UriKind.Absolute, out uri) || (uri.Scheme != "http" && uri.Scheme != "https")) throw new InvalidOperationException("Invalid website address.");
                    if (uri.IsLoopback && !ManagerSettings.IsLocal) throw new InvalidOperationException("This endpoint is local to " + ManagerSettings.TargetHost + ". Open it in a browser on that computer.");
                } else {
                    path = ToAccessiblePath(path);
                    if (!Directory.Exists(path)) throw new DirectoryNotFoundException("The folder is unavailable or has not been created: " + path);
                }
                Process.Start(new ProcessStartInfo(path) { UseShellExecute = true });
            } catch (Exception ex) { MessageBox.Show(this, ex.Message, "Cannot open location", MessageBoxButtons.OK, MessageBoxIcon.Information); }
        }

        private static string ToAccessiblePath(string path)
        {
            if (ManagerSettings.IsLocal) return path;
            if (path != null && path.Length >= 3 && char.IsLetter(path[0]) && path[1] == ':' && path[2] == '\\') return "\\\\" + ManagerSettings.TargetHost + "\\" + path[0] + "$" + path.Substring(2);
            throw new InvalidOperationException("The server folder is not an absolute drive path.");
        }

        private void Log(string message)
        {
            string line = DateTime.Now.ToString("HH:mm:ss") + "  " + message + Environment.NewLine;
            activity.AppendText(line);
            if (activity.TextLength > 24000) activity.Text = activity.Text.Substring(activity.TextLength - 16000);
        }

        public void RestoreWindow() { Show(); WindowState = FormWindowState.Normal; Activate(); tray.Visible = false; }

        private static Reply DemoReply()
        {
            var rows = new List<Site>();
            foreach (var pair in new[] { new[] { "website", "Example Website", "12000", "8088" }, new[] { "api", "Example API", "12001", "8089" } }) {
                rows.Add(new Site { Id = pair[0], Name = pair[1], CanControl = true, Process = "Running", Web = "HTTP 200", Pid = pair[2], Architecture = "x86", Url = "http://localhost:" + pair[3] + "/", Root = "C:\\Sites\\" + pair[0], Config = "C:\\Sites\\" + pair[0] + "\\applicationhost.config", Task = "Example-" + pair[0], TaskState = "Running", Bindings = "http *:" + pair[3] + ":localhost" });
            }
            rows.Add(new Site { Id = "planned", Name = "Planned Website", Process = "Not configured", Web = "Not checked" });
            return new Reply { Ok = true, Complete = true, Host = "DEMO-PC", Identity = "DEMO\\developer", CheckedUtc = DateTime.UtcNow.ToString("o"), Sites = rows, Message = "Demo loaded. Sample values only; no server requests were sent." };
        }
    }
}
