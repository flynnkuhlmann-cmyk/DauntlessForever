# SPDX-License-Identifier: AGPL-3.0-only
# SlayerBot's hands: reads "keycodes dx dy" lines (from bot.js) and holds those keys / moves the mouse.
# Safety: it only presses anything while the bot is on (F9) AND Dauntless is the window in front, and it lets go of
# everything when you alt-tab, press F9 / F10, or bot.js stops sending for half a second.
param([string[]]$GameProcess = @('Dauntless', 'Archon'))
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

public static class SlayerInput
{
    [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT { public int dx; public int dy; public uint data; public uint flags; public uint time; public IntPtr extra; }
    [StructLayout(LayoutKind.Sequential)] struct KEYBDINPUT { public ushort vk; public ushort scan; public uint flags; public uint time; public IntPtr extra; }
    [StructLayout(LayoutKind.Explicit)] struct UNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public UNION u; }
    [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint n, INPUT[] inputs, int size);
    [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint type);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr w, out uint pid);
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int vk);

    static readonly object Gate = new object();
    static HashSet<int> want = new HashSet<int>();
    static readonly HashSet<int> down = new HashSet<int>();
    static int moveX, moveY;
    static bool closed;
    static Stopwatch clock = Stopwatch.StartNew();
    static long lastLine = -10000;

    static void Send(INPUT i) { SendInput(1, new INPUT[] { i }, Marshal.SizeOf(typeof(INPUT))); }
    static void Press(int vk, bool on)
    {
        INPUT i = new INPUT();
        if (vk <= 6)
        {
            i.type = 0;
            if (vk == 1) i.u.mi.flags = on ? 0x0002u : 0x0004u;
            else if (vk == 2) i.u.mi.flags = on ? 0x0008u : 0x0010u;
            else if (vk == 4) i.u.mi.flags = on ? 0x0020u : 0x0040u;
            else { i.u.mi.flags = on ? 0x0080u : 0x0100u; i.u.mi.data = vk == 5 ? 1u : 2u; }
        }
        else
        {
            i.type = 1;
            i.u.ki.vk = (ushort)vk;
            i.u.ki.scan = (ushort)MapVirtualKey((uint)vk, 0);
            i.u.ki.flags = 0x0008u | (on ? 0u : 0x0002u);                                  // by scan code, as games expect
            if ((vk >= 37 && vk <= 40) || vk == 163 || vk == 165) i.u.ki.flags |= 0x0001u;    // extended keys
        }
        Send(i);
        if (on) down.Add(vk); else down.Remove(vk);
    }
    static void ReleaseAll() { foreach (int k in new List<int>(down)) Press(k, false); }

    static void Reader()
    {
        string line;
        while ((line = Console.In.ReadLine()) != null)
        {
            string[] p = line.Trim().Split(' ');
            int x, y;
            if (p.Length != 3 || !int.TryParse(p[1], out x) || !int.TryParse(p[2], out y)) continue;
            HashSet<int> s = new HashSet<int>();
            foreach (string k in p[0].Split(',')) { int v; if (int.TryParse(k, out v) && v > 0 && v < 255) s.Add(v); }
            lock (Gate) { want = s; moveX = x; moveY = y; lastLine = clock.ElapsedMilliseconds; }
        }
        closed = true;
    }

    static uint cachedPid; static bool cachedIsGame;
    static bool GameInFront(string[] names)
    {
        uint pid; GetWindowThreadProcessId(GetForegroundWindow(), out pid);
        if (pid != cachedPid)
        {
            cachedPid = pid; cachedIsGame = false;
            try
            {
                string n = Process.GetProcessById((int)pid).ProcessName;
                // the launcher is called "Dauntless Forever": not the game
                if (n.IndexOf("Forever", StringComparison.OrdinalIgnoreCase) < 0)
                    foreach (string g in names) if (n.StartsWith(g, StringComparison.OrdinalIgnoreCase)) cachedIsGame = true;
            }
            catch { }
        }
        return cachedIsGame;
    }

    public static void Run(string[] names)
    {
        Thread t = new Thread(Reader); t.IsBackground = true; t.Start();
        Console.Out.WriteLine("ready"); Console.Out.Flush();
        bool on = false, f9 = false;
        try
        {
            while (!closed)
            {
                bool front = GameInFront(names);
                bool f9now = (GetAsyncKeyState(0x78) & 0x8000) != 0;
                if (f9now && !f9 && (front || on))
                {
                    on = !on;
                    lock (Gate) { want = new HashSet<int>(); moveX = moveY = 0; }
                    Console.Out.WriteLine(on ? "on" : "off"); Console.Out.Flush();
                }
                f9 = f9now;
                if ((front || on) && (GetAsyncKeyState(0x79) & 0x8000) != 0) break;

                HashSet<int> w; int x = 0, y = 0;
                lock (Gate)
                {
                    bool live = on && front && clock.ElapsedMilliseconds - lastLine < 500;
                    w = live ? want : new HashSet<int>();
                    // spread the movement over the next ticks so the camera turns smoothly
                    if (live) { x = Part(moveX); y = Part(moveY); }
                    moveX -= x; moveY -= y;
                    if (!live) { moveX = 0; moveY = 0; }
                }
                foreach (int k in new List<int>(down)) if (!w.Contains(k)) Press(k, false);
                foreach (int k in w) if (!down.Contains(k)) Press(k, true);
                if (x != 0 || y != 0) { INPUT m = new INPUT(); m.type = 0; m.u.mi.dx = x; m.u.mi.dy = y; m.u.mi.flags = 0x0001u; Send(m); }
                Thread.Sleep(10);
            }
        }
        finally { ReleaseAll(); }
    }
    static int Part(int v) { return Math.Abs(v) <= 4 ? v : v / 3; }
}
"@
[SlayerInput]::Run($GameProcess)
