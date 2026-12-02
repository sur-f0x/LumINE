using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Windows.ApplicationModel.Contacts;
using Windows.Security.Cryptography;
using Windows.Security.Cryptography.Core;
using Windows.Storage;
using Windows.Storage.Streams;

namespace LumINE.Services.Vyline
{
    public static class PeopleContactSync
    {
        private static readonly SemaphoreSlim Gate = new SemaphoreSlim(1, 1);
        private static readonly Dictionary<string, DateTimeOffset> Attempts = new Dictionary<string, DateTimeOffset>(StringComparer.Ordinal);
        private static readonly Dictionary<string, int> Versions = new Dictionary<string, int>(StringComparer.Ordinal);
        private static readonly object State = new object();

        public static bool IsEnabled(string account) { return !string.IsNullOrEmpty(account) && AppSettings.PeopleSyncEnabled(account); }
        public static bool HasManagedContacts(string account) { return !string.IsNullOrEmpty(account) && ApplicationData.Current.LocalSettings.Values.ContainsKey("peopleSync.list." + account); }
        public static string Status(string account)
        {
            if (string.IsNullOrEmpty(account)) return "ログイン後に設定できます。";
            var value = ApplicationData.Current.LocalSettings.Values["peopleSync.status." + account] as string;
            return value ?? (IsEnabled(account) ? "Peopleへの同期がオンです。" : "Peopleへの同期はオフです。");
        }
        private static int Version(string account) { lock (State) { int n; return Versions.TryGetValue(account, out n) ? n : 0; } }
        private static int Invalidate(string account) { lock (State) { int n = Version(account) + 1; Versions[account] = n; return n; } }
        private static void SetStatus(string account, string text) { ApplicationData.Current.LocalSettings.Values["peopleSync.status." + account] = text; }
        private static void Check(LineSession session, int version)
        {
            if (!IsEnabled(session.AccountId) || Version(session.AccountId) != version || !object.ReferenceEquals(session, SessionManager.Current) || session.Disabled) throw new OperationCanceledException();
        }
        private static string ListName(string account)
        {
            var hash = HashAlgorithmProvider.OpenAlgorithm(HashAlgorithmNames.Sha256).HashData(CryptographicBuffer.ConvertStringToBinary(account, BinaryStringEncoding.Utf8));
            return "LumINE - LINE (" + CryptographicBuffer.EncodeToHexString(hash).Substring(0, 12) + ")";
        }
        private static async Task<ContactStore> StoreAsync()
        {
            var store = await ContactManager.RequestStoreAsync(ContactStoreAccessType.AppContactsReadWrite);
            if (store == null) throw new UnauthorizedAccessException("Windowsの連絡先アクセスを許可してください。プライバシー設定の「連絡先」も確認してください。");
            return store;
        }

        private static async Task<ContactAnnotationStore> AnnotationStoreAsync()
        {
            var store = await ContactManager.RequestAnnotationStoreAsync(ContactAnnotationStoreAccessType.AppAnnotationsReadWrite);
            if (store == null) throw new UnauthorizedAccessException("Peopleのメッセージ送信ボタンを登録できませんでした。Windowsの連絡先アクセスを確認してください。");
            return store;
        }

        private static async Task<ContactAnnotationList> AnnotationListAsync(ContactAnnotationStore store, string account)
        {
            string key = "peopleSync.annotations." + account;
            string id = ApplicationData.Current.LocalSettings.Values[key] as string;
            var lists = await store.FindAnnotationListsAsync();
            var list = lists.FirstOrDefault(item => item.Id == id);
            if (list == null)
            {
                list = await store.CreateAnnotationListAsync();
                ApplicationData.Current.LocalSettings.Values[key] = list.Id;
            }
            return list;
        }

        public static async Task SetEnabledAsync(LineSession session, bool enabled)
        {
            if (session == null) throw new InvalidOperationException("ログインしてください。");
            string account = session.AccountId;
            int version = Invalidate(account);
            if (!enabled) AppSettings.SetPeopleSyncEnabled(account, false);
            await Gate.WaitAsync();
            try
            {
                if (Version(account) != version) return;
                var store = await StoreAsync();
                if (Version(account) != version) return;
                if (enabled)
                {
                    if (!object.ReferenceEquals(session, SessionManager.Current) || session.Disabled) throw new OperationCanceledException();
                    AppSettings.SetPeopleSyncEnabled(account, true);
                    await SyncCoreAsync(session, store, version);
                }
                else
                {
                    await RemoveListAsync(store, account);
                    SetStatus(account, "同期をオフにし、LumINEが同期した連絡先をPeopleから削除しました。");
                }
            }
            catch (Exception ex) { SetStatus(account, "People同期: " + ex.Message); throw; }
            finally { Gate.Release(); }
        }

        public static async Task SyncNowAsync(LineSession session)
        {
            if (session == null || !IsEnabled(session.AccountId)) return;
            int version = Version(session.AccountId);
            await Gate.WaitAsync();
            try { Check(session, version); await SyncCoreAsync(session, await StoreAsync(), version); }
            catch (Exception ex) { SetStatus(session.AccountId, "People同期に失敗しました: " + ex.Message); throw; }
            finally { Gate.Release(); }
        }

        // Called by the foreground roster, never by background notifications.
        // Coalesce repeated roster refreshes and don't block opening a chat.
        public static async Task RefreshIfEnabledAsync(LineSession session)
        {
            if (session == null || !IsEnabled(session.AccountId) || !BackgroundNotifications.IsForeground) return;
            lock (State)
            {
                DateTimeOffset previous;
                if (Attempts.TryGetValue(session.AccountId, out previous) && DateTimeOffset.UtcNow - previous < TimeSpan.FromMinutes(10)) return;
                Attempts[session.AccountId] = DateTimeOffset.UtcNow;
            }
            try { await SyncNowAsync(session); }
            catch (OperationCanceledException) { }
            catch (Exception ex) { SetStatus(session.AccountId, "People同期に失敗しました: " + ex.Message); LumINE.Utils.CrashDiagnostics.Record("People.Sync", ex); }
        }

        private static async Task SyncCoreAsync(LineSession session, ContactStore store, int version)
        {
            Check(session, version);
            string account = session.AccountId;
            lock (State) Attempts[account] = DateTimeOffset.UtcNow;
            SetStatus(account, "友だちをPeopleに同期しています…");
            var mids = PeopleContactPolicy.FriendIds(await session.Talk.GetAllContactIdsAsync(true), session.Mid);
            Check(session, version);
            var friends = PeopleContactPolicy.Snapshot(mids, await session.Talk.GetContactsAsync(mids));
            Check(session, version);
            var annotationStore = await AnnotationStoreAsync();
            Check(session, version);
            var annotations = await AnnotationListAsync(annotationStore, account);
            Check(session, version);
            var oldAnnotations = await annotations.FindAnnotationsAsync();
            Check(session, version);
            var byRemoteId = oldAnnotations.Where(a => !string.IsNullOrEmpty(a.RemoteId))
                .GroupBy(a => a.RemoteId, StringComparer.Ordinal).ToDictionary(g => g.Key, g => g.First(), StringComparer.Ordinal);
            var keepAnnotations = new HashSet<string>(StringComparer.Ordinal);
            var lists = await store.FindContactListsAsync();
            Check(session, version);
            // The store is app-scoped. Only our exact account-specific list may
            // be changed; never touch an aggregated/user-created contact list.
            var list = lists.FirstOrDefault(item => item.DisplayName == ListName(account));
            if (list == null) list = await store.CreateContactListAsync(ListName(account));
            ApplicationData.Current.LocalSettings.Values["peopleSync.list." + account] = list.Id;
            Check(session, version);
            list.OtherAppReadAccess = ContactListOtherAppReadAccess.SystemOnly;
            list.OtherAppWriteAccess = ContactListOtherAppWriteAccess.None;
            await list.SaveAsync();
            var existing = new List<Contact>();
            var reader = list.GetContactReader();
            while (true)
            {
                var batch = await reader.ReadBatchAsync();
                Check(session, version);
                if (batch.Contacts.Count == 0) break;
                existing.AddRange(batch.Contacts);
            }
            var byId = existing.Where(c => !string.IsNullOrEmpty(c.RemoteId)).GroupBy(c => c.RemoteId, StringComparer.Ordinal).ToDictionary(g => g.Key, g => g.First(), StringComparer.Ordinal);
            var keep = new HashSet<string>(StringComparer.Ordinal);
            foreach (var friend in friends)
            {
                Check(session, version);
                Contact person;
                if (!byId.TryGetValue(friend.Mid, out person)) person = new Contact { RemoteId = friend.Mid };
                person.FirstName = friend.Name; person.LastName = "";
                person.Notes = "LINEの友だち（LumINEから同期）";
                // No phone, email or website is invented from a LINE MID.
                if (!string.IsNullOrEmpty(friend.PicturePath))
                {
                    try
                    {
                        var file = await AvatarCache.GetFileAsync(account, friend.PicturePath);
                        Check(session, version);
                        if (file != null) person.SourceDisplayPicture = RandomAccessStreamReference.CreateFromFile(file);
                    }
                    catch (OperationCanceledException) { throw; }
                    catch (Exception ex) { System.Diagnostics.Debug.WriteLine("[People] picture: " + ex.Message); }
                }
                else person.SourceDisplayPicture = null;
                Check(session, version);
                await list.SaveContactAsync(person);
                keep.Add(person.Id);
                Check(session, version);
                string remoteId = LumINE.Utils.PeopleMessageNavigation.RemoteId(account, friend.Mid);
                ContactAnnotation annotation;
                if (!byRemoteId.TryGetValue(remoteId, out annotation)) annotation = new ContactAnnotation();
                annotation.ContactId = person.Id;
                annotation.RemoteId = remoteId;
                annotation.SupportedOperations = ContactAnnotationOperations.Message;
                if (!await annotations.TrySaveAnnotationAsync(annotation))
                    throw new InvalidOperationException("Peopleのメッセージ送信ボタンを保存できませんでした。「今すぐ同期」で再試行してください。");
                Check(session, version);
                LumINE.Utils.PeopleMessageNavigation.Register(account, friend.Mid);
                keepAnnotations.Add(annotation.Id);
            }
            // Remove annotations before their contacts: Windows may cascade a
            // contact deletion, which would otherwise delete an annotation twice.
            foreach (var old in oldAnnotations)
            {
                Check(session, version);
                if (!keepAnnotations.Contains(old.Id)) await annotations.DeleteAnnotationAsync(old);
            }
            // All LINE data was obtained successfully before deleting stale
            // app-owned entries, including newly identified official accounts.
            foreach (var old in existing)
            {
                Check(session, version);
                if (!keep.Contains(old.Id)) await list.DeleteContactAsync(old);
            }
            Check(session, version);
            LumINE.Utils.PeopleMessageNavigation.Retain(account, friends.Select(f => f.Mid));
            SetStatus(account, friends.Count + "人をPeopleに同期しました（" + DateTime.Now.ToString("M/d HH:mm") + "）。");
        }

        private static async Task RemoveListAsync(ContactStore store, string account)
        {
            LumINE.Utils.PeopleMessageNavigation.Retain(account, new string[0]);
            string key = "peopleSync.annotations." + account;
            string id = ApplicationData.Current.LocalSettings.Values[key] as string;
            if (!string.IsNullOrEmpty(id))
            {
                var annotations = await AnnotationStoreAsync();
                foreach (var list in await annotations.FindAnnotationListsAsync())
                    if (list.Id == id) await list.DeleteAsync();
                ApplicationData.Current.LocalSettings.Values.Remove(key);
            }
            var lists = await store.FindContactListsAsync();
            foreach (var list in lists)
                if (list.DisplayName == ListName(account)) await list.DeleteAsync();
            ApplicationData.Current.LocalSettings.Values.Remove("peopleSync.list." + account);
        }

        public static async Task DisableOnLogoutAsync(LineSession session)
        {
            if (session == null) return;
            string account = session.AccountId;
            bool managed = HasManagedContacts(account) || IsEnabled(account);
            Invalidate(account); AppSettings.SetPeopleSyncEnabled(account, false);
            if (!managed) return;
            await Gate.WaitAsync();
            try { await RemoveListAsync(await StoreAsync(), account); }
            catch (Exception ex) { SetStatus(account, "同期は停止しました。Peopleの同期済み連絡先を削除できませんでした: " + ex.Message); LumINE.Utils.CrashDiagnostics.Record("People.Logout", ex); }
            finally { Gate.Release(); }
        }
    }
}
