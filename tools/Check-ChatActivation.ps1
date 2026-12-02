$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
function Method($source,$signature){
 $start=$source.IndexOf($signature);if($start -lt 0){throw "Missing $signature"}
 $end=$source.IndexOf('{',$start)+1;$depth=1
 while($depth -gt 0){if($source[$end] -eq '{'){$depth++};if($source[$end] -eq '}'){$depth--};$end++}
 $source.Substring($start,$end-$start)
}
$list=Get-Content (Join-Path $root 'LumINE/Views/ChatListPage.xaml.cs') -Raw
$room=Get-Content (Join-Path $root 'LumINE/Views/ChatRoomPage.xaml.cs') -Raw
$store=Get-Content (Join-Path $root 'LumINE/Services/Vyline/ChatStore.cs') -Raw
$navigation=Get-Content (Join-Path $root 'LumINE/Utils/NotificationNavigation.cs') -Raw
$queue=Method $navigation 'public sealed class ChatActivationQueue'
$listMethods=@('public void QueueOpenChat(', 'private async void SchedulePendingChat(')|ForEach-Object{Method $list $_}
$roomMethods=@('private static string ResolveChatName(', 'private bool CanUpdateHeader(', 'private async Task UpdateChatHeaderAsync(', 'private static int CountGroupMembers(', 'private static string StripMemberSuffix(')|ForEach-Object{Method $room $_}
$storeMethod=Method $store 'public async Task<Chat> GetCachedChatAsync('
$fixture=@'
namespace Windows.UI.Core{public enum CoreDispatcherPriority{Low}}
namespace Windows.Storage{
 public class Folder{public Task<object> GetFileAsync(string path){return Task.FromResult(new object());}}
 public class ApplicationData{public static ApplicationData Current=new ApplicationData();public Folder LocalFolder=new Folder();}
 public static class FileIO{public static Task<string> Input=Task.FromResult("");public static int Reads;public static Task<string> ReadTextAsync(object file){Reads++;return Input;}}
}
namespace Windows.Data.Json{
 public class JsonValue{public Dictionary<string,string> Fields=new Dictionary<string,string>();public Dictionary<string,string> GetObject(){return Fields;}}
 public static class JsonArray{public static List<JsonValue> Rows=new List<JsonValue>();public static List<JsonValue> Parse(string text){return Rows;}}
}
namespace LumINE.Utils{
 public static class ForegroundUi{public static bool IsReady=true;}
 public static class CrashDiagnostics{public static int Errors;public static void Record(string stage,Exception ex){Errors++;}}
 __QUEUE__
}
namespace LumINE.Models{public class Chat{public string ChatMid,ChatName;public int? MemberCount;}}
namespace LumINE.Services.Vyline{
 public static class SessionManager{public static LineSession Current;}
 public class LineSession{public string AccountId="account";public bool Disabled;public Store Store=new Store();public Talk Talk=new Talk();}
 public class Store{
  public List<Chat> Cached=new List<Chat>();public Task<Chat> Disk=Task.FromResult<Chat>(null);
  public List<Chat> GetCachedChats(){return Cached;}
  public Task<Chat> GetCachedChatAsync(string id){return Disk;}
 }
 public class Talk{
  public int Contacts;public Task<Dictionary<int,object>> Contact=Task.FromResult(new Dictionary<int,object>());
  public List<Chat> Chats=new List<Chat>();public List<Dictionary<int,object>> Groups=new List<Dictionary<int,object>>();
  public Task<Dictionary<int,object>> GetContactAsync(string id){Contacts++;return Contact;}
  public Task<List<Chat>> GetChatsAsync(bool f,int n,List<string> ids){return Task.FromResult(Chats);}
  public Task<List<Dictionary<int,object>>> GetGroupsAsync(List<string> ids){return Task.FromResult(Groups);}
 }
}
public class ChatRoomPage{}
public class Frame{public object Content;}
public class ViewModel{public string StatusMessage;}
public class DeferredDispatcher{
 public Queue<Action> Work=new Queue<Action>();
 public Task RunAsync(Windows.UI.Core.CoreDispatcherPriority p,Action work){var done=new TaskCompletionSource<bool>();Work.Enqueue(()=>{try{work();done.SetResult(true);}catch(Exception ex){done.SetException(ex);}});return done.Task;}
 public void Drain(){while(Work.Count>0)Work.Dequeue()();}
}
public class ListHost{
 bool _active=true,_loaded,_chatOpenQueued;string _selectedChat;
 readonly ChatActivationQueue _chatActivation=new ChatActivationQueue();
 public DeferredDispatcher Dispatcher=new DeferredDispatcher();public Frame ConversationFrame=new Frame();public ViewModel ViewModel=new ViewModel();
 public List<string> Opened=new List<string>();public bool InRootNavigation,Fail;
 public void OpenChat(string chat){if(InRootNavigation)throw new Exception("Nested root/child navigation");if(Fail)throw new Exception("Navigation failure");_selectedChat=chat;ConversationFrame.Content=new ChatRoomPage();Opened.Add(chat);}
 public void Ready(bool loaded,bool foreground){_loaded=loaded;ForegroundUi.IsReady=foreground;SchedulePendingChat();}
 public void Leave(){_active=false;_chatActivation.Clear();}
 __LIST__
}
public class Label{public string Text="トーク";}
public class StoreProbe{
 readonly object _lock=new object();readonly List<Chat> _chats=new List<Chat>();public string AccountId="account";
 public void Add(Chat chat){lock(_lock)_chats.Add(chat);}public Chat[] Memory{get{lock(_lock)return _chats.ToArray();}}
 static string GetJsonStr(Dictionary<string,string> fields,string key){string value;return fields.TryGetValue(key,out value)?value:null;}
 __STORE__
}
public class HeaderHost{
 bool _active=true;string _chatMid;int _headerRequest;
 public Label ChatNameText=new Label();
 public HeaderHost(string mid){_chatMid=mid;}
 public string Initial(LineSession s){return ResolveChatName(s,_chatMid);}
 public Task Refresh(LineSession s){return UpdateChatHeaderAsync(s,_chatMid);}
 public void Leave(){_active=false;_headerRequest++;}
 __ROOM__
}
public static class ActivationChecks{
 static int count;static void Check(bool ok,string message){if(!ok)throw new Exception(message);count++;}
 static LineSession Session(){var s=new LineSession();SessionManager.Current=s;ForegroundUi.IsReady=true;return s;}
 static Dictionary<int,object> Contact(string id,string name,string custom=null){var c=new Dictionary<int,object>{{1,id},{22,name}};if(custom!=null)c[27]=custom;return c;}
 public static async Task Run(){
  var s=Session();var host=new ListHost{InRootNavigation=true};host.QueueOpenChat("uone");
  Check(host.Opened.Count==0&&host.Dispatcher.Work.Count==0,"Navigated before the parent was loaded.");
  host.Ready(true,false);Check(host.Dispatcher.Work.Count==0,"Navigated while the foreground was paused.");
  host.Ready(true,true);Check(host.Opened.Count==0&&host.Dispatcher.Work.Count==1,"Child navigation did not defer to a dispatcher turn.");
  host.InRootNavigation=false;host.Dispatcher.Drain();Check(host.Opened.SequenceEqual(new[]{"uone"}),"Cold activation lost its selected conversation.");
  host.QueueOpenChat("uone");host.Dispatcher.Drain();Check(host.Opened.Count==1,"A warm same-chat activation recreated the page/draft.");
  host.QueueOpenChat("uold");host.QueueOpenChat("clatest");host.Dispatcher.Drain();Check(host.Opened.Last()=="clatest"&&host.Opened.Count==2,"Repeated activation opened a stale conversation.");
  host.QueueOpenChat("ustale");SessionManager.Current=new LineSession{AccountId="other"};host.Dispatcher.Drain();Check(host.Opened.Count==2,"Activation crossed accounts.");
  SessionManager.Current=s;host.QueueOpenChat("uclosed");host.Leave();host.Dispatcher.Drain();Check(host.Opened.Count==2,"Activation navigated after the list was closed.");
  host=new ListHost();host.Ready(true,true);host.QueueOpenChat("uheld");host.Ready(true,false);host.Dispatcher.Drain();Check(host.Opened.Count==0,"A queued activation ignored a later background transition.");
  host.Ready(true,true);host.Dispatcher.Drain();Check(host.Opened.Single()=="uheld","Pending activation was lost on foreground resume.");
  host=new ListHost{Fail=true};host.Ready(true,true);host.QueueOpenChat("ufail");host.Dispatcher.Drain();Check(host.ViewModel.StatusMessage!=null,"Navigation failure escaped an async-void callback.");
  s=Session();var header=new HeaderHost("upeer");Check(header.Initial(s)=="トーク","An internal MID was shown as a display name.");
  s.Store.Cached.Add(new Chat{ChatMid="upeer",ChatName="upeer"});Check(header.Initial(s)=="トーク","A cached MID leaked into the header.");
  s.Store.Disk=Task.FromResult(new Chat{ChatMid="upeer",ChatName="保存した名前"});await header.Refresh(s);Check(header.ChatNameText.Text=="保存した名前"&&s.Talk.Contacts==0,"Disk cache was ignored or roster-wide networking was required.");
  s=Session();s.Talk.Contact=Task.FromResult(Contact("upeer","名前","呼び名"));header=new HeaderHost("upeer");await header.Refresh(s);Check(header.ChatNameText.Text=="呼び名"&&s.Talk.Contacts==1,"Cold direct contact lookup failed.");
  s=Session();s.Talk.Contact=Task.FromResult(Contact("uwrong","Wrong"));header=new HeaderHost("upeer");await header.Refresh(s);Check(header.ChatNameText.Text=="トーク","An unrelated contact's name was displayed.");
  s=Session();var old=new TaskCompletionSource<Dictionary<int,object>>();s.Talk.Contact=old.Task;header=new HeaderHost("upeer");var pending=header.Refresh(s);
  s.Talk.Contact=Task.FromResult(Contact("upeer","最新の名前"));await header.Refresh(s);old.SetResult(Contact("upeer","古い名前"));await pending;Check(header.ChatNameText.Text=="最新の名前","Older header request overwrote a newer result.");
  s=Session();old=new TaskCompletionSource<Dictionary<int,object>>();s.Talk.Contact=old.Task;header=new HeaderHost("upeer");pending=header.Refresh(s);header.Leave();old.SetResult(Contact("upeer","Gone"));await pending;Check(header.ChatNameText.Text=="トーク","Header changed after navigating away.");
  s=Session();old=new TaskCompletionSource<Dictionary<int,object>>();s.Talk.Contact=old.Task;header=new HeaderHost("upeer");pending=header.Refresh(s);SessionManager.Current=new LineSession();old.SetResult(Contact("upeer","Other account"));await pending;Check(header.ChatNameText.Text=="トーク","Header request crossed accounts.");
  s=Session();old=new TaskCompletionSource<Dictionary<int,object>>();s.Talk.Contact=old.Task;header=new HeaderHost("upeer");pending=header.Refresh(s);ForegroundUi.IsReady=false;old.SetResult(Contact("upeer","Hidden"));await pending;Check(header.ChatNameText.Text=="トーク","Hidden UI received a header update.");
  ForegroundUi.IsReady=true;await header.Refresh(s);Check(header.ChatNameText.Text=="Hidden","Header did not recover on resume.");
  s=Session();s.Talk.Chats.Add(new Chat{ChatMid="cgroup",ChatName="グループ",MemberCount=7});header=new HeaderHost("cgroup");await header.Refresh(s);Check(header.ChatNameText.Text=="グループ (7)","Group member count regressed.");
  s=Session();s.Talk.Contact=Task.FromException<Dictionary<int,object>>(new Exception("Offline"));header=new HeaderHost("upeer");await header.Refresh(s);Check(header.ChatNameText.Text=="トーク","Profile lookup failure escaped or leaked an ID.");
  var store=new StoreProbe();store.Add(new Chat{ChatMid="umemory",ChatName="Memory"});int reads=FileIO.Reads;
  Check((await store.GetCachedChatAsync("umemory")).ChatName=="Memory"&&FileIO.Reads==reads,"Cached identity unnecessarily read disk.");
  Windows.Data.Json.JsonArray.Rows=new List<Windows.Data.Json.JsonValue>{new Windows.Data.Json.JsonValue{Fields=new Dictionary<string,string>{{"mid","udisk"},{"name","Saved name"}}}};
  Check((await store.GetCachedChatAsync("udisk")).ChatName=="Saved name"&&store.Memory.Length==1,"Disk identity replaced the in-memory roster.");
  var diskRead=new TaskCompletionSource<string>();FileIO.Input=diskRead.Task;var diskTask=store.GetCachedChatAsync("udisk");store.Add(new Chat{ChatMid="ufresh",ChatName="Fresh roster"});diskRead.SetResult("");await diskTask;
  Check(store.Memory.Length==2&&store.Memory.Last().ChatName=="Fresh roster","Delayed disk lookup overwrote the newer roster.");
  FileIO.Input=Task.FromException<string>(new Exception("Cache damaged"));Check(await store.GetCachedChatAsync("umissing")==null,"Missing/damaged cache fault escaped.");
  Console.WriteLine("PASS: "+count+" deferred activation, XAML/foreground readiness, duplicate taps, account/lifetime guards, cold profile names and header request ordering checks.");
 }
}
'@
$fixture=$fixture.Replace('__QUEUE__',$queue).Replace('__LIST__',($listMethods -join "`n")).Replace('__ROOM__',($roomMethods -join "`n")).Replace('__STORE__',$storeMethod)
Add-Type -TypeDefinition ('using System;using System.Linq;using System.Collections.Generic;using System.Threading.Tasks;using Windows.Storage;using LumINE.Models;using LumINE.Utils;using LumINE.Services.Vyline;'+$fixture)
[ActivationChecks]::Run().GetAwaiter().GetResult() | Out-Null
