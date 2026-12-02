$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
function Source($p){[regex]::Replace([IO.File]::ReadAllText((Join-Path $root $p)),'(?m)^using [^\r\n]+;\r?\n','')}
$fixture=@'
namespace Windows.Storage {
 public class Values:Dictionary<string,object>{public new object this[string k]{get{object v;return TryGetValue(k,out v)?v:null;}set{base[k]=value;}}}
 public class Settings{public Values Values=new Values();}
 public class ApplicationData{public static ApplicationData Current=new ApplicationData();public Settings LocalSettings=new Settings();}
 public class StorageFile{}
}
namespace Windows.Storage.Streams {public class RandomAccessStreamReference{public static RandomAccessStreamReference CreateFromFile(Windows.Storage.StorageFile f){return new RandomAccessStreamReference();}}}
namespace Windows.Security.Cryptography{
 public enum BinaryStringEncoding{Utf8}
 public static class CryptographicBuffer{public static byte[] ConvertStringToBinary(string s,BinaryStringEncoding e){return System.Text.Encoding.UTF8.GetBytes(s);}public static string EncodeToHexString(byte[] b){return BitConverter.ToString(b).Replace("-","").ToLowerInvariant();}}
}
namespace Windows.Security.Cryptography.Core{
 public static class HashAlgorithmNames{public const string Sha256="SHA256";}
 public class HashAlgorithmProvider{public static HashAlgorithmProvider OpenAlgorithm(string n){return new HashAlgorithmProvider();}public byte[] HashData(byte[] b){return System.Security.Cryptography.SHA256.HashData(b);}}
}
namespace Windows.ApplicationModel.Contacts{
 public enum ContactStoreAccessType{AppContactsReadWrite}
 public enum ContactListOtherAppReadAccess{SystemOnly}
 public enum ContactListOtherAppWriteAccess{None}
 public enum ContactAnnotationStoreAccessType{AppAnnotationsReadWrite}
 public enum ContactAnnotationOperations{Message=2}
 public class ContactAnnotation{public string Id,ContactId,RemoteId;public ContactAnnotationOperations SupportedOperations;}
 public class ContactAnnotationList{
  public string Id=Guid.NewGuid().ToString();public bool Deleted,FailSave;public List<ContactAnnotation> Items=new List<ContactAnnotation>();
  public Task<IReadOnlyList<ContactAnnotation>> FindAnnotationsAsync(){return Task.FromResult((IReadOnlyList<ContactAnnotation>)Items.ToList());}
  public Task<bool> TrySaveAnnotationAsync(ContactAnnotation a){if(FailSave)return Task.FromResult(false);if(a.Id==null){a.Id=Guid.NewGuid().ToString();Items.Add(a);}return Task.FromResult(true);}
  public Task DeleteAnnotationAsync(ContactAnnotation a){if(!Items.Remove(a))throw new Exception("Annotation was deleted twice after a contact cascade");return Task.CompletedTask;}
  public Task DeleteAsync(){Deleted=true;Items.Clear();return Task.CompletedTask;}
 }
 public class ContactAnnotationStore{
  public List<ContactAnnotationList> Lists=new List<ContactAnnotationList>();
  public Task<IReadOnlyList<ContactAnnotationList>> FindAnnotationListsAsync(){return Task.FromResult((IReadOnlyList<ContactAnnotationList>)Lists.Where(l=>!l.Deleted).ToList());}
  public Task<ContactAnnotationList> CreateAnnotationListAsync(){var l=new ContactAnnotationList();Lists.Add(l);return Task.FromResult(l);}
 }
 public class Contact{public string Id,RemoteId,FirstName,LastName,Notes;public object SourceDisplayPicture;}
 public class ContactBatch{public List<Contact> Contacts=new List<Contact>();}
 public class Reader{ContactList list;bool read;public Reader(ContactList l){list=l;}public Task<ContactBatch> ReadBatchAsync(){var b=new ContactBatch();if(!read){read=true;b.Contacts.AddRange(list.Contacts);}return Task.FromResult(b);}}
 public class ContactList{
  public string DisplayName,Id=Guid.NewGuid().ToString();public ContactListOtherAppReadAccess OtherAppReadAccess;public ContactListOtherAppWriteAccess OtherAppWriteAccess;
  public List<Contact> Contacts=new List<Contact>();public int Saves,Deletes;public bool Deleted,FailSave;
  public Task SaveAsync(){return Task.CompletedTask;}public Reader GetContactReader(){return new Reader(this);}
  public Task SaveContactAsync(Contact c){if(FailSave)throw new Exception("save failure");if(c.Id==null){c.Id=Guid.NewGuid().ToString();Contacts.Add(c);}Saves++;return Task.CompletedTask;}
  public Task DeleteContactAsync(Contact c){Deletes++;Contacts.Remove(c);foreach(var list in ContactManager.Annotations.Lists)list.Items.RemoveAll(a=>a.ContactId==c.Id);return Task.CompletedTask;}
  public Task DeleteAsync(){Deleted=true;Contacts.Clear();return Task.CompletedTask;}
 }
 public class ContactStore{
  public List<ContactList> Lists=new List<ContactList>();
  public Task<IReadOnlyList<ContactList>> FindContactListsAsync(){return Task.FromResult((IReadOnlyList<ContactList>)Lists.Where(l=>!l.Deleted).ToList());}
  public Task<ContactList> CreateContactListAsync(string name){var list=new ContactList{DisplayName=name};Lists.Add(list);return Task.FromResult(list);}
 }
 public static class ContactManager{
  public static ContactAnnotationStore Annotations=new ContactAnnotationStore();public static bool AnnotationDenied;
  public static Task<ContactAnnotationStore> RequestAnnotationStoreAsync(ContactAnnotationStoreAccessType access){return Task.FromResult(AnnotationDenied?null:Annotations);}
  public static ContactStore Store=new ContactStore();public static bool Denied;public static int Calls;public static ContactStoreAccessType Access;
  public static TaskCompletionSource<bool> Delay;
  public static async Task<ContactStore> RequestStoreAsync(ContactStoreAccessType access){Calls++;Access=access;if(Delay!=null)await Delay.Task;return Denied?null:Store;}
 }
}
namespace LumINE.Utils{public static class CrashDiagnostics{public static void Record(string s,Exception e){}}}
namespace Windows.UI.Xaml.Navigation{}
namespace Windows.UI.Xaml.Controls{
 public class Frame{public object Content;public List<object> BackStack=new List<object>();public bool Navigate(Type type,object p){Content=Activator.CreateInstance(type);return true;}}
}
namespace LumINE.Views{public class UnlockPage{} public class ChatRoomPage{} public class ChatListPage{public string ChatId;public void QueueOpenChat(string id){ChatId=id;}}}
namespace LumINE.Services.Vyline{
 public static class BackgroundNotifications{public static bool IsForeground=true;}
 public static class AvatarCache{public static Task<Windows.Storage.StorageFile> GetFileAsync(string a,string p){return Task.FromResult(new Windows.Storage.StorageFile());}}
 public class LineSession{public string AccountId="a",Mid="uself";public bool Disabled;public FakeTalk Talk=new FakeTalk();}
 public static class SessionManager{public static LineSession Current;public static bool IsLoggedIn{get{return Current!=null;}}}
 public class FakeTalk{
  public List<string> Ids=new List<string>();public List<object> Profiles=new List<object>();public TaskCompletionSource<bool> Delay;public int Calls;
  public async Task<List<string>> GetAllContactIdsAsync(bool strict=false){if(!strict)throw new Exception("Destructive sync requires strict roster validation");Calls++;if(Delay!=null)await Delay.Task;return Ids;}
  public Task<List<object>> GetContactsAsync(List<string> ids){return Task.FromResult(Profiles);}
 }
}
public static class PeopleChecks{
 static int count;static void Check(bool b,string m){if(!b)throw new Exception(m);count++;}
 static Dictionary<int,object> Profile(string id,string name,int attr=0,int type=0,int status=1){return new Dictionary<int,object>{{1,id},{10,type},{11,status},{22,name},{35,attr},{37,"icon"}};}
 static LineSession Session(string account){var s=new LineSession{AccountId=account};s.Talk.Ids.AddRange(new[]{"u1","u2","uoa","ubot","cgroup","rroom","uself"});s.Talk.Profiles.AddRange(new object[]{Profile("u1","Alice"),Profile("u2","Bob",0,5),Profile("uoa","Official",32),Profile("ubot","Promotion",0,8)});return s;}
 public static async Task Run(){
  var ids=PeopleContactPolicy.FriendIds(new[]{"u1","u1","u2","uself","cgroup","rroom",null,""},"uself");
  Check(ids.SequenceEqual(new[]{"u1","u2"}),"Groups, rooms, self or duplicates leaked into canonical friend IDs.");
  var normal=Profile("u1","Alice");normal[27]="呼び名";var snapshot=PeopleContactPolicy.Snapshot(new List<string>{"u1"},new List<object>{normal});
  Check(snapshot.Count==1&&snapshot[0].Name=="呼び名","Display-name override was not preserved.");
  var filter=new List<object>{Profile("u1","Human"),Profile("u2","Added from group",0,5),Profile("uoa","Official",32),Profile("ubot","Bot",0,8),Profile("ublocked","Blocked",0,0,2)};
  snapshot=PeopleContactPolicy.Snapshot(new List<string>{"u1","u2","uoa","ubot","ublocked"},filter);
  Check(snapshot.Select(p=>p.Mid).SequenceEqual(new[]{"u1","u2"}),"Official accounts/blocked contacts leaked, or human GROUP acquisition was excluded.");
  bool rejected=false;try{PeopleContactPolicy.Snapshot(new List<string>{"u1","u2"},new List<object>{normal});}catch(InvalidOperationException){rejected=true;}Check(rejected,"Partial RPC was allowed to delete existing people.");
  var unknown=Profile("u1","Unknown");unknown.Remove(35);rejected=false;try{PeopleContactPolicy.Snapshot(new List<string>{"u1"},new List<object>{unknown});}catch(InvalidOperationException){rejected=true;}Check(rejected,"Unknown official-account classification was exported.");
  var a=Session("a");SessionManager.Current=a;Check(!PeopleContactSync.IsEnabled("a")&&!PeopleContactSync.IsEnabled("b"),"People sync must be opt-in and account-specific.");
  await PeopleContactSync.RefreshIfEnabledAsync(a);Check(ContactManager.Calls==0,"Disabled feature requested contact access.");
  ContactManager.Denied=true;rejected=false;try{await PeopleContactSync.SetEnabledAsync(a,true);}catch(UnauthorizedAccessException){rejected=true;}
  Check(rejected&&!PeopleContactSync.IsEnabled("a")&&ContactManager.Store.Lists.Count==0,"Permission denial enabled sync or created contacts.");ContactManager.Denied=false;
  var unrelated=new ContactList{DisplayName="Other feature"};unrelated.Contacts.Add(new Contact{Id="unrelated",RemoteId="leave-alone"});ContactManager.Store.Lists.Add(unrelated);
  await PeopleContactSync.SetEnabledAsync(a,true);var list=ContactManager.Store.Lists.Single(l=>l.DisplayName.StartsWith("LumINE"));
  Check(list.Contacts.Count==2&&list.Contacts.All(c=>c.RemoteId=="u1"||c.RemoteId=="u2"),"People contained an official account or group.");
  Check(list.Contacts.All(c=>c.SourceDisplayPicture!=null)&&ContactManager.Access==ContactStoreAccessType.AppContactsReadWrite,"Avatar or app-scoped contact store missing.");
  var annotations=ContactManager.Annotations.Lists.Single();var remote=PeopleMessageNavigation.RemoteId("a","u1");
  Check(annotations.Items.Count==2&&annotations.Items.All(x=>x.SupportedOperations==ContactAnnotationOperations.Message),"Message actions missing or extra operations advertised.");
  Check(annotations.Items.Single(x=>x.RemoteId==remote).ContactId==list.Contacts.Single(x=>x.RemoteId=="u1").Id,"Action linked to the wrong contact.");
  string link="ms-ipmessaging:"+remote;var route=NotificationRoute.Parse(PeopleMessageNavigation.Resolve(new Uri(link)));
  Check(route!=null&&route.AccountId=="a"&&route.ChatId=="u1","People message did not resolve its account and chat.");
  foreach(var uri in new[]{"ms-ipmessaging://"+remote,"ms-ipmessaging:?remoteId="+remote,"ms-ipmessaging://message?ContactRemoteIds="+remote})
   Check(PeopleMessageNavigation.Resolve(new Uri(uri))!=null,"Supported People URI shape failed: "+uri);
  foreach(var uri in new[]{"https://example.com/"+remote,"ms-ipmessaging:u1","ms-ipmessaging:lumine-"+new string('0',64),link+"#extra","ms-ipmessaging:?remoteId="+remote+"&remoteId="+remote})
   Check(PeopleMessageNavigation.Resolve(new Uri(uri))==null,"Unpublished/malformed People action accepted: "+uri);
  Check(PeopleMessageNavigation.RemoteId("a","u1")!=PeopleMessageNavigation.RemoteId("b","u1"),"Accounts share a People route ID.");
  var frame=new Frame();NotificationNavigation.Receive(PeopleMessageNavigation.Resolve(new Uri(link)));
  Check(NotificationNavigation.OpenPending(frame)&&((ChatListPage)frame.Content).ChatId=="u1","Cold People activation did not open a chat with a list back path.");
  frame.Content=new ChatRoomPage();NotificationNavigation.Receive(PeopleMessageNavigation.Resolve(new Uri(link)));
  Check(NotificationNavigation.OpenPending(frame)&&((ChatListPage)frame.Content).ChatId=="u1","Warm People activation failed.");
  frame.Content=new UnlockPage();NotificationNavigation.Receive(PeopleMessageNavigation.Resolve(new Uri(link)));
  Check(!NotificationNavigation.OpenPending(frame)&&NotificationNavigation.PendingAccountId=="a","People bypassed Windows Hello.");
  frame.Content=new ChatListPage();Check(NotificationNavigation.OpenPending(frame),"People target lost after unlock.");
  SessionManager.Current=null;NotificationNavigation.Receive(PeopleMessageNavigation.Resolve(new Uri(link)));
  Check(!NotificationNavigation.OpenPending(new Frame())&&NotificationNavigation.PendingAccountId=="a","People bypassed login restore.");
  SessionManager.Current=a;Check(NotificationNavigation.OpenPending(new Frame()),"People target lost after restoring login.");
  string aliceId=list.Contacts.Single(c=>c.RemoteId=="u1").Id;await PeopleContactSync.SyncNowAsync(a);
  Check(list.Contacts.Count==2&&list.Contacts.Single(c=>c.RemoteId=="u1").Id==aliceId,"Repeat sync created duplicates or lost stable remote IDs.");
  Check(annotations.Items.Count==2,"Repeated sync duplicated message actions.");
  annotations.FailSave=true;rejected=false;try{await PeopleContactSync.SyncNowAsync(a);}catch(InvalidOperationException){rejected=true;}annotations.FailSave=false;
  Check(rejected&&annotations.Items.Count==2&&list.Contacts.Count==2&&PeopleMessageNavigation.Resolve(new Uri(link))!=null,"Annotation save failure removed previously published contacts/actions or reported success.");
  a.Talk.Profiles[0]=Profile("u1","Alice renamed");await PeopleContactSync.SyncNowAsync(a);Check(list.Contacts.Single(c=>c.RemoteId=="u1").FirstName=="Alice renamed","Renamed friend was not updated.");
  a.Talk.Ids.Remove("u2");a.Talk.Profiles.RemoveAt(1);await PeopleContactSync.SyncNowAsync(a);Check(list.Contacts.Count==1&&list.Deletes==1,"Removed friend remained in the managed list.");
  Check(annotations.Items.Count==1&&PeopleMessageNavigation.Resolve(new Uri("ms-ipmessaging:"+PeopleMessageNavigation.RemoteId("a","u2")))==null,"Removed friend retained a messaging action.");
  a.Talk.Profiles.RemoveAt(0);int deletes=list.Deletes;rejected=false;try{await PeopleContactSync.SyncNowAsync(a);}catch(InvalidOperationException){rejected=true;}
  Check(rejected&&list.Contacts.Count==1&&list.Deletes==deletes,"Partial fetch removed existing contacts.");a.Talk.Profiles.Insert(0,Profile("u1","Alice"));
  var b=Session("b");SessionManager.Current=b;await PeopleContactSync.SetEnabledAsync(b,true);
  Check(ContactManager.Store.Lists.Count(l=>!l.Deleted&&l.DisplayName.StartsWith("LumINE"))==2,"Account separation reused another account's contact list.");
  await PeopleContactSync.SetEnabledAsync(b,false);Check(PeopleContactSync.IsEnabled("a")&&!PeopleContactSync.IsEnabled("b")&&!list.Deleted&&unrelated.Contacts.Count==1,"Disabling an account deleted unrelated contacts.");
  Check(!annotations.Deleted&&PeopleMessageNavigation.Resolve(new Uri(link))!=null&&PeopleMessageNavigation.Resolve(new Uri("ms-ipmessaging:"+PeopleMessageNavigation.RemoteId("b","u1")))==null,"Disabled account action survived or another account's action was deleted.");
  SessionManager.Current=a;a.Talk.Delay=new TaskCompletionSource<bool>();var running=PeopleContactSync.SyncNowAsync(a);var off=PeopleContactSync.SetEnabledAsync(a,false);a.Talk.Delay.SetResult(true);
  try{await running;}catch(OperationCanceledException){}await off;a.Talk.Delay=null;
  Check(list.Deleted&&!PeopleContactSync.IsEnabled("a")&&unrelated.Contacts.Count==1,"In-flight sync recreated contacts after off.");
  Check(annotations.Deleted&&PeopleMessageNavigation.Resolve(new Uri(link))==null,"Disable left annotations or working deep links.");
  a=Session("logout");SessionManager.Current=a;await PeopleContactSync.SetEnabledAsync(a,true);var logoutList=ContactManager.Store.Lists.Last();await PeopleContactSync.DisableOnLogoutAsync(a);
  Check(logoutList.Deleted&&!PeopleContactSync.IsEnabled("logout")&&!unrelated.Deleted,"Logout did not clean only its own contacts.");
  var c=Session("race");SessionManager.Current=c;ContactManager.Delay=new TaskCompletionSource<bool>();var enable=PeopleContactSync.SetEnabledAsync(c,true);var disable=PeopleContactSync.SetEnabledAsync(c,false);ContactManager.Delay.SetResult(true);await enable;await disable;ContactManager.Delay=null;
  Check(!PeopleContactSync.IsEnabled("race"),"A delayed permission result re-enabled a disabled setting.");
  var d=Session("throttle");SessionManager.Current=d;await PeopleContactSync.SetEnabledAsync(d,true);int calls=d.Talk.Calls;await PeopleContactSync.RefreshIfEnabledAsync(d);Check(d.Talk.Calls==calls,"Roster refresh bypassed the automatic-sync throttle.");
  Check(unrelated.Contacts.Count==1&&!unrelated.Deleted,"Unrelated People data was modified.");
  var denied=Session("annotation-denied");SessionManager.Current=denied;ContactManager.AnnotationDenied=true;int listsBefore=ContactManager.Store.Lists.Count;
  rejected=false;try{await PeopleContactSync.SetEnabledAsync(denied,true);}catch(UnauthorizedAccessException){rejected=true;}
  Check(rejected&&ContactManager.Store.Lists.Count==listsBefore,"Denied annotation access silently published contacts without messaging actions.");
  ContactManager.AnnotationDenied=false;await PeopleContactSync.SetEnabledAsync(denied,false);
  Console.WriteLine("PASS: "+count+" People filtering, annotations, protocol routing, cold/warm launch, Hello/login, account isolation, upsert/delete and sync race checks.");
 }
}
'@
$code='using System;using System.Linq;using System.Collections.Generic;using System.Threading;using System.Threading.Tasks;using Windows.UI.Xaml.Controls;using LumINE.Views;using Windows.ApplicationModel.Contacts;using Windows.Security.Cryptography;using Windows.Security.Cryptography.Core;using Windows.Storage;using Windows.Storage.Streams;using LumINE.Services;using LumINE.Services.Vyline;using LumINE.Utils;'
$code+=Source 'LumINE/Utils/NotificationNavigation.cs'
foreach($p in @('LumINE/Services/AppSettings.cs','LumINE/Utils/PeopleMessageNavigation.cs','LumINE/Services/Vyline/PeopleContactPolicy.cs','LumINE/Services/Vyline/PeopleContactSync.cs')){$code+=Source $p}
Add-Type -TypeDefinition ($code+$fixture)
[PeopleChecks]::Run().GetAwaiter().GetResult() | Out-Null
[xml]$manifest=Get-Content (Join-Path $root 'LumINE/Package.appxmanifest')
if(!($manifest.Package.Capabilities.ChildNodes | Where-Object {$_.Name -eq 'contacts'})){throw 'Contact capability missing'}
$ns=[Xml.XmlNamespaceManager]::new($manifest.NameTable)
$ns.AddNamespace('uap','http://schemas.microsoft.com/appx/manifest/uap/windows10')
if(!$manifest.SelectSingleNode('//uap:Extension[@Category="windows.protocol"]/uap:Protocol[@Name="ms-ipmessaging"]',$ns)){throw 'People message protocol missing'}
