using System;
using System.Runtime.InteropServices;
public static class ProbeHandles {
 [DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int which);
 [DllImport("kernel32.dll")] public static extern uint GetFileType(IntPtr handle);
}
