#include <libproc.h>
#include <sys/resource.h>
#include <mach/mach_time.h>
#include <stdio.h>
#include <unistd.h>
#include <stdlib.h>
#include <time.h>
#include <string.h>
int main(int argc,char**argv){
 if(argc<4)return 1;
 int pid=atoi(argv[1]); int count=atoi(argv[2]); int ms=atoi(argv[3]);
 mach_timebase_info_data_t tb; mach_timebase_info(&tb);
 struct rusage_info_v4 r={};
 double prev=0,t=0;
 for(int i=0;i<=count;i++){
 if(proc_pid_rusage(pid,RUSAGE_INFO_V4,(rusage_info_t*)&r)!=0){perror("rusage");return 2;}
 double now=(double)clock_gettime_nsec_np(CLOCK_MONOTONIC)/1e9;
 double cpu=(double)(r.ri_user_time+r.ri_system_time)*tb.numer/tb.denom/1e9;
 char label[128]="none";FILE*fp=fopen("phase","r");if(fp){fscanf(fp,"%127s",label);fclose(fp);}
 if(i)printf("%d,%.3f,%s,%.3f,%.3f,%.3f,%llu\n",pid,(double)clock_gettime_nsec_np(CLOCK_REALTIME)/1e9,label,100*(cpu-prev)/(now-t),r.ri_resident_size/1048576.,r.ri_phys_footprint/1048576.,(unsigned long long)r.ri_pageins);
 fflush(stdout);prev=cpu;t=now;if(i<count)usleep(ms*1000);
 }
}
