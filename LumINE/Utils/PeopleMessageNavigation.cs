using System;
using System.Collections.Generic;
using System.Linq;
using Windows.Security.Cryptography;
using Windows.Security.Cryptography.Core;
using Windows.Storage;
using LumINE.Services;

namespace LumINE.Utils
{
    // People receives an opaque per-account ID, never a token or a phone number.
    // Only IDs actually published by the contact sync can open a conversation.
    public static class PeopleMessageNavigation
    {
        private const string Prefix = "peopleMessage.route.";
        public static string RemoteId(string account, string mid)
        {
            var bytes = CryptographicBuffer.ConvertStringToBinary(account + "\n" + mid, BinaryStringEncoding.Utf8);
            var hash = HashAlgorithmProvider.OpenAlgorithm(HashAlgorithmNames.Sha256).HashData(bytes);
            return "lumine-" + CryptographicBuffer.EncodeToHexString(hash);
        }
        public static void Register(string account, string mid)
        {
            ApplicationData.Current.LocalSettings.Values[Prefix + RemoteId(account, mid)] = NotificationRoute.Encode(account, mid);
        }
        public static void Retain(string account, IEnumerable<string> mids)
        {
            var keep = new HashSet<string>(mids.Select(mid => Prefix + RemoteId(account, mid)), StringComparer.Ordinal);
            var values = ApplicationData.Current.LocalSettings.Values;
            foreach (var key in values.Keys.Where(k => k.StartsWith(Prefix, StringComparison.Ordinal)).ToList())
            {
                var route = NotificationRoute.Parse(values[key] as string);
                if (route != null && route.AccountId == account && !keep.Contains(key)) values.Remove(key);
            }
        }
        public static string Resolve(Uri uri)
        {
            if (uri == null || !uri.IsAbsoluteUri || !uri.Scheme.Equals("ms-ipmessaging", StringComparison.OrdinalIgnoreCase)) return null;
            try
            {
                string payload = uri.OriginalString.Substring(uri.OriginalString.IndexOf(':') + 1);
                if (payload.Length > 2048 || payload.Contains("#")) return null;
                string id;
                int query = payload.IndexOf('?');
                if (query >= 0)
                {
                    // Some People versions pass the annotation ID in the query.
                    id = null;
                    foreach (string field in payload.Substring(query + 1).Split('&'))
                    {
                        int equals = field.IndexOf('=');
                        string key = equals < 0 ? "remoteId" : Uri.UnescapeDataString(field.Substring(0, equals));
                        if (!key.Equals("remoteId", StringComparison.OrdinalIgnoreCase) && !key.Equals("contactRemoteIds", StringComparison.OrdinalIgnoreCase)) continue;
                        if (id != null) return null;
                        id = Uri.UnescapeDataString(equals < 0 ? field : field.Substring(equals + 1));
                    }
                }
                else id = Uri.UnescapeDataString(payload.StartsWith("//", StringComparison.Ordinal) ? payload.Substring(2).TrimEnd('/') : payload);
                if (id == null || id.Length != 71 || !id.StartsWith("lumine-", StringComparison.Ordinal)) return null;
                foreach (char c in id.Substring(7)) if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))) return null;
                string arguments = ApplicationData.Current.LocalSettings.Values[Prefix + id] as string;
                var route = NotificationRoute.Parse(arguments);
                if (route == null || route.ChatId[0] != 'u' || !AppSettings.PeopleSyncEnabled(route.AccountId)) return null;
                return arguments;
            }
            catch (ArgumentException) { return null; }
            catch (UriFormatException) { return null; }
        }
    }
}
