using System;
using System.Management;
using System.Runtime.InteropServices;

internal static class Program
{
    private static int Main(string[] args)
    {
        Console.WriteLine("Flash UHD RenderFix — Hardware Detector");
        Console.WriteLine("========================================");
        Console.WriteLine("OS: " + Environment.OSVersion);
        Console.WriteLine("64-bit OS: " + Environment.Is64BitOperatingSystem);
        Console.WriteLine("64-bit process: " + Environment.Is64BitProcess);
        Console.WriteLine("Framework: " + RuntimeInformation.FrameworkDescription);
        Console.WriteLine();

        try
        {
            using (ManagementObjectSearcher searcher = new ManagementObjectSearcher(
                "SELECT Name, DriverVersion, AdapterRAM, VideoProcessor FROM Win32_VideoController"))
            using (ManagementObjectCollection results = searcher.Get())
            {
                foreach (ManagementObject item in results)
                {
                    Console.WriteLine("Adapter: " + Safe(item, "Name"));
                    Console.WriteLine("Driver: " + Safe(item, "DriverVersion"));
                    Console.WriteLine("Video processor: " + Safe(item, "VideoProcessor"));
                    object memory = item["AdapterRAM"];
                    if (memory != null)
                        Console.WriteLine("Reported adapter memory: " +
                            (Convert.ToUInt64(memory) / (1024UL * 1024UL)) + " MiB");
                    Console.WriteLine();
                }
            }
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine("WMI query failed: " + ex.Message);
            return 2;
        }

        Console.WriteLine("Next: run FlashUHDNative.exe to inspect DXGI adapters and D3D12.");
        Console.WriteLine("No game files or graphics settings were changed.");
        return 0;
    }

    private static string Safe(ManagementBaseObject item, string property)
    {
        object value = item[property];
        return value == null ? "(unavailable)" : value.ToString();
    }
}
