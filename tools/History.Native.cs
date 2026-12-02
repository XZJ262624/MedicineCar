using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

namespace MedicineCar.History {
    public static class Native {
        [StructLayout(LayoutKind.Sequential)]
        private struct FileInfo {
            public uint Attributes;
            public System.Runtime.InteropServices.ComTypes.FILETIME Creation, Access, Write;
            public uint Volume, SizeHigh, SizeLow, Links, IndexHigh, IndexLow;
        }
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct StreamInfo {
            public long Size;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 296)] public string Name;
        }
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern SafeFileHandle CreateFileW(string path, uint access, uint share,
            IntPtr security, uint disposition, uint flags, IntPtr template);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetFileInformationByHandle(SafeFileHandle handle, out FileInfo info);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern uint GetFinalPathNameByHandleW(SafeFileHandle handle, StringBuilder path, uint size, uint flags);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern IntPtr FindFirstStreamW(string path, int level, out StreamInfo info, uint flags);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool FindNextStreamW(IntPtr handle, out StreamInfo info);
        [DllImport("kernel32.dll")] private static extern bool FindClose(IntPtr handle);

        private static string Extended(string path) {
            return path.StartsWith(@"\\?\") ? path : @"\\?\" + path;
        }
        public static string[] Identity(string path) {
            // OPEN_EXISTING, desired access 0: query metadata without requesting writes.
            using (var handle = CreateFileW(Extended(path), 0, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero)) {
                if (handle.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error(), path);
                FileInfo info;
                if (!GetFileInformationByHandle(handle, out info)) throw new Win32Exception(Marshal.GetLastWin32Error(), path);
                var name = new StringBuilder(32768);
                if (GetFinalPathNameByHandleW(handle, name, (uint)name.Capacity, 0) == 0)
                    throw new Win32Exception(Marshal.GetLastWin32Error(), path);
                return new[] {name.ToString(), info.Volume.ToString("X8") + ":" +
                    info.IndexHigh.ToString("X8") + info.IndexLow.ToString("X8"), info.Links.ToString()};
            }
        }
        public static int ProbeExistingHandle(string path, uint desiredAccess) {
            // OPEN_EXISTING only; never create/truncate/write/delete/set attributes or ACLs.
            using (var handle = CreateFileW(Extended(path), desiredAccess, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero)) {
                return handle.IsInvalid ? Marshal.GetLastWin32Error() : 0;
            }
        }
        public static string[] AlternateStreams(string path) {
            var names = new System.Collections.Generic.List<string>();
            StreamInfo info;
            var handle = FindFirstStreamW(Extended(path), 0, out info, 0);
            if (handle == new IntPtr(-1)) {
                int error = Marshal.GetLastWin32Error();
                if (error == 38) return names.ToArray(); // ERROR_HANDLE_EOF: no streams.
                throw new Win32Exception(error, path);
            }
            try {
                do { if (info.Name != "::$DATA") names.Add(info.Name); }
                while (FindNextStreamW(handle, out info));
                int error = Marshal.GetLastWin32Error();
                if (error != 38) throw new Win32Exception(error, path);
            } finally { FindClose(handle); }
            return names.ToArray();
        }
    }
}
