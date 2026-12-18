// Start program of the Microsoft Store package: the manifest starts this exe, and it starts MIB3.exe.
//
// The launcher that MATLAB Compiler puts into MIB3.exe looks for mclmcrrt*.dll in the folders of
// PATH and ignores the DLL search folders of the package manifest. On a PC without MATLAB or the
// MATLAB Runtime it therefore stops at once with "Could not find version 26.1 of the MATLAB
// Runtime", although the Runtime is in the package. A manifest cannot set environment variables,
// so the Runtime folder of the package is added to PATH here; MIB3.exe inherits it, together with
// the console window and the package identity.
//
// Compiled by packageMsix_Win.m with csc.exe of the .NET Framework, which is a part of Windows.
// That compiler knows C# 5 only.

using System;
using System.Diagnostics;
using System.IO;

static class Mib3Start
{
    static int Main()
    {
        string packageFolder = AppDomain.CurrentDomain.BaseDirectory;
        string runtimeFolder = Path.Combine(packageFolder, @"runtime\runtime\win64");
        Environment.SetEnvironmentVariable("PATH",
            runtimeFolder + ";" + Environment.GetEnvironmentVariable("PATH"));

        // Ctrl+C in the console is for MIB3.exe, this program has to wait for it to finish
        Console.CancelKeyPress += delegate(object sender, ConsoleCancelEventArgs eventArgs) { eventArgs.Cancel = true; };

        ProcessStartInfo startInfo = new ProcessStartInfo(Path.Combine(packageFolder, "MIB3.exe"));
        startInfo.UseShellExecute = false;  // same console window and environment
        using (Process mibProcess = Process.Start(startInfo))
        {
            mibProcess.WaitForExit();
            return mibProcess.ExitCode;
        }
    }
}
