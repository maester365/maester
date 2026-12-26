using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Security.Cryptography.X509Certificates;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Identity.Client;

namespace Maester.Auth
{
    /// <summary>
    /// Gets access tokens for the services Maester reads over REST. Tokens are cached in memory for the
    /// process only, per client and authority, and never written to disk.
    /// </summary>
    public static class MtTokenBroker
    {
        private static readonly ConcurrentDictionary<string, IPublicClientApplication> PublicClients =
            new ConcurrentDictionary<string, IPublicClientApplication>(StringComparer.OrdinalIgnoreCase);

        private static readonly ConcurrentDictionary<string, IConfidentialClientApplication> ConfidentialClients =
            new ConcurrentDictionary<string, IConfidentialClientApplication>(StringComparer.OrdinalIgnoreCase);

        // Device codes are valid for about 15 minutes; give the user all of it.
        private static readonly TimeSpan SignInTimeout = TimeSpan.FromMinutes(15);

        /// <summary>
        /// Signs a user in, silently when this process already holds a token for the client, otherwise in the
        /// system browser (interactive) or with a device code. The device code message is written to the
        /// console's error stream, so it shows whatever the output is piped to.
        /// </summary>
        public static Dictionary<string, string> AcquireUserToken(string clientId, string authority, string[] scopes, bool useDeviceCode, string loginHint)
        {
            IPublicClientApplication app = PublicClients.GetOrAdd(clientId + "|" + authority, _ =>
                PublicClientApplicationBuilder.Create(clientId)
                    .WithAuthority(authority)
                    .WithRedirectUri("http://localhost")
                    .Build());

            return Run(async cancel =>
            {
                IEnumerable<IAccount> accounts = await app.GetAccountsAsync().ConfigureAwait(false);
                foreach (IAccount account in accounts)
                {
                    if (!string.IsNullOrEmpty(loginHint) && !string.Equals(account.Username, loginHint, StringComparison.OrdinalIgnoreCase))
                    {
                        continue;
                    }
                    try
                    {
                        return await app.AcquireTokenSilent(scopes, account).ExecuteAsync(cancel).ConfigureAwait(false);
                    }
                    catch (MsalUiRequiredException)
                    {
                        break;
                    }
                }

                if (useDeviceCode)
                {
                    return await app.AcquireTokenWithDeviceCode(scopes, code =>
                    {
                        Console.Error.WriteLine(code.Message);
                        return Task.CompletedTask;
                    }).ExecuteAsync(cancel).ConfigureAwait(false);
                }

                AcquireTokenInteractiveParameterBuilder interactive = app.AcquireTokenInteractive(scopes)
                    .WithUseEmbeddedWebView(false);
                if (!string.IsNullOrEmpty(loginHint))
                {
                    interactive = interactive.WithLoginHint(loginHint);
                }
                return await interactive.ExecuteAsync(cancel).ConfigureAwait(false);
            });
        }

        /// <summary>Gets an app-only token with a certificate that holds its private key.</summary>
        public static Dictionary<string, string> AcquireAppTokenWithCertificate(string clientId, string authority, string[] scopes, X509Certificate2 certificate)
        {
            if (certificate == null || !certificate.HasPrivateKey)
            {
                throw new ArgumentException("The certificate must include its private key.", nameof(certificate));
            }
            string key = clientId + "|" + authority + "|" + certificate.Thumbprint;
            IConfidentialClientApplication app = ConfidentialClients.GetOrAdd(key, _ =>
                ConfidentialClientApplicationBuilder.Create(clientId)
                    .WithAuthority(authority)
                    .WithCertificate(certificate, true)
                    .Build());
            return Run(cancel => app.AcquireTokenForClient(scopes).ExecuteAsync(cancel));
        }

        /// <summary>Forgets every account and token this process holds.</summary>
        public static void Clear()
        {
            PublicClients.Clear();
            ConfidentialClients.Clear();
        }

        private static Dictionary<string, string> Run(Func<CancellationToken, Task<AuthenticationResult>> acquire)
        {
            using (CancellationTokenSource cancel = new CancellationTokenSource(SignInTimeout))
            {
                // On the thread pool, so a caller with a synchronization context cannot deadlock the await.
                AuthenticationResult result = Task.Run(() => acquire(cancel.Token)).GetAwaiter().GetResult();
                return new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
                {
                    ["AccessToken"] = result.AccessToken,
                    ["ExpiresOn"] = result.ExpiresOn.ToUnixTimeSeconds().ToString(System.Globalization.CultureInfo.InvariantCulture),
                    ["TenantId"] = result.TenantId ?? string.Empty,
                    ["Account"] = result.Account != null ? result.Account.Username ?? string.Empty : string.Empty,
                };
            }
        }
    }
}
