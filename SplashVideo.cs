using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Forms.Integration;

namespace S2HIisExpressManager
{
    // SE 12-08-26 - Optional local video uses Windows' installed media codecs. It is always muted and never holds up site management.
    public sealed class SplashVideo : IDisposable
    {
        public ElementHost Host { get; private set; }
        private readonly MediaElement media;
        public bool Opened { get; private set; }
        public string Error { get; private set; }
        public double PositionSeconds { get { return media.Position.TotalSeconds; } }
        public SplashVideo(string path, Action failed, Action dismiss)
        {
            Host = new ElementHost { Dock = System.Windows.Forms.DockStyle.Fill, TabStop = false };
            var grid = new Grid { Background = Brushes.Black, Focusable = false };
            media = new MediaElement { LoadedBehavior = MediaState.Manual, UnloadedBehavior = MediaState.Close, Stretch = Stretch.UniformToFill, Volume = 0, IsMuted = true, Focusable = false };
            grid.Children.Add(media);
            var overlay = new Grid { Background = new LinearGradientBrush(Color.FromArgb(0, 0, 0, 0), Color.FromArgb(205, 0, 0, 0), 0), IsHitTestVisible = false };
            grid.Children.Add(overlay);
            var canvas = new Canvas { Width = 960, Height = 540, IsHitTestVisible = false };
            var viewbox = new Viewbox { Stretch = Stretch.Fill, Child = canvas, IsHitTestVisible = false };
            grid.Children.Add(viewbox);
            AddText(canvas, Branding.Current.BrandName, 555, 151, 64, FontWeights.SemiBold, false, 345, 85);
            AddText(canvas, Branding.Subtitle, 558, 238, 29, FontWeights.SemiBold, false, 345, 76);
            AddText(canvas, Branding.Current.AuthorLine, 560, 316, 20, FontWeights.Normal, true, 332, 38);
            AddText(canvas, "Connecting to your sites…", 560, 382, 18, FontWeights.Normal, false, 332, 32);
            var color = Branding.SplashAccent;
            var progress = new ProgressBar { IsIndeterminate = true, Width = 332, Height = 5, Foreground = new SolidColorBrush(Color.FromRgb(color.R, color.G, color.B)), Background = new SolidColorBrush(Color.FromRgb(58, 53, 75)), BorderThickness = new Thickness(0) };
            Canvas.SetLeft(progress, 560); Canvas.SetTop(progress, 422); canvas.Children.Add(progress);
            AddText(canvas, Branding.Current.BrandName + "  ·  Version " + ProductInfo.Version, 560, 466, 13, FontWeights.Normal, false, 332, 25);
            grid.KeyDown += (s, e) => { if (e.Key == System.Windows.Input.Key.Escape) dismiss(); };
            Host.Child = grid;
            media.MediaOpened += (s, e) => { Opened = true; };
            media.MediaEnded += (s, e) => { media.Position = TimeSpan.Zero; media.Play(); };
            media.MediaFailed += (s, e) => { Error = e.ErrorException == null ? "Windows could not play this video." : e.ErrorException.Message; failed(); };
            Host.HandleCreated += (s, e) => { media.Source = new Uri(path, UriKind.Absolute); media.Play(); };
        }
        private static void AddText(Canvas canvas, string text, double x, double y, double size, FontWeight weight, bool italic, double width, double height)
        {
            var block = new TextBlock { Text = text, FontFamily = new FontFamily("Segoe UI"), FontSize = size, FontWeight = weight, FontStyle = italic ? FontStyles.Italic : FontStyles.Normal, Foreground = new SolidColorBrush(Color.FromRgb(255, 239, 214)), Width = width, Height = height, TextWrapping = TextWrapping.Wrap, TextTrimming = TextTrimming.CharacterEllipsis };
            Canvas.SetLeft(block, x); Canvas.SetTop(block, y); canvas.Children.Add(block);
        }
        public void Dispose() { media.Stop(); media.Close(); if (Host != null) { Host.Child = null; Host.Dispose(); Host = null; } }
    }
}
