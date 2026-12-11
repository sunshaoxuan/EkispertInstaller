using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using Renci.SshNet;
using Renci.SshNet.Common;

namespace Ekispert.Setup
{
    public sealed class UnattendedSsh : IDisposable
    {
        private readonly SshClient client;

        public UnattendedSsh(string host, int port, string user, string password,
            string keyType, string fingerprint)
        {
            var keyboard = new KeyboardInteractiveAuthenticationMethod(user);
            keyboard.AuthenticationPrompt += (_, args) =>
            {
                if (args.Prompts.Count() == 1)
                {
                    var prompt = args.Prompts.Single();
                    if (!prompt.IsEchoed && Regex.IsMatch(prompt.Request, @"\bpassword:\s*$",
                        RegexOptions.IgnoreCase | RegexOptions.CultureInvariant))
                        prompt.Response = password;
                }
            };
            var connection = new ConnectionInfo(host, port, user,
                new PasswordAuthenticationMethod(user, password), keyboard)
            {
                Timeout = TimeSpan.FromSeconds(20)
            };
            var accepted = keyType == "ssh-rsa"
                ? new[] { "rsa-sha2-512", "rsa-sha2-256" } : new[] { keyType };
            foreach (string algorithm in connection.HostKeyAlgorithms.Keys.ToArray())
                if (!accepted.Contains(algorithm))
                    connection.HostKeyAlgorithms.Remove(algorithm);
            if (connection.HostKeyAlgorithms.Count == 0)
                throw new InvalidOperationException("Unsupported pinned SSH host key type.");
            client = new SshClient(connection);
            client.HostKeyReceived += (_, args) => args.CanTrust =
                string.Equals("SHA256:" + args.FingerPrintSHA256, fingerprint, StringComparison.Ordinal);
            try { client.Connect(); }
            catch { client.Dispose(); throw; }
        }

        public void RunUserCommand(string command)
        {
            using var operation = client.CreateCommand(command);
            operation.CommandTimeout = TimeSpan.FromSeconds(30);
            operation.Execute();
            if (operation.ExitStatus != 0)
                throw new InvalidOperationException("SSH public-key registration failed.");
        }

        public void RunSuCommand(string password, string script)
        {
            var deadline = TimeSpan.FromMinutes(15);
            string token = Guid.NewGuid().ToString("N");
            string start = "EKISPERT_SU_" + token;
            string payload = Convert.ToBase64String(Encoding.UTF8.GetBytes(script));
            var modes = new Dictionary<TerminalModes, uint> { [TerminalModes.ECHO] = 0 };
            using var shell = client.CreateShellStream("dumb", 100, 24, 800, 600, 8192, modes);
            int closed = 0;
            shell.Closed += (_, _) => Interlocked.Exchange(ref closed, 1);
            shell.WriteLine("unset PROMPT_COMMAND; PS1=''; PS2=''; stty -echo && printf '\\n%s%s\\n' EKISPERT_ SU_" + token);
            if (shell.Expect(new Regex(@"(?:^|\r?\n)" + start + @"\r?\n"),
                    TimeSpan.FromSeconds(20)) is null)
                throw new InvalidOperationException("Unable to open a protected su terminal.");
            shell.WriteLine("payload=''");
            for (int offset = 0; offset < payload.Length; offset += 1000)
                shell.WriteLine("payload=$payload" + "'" +
                    payload.Substring(offset, Math.Min(1000, payload.Length - offset)) + "'");
            shell.WriteLine("if LC_ALL=C su - root -c \"printf %s '$payload' | base64 -d | /bin/bash\"; " +
                "then result=0; else result=$?; fi; printf '\\n%s%s:%s\\n' EKISPERT_ DONE_" +
                token + " \"$result\"");
            var handshake = new Regex(@"(?:^|\r?\n)(?:Password:[ \t]*|EKISPERT_DONE_" + token + @":\d+\r?\n)");
            var ready = shell.Expect(handshake, TimeSpan.FromSeconds(20));
            if (ready is null)
                throw new InvalidOperationException("The expected su prompt did not appear.");
            if (!ready.EndsWith("\n", StringComparison.Ordinal))
            {
                shell.WriteLine(password);
                ready = null;
            }
            var done = new Regex(@"(?:^|\r?\n)EKISPERT_DONE_" + token + @":(?<status>\d+)\r?\n");
            var output = ready;
            var end = DateTime.UtcNow + deadline;
            while (output is null && Volatile.Read(ref closed) == 0 && DateTime.UtcNow < end)
                output = shell.Expect(done, TimeSpan.FromSeconds(2));
            output ??= shell.Expect(done, TimeSpan.Zero);
            if (output is null || !done.Match(output).Groups["status"].Value.Equals("0", StringComparison.Ordinal))
                throw new InvalidOperationException("The su operation failed or exceeded its time limit. Check the server deployment log.");
        }

        public void Dispose() => client.Dispose();
    }
}
