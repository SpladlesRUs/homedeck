using System;
using System.IO;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Forms;
public static class LaunchFixtureMain {
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [STAThread] public static void Main(string[] args) {
    int hold = 8000;
    if (args.Length > 0) { int.TryParse(args[0], out hold); }
    string dir = AppDomain.CurrentDomain.BaseDirectory;
    File.AppendAllText(Path.Combine(dir, "fixture-starts.txt"), "started pid=" + Process.GetCurrentProcess().Id + Environment.NewLine);
    var form = new Form();
    form.Text = "HomeDeck Launch Fixture";
    form.Width = 640; form.Height = 360;
    form.StartPosition = FormStartPosition.CenterScreen;
    form.Shown += (s, e) => { form.Activate(); SetForegroundWindow(form.Handle); };
    var timer = new Timer();
    timer.Interval = Math.Max(500, hold);
    timer.Tick += (s, e) => { timer.Stop(); form.Close(); };
    timer.Start();
    Application.Run(form);
  }
}
