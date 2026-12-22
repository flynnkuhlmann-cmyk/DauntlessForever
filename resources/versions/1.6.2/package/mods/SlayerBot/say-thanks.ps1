# SPDX-License-Identifier: AGPL-3.0-only
# Press F11 in Dauntless to say a message in the game chat. One press = one message, at most one every 5 seconds.
# It only types while Dauntless is the window in front. Close this window to stop it.
param(
    [string]$Message = 'Thank you. You have a big heart',
    [int]$ChatKey = 13      # the key that opens chat, as a Windows key code: 13 = Enter, 84 = T, 89 = Y
)
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @"
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

public static class SayInput
{
    [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT { public int dx; public int dy; public uint data; public uint flags; public uint time; public IntPtr extra; }
    [StructLayout(LayoutKind.Sequential)] struct KEYBDINPUT { public ushort vk; public ushort scan; public uint flags; public uint time; public IntPtr extra; }
    [StructLayout(LayoutKind.Explicit)] struct UNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public UNION u; }
    [DllImport("user32.dll")] static extern uint SendInput(uint n, INPUT[] inputs, int size);
    [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint type);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr w, out uint pid);
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int vk);

    static void Key(ushort vk, ushort scan, uint flags)
    {
        INPUT i = new INPUT(); i.type = 1; i.u.ki.vk = vk; i.u.ki.scan = scan; i.u.ki.flags = flags;
        SendInput(1, new INPUT[] { i }, Marshal.SizeOf(typeof(INPUT)));
    }
    static void Tap(int vk)
    {
        ushort scan = (ushort)MapVirtualKey((uint)vk, 0);
        Key((ushort)vk, scan, 0x0008u); Thread.Sleep(60); Key((ushort)vk, scan, 0x0008u | 0x0002u);
    }
    static bool GameInFront()
    {
        try
        {
            uint pid; GetWindowThreadProcessId(GetForegroundWindow(), out pid);
            string n = Process.GetProcessById((int)pid).ProcessName;
            return n.IndexOf("Forever", StringComparison.OrdinalIgnoreCase) < 0
                && (n.StartsWith("Dauntless", StringComparison.OrdinalIgnoreCase) || n.StartsWith("Archon", StringComparison.OrdinalIgnoreCase));
        }
        catch { return false; }
    }
    static void Say(string text, int chatKey)
    {
        Tap(chatKey); Thread.Sleep(300);
        foreach (char c in text)
        {
            if (!GameInFront()) return;                       // alt-tabbed: do not type into another window
            Key(0, c, 0x0004u); Key(0, c, 0x0004u | 0x0002u);    // by character, so any keyboard layout works
            Thread.Sleep(15);
        }
        Thread.Sleep(100);
        if (GameInFront()) Tap(13);
    }
    public static void Run(string text, int chatKey)
    {
        bool was = false; Stopwatch since = null;
        while (true)
        {
            bool now = (GetAsyncKeyState(0x7A) & 0x8000) != 0;
            if (now && !was && GameInFront() && (since == null || since.ElapsedMilliseconds > 5000))
            {
                Say(text, chatKey); since = Stopwatch.StartNew();
                Console.WriteLine("  said it");
            }
            was = now; Thread.Sleep(15);
        }
    }
}
"@
Write-Host "Press F11 in the game to say: $Message"
Write-Host 'Close this window to stop.'
[SayInput]::Run($Message, $ChatKey)
