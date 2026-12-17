using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Text;
using System.Windows.Forms;

[assembly: AssemblyTitle("Installer Wifi Meilleur Signal")]
[assembly: AssemblyProduct("Installer Wifi Meilleur Signal")]
[assembly: AssemblyDescription("Installe le contrôleur système de sélection du meilleur signal Wi-Fi.")]
[assembly: AssemblyCompany("Alfly-Alyx")]
[assembly: AssemblyVersion("1.3.0.0")]
[assembly: AssemblyFileVersion("1.3.0.0")]

internal static class InstallerWifiMeilleurSignal
{
    private static readonly string[] PayloadFiles =
    {
        "Installer_WiFi_Meilleur_Signal.cmd",
        "installer.ps1",
        "wifi_meilleur_signal.ps1",
        "configuration.json",
        "desinstaller.ps1",
        "Desinstaller_WiFi_Meilleur_Signal.cmd",
        "LISEZ_MOI.txt",
        "icone_wifi.ico"
    };

    [STAThread]
    private static int Main(string[] arguments)
    {
        bool quiet = Array.Exists(arguments, delegate(string argument)
        {
            return string.Equals(argument, "/quiet", StringComparison.OrdinalIgnoreCase) ||
                   string.Equals(argument, "-quiet", StringComparison.OrdinalIgnoreCase);
        });
        // Program Files et non le dossier temporaire : un programme sans droits
        // administrateur ne peut pas y modifier les scripts avant leur exécution.
        string temporaryDirectory = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
            "WiFiMeilleurSignal_" + Guid.NewGuid().ToString("N"));

        try
        {
            Directory.CreateDirectory(temporaryDirectory);
            Assembly assembly = Assembly.GetExecutingAssembly();

            foreach (string fileName in PayloadFiles)
            {
                string resourceName = "payload." + fileName;
                string destinationPath = Path.Combine(temporaryDirectory, fileName);
                using (Stream input = assembly.GetManifestResourceStream(resourceName))
                {
                    if (input == null)
                    {
                        throw new InvalidOperationException("Ressource manquante : " + fileName);
                    }
                    using (FileStream output = File.Create(destinationPath))
                    {
                        input.CopyTo(output);
                    }
                }
            }

            string powershellPath = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.System),
                @"WindowsPowerShell\v1.0\powershell.exe");
            string installerPath = Path.Combine(temporaryDirectory, "installer.ps1");

            ProcessStartInfo startInfo = new ProcessStartInfo
            {
                FileName = powershellPath,
                Arguments = "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"" +
                            installerPath.Replace("\"", "\\\"") + "\" -Elevated",
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8,
                StandardErrorEncoding = Encoding.UTF8,
                WorkingDirectory = temporaryDirectory
            };

            StringBuilder outputText = new StringBuilder();
            StringBuilder errorText = new StringBuilder();
            using (Process process = new Process())
            {
                process.StartInfo = startInfo;
                process.OutputDataReceived += delegate(object sender, DataReceivedEventArgs eventArgs)
                {
                    if (eventArgs.Data != null) outputText.AppendLine(eventArgs.Data);
                };
                process.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs eventArgs)
                {
                    if (eventArgs.Data != null) errorText.AppendLine(eventArgs.Data);
                };

                process.Start();
                process.BeginOutputReadLine();
                process.BeginErrorReadLine();
                process.WaitForExit();

                if (process.ExitCode != 0)
                {
                    string details = errorText.Length > 0 ? errorText.ToString() : outputText.ToString();
                    if (details.Length > 3500) details = details.Substring(details.Length - 3500);
                    if (!quiet)
                    {
                        MessageBox.Show(
                            "L’installation n’a pas pu être terminée (code " + process.ExitCode + ").\r\n\r\n" +
                            "Détails :\r\n" + details,
                            "Installer Wifi Meilleur Signal — Installation impossible",
                            MessageBoxButtons.OK,
                            MessageBoxIcon.Error);
                    }
                    return process.ExitCode;
                }
            }

            if (!quiet)
            {
                MessageBox.Show(
                    "Installation terminée pour tout le PC.",
                    "Installer Wifi Meilleur Signal",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Information);
            }
            return 0;
        }
        catch (Exception exception)
        {
            if (!quiet)
            {
                MessageBox.Show(
                    "L’installation n’a pas pu être terminée.\r\n\r\nDétails :\r\n" + exception.Message,
                    "Installer Wifi Meilleur Signal — Installation impossible",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error);
            }
            return 1;
        }
        finally
        {
            try
            {
                if (Directory.Exists(temporaryDirectory) &&
                    Path.GetFileName(temporaryDirectory).StartsWith("WiFiMeilleurSignal_", StringComparison.Ordinal))
                {
                    Directory.Delete(temporaryDirectory, true);
                }
            }
            catch
            {
            }
        }
    }
}
