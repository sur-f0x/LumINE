using System;
using System.Threading;
using System.Threading.Tasks;
using Windows.ApplicationModel.Core;
using Windows.Graphics.Imaging;
using Windows.Storage;
using Windows.UI.Xaml.Media.Imaging;

namespace LumINE.Utils
{
    // Cold login can start hundreds of avatar loads alongside chat media.
    // Bound native decodes process-wide and create XAML objects only on the UI.
    public static class UiImageLoader
    {
        private static readonly SemaphoreSlim DecodeGate = new SemaphoreSlim(1, 1);
        public static async Task<BitmapImage> LoadAsync(StorageFile file, int maxEdge, CancellationToken cancellation = default(CancellationToken))
        {
            int generation = ForegroundUi.Generation;
            // Even cached files can complete synchronously. Leave the native
            // item-realization callback before creating or changing XAML images.
            await Task.Yield();
            await DecodeGate.WaitAsync(cancellation);
            try
            {
                if (!ForegroundUi.IsCurrent(generation)) return null;
                BitmapImage image = null;
                await UiDispatcher.RunAsync(CoreApplication.MainView.Dispatcher, async () =>
                {
                    if (!ForegroundUi.IsCurrent(generation)) return;
                    cancellation.ThrowIfCancellationRequested();
                    using (var stream = await file.OpenAsync(FileAccessMode.Read))
                    {
                        var decoder = await BitmapDecoder.CreateAsync(stream);
                        int width, height;
                        ImageDecodeSize.Fit(decoder.PixelWidth, decoder.PixelHeight, maxEdge, out width, out height);
                        if (!ForegroundUi.IsCurrent(generation)) return;
                        cancellation.ThrowIfCancellationRequested();
                        stream.Seek(0);
                        image = new BitmapImage { DecodePixelWidth = width, DecodePixelHeight = height };
                        await image.SetSourceAsync(stream);
                    }
                    if (!ForegroundUi.IsCurrent(generation) || cancellation.IsCancellationRequested) image = null;
                });
                return image;
            }
            finally { DecodeGate.Release(); }
        }
    }

    public static class ImageDecodeSize
    {
        public static void Fit(uint sourceWidth, uint sourceHeight, int maxEdge, out int width, out int height)
        {
            if (sourceWidth == 0 || sourceHeight == 0 || maxEdge <= 0) throw new ArgumentOutOfRangeException("sourceWidth");
            double scale = Math.Min(1.0, maxEdge / (double)Math.Max(sourceWidth, sourceHeight));
            width = Math.Max(1, (int)(sourceWidth * scale));
            height = Math.Max(1, (int)(sourceHeight * scale));
        }
    }
}
