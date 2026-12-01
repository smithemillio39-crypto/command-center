# Command Center desktop-shortcut helper.
#
#   desktop.ps1 -List [-Dirs "C:\Users\me\Desktop;C:\Users\Public\Desktop"]
#                     [-IconDir "C:\Temp\cc-icons"]
#
# Emits one JSON object:
#   { ok, dirs, apps: [{ id, title, iconPath, iconVersion, source }] }
#
# Only .lnk and .url files are treated as desktop shortcuts. The phone never
# sees `source`; Node keeps it for launch-by-id and icon serving.

param(
    [switch]$List,
    [string]$Dirs = '',
    [string]$IconDir = ''
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($IconDir)) {
    $IconDir = Join-Path $env:TEMP 'command-center-icons'
}
New-Item -ItemType Directory -Force -Path $IconDir | Out-Null

if ([string]::IsNullOrWhiteSpace($Dirs)) {
    $Dirs = @(
        [Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory),
        [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonDesktopDirectory)
    ) -join ';'
}

# Do not assign this array back to $Dirs: the [string] parameter constraint
# would join it with spaces and lose the boundary between the two folders.
$dirList = @(
    $Dirs -split ';' |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        ForEach-Object { [IO.Path]::GetFullPath($_.Trim()) } |
        Select-Object -Unique
)


Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing @"
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;

[StructLayout(LayoutKind.Sequential)]
public struct CCSIZE
{
    public int cx;
    public int cy;
}

[ComImport]
[Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b")]
[InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IShellItemImageFactory
{
    [PreserveSig]
    int GetImage(CCSIZE size, uint flags, out IntPtr phbm);
}

public static class CCDesktop
{
    private const uint SIIGBF_BIGGERSIZEOK = 0x1;
    private const uint SIIGBF_ICONONLY = 0x4;

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    private static extern void SHCreateItemFromParsingName(
        string pszPath,
        IntPtr pbc,
        [MarshalAs(UnmanagedType.LPStruct)] Guid riid,
        [MarshalAs(UnmanagedType.Interface)] out IShellItemImageFactory ppv);

    [DllImport("gdi32.dll")]
    private static extern bool DeleteObject(IntPtr hObject);

    public static string HashPath(string path)
    {
        using (var sha = SHA256.Create())
        {
            var normalized = path.Replace('/', '\\').ToLowerInvariant();
            var bytes = Encoding.UTF8.GetBytes(normalized);
            return BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-", "").ToLowerInvariant();
        }
    }

    public static bool SaveShellIcon(string path, string outPath, int size)
    {
        IntPtr bitmap = IntPtr.Zero;
        IShellItemImageFactory factory = null;
        try
        {
            var iid = typeof(IShellItemImageFactory).GUID;
            SHCreateItemFromParsingName(path, IntPtr.Zero, iid, out factory);
            var request = new CCSIZE { cx = size, cy = size };
            var hr = factory.GetImage(request, SIIGBF_ICONONLY | SIIGBF_BIGGERSIZEOK, out bitmap);
            if (hr != 0 || bitmap == IntPtr.Zero) return false;

            using (var image = Image.FromHbitmap(bitmap))
            {
                image.Save(outPath, ImageFormat.Png);
            }
            return true;
        }
        catch
        {
            return false;
        }
        finally
        {
            if (bitmap != IntPtr.Zero) DeleteObject(bitmap);
            if (factory != null) Marshal.ReleaseComObject(factory);
        }
    }

    public static bool SaveFallbackIcon(string outPath)
    {
        try
        {
            using (var image = SystemIcons.Application.ToBitmap())
            {
                image.Save(outPath, ImageFormat.Png);
            }
            return true;
        }
        catch
        {
            return false;
        }
    }
}
"@

$apps = New-Object System.Collections.Generic.List[object]

foreach ($dir in $dirList) {
    if (-not (Test-Path -LiteralPath $dir)) { continue }

    $files = @(Get-ChildItem -LiteralPath $dir -File -Force -ErrorAction SilentlyContinue |
        Where-Object { @('.lnk', '.url') -contains $_.Extension.ToLowerInvariant() })

    foreach ($file in $files) {
        $source = $file.FullName
        $id = [CCDesktop]::HashPath($source)
        $iconPath = Join-Path $IconDir ($id + '.png')
        $version = '{0}:{1}' -f $file.LastWriteTimeUtc.Ticks, $file.Length

        $needsIcon = $true
        if (Test-Path -LiteralPath $iconPath) {
            $existing = Get-Item -LiteralPath $iconPath
            if ($existing.Length -gt 0 -and $existing.LastWriteTimeUtc -ge $file.LastWriteTimeUtc) {
                $needsIcon = $false
            }
        }

        if ($needsIcon) {
            $saved = [CCDesktop]::SaveShellIcon($source, $iconPath, 128)
            if (-not $saved) {
                [void][CCDesktop]::SaveFallbackIcon($iconPath)
            }
            if (Test-Path -LiteralPath $iconPath) {
                (Get-Item -LiteralPath $iconPath).LastWriteTimeUtc = $file.LastWriteTimeUtc
            }
        }

        $apps.Add([pscustomobject]@{
            id          = $id
            title       = [IO.Path]::GetFileNameWithoutExtension($file.Name)
            iconPath    = $iconPath
            iconVersion = $version
            source      = $source
        })
    }
}

$sorted = @($apps | Sort-Object title, id)
[pscustomobject]@{
    ok   = $true
    dirs = @($dirList)
    apps = $sorted
} | ConvertTo-Json -Compress -Depth 4
