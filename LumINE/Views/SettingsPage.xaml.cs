using System;
using Windows.Security.Credentials.UI;
using Windows.UI.Core;
using Windows.UI.Xaml;
using Windows.UI.Xaml.Controls;
using Windows.UI.Xaml.Navigation;
using LumINE.Services;
using LumINE.Services.Vyline;
using LumINE.ViewModels;

namespace LumINE.Views
{
    public sealed partial class SettingsPage : Page
    {
        private readonly BaseViewModel _progress = new BaseViewModel();
        private bool _saving;
        public bool IsSaving { get { return _saving; } }
        private void Attributions_Click(object sender, RoutedEventArgs args) { if (!_saving) Frame.Navigate(typeof(AttributionsPage)); }
        public SettingsPage() { InitializeComponent(); DataContext = _progress; }
        protected override void OnNavigatedTo(NavigationEventArgs args)
        {
            base.OnNavigatedTo(args);
            SystemNavigationManager.GetForCurrentView().BackRequested += OnBackRequested;
            var session = SessionManager.Current;
            NotificationsToggle.IsEnabled = session != null;
            NotificationsToggle.IsOn = session != null && BackgroundNotifications.IsEnabled(session.AccountId);
            HelloToggle.IsOn = AppSettings.RequireHello; HideContentToggle.IsOn = AppSettings.HideMessageContent; AnimateToggle.IsOn = AppSettings.AnimateStickers;
            StickerSoundToggle.IsOn = AppSettings.PlayStickerSounds;
            PeopleSyncToggle.IsEnabled = session != null;
            PeopleSyncToggle.IsOn = session != null && PeopleContactSync.IsEnabled(session.AccountId);
            RefreshStatus();
        }
        protected override void OnNavigatedFrom(NavigationEventArgs args) { SystemNavigationManager.GetForCurrentView().BackRequested -= OnBackRequested; base.OnNavigatedFrom(args); }
        private void OnBackRequested(object sender, BackRequestedEventArgs args) { if (args.Handled) return; if (_saving) { args.Handled = true; return; } if (Frame != null && Frame.CanGoBack) { args.Handled = true; Frame.GoBack(); } }
        private void BackButton_Click(object sender, RoutedEventArgs args) { if (!_saving && Frame.CanGoBack) Frame.GoBack(); else if (!_saving && Frame.Tag is ChatListPage) ((ChatListPage)Frame.Tag).ShowChatList(); }
        private void RefreshStatus()
        {
            NotificationStatusText.Text = BackgroundNotifications.RegistrationStatus + "\n" + BackgroundNotifications.RealtimeStatus + "\n" + BackgroundNotifications.DeliveryStatus;
            var session = SessionManager.Current;
            PeopleSyncStatusText.Text = PeopleContactSync.Status(session == null ? null : session.AccountId);
            PeopleSyncNowButton.IsEnabled = !_saving && session != null && PeopleContactSync.IsEnabled(session.AccountId);
        }
        private async void Save_Click(object sender, RoutedEventArgs args)
        {
            if (_saving) return; _saving = true; SaveButton.IsEnabled = false;
            bool hello = HelloToggle.IsOn, hide = HideContentToggle.IsOn, animate = AnimateToggle.IsOn, notifications = NotificationsToggle.IsOn;
            bool stickerSounds = StickerSoundToggle.IsOn;
            bool people = PeopleSyncToggle.IsOn;
            using (_progress.BeginBusy())
            try
            {
                if (hello != AppSettings.RequireHello)
                {
                    if (!await AppAuthentication.VerifyAsync("LumINEの起動時認証の設定を変更します。")) { StatusText.Text = "本人確認が完了しなかったため、設定を保存しませんでした。"; return; }
                }
                var session = SessionManager.Current;
                if (session != null && notifications != BackgroundNotifications.IsEnabled(session.AccountId)) await BackgroundNotifications.SetEnabledAsync(session.AccountId, notifications);
                AppSettings.RequireHello = hello; AppSettings.HideMessageContent = hide; AppSettings.AnimateStickers = animate;
                AppSettings.PlayStickerSounds = stickerSounds;
                if (!animate) PreparedStickerCache.Clear();
                await BackgroundNotifications.ApplyContentPrivacyAsync();
                if (session != null && (people != PeopleContactSync.IsEnabled(session.AccountId) || (!people && PeopleContactSync.HasManagedContacts(session.AccountId))))
                {
                    PeopleSyncStatusText.Text = people ? "Peopleへの同期を開始しています…" : "Peopleの同期済み連絡先を削除しています…";
                    await PeopleContactSync.SetEnabledAsync(session, people);
                }
                StatusText.Text = "設定を保存しました。"; RefreshStatus();
            }
            catch (Exception ex) { StatusText.Text = "設定を保存できませんでした: " + ex.Message; var session = SessionManager.Current; PeopleSyncToggle.IsOn = session != null && PeopleContactSync.IsEnabled(session.AccountId); }
            finally { _saving = false; SaveButton.IsEnabled = true; RefreshStatus(); }
        }
        private async void PeopleSyncNow_Click(object sender, RoutedEventArgs args)
        {
            if (_saving) return;
            var session = SessionManager.Current;
            if (session == null || !PeopleContactSync.IsEnabled(session.AccountId)) return;
            _saving = true; SaveButton.IsEnabled = false; PeopleSyncNowButton.IsEnabled = false;
            using (_progress.BeginBusy())
            try { PeopleSyncStatusText.Text = "Peopleに同期しています…"; await PeopleContactSync.SyncNowAsync(session); StatusText.Text = "Peopleへの同期が完了しました。"; }
            catch (Exception ex) { StatusText.Text = "Peopleに同期できませんでした: " + ex.Message; }
            finally { _saving = false; SaveButton.IsEnabled = true; RefreshStatus(); }
        }
        private void TestNotification_Click(object sender, RoutedEventArgs args) { try { BackgroundNotifications.ShowTestNotification(); RefreshStatus(); StatusText.Text = "保存済みの設定でテスト通知を送信しました。"; } catch (Exception ex) { StatusText.Text = ex.Message; } }
        private async void LockScreen_Click(object sender, RoutedEventArgs args) { await Windows.System.Launcher.LaunchUriAsync(new Uri("ms-settings:lockscreen")); }
        private async void Logout_Click(object sender, RoutedEventArgs args)
        {
            if (_saving) return;
            if (await new ContentDialog { Title = "ログアウトしますか？", PrimaryButtonText = "ログアウト", CloseButtonText = "キャンセル" }.ShowAsync() != ContentDialogResult.Primary) return;
            _saving = true;
            try { using (_progress.BeginBusy()) await SessionManager.LogoutAsync(); var root = (Frame)Window.Current.Content; root.Navigate(typeof(LoginPage)); root.BackStack.Clear(); }
            catch (Exception ex) { StatusText.Text = "ログアウトできませんでした: " + ex.Message; }
            finally { _saving = false; }
        }
    }
}
