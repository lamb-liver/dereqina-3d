# Read only the active C preview. Leave it in long-walk mode for the whole sample.
param([ValidateRange(5,3600)][int]$Seconds=60)
$ErrorActionPreference='Stop'
$preview=Get-Process -Name DereqinaPreview
if (@($preview).Count -ne 1) {throw 'Expected one preview process.'}
if (-not ('CPreviewMeter' -as [type])) {
Add-Type @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
public static class CPreviewMeter {
    delegate bool Visitor(IntPtr h,IntPtr data);
    [DllImport("user32")] static extern bool EnumThreadWindows(int thread,Visitor visit,IntPtr data);
    [DllImport("user32",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder s,int n);
    [DllImport("user32")] static extern IntPtr GetDlgItem(IntPtr h,int id);
    [DllImport("user32")] static extern bool GetWindowRect(IntPtr h,out Rect rect);
    [DllImport("user32",CharSet=CharSet.Unicode)] static extern IntPtr SendMessageTimeout(
        IntPtr h,int msg,int n,StringBuilder s,int flags,int timeout,out IntPtr result);
    struct Rect {public int x,y,right,bottom;}
    public static void Sample(Process p,int seconds) {
        IntPtr panel=IntPtr.Zero,status=IntPtr.Zero;
        foreach(ProcessThread thread in p.Threads) {
            EnumThreadWindows(thread.Id,(h,data)=>{
                var cls=new StringBuilder(100);
                GetClassName(h,cls,100);
                if(cls.ToString()=="DereqinaCPanel") panel=h;
                if(cls.ToString()=="#32770" && GetDlgItem(h,101)!=IntPtr.Zero) status=GetDlgItem(h,101);
                return true;
            },IntPtr.Zero);
        }
        if(panel==IntPtr.Zero || status==IntPtr.Zero) throw new Exception("Wait until the preview starts walking.");
        var times=new List<long>();
        int x=int.MinValue,slow=0;
        long last=0;
        string previous="";
        double cpu=p.TotalProcessorTime.TotalMilliseconds;
        var watch=Stopwatch.StartNew();
        while(watch.ElapsedMilliseconds<seconds*1000) {
            Rect r;
            if(!GetWindowRect(panel,out r)) throw new Exception("Preview closed.");
            if(x!=r.x) {
                long now=watch.ElapsedMilliseconds;
                var label=new StringBuilder(100);
                IntPtr result;
                if(SendMessageTimeout(status,13,100,label,2,1000,out result)==IntPtr.Zero)
                    throw new Exception("Status unavailable.");
                string state=label.ToString();
                if(state==previous && state.Contains("走")) {
                    times.Add(now-last);
                    if(now-last>100) slow++;
                }
                previous=state; last=now; x=r.x;
            }
            System.Threading.Thread.Sleep(3);
        }
        p.Refresh();
        times.Sort();
        int n=times.Count;
        if(n<2) throw new Exception("Not enough walking samples.");
        Console.WriteLine("n={0} median={1}ms p95={2}ms max={3}ms over100={4}",
            n,times[n/2],times[(int)(n*.95)],times[n-1],slow);
        Console.WriteLine("CPU={0:F2}ms/s working={1:F2}MiB private={2:F2}MiB",
            (p.TotalProcessorTime.TotalMilliseconds-cpu)*1000/watch.ElapsedMilliseconds,
            p.WorkingSet64/1048576.0,p.PrivateMemorySize64/1048576.0);
    }
}
"@
}
[CPreviewMeter]::Sample($preview,$Seconds)
