@echo off & goto :launch
/*
:launch
setlocal EnableExtensions DisableDelayedExpansion
set "interactive="
if "%~1"=="" if not defined CI set "interactive=1"
set "RECORD_SIGNING_ARGC=0"
:readArgs
if "%~1"=="" goto :endArgs
set /a RECORD_SIGNING_ARGC+=1 >nul
set "RECORD_SIGNING_ARG_%RECORD_SIGNING_ARGC%=%~1"
shift /1
goto :readArgs
:endArgs
if not [%1]==[] (
    echo Empty command arguments are invalid. 1>&2
    goto :failed
)
set "framework=%SystemRoot%\Microsoft.NET\Framework64\v4.0.30319"
if not exist "%framework%\csc.exe" set "framework=%SystemRoot%\Microsoft.NET\Framework\v4.0.30319"
if not exist "%framework%\csc.exe" (
    echo The Windows .NET Framework 4.x compiler is required. 1>&2
    goto :failed
)
for %%N in (System System.Core System.IO.Compression System.Web.Extensions) do call :reference %%N
set "scratch=%TEMP%\record-signing-%RANDOM%-%RANDOM%-%RANDOM%"
md "%scratch%" 2>nul || goto :failed
rem The batch prologue ends with a C# comment terminator.
> "%scratch%\setup.cs" echo /*
type "%~f0" >> "%scratch%\setup.cs"
if errorlevel 1 goto :cleanupFailed
"%framework%\csc.exe" /nologo /noconfig /target:exe /out:"%scratch%\setup.exe" /r:"%ref.System%" /r:"%ref.System.Core%" /r:"%ref.System.IO.Compression%" /r:"%ref.System.Web.Extensions%" "%scratch%\setup.cs"
if errorlevel 1 goto :cleanupFailed
rem The helper requests removal only after the confirmed GitHub deletion.
"%scratch%\setup.exe" "%~f0"
set "result=%errorlevel%"
rd /s /q "%scratch%"
if "%result%"=="20" goto :removeSelf
if not "%result%"=="0" goto :failed
if defined interactive pause
exit /b 0

:removeSelf
rem Keep deletion and exit on the same physical line. CMD cannot reopen itself after DEL.
(goto) 2>nul & del /f /q "%~f0" & if exist "%~f0" ("%ComSpec%" /d /c exit 1) else (if "%interactive%"=="1" pause & "%ComSpec%" /d /c exit 0)

:cleanupFailed
rd /s /q "%scratch%"
:failed
if defined interactive pause
exit /b 1

:reference
set "ref.%1=%framework%\%1.dll"
if exist "%framework%\%1.dll" exit /b 0
for /d %%D in ("%SystemRoot%\Microsoft.NET\assembly\GAC_MSIL\%1\v4.0_4.0.0.0__*") do set "ref.%1=%%~fD\%1.dll"
exit /b 0
*/
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO.Compression;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Cryptography.X509Certificates;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text.RegularExpressions;
using System.Text;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System;

static partial class Setup
{
    const string ReleaseAlias = "record-everything-release";
    const string ProjectRepo = "suyh1/record-everything";
    // The standalone download can check the project's public certificate offline.
    const string ProjectPin = "957a569d01ec5d417440268ee5918b7c115d1f682f34a2801132179f89b6f63d";

    static Dictionary<string, string> SigningValues(byte[] p12, string password, string pin)
    {
        if (password.Length == 0 || password.IndexOfAny(new char[] { '\0', '\r', '\n' }) >= 0)
            throw new InvalidDataException("The password file must contain one nonempty line.");
        var certificates = new X509Certificate2Collection();
        try
        {
            var flags = X509KeyStorageFlags.DefaultKeySet;
            if (Enum.IsDefined(typeof(X509KeyStorageFlags), "EphemeralKeySet"))
                flags = (X509KeyStorageFlags)Enum.Parse(typeof(X509KeyStorageFlags), "EphemeralKeySet");
            certificates.Import(p12, password, flags);
            var signers = certificates.Cast<X509Certificate2>().Where(c => c.HasPrivateKey).ToArray();
            if (signers.Length != 1)
                throw new InvalidDataException("Expected exactly one signing certificate with a private key.");
            var signer = signers[0];
            if (!String.IsNullOrEmpty(signer.FriendlyName) && signer.FriendlyName != ReleaseAlias)
                throw new InvalidDataException("The signing key has the wrong alias.");
            using (var sha = SHA256.Create())
            {
                var actual = BitConverter.ToString(sha.ComputeHash(signer.RawData)).Replace("-", "").ToLowerInvariant();
                if (actual != pin)
                    throw new InvalidDataException("The certificate does not match the public release fingerprint.");
            }
        }
        catch (CryptographicException)
        {
            throw new InvalidDataException("Cannot open the PKCS12 signing key. Check the key and its password file.");
        }
        finally
        {
            foreach (var certificate in certificates) certificate.Reset();
        }
        return new Dictionary<string, string>(StringComparer.Ordinal) {
            { "ANDROID_KEYSTORE_BASE64", Convert.ToBase64String(p12) }, { "ANDROID_KEY_ALIAS", ReleaseAlias },
            { "ANDROID_STORE_PASSWORD", password }, { "ANDROID_KEY_PASSWORD", password }
        };
    }

    static void Usage(bool recoveryOnly)
    {
        if (!recoveryOnly)
        {
            Console.WriteLine("set-android-secrets.cmd [--signing-directory DIR] [--backup-root DIR] [--verify-only]");
            Console.WriteLine("Defaults: signing files in Downloads, backups in %USERPROFILE%\\.record-everything-signing-backups.");
            Console.WriteLine("Optional: --fingerprint-path FILE, --repository OWNER/NAME");
        }
        Console.WriteLine("Restore offline: restore-android-signing.cmd --restore BACKUP.zip RECOVERY.key NEW_DIRECTORY");
    }

    static int Main(string[] args)
    {
        try
        {
            // Pass CMD arguments through the environment so a quoted Windows directory
            // ending in a backslash survives the native executable argument parser.
            int count;
            if (args.Length == 1 && Int32.TryParse(Environment.GetEnvironmentVariable("RECORD_SIGNING_ARGC"), out count))
            {
                Array.Resize(ref args, count + 1);
                for (int i = 1; i <= count; i++)
                    args[i] = Environment.GetEnvironmentVariable("RECORD_SIGNING_ARG_" + i);
            }
            string script = Path.GetFullPath(args[0]);
            bool recoveryOnly = String.Equals(Path.GetFileName(script), "restore-android-signing.cmd", StringComparison.OrdinalIgnoreCase);
            if (args.Length == 2 && (args[1] == "--help" || args[1] == "/?"))
            {
                Usage(recoveryOnly);
                return 0;
            }
            if (args.Length == 5 && args[1] == "--restore")
            {
                Restore(args[2], args[3], args[4]);
                return 0;
            }
            if (recoveryOnly)
            {
                Usage(true);
                return 1;
            }
            var options = new Dictionary<string, string>(StringComparer.Ordinal);
            bool verify = false;
            for (int i = 1; i < args.Length; i++)
            {
                string name = args[i];
                if (name == "--verify-only")
                {
                    verify = true;
                    continue;
                }
                if ((name != "--signing-directory" && name != "--backup-root" && name != "--fingerprint-path" && name != "--repository")
                    || ++i >= args.Length || String.IsNullOrWhiteSpace(args[i]) || args[i].StartsWith("--", StringComparison.Ordinal)
                    || options.ContainsKey(name))
                {
                    Usage(false);
                    return 1;
                }
                options.Add(name, args[i]);
            }
            var profile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
            string dir, root, repo, fingerprint;
            if (!options.TryGetValue("--signing-directory", out dir)) dir = Path.Combine(profile, "Downloads");
            if (!options.TryGetValue("--backup-root", out root)) root = Path.Combine(profile, ".record-everything-signing-backups");
            if (!options.TryGetValue("--repository", out repo)) repo = ProjectRepo;
            if (!Regex.IsMatch(repo, @"\A[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9][A-Za-z0-9._-]*\z"))
                throw new ArgumentException("Specify the repository as OWNER/NAME.");
            string pin;
            if (options.TryGetValue("--fingerprint-path", out fingerprint))
                pin = File.ReadAllText(fingerprint).Trim().ToLowerInvariant();
            else if (String.Equals(repo, ProjectRepo, StringComparison.OrdinalIgnoreCase))
                pin = ProjectPin;
            else
                throw new ArgumentException("Supply --fingerprint-path for a different repository.");
            if (!Regex.IsMatch(pin, @"\A[0-9a-f]{64}\z"))
                throw new InvalidDataException("The release fingerprint must be a SHA-256 hex digest.");

            byte[] original = File.ReadAllBytes(script);
            byte[] bytes = File.ReadAllBytes(Path.Combine(dir, ReleaseAlias + ".p12"));
            try
            {
                string password = File.ReadAllText(Path.Combine(dir, "keystore-password.txt"), new UTF8Encoding(false, true));
                password = Regex.Replace(password, @"(?:\r\n|[\r\n])\z", "");
                var values = SigningValues(bytes, password, pin);
                Console.WriteLine("Verified signing certificate SHA-256 " + pin + ".");
                if (verify) return 0;

                Configure(repo, script, Path.GetFullPath(dir), Path.GetFullPath(root), pin, values);
                if (!original.SequenceEqual(File.ReadAllBytes(script)))
                    throw new IOException("The local setup file changed. Keeping the replacement.");
                return 20; // CMD removes itself as its final command.
            }
            finally { Array.Clear(bytes, 0, bytes.Length); }
        }
        catch (Exception error)
        {
            Console.Error.WriteLine(error.Message);
            return 1;
        }
    }
}

static partial class Setup
{
    static readonly UTF8Encoding BackupEncoding = new UTF8Encoding(false, true);
    const string BackupP12 = "record-everything-release.p12";
    const string BackupAlias = "android-key-alias.txt";
    const string BackupPin = "android-release-cert.sha256";
    const string BackupCmd = "restore-android-signing.cmd";
    const string BackupKeyVersion = "Record Everything recovery v2";
    static readonly string[] BackupNames = {
        "ANDROID_KEYSTORE_BASE64", "ANDROID_STORE_PASSWORD", "ANDROID_KEY_ALIAS", "ANDROID_KEY_PASSWORD"
    };

    static bool BackupIsWindows { get { return Path.DirectorySeparatorChar == '\\'; } }

    [DllImport("libc", EntryPoint = "mkdir", SetLastError = true)]
    static extern int BackupMkdir(string path, uint mode);
    [DllImport("libc", EntryPoint = "chmod", SetLastError = true)]
    static extern int BackupChmod(string path, uint mode);

    static string BackupDigest(byte[] bytes)
    {
        using (var sha = SHA256.Create())
            return BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-", "").ToLowerInvariant();
    }

    static void CheckBackupPath(string path)
    {
        for (var dir = new DirectoryInfo(Path.GetFullPath(path)); dir != null; dir = dir.Parent)
        {
            if (dir.Exists && (dir.Attributes & FileAttributes.ReparsePoint) != 0)
                throw new IOException("Choose a backup or recovery location without junctions or symlinks.");
            string git = Path.Combine(dir.FullName, ".git");
            if (Directory.Exists(git) || File.Exists(git))
                throw new IOException("Choose a backup or recovery location outside a Git working tree.");
        }
    }

    [StructLayout(LayoutKind.Sequential)]
    struct BackupSecurityAttributes
    {
        public int Length;
        public IntPtr Descriptor;
        [MarshalAs(UnmanagedType.Bool)] public bool InheritHandle;
    }
    [DllImport("kernel32.dll", EntryPoint = "CreateDirectoryW", CharSet = CharSet.Unicode, ExactSpelling = true, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool BackupCreateDirectory(string path, ref BackupSecurityAttributes attributes);

    static DirectorySecurity BackupOwnerAcl()
    {
        using (var identity = WindowsIdentity.GetCurrent())
        {
            var owner = identity.User;
            if (owner == null) throw new IOException("Unable to determine the current Windows user.");
            var acl = new DirectorySecurity();
            acl.SetOwner(owner);
            acl.SetAccessRuleProtection(true, false);
            acl.AddAccessRule(new FileSystemAccessRule(owner, FileSystemRights.FullControl,
                InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit,
                PropagationFlags.None, AccessControlType.Allow));
            return acl;
        }
    }

    static void NewPrivateBackupDir(string path)
    {
        if (Directory.Exists(path) || File.Exists(path))
            throw new IOException("The private output directory already exists.");
        if (!BackupIsWindows)
        {
            if (BackupMkdir(path, 448) != 0) // 0700
                throw new IOException("Cannot create an owner-only backup or restore directory.");
            return;
        }
        // CreateDirectoryW both installs the protected DACL and rejects a name
        // that appeared concurrently. DirectoryInfo.Create silently adopts it.
        byte[] descriptor = BackupOwnerAcl().GetSecurityDescriptorBinaryForm();
        var pinned = GCHandle.Alloc(descriptor, GCHandleType.Pinned);
        try
        {
            var attributes = new BackupSecurityAttributes();
            attributes.Length = Marshal.SizeOf(typeof(BackupSecurityAttributes));
            attributes.Descriptor = pinned.AddrOfPinnedObject();
            if (!BackupCreateDirectory(path, ref attributes))
                throw new IOException("Cannot create an owner-only backup or restore directory (Win32 " +
                    Marshal.GetLastWin32Error().ToString(CultureInfo.InvariantCulture) + ").");
        }
        finally { pinned.Free(); }
    }

    static bool BackupMarkerMatches(string marker, string expected)
    {
        return File.Exists(marker) && (File.GetAttributes(marker) & FileAttributes.ReparsePoint) == 0
            && String.Equals(File.ReadAllText(marker, BackupEncoding), expected, StringComparison.Ordinal);
    }

    static void EnsureBackupParents(string root, string archives, string keys)
    {
        const string magic = "Record Everything signing backups v1";
        CheckBackupPath(archives);
        CheckBackupPath(keys);
        string marker = Path.Combine(root, ".record-everything-backup-v1");
        Directory.CreateDirectory(root);
        if (!BackupMarkerMatches(marker, magic))
        {
            if (File.Exists(marker) || Directory.Exists(archives) || Directory.Exists(keys))
                throw new IOException("This location already has unrelated backup directories. Choose a dedicated backup root.");
            WriteBackupFile(marker, BackupEncoding.GetBytes(magic));
        }

        foreach (string path in new string[] {archives, keys})
        {
            if (!Directory.Exists(path)) { NewPrivateBackupDir(path); continue; }
            // Only an established, marked backup layout may have its ACL refreshed.
            if (BackupIsWindows) new DirectoryInfo(path).SetAccessControl(BackupOwnerAcl());
            else if (BackupChmod(path, 448) != 0) throw new IOException("Cannot restrict the dedicated backup directory.");
        }
    }

    static void WriteBackupFile(string path, byte[] bytes)
    {
        var file = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None);
        try
        {
            using (file)
            {
                // All sensitive files are created inside an already private directory.
                if (!BackupIsWindows && BackupChmod(path, 384) != 0) // 0600
                    throw new IOException("Cannot restrict the output file to its owner.");
                file.Write(bytes, 0, bytes.Length);
                file.Flush(true);
            }
        }
        catch { File.Delete(path); throw; }
    }

    static void AddBackupEntry(ZipArchive zip, string name, byte[] data)
    {
        using (var stream = zip.CreateEntry(name, CompressionLevel.Optimal).Open())
            stream.Write(data, 0, data.Length);
    }

    static byte[] ReadBackupEntry(ZipArchive zip, string name)
    {
        var entry = zip.GetEntry(name);
        if (entry == null) throw new InvalidDataException("A required backup entry is missing.");
        using (var stream = entry.Open())
        using (var target = new MemoryStream()) { stream.CopyTo(target); return target.ToArray(); }
    }

    // The recovery key and archive can travel separately. Verify the complete ZIP
    // against the external receipt before parsing it or using its signing material.
    static Dictionary<string,string> ReadSigningBackup(string archive, string keyPath,
            string expectedPin, byte[] expectedScript, out byte[] p12)
    {
        string[] lines = File.ReadAllLines(keyPath, BackupEncoding);
        if (lines.Length != 3 || lines[0] != BackupKeyVersion || lines[1].Length != 64)
            throw new InvalidDataException("Invalid recovery key file.");
        byte[] archiveBytes = File.ReadAllBytes(archive);
        if (!String.Equals(lines[1], BackupDigest(archiveBytes), StringComparison.Ordinal))
            throw new InvalidDataException("The recovery key does not match the complete backup ZIP.");
        string password;
        byte[] encodedPassword = null;
        try
        {
            encodedPassword = Convert.FromBase64String(lines[2]);
            password = BackupEncoding.GetString(encodedPassword);
        }
        catch (FormatException) { throw new InvalidDataException("Invalid recovery key file."); }
        finally { if (encodedPassword != null) Array.Clear(encodedPassword, 0, encodedPassword.Length); }

        using (var memory = new MemoryStream(archiveBytes, false))
        using (var zip = new ZipArchive(memory, ZipArchiveMode.Read))
        {
            if (zip.Entries.Count != 4) throw new InvalidDataException("Incorrect backup entry count.");
            p12 = ReadBackupEntry(zip, BackupP12);
            string pin = BackupEncoding.GetString(ReadBackupEntry(zip, BackupPin));
            string alias = BackupEncoding.GetString(ReadBackupEntry(zip, BackupAlias));
            byte[] script = ReadBackupEntry(zip, BackupCmd);
            if (script.Length == 0 || (expectedScript != null && BackupDigest(script) != BackupDigest(expectedScript)))
                throw new InvalidDataException("The backup restore program did not round-trip.");
            if (expectedPin != null && !String.Equals(pin, expectedPin, StringComparison.Ordinal))
                throw new InvalidDataException("The backup certificate fingerprint differs from the source.");
            var values = SigningValues(p12, password, pin);
            if (!String.Equals(alias, values["ANDROID_KEY_ALIAS"], StringComparison.Ordinal))
                throw new InvalidDataException("The backup alias does not match the verified signing identity.");
            return values;
        }
    }

    public static void Backup(string root, string signingDir, string pin, Dictionary<string,string> values, string script)
    {
        if (String.IsNullOrWhiteSpace(root))
        {
            string profile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
            if (String.IsNullOrEmpty(profile)) throw new IOException("Cannot determine the user's backup directory.");
            root = Path.Combine(profile, ".record-everything-signing-backups");
        }
        root = Path.GetFullPath(root);
        string source = new DirectoryInfo(signingDir).FullName.TrimEnd(Path.DirectorySeparatorChar);
        var comparison = BackupIsWindows ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal;
        if (String.Equals(root.TrimEnd(Path.DirectorySeparatorChar), source, comparison) ||
            root.StartsWith(source + Path.DirectorySeparatorChar, comparison))
            throw new IOException("Choose a backup root outside the source signing directory.");
        if (values.Count != BackupNames.Length) throw new InvalidDataException("Expected four signing inputs.");
        foreach (string name in BackupNames)
            if (!values.ContainsKey(name) || values[name] == null) throw new InvalidDataException("Missing signing input.");

        string archives = Path.Combine(root, "archives"), keys = Path.Combine(root, "recovery-keys");
        EnsureBackupParents(root, archives, keys);
        string id = DateTime.UtcNow.ToString("yyyyMMdd'T'HHmmss'Z'", CultureInfo.InvariantCulture) + "-" + Guid.NewGuid().ToString("N");
        string run = Path.Combine(archives, id), archive = Path.Combine(run, "android-signing-backup.zip");
        string recoveryKey = Path.Combine(keys, id + ".key");
        NewPrivateBackupDir(run);
        bool finished = false;
        bool keyCreated = false;
        try
        {
            byte[] original = Convert.FromBase64String(values["ANDROID_KEYSTORE_BASE64"]);
            byte[] cmd = File.ReadAllBytes(script);
            using (var file = new FileStream(archive, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                using (var zip = new ZipArchive(file, ZipArchiveMode.Create, true))
                {
                    AddBackupEntry(zip, BackupP12, original);
                    AddBackupEntry(zip, BackupPin, BackupEncoding.GetBytes(pin));
                    AddBackupEntry(zip, BackupAlias, BackupEncoding.GetBytes(values["ANDROID_KEY_ALIAS"]));
                    AddBackupEntry(zip, BackupCmd, cmd);
                }
                file.Flush(true);
            }
            string hash = BackupDigest(File.ReadAllBytes(archive));
            byte[] password = BackupEncoding.GetBytes(values["ANDROID_STORE_PASSWORD"]);
            byte[] receipt = BackupEncoding.GetBytes(BackupKeyVersion + "\n" + hash + "\n" + Convert.ToBase64String(password) + "\n");
            try
            {
                WriteBackupFile(recoveryKey, receipt);
                keyCreated = true;
            }
            finally { Array.Clear(password, 0, password.Length); Array.Clear(receipt, 0, receipt.Length); }

            byte[] diskP12;
            var read = ReadSigningBackup(archive, recoveryKey, pin, cmd, out diskP12);
            foreach (string name in BackupNames)
                if (!String.Equals(values[name], read[name], StringComparison.Ordinal))
                    throw new InvalidDataException("A restored signing input did not exactly match its source.");
            finished = true;
            Console.WriteLine("Verified signing backup: " + archive);
            Console.WriteLine("Separate recovery key: " + recoveryKey);
        }
        finally
        {
            if (!finished)
            {
                if (keyCreated) File.Delete(recoveryKey);
                Directory.Delete(run, true);
            }
        }
    }

    public static void Restore(string archive, string keyPath, string output)
    {
        output = Path.GetFullPath(output);
        CheckBackupPath(output);
        if (File.Exists(output) || Directory.Exists(output))
            throw new IOException("Restore into a new directory; the destination already exists.");
        byte[] p12;
        var values = ReadSigningBackup(archive, keyPath, null, null, out p12);
        string parent = Path.GetDirectoryName(output);
        Directory.CreateDirectory(parent);
        string stage = Path.Combine(parent, ".record-restore-" + Guid.NewGuid().ToString("N"));
        NewPrivateBackupDir(stage);
        try
        {
            foreach (string name in BackupNames)
                WriteBackupFile(Path.Combine(stage, name + ".txt"), BackupEncoding.GetBytes(values[name]));
            WriteBackupFile(Path.Combine(stage, BackupP12), p12);
            WriteBackupFile(Path.Combine(stage, "keystore-password.txt"), BackupEncoding.GetBytes(values["ANDROID_STORE_PASSWORD"]));
            Directory.Move(stage, output);
        }
        finally { if (Directory.Exists(stage)) Directory.Delete(stage, true); }
        Console.WriteLine("Recovered four signing values in " + output);
    }
}

static partial class Setup
{
    const string GitSetupPath = "packaging/set-android-secrets.cmd";
    static readonly UTF8Encoding GitUtf8 = new UTF8Encoding(false, true);
    static readonly string[] GitSecretNames = {
        "ANDROID_KEYSTORE_BASE64", "ANDROID_KEY_ALIAS", "ANDROID_STORE_PASSWORD", "ANDROID_KEY_PASSWORD"
    };

    static string GitExecutable()
    {
        bool windows = Path.DirectorySeparatorChar == '\\';
        foreach (string entry in (Environment.GetEnvironmentVariable("PATH") ?? "").Split(Path.PathSeparator))
        {
            string directory = entry.Trim().Trim('"');
            if (directory.Length == 0 || !Path.IsPathRooted(directory)) continue;
            string executable = Path.Combine(directory, windows ? "gh.exe" : "gh");
            if (File.Exists(executable)) return executable;
        }
        throw new InvalidOperationException("GitHub CLI was not found on PATH. Install gh and sign in with gh auth login.");
    }

    // Every token is fixed, a validated repository name, or a URI-escaped API path.
    // Both output pipes are drained while stdin is being written. Never print gh output:
    // credential helpers and debug settings can place sensitive diagnostics in either pipe.
    static string GitRun(string executable, string step, string[] tokens, string input, bool allowNotFound)
    {
        var start = new ProcessStartInfo(executable, String.Join(" ", tokens)) {
            UseShellExecute = false, CreateNoWindow = true, RedirectStandardInput = true,
            RedirectStandardOutput = true, RedirectStandardError = true,
            StandardOutputEncoding = GitUtf8, StandardErrorEncoding = GitUtf8
        };
        start.EnvironmentVariables["GH_PROMPT_DISABLED"] = "1";
        using (var child = new Process())
        {
            child.StartInfo = start;
            // Framework creates its redirected stdin writer with Console.InputEncoding and
            // immediately enables AutoFlush. A user-selected Unicode code page can emit a BOM
            // before we ever obtain the raw pipe. Use a BOM-free encoding for that case.
            Encoding previous = Console.InputEncoding;
            bool resetEncoding = previous.GetPreamble().Length != 0;
            try
            {
                if (resetEncoding) Console.InputEncoding = GitUtf8;
                child.Start();
            }
            finally
            {
                if (resetEncoding) Console.InputEncoding = previous;
            }
            Task<string> output = child.StandardOutput.ReadToEndAsync();
            Task<string> errors = child.StandardError.ReadToEndAsync();
            using (Stream pipe = child.StandardInput.BaseStream)
            {
                if (input != null)
                {
                    byte[] bytes = GitUtf8.GetBytes(input);
                    try { pipe.Write(bytes, 0, bytes.Length); }
                    finally { Array.Clear(bytes, 0, bytes.Length); }
                }
            }
            child.WaitForExit();
            Task.WaitAll(output, errors);
            if (child.ExitCode == 0) return output.Result;
            if (allowNotFound && errors.Result.IndexOf("(HTTP 404)", StringComparison.Ordinal) >= 0) return null;
            throw new InvalidOperationException("gh failed during " + step + " (exit " + child.ExitCode + ").");
        }
    }

    static object GitJson(string executable, string endpoint, bool allowNotFound)
    {
        string raw = GitRun(executable, "reading repository metadata",
            new[] { "api", "--hostname", "github.com", endpoint }, null, allowNotFound);
        return raw == null ? null : GitParse(raw);
    }

    static object GitParse(string raw)
    {
        try
        {
            object parsed = new JavaScriptSerializer().DeserializeObject(raw);
            if (parsed != null) return parsed;
        }
        catch (ArgumentException) { }
        catch (InvalidOperationException) { }
        throw new InvalidDataException("GitHub returned an invalid API response.");
    }

    static Dictionary<string, object> GitObject(object value)
    {
        var obj = value as Dictionary<string, object>;
        if (obj == null) throw new InvalidDataException("GitHub returned an unexpected API object.");
        return obj;
    }

    static object GitField(object obj, string name)
    {
        object value;
        return GitObject(obj).TryGetValue(name, out value) ? value : null;
    }

    static string GitText(object obj, string name) { return GitField(obj, name) as string; }

    static object GitSingle(object value)
    {
        var items = value as object[];
        return items != null && items.Length == 1 ? items[0] : null;
    }

    static bool GitIsHash(string value)
    {
        return value != null && Regex.IsMatch(value, @"\A[a-f0-9]{40}([a-f0-9]{24})?\z");
    }

    static string GitHex(byte[] bytes) { return BitConverter.ToString(bytes).Replace("-", "").ToLowerInvariant(); }

    static string GitScriptDigest(byte[] source)
    {
        string lf = GitUtf8.GetString(source).Replace("\r\n", "\n");
        using (SHA256 hash = SHA256.Create()) return GitHex(hash.ComputeHash(GitUtf8.GetBytes(lf)));
    }

    static string GitBranch(string executable, string root)
    {
        string branch = GitText(GitJson(executable, root, false), "default_branch");
        if (String.IsNullOrWhiteSpace(branch) || Regex.IsMatch(branch, @"[\x00-\x20\x7f]"))
            throw new InvalidDataException("Cannot identify the repository default branch.");
        return branch;
    }

    static string GitCheckBlob(object file, string digest)
    {
        string sha = GitText(file, "sha");
        string content = GitText(file, "content");
        if (GitText(file, "type") != "file" || GitText(file, "path") != GitSetupPath ||
            GitText(file, "encoding") != "base64" || !GitIsHash(sha) || String.IsNullOrEmpty(content))
            throw new InvalidDataException("GitHub did not return the expected setup file and blob SHA.");
        byte[] bytes = Convert.FromBase64String(content);
        if (GitScriptDigest(bytes) != digest)
            throw new InvalidOperationException("The local and remote setup scripts differ. Download the current script and retry.");
        byte[] header = Encoding.ASCII.GetBytes("blob " + bytes.Length.ToString(CultureInfo.InvariantCulture) + "\0");
        using (HashAlgorithm hash = sha.Length == 40 ? (HashAlgorithm)SHA1.Create() : SHA256.Create())
        {
            hash.TransformBlock(header, 0, header.Length, header, 0);
            hash.TransformFinalBlock(bytes, 0, bytes.Length);
            if (GitHex(hash.Hash) != sha) throw new InvalidDataException("The returned script did not match its Git blob SHA.");
        }
        return sha;
    }

    sealed class GitCleanup
    {
        public string Blob;
        public string Commit;
    }

    static GitCleanup GitCleanupState(string executable, string root, string branch, string digest, string message)
    {
        string target = root + "/contents/" + GitSetupPath;
        string reference = Uri.EscapeDataString(branch);
        object file = GitJson(executable, target + "?ref=" + reference, true);
        if (file != null) return new GitCleanup { Blob = GitCheckBlob(file, digest) };

        // A 404 may be unrelated to us. Require the latest change to this path on the
        // default branch to be our single-file deletion, with the matching parent blob.
        object change = GitSingle(GitJson(executable, root + "/commits?sha=" + reference +
            "&path=" + Uri.EscapeDataString(GitSetupPath) + "&per_page=1", false));
        string revision = change == null ? null : GitText(change, "sha");
        if (!GitIsHash(revision)) throw new InvalidOperationException("Cannot confirm the deletion of the missing setup script.");
        object commit = GitJson(executable, root + "/commits/" + revision, false);
        object removed = GitSingle(GitField(commit, "files"));
        object parent = GitSingle(GitField(commit, "parents"));
        string parentSha = parent == null ? null : GitText(parent, "sha");
        if (GitText(commit, "sha") != revision || GitText(GitField(commit, "commit"), "message") != message ||
            removed == null || GitText(removed, "filename") != GitSetupPath || GitText(removed, "status") != "removed" ||
            !GitIsHash(parentSha))
            throw new InvalidOperationException("The last change to the missing script was not its expected cleanup commit.");
        string previousSha = GitCheckBlob(GitJson(executable, target + "?ref=" + parentSha, false), digest);
        if (previousSha != GitText(removed, "sha")) throw new InvalidDataException("The deleted blob did not match its parent revision.");
        return new GitCleanup { Commit = revision };
    }

    static void Configure(string repo, string script, string signingDir, string backupRoot, string pin, Dictionary<string, string> values)
    {
        if (repo == null || !Regex.IsMatch(repo, @"\A[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9][A-Za-z0-9._-]*\z"))
            throw new ArgumentException("Use a GitHub repository in OWNER/REPOSITORY form.");
        foreach (string name in GitSecretNames)
        {
            string value;
            if (!values.TryGetValue(name, out value) || String.IsNullOrEmpty(value))
                throw new ArgumentException("Missing signing data for " + name + ".");
        }
        string executable = GitExecutable();
        string root = "repos/" + repo;
        GitRun(executable, "GitHub authentication", new[] { "auth", "status", "--hostname", "github.com" }, null, false);
        GitRun(executable, "checking Actions secrets access", new[] {
            "api", "--hostname", "github.com", "--silent", root + "/actions/secrets/public-key" }, null, false);
        string digest = GitScriptDigest(File.ReadAllBytes(script));
        string branch = GitBranch(executable, root);
        string message = "Remove one-time Android signing setup (" + digest + ")";
        GitCleanup state = GitCleanupState(executable, root, branch, digest, message);

        Backup(backupRoot, signingDir, pin, values, script);
        foreach (string name in GitSecretNames)
        {
            GitRun(executable, "setting " + name, new[] { "secret", "set", name, "--repo", "github.com/" + repo }, values[name], false);
            Console.WriteLine("Configured " + name + ".");
        }

        if (GitBranch(executable, root) != branch) throw new InvalidOperationException("The default branch changed during setup.");
        string revision;
        if (state.Commit != null)
        {
            revision = GitCleanupState(executable, root, branch, digest, message).Commit;
            if (revision != state.Commit) throw new InvalidOperationException("The remote script changed during cleanup.");
        }
        else
        {
            string body = new JavaScriptSerializer().Serialize(new Dictionary<string, string> {
                { "message", message }, { "sha", state.Blob }, { "branch", branch }
            });
            string result = GitRun(executable, "committing deletion of the setup script", new[] {
                "api", "--hostname", "github.com", "--method", "DELETE", "--input", "-", root + "/contents/" + GitSetupPath
            }, body, false);
            var response = GitObject(GitParse(result));
            object content;
            revision = GitText(GitField(response, "commit"), "sha");
            if (!GitIsHash(revision) || !response.TryGetValue("content", out content) || content != null)
                throw new InvalidDataException("GitHub did not confirm the deletion commit.");
        }
        Console.WriteLine("Configured four secrets and confirmed cleanup commit " + revision + " on " + repo + " (" + branch + ").");
    }
}
