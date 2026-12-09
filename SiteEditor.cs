using System;
using System.Drawing;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace S2HIisExpressManager
{
    // SE 12-08-26 - Keep editable registration data separate from observed process status.
    public sealed class SiteDefinition
    {
        public string Id { get; set; } = "";
        public string Name { get; set; } = "";
        public string ConfigPath { get; set; } = "";
        public string SiteName { get; set; } = "";
        public string Executable { get; set; } = "";
        public string Path { get; set; } = "";
        public string Port { get; set; } = "";
        public string Url { get; set; } = "";
        public string TaskName { get; set; } = "";
        public bool CanControl { get; set; }
    }

    public sealed class SiteEditor : Form
    {
        private readonly ComboBox mode = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList };
        private readonly TextBox id = new TextBox { MaxLength = 64 };
        private readonly TextBox name = new TextBox { MaxLength = 100 };
        private readonly TextBox config = new TextBox { MaxLength = 1024 };
        private readonly TextBox siteName = new TextBox { MaxLength = 100 };
        private readonly ComboBox executable = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList };
        private readonly TextBox folder = new TextBox { MaxLength = 1024 };
        private readonly TextBox port = new TextBox { MaxLength = 5 };
        private readonly TextBox url = new TextBox { MaxLength = 1024 };
        private readonly TextBox task = new TextBox { MaxLength = 200 };
        private readonly CheckBox control = new CheckBox { Text = "Enable Start, Stop and Restart", AutoSize = true };
        private readonly Label help = new Label { Dock = DockStyle.Fill, AutoSize = false };
        private readonly Button save = new Button { Text = "Save site", Width = 120, Height = 34 };
        private readonly Button cancel = new Button { Text = "Cancel", Width = 90, Height = 34, DialogResult = DialogResult.Cancel };
        private readonly bool editing;
        private bool saving;
        private string autoId = "";

        public SiteEditor(SiteDefinition previous, Func<SiteDefinition, string, Task<bool>> commit)
        {
            editing = previous != null;
            Text = editing ? "Edit site" : "Add site";
            Font = new Font("Segoe UI", 10); BackColor = Color.White; ForeColor = Color.FromArgb(27, 43, 62);
            Icon = Branding.LoadIcon(32); StartPosition = FormStartPosition.CenterParent;
            FormBorderStyle = FormBorderStyle.FixedDialog; MinimizeBox = false; MaximizeBox = false; ShowInTaskbar = false;
            ClientSize = new Size(730, 690); AutoScaleMode = AutoScaleMode.Dpi;
            var layout = new TableLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(22), ColumnCount = 2, RowCount = 14 };
            layout.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 160)); layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            Controls.Add(layout);
            var intro = new Label { Text = "Paths refer to " + ManagerSettings.TargetHost + ". Saving never starts or restarts a site.", Dock = DockStyle.Fill, AutoSize = false };
            layout.Controls.Add(intro, 0, 0); layout.SetColumnSpan(intro, 2); layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 38));
            mode.Items.AddRange(new object[] { "Register existing configuration", "Create new from a project folder", "Observe an existing folder / port host" });
            executable.Items.AddRange(new object[] { @"C:\Program Files (x86)\IIS Express\iisexpress.exe", @"C:\Program Files\IIS Express\iisexpress.exe" });
            int row = 1;
            foreach (var field in new[] {
                Tuple.Create("Site type", (Control)mode), Tuple.Create("Display name", (Control)name), Tuple.Create("Site ID", (Control)id),
                Tuple.Create("Configuration file", (Control)config), Tuple.Create("IIS site name", (Control)siteName), Tuple.Create("IIS Express", (Control)executable),
                Tuple.Create("Project folder", (Control)folder), Tuple.Create("HTTP port", (Control)port), Tuple.Create("Open site URL", (Control)url), Tuple.Create("Existing task name", (Control)task) }) {
                layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 39));
                layout.Controls.Add(new Label { Text = field.Item1, Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleLeft }, 0, row);
                field.Item2.Dock = DockStyle.Fill; field.Item2.Margin = new Padding(0, 5, 0, 5); layout.Controls.Add(field.Item2, 1, row++);
            }
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 36)); layout.Controls.Add(control, 1, row++);
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100)); layout.Controls.Add(help, 0, row); layout.SetColumnSpan(help, 2); row++;
            var buttons = new FlowLayoutPanel { Dock = DockStyle.Fill, FlowDirection = FlowDirection.RightToLeft, WrapContents = false };
            save.BackColor = Branding.Accent; save.ForeColor = Color.White; save.FlatStyle = FlatStyle.Flat;
            buttons.Controls.Add(cancel); buttons.Controls.Add(save); layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 40)); layout.Controls.Add(buttons, 0, row); layout.SetColumnSpan(buttons, 2);
            AcceptButton = save; CancelButton = cancel;
            var value = previous ?? new SiteDefinition { Executable = @"C:\Program Files (x86)\IIS Express\iisexpress.exe", Port = "8088" };
            id.Text = value.Id; id.ReadOnly = editing; name.Text = value.Name; config.Text = value.ConfigPath; siteName.Text = value.SiteName;
            executable.SelectedIndex = value.Executable == @"C:\Program Files\IIS Express\iisexpress.exe" ? 1 : 0;
            folder.Text = value.Path; port.Text = value.Port; url.Text = value.Url; task.Text = value.TaskName; control.Checked = value.CanControl;
            mode.SelectedIndexChanged += (s, e) => UpdateMode();
            mode.SelectedIndex = string.IsNullOrEmpty(value.Path) ? 0 : 2; mode.Enabled = !editing;
            name.TextChanged += (s, e) => {
                if (editing || (id.Text.Length != 0 && id.Text != autoId)) return;
                autoId = Regex.Replace(name.Text.ToLowerInvariant(), "[^a-z0-9]+", "-").Trim('-');
                if (autoId.Length > 64) autoId = autoId.Substring(0, 64).TrimEnd('-'); id.Text = autoId;
            };
            save.Click += async (s, e) => {
                if (saving) return;
                var definition = ReadDefinition();
                if (definition == null) return;
                saving = true; layout.Enabled = false;
                try { if (await commit(definition, editing ? "EditSite" : mode.SelectedIndex == 1 ? "CreateSite" : "AddSite")) { DialogResult = DialogResult.OK; Close(); } }
                catch (Exception ex) { MessageBox.Show(this, ex.Message, "Site was not saved", MessageBoxButtons.OK, MessageBoxIcon.Warning); }
                finally { saving = false; if (!IsDisposed) layout.Enabled = true; }
            };
            FormClosing += (s, e) => { if (saving && DialogResult != DialogResult.OK) e.Cancel = true; };
            FormClosed += (s, e) => { if (Icon != null) Icon.Dispose(); };
            UpdateMode();
        }

        private void UpdateMode()
        {
            bool create = mode.SelectedIndex == 1, path = mode.SelectedIndex == 2;
            config.Enabled = !create && !path; siteName.Enabled = config.Enabled; executable.Enabled = !create;
            folder.Enabled = create || path; port.Enabled = folder.Enabled; url.Enabled = !create; task.Enabled = !create && !path; control.Enabled = !path;
            if (path) control.Checked = false;
            if (create && !editing) control.Checked = true;
            if (create && string.IsNullOrEmpty(port.Text)) port.Text = "8088";
            help.Text = create
                ? "Creates an x86 .NET Framework 4 configuration under the manager's Hosts folder, using localhost HTTP. With controls enabled, also creates an on-demand task that requires you to be signed in. No automatic startup. Project files, HTTPS and firewall settings stay unchanged. Start separately when ready."
                : path ? "Observes an IIS Express host launched with /path and /port. To use Start/Stop controls, create a dedicated configuration instead."
                : "Choose the exact site name inside an existing applicationhost.config. Enabling controls requires a dedicated host and, if specified, an existing matching scheduled task. Leave hosting fields blank to keep an observation-only placeholder. Stop the old host before changing hosting details.";
        }

        private SiteDefinition ReadDefinition()
        {
            if (!Regex.IsMatch(id.Text.Trim(), "^[a-z0-9][a-z0-9-]{0,63}$") || string.IsNullOrWhiteSpace(name.Text)) {
                MessageBox.Show(this, "Enter a display name and a site ID using lowercase letters, numbers and hyphens.", "Check site details"); return null;
            }
            bool create = mode.SelectedIndex == 1, path = mode.SelectedIndex == 2;
            return new SiteDefinition { Id = id.Text.Trim(), Name = name.Text.Trim(), ConfigPath = create || path ? "" : config.Text.Trim(),
                SiteName = create || path ? "" : siteName.Text.Trim(), Executable = !create && !path && string.IsNullOrWhiteSpace(config.Text) ? "" : executable.Text, Path = create || path ? folder.Text.Trim() : "", Port = create || path ? port.Text.Trim() : "",
                Url = create ? "" : url.Text.Trim(), TaskName = create || path ? "" : task.Text.Trim(), CanControl = !path && control.Checked };
        }
    }
}
