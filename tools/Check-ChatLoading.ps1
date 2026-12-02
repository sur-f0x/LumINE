$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
function Source($p){[regex]::Replace([IO.File]::ReadAllText((Join-Path $root $p)),'(?m)^using [^\r\n]+;\r?\n','')}
$vm=Source 'LumINE/ViewModels/ChatRoomViewModel.cs'
function Method($name){
 $m=[regex]::Match($vm,'(?m)^        (?:private|public) .*\b'+$name+'\(')
 if(!$m.Success){throw "Missing $name"};$b=$vm.IndexOf('{',$m.Index);$depth=1;$end=$b+1
 while($depth -gt 0){if($vm[$end] -eq '{'){$depth++};if($vm[$end] -eq '}'){$depth--};$end++}
 $vm.Substring($m.Index,$end-$m.Index)
}
$methods=@('Deactivate','IsActive','LoadMessagesAsync','LoadMessagesCoreAsync','LoadOlderHistoryAsync','LoadHistoryCoreAsync','PrepareMedia','LoadMessageImageAsync')|ForEach-Object{Method $_}
$fixture=@'
namespace Windows.ApplicationModel.Core{public static class CoreApplication{public static object MainView=new View();public class View{public object Dispatcher=new object();}}}
namespace Windows.Storage{
 public enum FileAccessMode{Read}
 public class Stream:IDisposable{public uint Width,Height;public void Seek(ulong p){}public void Dispose(){}}
 public class StorageFile{public uint Width=4096,Height=2048;public Task<Stream> OpenAsync(FileAccessMode mode){return Task.FromResult(new Stream{Width=Width,Height=Height});}}
}
namespace Windows.Graphics.Imaging{
 public class BitmapDecoder{
  public uint PixelWidth,PixelHeight;
  public static Task<BitmapDecoder> CreateAsync(Windows.Storage.Stream stream){return Task.FromResult(new BitmapDecoder{PixelWidth=stream.Width,PixelHeight=stream.Height});}
 }
}
namespace Windows.UI.Xaml.Media.Imaging{
 public class BitmapImage{
  public static int Active,Maximum,Created;public static TaskCompletionSource<bool> Pause;
  public int DecodePixelWidth,DecodePixelHeight;
  public BitmapImage(){if(!LumINE.Utils.UiDispatcher.InUi)throw new Exception("XAML bitmap created off dispatcher");Created++;}
  public async Task SetSourceAsync(Windows.Storage.Stream stream){int n=Interlocked.Increment(ref Active);Maximum=Math.Max(Maximum,n);try{if(Pause!=null)await Pause.Task;else await Task.Delay(1);}finally{Interlocked.Decrement(ref Active);}}
 }
}
namespace LumINE.Utils{
 public static class ForegroundUi{public static int Generation;public static bool Ready=true;public static bool IsCurrent(int n){return Ready&&n==Generation;}}
 public static class UiDispatcher{public static bool InUi;public static async Task RunAsync(object dispatcher,Func<Task> work){InUi=true;try{await work();}finally{InUi=false;}}}
 public static class CrashDiagnostics{public static int Errors;public static void Record(string stage,Exception ex){Errors++;}}
}
namespace LumINE.Models{
 public class Message{public string Id,MediaLoadError;public int ContentType=1;public bool IsDateSeparator,IsRevoked;public object MediaImage;}
}
namespace LumINE.Services.Vyline{
 public static class SessionManager{public static LineSession Current;}
 public class LineSession{public Line Line=new Line();public Store Store=new Store();}
 public class Store{public List<Message> GetCachedMessages(string chat){return new List<Message>{new Message{Id="cached"}};}}
 public class Line{
  public int CachedCalls,LatestCalls,HistoryCalls;
  public TaskCompletionSource<List<Message>> Cached=new TaskCompletionSource<List<Message>>(),Latest=new TaskCompletionSource<List<Message>>(),History=new TaskCompletionSource<List<Message>>();
  public Task<List<Message>> FetchCachedLatestMessagesAsync(string c,int n){CachedCalls++;return Cached.Task;}
  public Task<List<Message>> FetchLatestMessagesAsync(string c,int n){LatestCalls++;return Latest.Task;}
  public Task<List<Message>> FetchMessagesAsync(string c,int n){HistoryCalls++;return History.Task;}
 }
 public static class MessageMediaCache{
  public static int Requests;public static TaskCompletionSource<object> Download=new TaskCompletionSource<object>();
  public static Task<object> GetImageAsync(LineSession session,Message message,CancellationToken cancellation){Requests++;return Download.Task;}
 }
}
public class LoadView{
 string _chatMid="cgroup";bool _historyLoaded;Task _latestLoadTask,_historyTask;
 CancellationTokenSource _lifetime=new CancellationTokenSource();SemaphoreSlim _mediaGate=new SemaphoreSlim(4,4);System.Collections.Concurrent.ConcurrentDictionary<Message,byte> _mediaLoads=new System.Collections.Concurrent.ConcurrentDictionary<Message,byte>();
 public string StatusMessage;public int Displays;public int PendingMedia{get{return _mediaLoads.Count;}}public int Slots{get{return _mediaGate.CurrentCount;}}
 Task RunBusyAsync(Func<Task> work){return work();}void DisplayMessages(LineSession session,List<Message> messages){if(IsActive(session))Displays++;}
__METHODS__
}
public static class LoadingChecks{
 static int count;static void Check(bool ok,string message){if(!ok)throw new Exception(message);count++;}
 static List<Message> Rows(){return new List<Message>{new Message{Id="1"}};}
 public static async Task Run(){
  int w,h;ImageDecodeSize.Fit(4096,2048,96,out w,out h);Check(w==96&&h==48,"Large avatar decoded at full resolution.");
  ImageDecodeSize.Fit(200,10000,640,out w,out h);Check(w==12&&h==640,"Tall chat image escaped the pixel budget.");
  ImageDecodeSize.Fit(20,10,96,out w,out h);Check(w==20&&h==10,"Small avatars should not be enlarged.");
  var rnd=new Random(4);for(int i=0;i<1000;i++){ImageDecodeSize.Fit((uint)rnd.Next(1,100000),(uint)rnd.Next(1,100000),640,out w,out h);Check(w>0&&h>0&&w<=640&&h<=640,"Decode size exceeds bound.");}
  var loads=Enumerable.Range(0,100).Select(_=>UiImageLoader.LoadAsync(new Windows.Storage.StorageFile(),96)).ToArray();await Task.WhenAll(loads);
  Check(BitmapImage.Maximum==1&&loads.All(t=>t.Result.DecodePixelWidth==96),"Cold-login native decodes overlapped or ignored thumbnail limits.");
  BitmapImage.Pause=new TaskCompletionSource<bool>();var decoding=UiImageLoader.LoadAsync(new Windows.Storage.StorageFile(),640);var cancelled=new CancellationTokenSource();var queued=UiImageLoader.LoadAsync(new Windows.Storage.StorageFile(),96,cancelled.Token);cancelled.Cancel();
  bool stopped=false;try{await queued;}catch(OperationCanceledException){stopped=true;}Check(stopped,"Cancelled queued decode still ran.");
  ForegroundUi.Ready=false;BitmapImage.Pause.SetResult(true);Check(await decoding==null,"Decode completed into a hidden UI.");BitmapImage.Pause=null;ForegroundUi.Generation++;ForegroundUi.Ready=true;
  Check(await UiImageLoader.LoadAsync(new Windows.Storage.StorageFile(),96)!=null,"Cancelled decode retained the process-wide gate.");
  var session=new LineSession();SessionManager.Current=session;var view=new LoadView();var first=view.LoadMessagesAsync();var second=view.LoadMessagesAsync();
  Check(object.ReferenceEquals(first,second)&&session.Line.CachedCalls==1,"Simultaneous initial refresh started duplicate loads.");
  session.Line.Cached.SetResult(Rows());await Task.Delay(1);Check(session.Line.LatestCalls==1,"Initial cached load did not advance to newest messages.");
  session.Line.Latest.SetResult(Rows());await first;Check(view.Displays==2,"Initial cached/network publication was lost.");
  session=new LineSession();SessionManager.Current=session;view=new LoadView();first=view.LoadMessagesAsync();view.Deactivate();session.Line.Cached.SetResult(Rows());await first;
  Check(view.Displays==0&&session.Line.LatestCalls==0,"A closed chat started a network/UI update after cache completion.");
  Check(view.LoadMessagesAsync().IsCompleted&&view.LoadOlderHistoryAsync().IsCompleted&&session.Line.HistoryCalls==0,"Closed chat started more history work.");
  session=new LineSession();SessionManager.Current=session;view=new LoadView();first=view.LoadMessagesAsync();SessionManager.Current=new LineSession();session.Line.Cached.SetResult(Rows());await first;
  Check(view.Displays==0&&session.Line.LatestCalls==0,"A previous account published into the current UI.");
  session=new LineSession();SessionManager.Current=session;view=new LoadView();first=view.LoadOlderHistoryAsync();view.Deactivate();session.Line.History.SetResult(Rows());await first;Check(view.Displays==0,"Old history request published after navigation away.");
  view=new LoadView();var messages=Enumerable.Range(0,12).Select(i=>new Message{Id=i.ToString()}).ToList();foreach(var m in messages)view.PrepareMedia(m);
  Check(MessageMediaCache.Requests==4,"Media concurrency was unbounded.");view.Deactivate();MessageMediaCache.Download.SetResult(new object());
  for(int i=0;i<500&&view.PendingMedia>0;i++)await Task.Delay(10);
  Check(view.PendingMedia==0&&view.Slots==4&&messages.All(m=>m.MediaImage==null),"Cancelled media callbacks leaked a gate or changed an unloaded row: pending="+view.PendingMedia+" slots="+view.Slots);
  Check(CrashDiagnostics.Errors==0,"Expected cancellation was recorded as a load failure.");
  Console.WriteLine("PASS: "+count+" cold-image sizing/serialization, queued cancellation, single-flight load, stale account/navigation and media lifetime checks.");
 }
}
'@
# The production loader dispatches to MainView.Dispatcher. The shim exposes that
# exact shape without creating WinRT objects on this test host.
$fixture=$fixture.Replace('public static object MainView=new View();','public static View MainView=new View();')
$code='using System;using System.Linq;using System.Collections.Generic;using System.Threading;using System.Threading.Tasks;using Windows.ApplicationModel.Core;using Windows.Graphics.Imaging;using Windows.Storage;using Windows.UI.Xaml.Media.Imaging;using LumINE.Utils;using LumINE.Models;using LumINE.Services.Vyline;'
Add-Type -TypeDefinition ($code+(Source 'LumINE/Utils/UiImageLoader.cs')+$fixture.Replace('__METHODS__',($methods -join "`n"))) -IgnoreWarnings -WarningAction SilentlyContinue
[LoadingChecks]::Run().GetAwaiter().GetResult() | Out-Null
