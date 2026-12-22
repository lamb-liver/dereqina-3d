# Build 35 驗證紀錄

2026-12-22 · [Build 35 原始碼](../../macos/src/) · [本倉庫 CI 紀錄](https://github.com/lamb-liver/dereqina-3d/actions/workflows/ci.yml)

本頁保留遷移前 Build 35 的開發機觀測、原始資料與複驗方法。新倉庫的 CI 另行執行。macOS 是首階段驗收平台。Windows 只有主機測試與交叉編譯，實機另驗。Linux 有 X11 自動測試，實機不列為發布門檻。CI 通過不表示已完成下載、安裝、電池或長期使用驗收。

## 1. 測試物與來源

Apple M4、24 GiB、macOS 27.2.1（26B131）、arm64、交流電。0.6.0（35）從工作目錄的 App 執行。以下命令在倉庫根目錄執行，使用自己的建置成品。請勿在仍需保留舊 App 的工作目錄直接重建。

~~~sh
app='./德蕾琪娜3D.app'
plutil -extract CFBundleVersion raw -o - "$app/Contents/Info.plist"
shasum -a 256 "$app/Contents/MacOS/Dereqina3D" macos/{pack,Extras}/manifest.json
codesign -dv --verbose=4 "$app" 2>&1 | grep -E '^(Identifier|Signature|TeamIdentifier|CDHash)'
codesign --verify --strict "$app"
echo "verify=$?"
spctl --assess --type execute --verbose=4 "$app"
echo "assess=$?"
xattr -p com.apple.quarantine "$app"
~~~

本機輸出節錄如下。二進位雜湊僅識別這份本機產物，其他工具鏈或建置產物可能不同。

~~~text
35
1d90359508387e10190c7083bca5343601861ee3a86679e2bb0fe33be8e48383  ./德蕾琪娜3D.app/Contents/MacOS/Dereqina3D
1a90fe627dd028e0fa062be83a3400f8ae04bcd5c8799b110595fa13c58dd16b  macos/pack/manifest.json
03a613fa1d1bea46cb69f3538129a88c5d2bbe1f4fe62e53413b6f4ef6af81f7  macos/Extras/manifest.json
Identifier=local.dereqina.pet3d.companion
CDHash=806abeb5e69b0ba7ef328e32fd5d36b0553c1d05
Signature=adhoc
TeamIdentifier=not set
verify=0
./德蕾琪娜3D.app: rejected
assess=3
xattr: ./德蕾琪娜3D.app: No such xattr: com.apple.quarantine
~~~

臨時簽章的完整性驗證通過，這台機器的執行政策評估拒絕。檔案沒有下載隔離標記。本次沒有透過瀏覽器下載再安裝，不能推論其他使用者一定看到哪個對話框。[Apple 安全開啟說明](https://support.apple.com/zh-tw/102445)

**登入項目**　同一台開發機、同一個已執行的 Build 35 行程，從選單列開啟「設定 → 一般」，讀取登入項目狀態，關閉設定再重複，共 3 次。透過輔助使用介面讀取文字，沒有切換勾選、註冊或撤銷。3/3 顯示「登入項目：失敗 · macOS 找不到此 App 的登入項目，請在系統設定中確認。」[狀態對應](../../macos/src/pet-main.swift#L1490-L1508)與[設定視窗](../../macos/src/SettingsWindow.swift#L147-L151)。這是單機重複觀測，缺少乾淨帳戶、Applications 路徑、重開機與其他機型對照，成因未定。

## 2. 常駐成本的短時樣本

[原始 181 筆讀值](resources.csv) · 2026-12-22 00:17:28 至 00:20:29 UTC。已執行約 8 分 43 秒後開始，每秒取一次，首筆為零點，共 180 個區間。只讀取桌寵本身的行程計數器，沒有調整使用者模式或偏好。未固定角色活動、尺寸、前景工作、顯示內容或其他程序負載。這三分鐘是連續觀察，不能拆成三輪獨立試驗。

| 指標 | 本機讀值 | 解讀 |
| --- | ---: | --- |
| 經過時間／CPU 累積 | 180.667169 秒／8.80891679 秒 | 100% 為一核心，兩者相除後乘 100 得平均 4.88% |
| 每段 CPU 中位／P95／峰值 | 4.12%／10.22%／11.22% | 每段分別用相鄰兩筆的時間差與 CPU 差 |
| RSS 中位／峰值 | 250.06／281.64 MiB | 駐留記憶體 |
| 實體佔用中位／峰值 | 118.17／119.14 MiB | 與 RSS 口徑不同，不可相加 |
| 實體佔用首筆／末筆 | 113.55／118.80 MiB | 缺少 8 小時同狀態對照，無法判定洩漏 |
| 中斷喚醒計數增量 | 5,170，約 28.62 次／秒 | 這個計數不表示電腦從睡眠喚醒了 5,170 次 |
| ri_energy_nj 增量 | 1,512,331,402 nJ，約 1.51 J | 只報系統歸屬給行程的累積欄位，未校準，不能推算整機用電 |

未量 WindowServer 增量、GPU、風扇或電池放電。此數據不支援「低耗電」「不影響遊戲」或「比前版省電」。[活動監視器的能源影響](https://support.apple.com/guide/activity-monitor/view-energy-consumption-actmntr43697/mac)是相對指標，另需 [Apple 能耗量測](https://developer.apple.com/documentation/xcode/reducing-your-app-s-battery-use)與同場關閉對照。

### 重跑採樣

把下列內容存為 sample.c，使用本機支援 RUSAGE_INFO_V6 的 SDK，編譯後指向由你確認的唯一桌寵 PID。樣本沒有帳號、視窗標題或滑鼠軌跡。

~~~sh
clang -O2 -Wall sample.c -o sample
pgrep -x Dereqina3D
read -r pid
./sample "$pid" > new-resources.csv
~~~

~~~c
#include <libproc.h>
#include <sys/resource.h>
#include <mach/mach_time.h>
#include <time.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
int main(int argc, char **argv) {
    if (argc!=2) return 1;
    int pid=atoi(argv[1]);
    mach_timebase_info_data_t tb;
    mach_timebase_info(&tb);
    double start=0, cpu0=0;
    unsigned long long energy0=0, wake0=0, born=0;
    puts("t_s,cpu_s,rss_MiB,footprint_MiB,interrupt_wakeups,energy_nJ");
    for (int i=0;i<=180;i++) {
        struct rusage_info_v6 r={0};
        if(proc_pid_rusage(pid,RUSAGE_INFO_V6,(rusage_info_t*)&r)!=0) return 2;
        double t=clock_gettime_nsec_np(CLOCK_MONOTONIC)/1e9;
        double cpu=(r.ri_user_time+r.ri_system_time)*(double)tb.numer/tb.denom/1e9;
        if(!i){start=t;cpu0=cpu;wake0=r.ri_interrupt_wkups;energy0=r.ri_energy_nj;born=r.ri_proc_start_abstime;}
        if(r.ri_proc_start_abstime!=born) return 3;
        printf("%.6f,%.8f,%.3f,%.3f,%llu,%llu\n",t-start,cpu-cpu0,r.ri_resident_size/1048576.,r.ri_phys_footprint/1048576.,r.ri_interrupt_wkups-wake0,r.ri_energy_nj-energy0);
        fflush(stdout);
        if(i<180) sleep(1);
    }
}
~~~

## 3. 素材初始化與離屏繪圖

執行 [benchmark.py](../../macos/verification/benchmark.py)，同一台機器 20 個全新測試行程，使用隔離偏好，未清空系統檔案快取。[原始 20 輪](draw.csv)。P95 取由小到大第 ⌈0.95 × n⌉ 筆。前兩欄計時起點相同，不要相加。

| 單位為毫秒 | 中位 | P95 | 最長 |
| --- | ---: | ---: | ---: |
| 素材初始化 | 173.89 | 180.60 | 192.67 |
| 初始化至待機首繪 | 191.11 | 200.91 | 206.87 |
| wind 第一次取用與繪圖 | 11.03 | 12.01 | 12.49 |

這裡沒有量從 Finder 開啟到可操作的時間，也沒有量實際螢幕每幀呈現間隔。複驗命令如下。

~~~sh
python3 macos/verification/benchmark.py
python3 macos/verification/test.py macos/pack --replay
shasum -a 256 docs/build35/*.csv
~~~

~~~text
PASS replay (26 checkpoints)
c078323caa83f41ff2ea318e78739182598dddde1e0dbf5fc0d273f8f7d95f03  docs/build35/draw.csv
b7a7f9d47e88d5496084b0fec1add78ba2031537275749a296fc3909dcf4dee9  docs/build35/resources.csv
~~~

[重播腳本](../../macos/verification/replay.swift)固定時鐘、亂數與事件，[預期輸出](../../macos/verification/replay.expected)來自拆分前。這組回歸可比對動作、位置、排隊和顯示狀態，不測真人感受。其他測試入口及需要登入桌面的條件見 [macOS 說明](../../macos/README.md)。

## 4. 姿勢銜接的反例

[基本清單](../../macos/pack/manifest.json)有 12 筆，[附加清單](../../macos/Extras/manifest.json)有 16 筆，start 和 stop 各重複一次，共 26 個不同 ID，清單均標示 15 fps。左右版本和由程式選取的姿勢也算 ID，不能視為 26 種獨立故事或互動。

以下 Python 3 程式對所有 144 × 156 遮罩點做檢查。門檻為 alpha 大於 24，差異為兩組輪廓的對稱差除以聯集。程式執行時的[快速比對](../../macos/src/Pet3DView.swift#L22-L43)會略過部分像素，這裡改用完整遮罩。索引從 0 起算，重心採所有有效點等權平均，Y 正方向朝下。

~~~python
import zlib
from pathlib import Path
def plane(pack,clip,i):
    b=zlib.decompress(Path(f'macos/{pack}/masks/{clip}.deflate').read_bytes(),-15)
    n=144*156
    return {j for j,x in enumerate(b[n*i:n*i+n]) if x>24}
def gap(a,b):return 100*len(a^b)/len(a|b)
def center(a):return [sum(i%144 for i in a)/len(a),sum(i//144 for i in a)/len(a)]
def delta(a,b):return [round(y-x,5) for x,y in zip(center(a),center(b))]
a,b=[plane('Extras','seatpat',i) for i in (22,23)]
for i in (0,22,23,24):
    c=plane('pack','perch',i)
    print(i,len(c),len(b^c),round(gap(b,c),5),delta(b,c))
print('entry',delta(a,b),'exit',delta(plane('pack','perch',23),plane('pack','perch',24)))
print('width',sorted({max(x)-min(x)+1 for i in range(90) for x in [[j%144 for j in plane('pack','idle',i)]]}))
~~~

| 比較 | 實測 |
| --- | --- |
| 待機 90 格外接寬 | 42 或 43 格，面板 144 pt 時約 42–43 pt，108 pt 時約 31.5–32.25 pt |
| seatpat[23] → perch[0] | 輪廓差 364／3,295，約 11.05% |
| seatpat[23] → perch[23] | 0／3,114，輪廓一致 |
| seatpat[22] → seatpat[23] | 重心位移 (+0.17281, +0.11910) |
| perch[23] → perch[24] | 重心位移 (+0.06064, −0.04005) |

目前[坐姿回復](../../macos/src/pet-main.swift#L3131-L3143)預設從索引 0 進入，另有[淡化判斷](../../macos/src/pet-main.swift#L2553-L2586)。若直接接 23，可能連續兩次顯示同一輪廓，且下一步的垂直重心變化反向。位移不到一個遮罩點，不能據此判定肉眼可見的頓挫。這裡未量 RGB、局部特徵速度、淡化後的畫面或真人偏好。索引 23 僅為候選，未更動動作。
