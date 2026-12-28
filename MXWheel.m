#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <IOKit/hid/IOHIDManager.h>
#import <os/log.h>

static const UInt8 gestureButton = 0xc3;
static UInt8 buffer[64], reply[20], feature, command;
static bool received;
static void input(void *ctx, IOReturn status, void *sender, IOHIDReportType type,
                  uint32_t reportID, UInt8 *bytes, CFIndex length) {
    if (status || reportID != 0x11 || length != 20 || bytes[0] != 0x11 ||
        bytes[2] != feature || bytes[3] != command) return;
    memcpy(reply,bytes,20);
    received=true;
}
static bool query(IOHIDDeviceRef d, UInt8 index, UInt8 function, UInt8 a, UInt8 b, UInt8 flags) {
    feature=index;
    command=(function<<4) | 0x0b;
    received=false;
    UInt8 request[20]={0x11,0xff,feature,command,a,b,flags};
    IOReturn err=IOHIDDeviceSetReport(d,kIOHIDReportTypeOutput,0x11,request,sizeof(request));
    if (err) { fprintf(stderr,"HID send error %#x\n",err); return false; }
    CFAbsoluteTime end=CFAbsoluteTimeGetCurrent()+1.2;
    while (!received && CFAbsoluteTimeGetCurrent()<end)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,0.05,true);
    if (!received) fprintf(stderr,"No reply to %02x/%02x\n",feature,command);
    return received;
}
// HID++ 0x2121. Bit 2 reverses the native vertical wheel. Preserve resolution.
static int desiredMode(int mode, bool invert) {
    if (mode & ~6) return -1; // do not touch diverted or unknown modes
    return (mode & 2) | (invert ? 4 : 0);
}
static int check(IOHIDDeviceRef d, int invert) {
    if (!query(d,0,0,0x21,0x21,0) || !reply[4]) return 1;
    UInt8 index=reply[4];
    if (!query(d,index,0,0,0,0)) return 1;
    if (!(reply[5]&4)) return 4;
    if (!query(d,index,1,0,0,0)) return 1;
    UInt8 original=reply[4];
    printf("Wheel mode=%#x inverted=%d\n",original,!!(original&4));
    if (invert<0) return 0;
    int mode=desiredMode(original,invert);
    if (mode<0) return 4;
    if (mode==original) return 0;
    if (!query(d,index,2,mode,0,0) || reply[4]!=mode) return 5;
    return query(d,index,1,0,0,0) && reply[4]==mode ? 0 : 5;
}

// HID++ 0x1b04. Change just the temporary diversion bit for the thumb button.
static int configureGesture(IOHIDDeviceRef device, int divert, UInt8 *featureIndex) {
    if (!query(device, 0, 0, 0x1b, 0x04, 0)) return 1;
    UInt8 index = reply[4];
    if (!index) return 4;
    if (!query(device, index, 2, 0, gestureButton, 0) ||
        reply[4] != 0 || reply[5] != gestureButton) return 1;
    if (divert >= 0 && (reply[6] & 1) != divert) {
        UInt8 flags = 0x02 | divert; // Bit 1 makes the change to bit 0 valid.
        if (!query(device, index, 3, 0, gestureButton, flags) ||
            !query(device, index, 2, 0, gestureButton, 0) ||
            reply[4] != 0 || reply[5] != gestureButton || (reply[6] & 1) != divert) return 5;
    }
    printf("Gesture button diverted=%d\n", reply[6] & 1);
    if (featureIndex) *featureIndex = index;
    return 0;
}

static NSDictionary *mouseMatch(void) {
    return @{@"VendorID":@0x046d,@"ProductID":@0xb023,@"Transport":@"Bluetooth Low Energy"};
}
static int run(int invert, int divert, UInt8 *featureIndex, int *gestureResult) {
    @autoreleasepool {
        NSDictionary *match=mouseMatch();
        IOHIDManagerRef m=IOHIDManagerCreate(NULL,0);
        IOHIDManagerSetDeviceMatching(m,(__bridge CFDictionaryRef)match);
        NSSet *devices=CFBridgingRelease(IOHIDManagerCopyDevices(m));
        if (devices.count!=1) { fprintf(stderr,"Found %lu matching mice\n",devices.count); CFRelease(m); return 2; }
        IOHIDDeviceRef d=(__bridge IOHIDDeviceRef)devices.anyObject;
        IOReturn err=IOHIDDeviceOpen(d,0);
        if(err) { fprintf(stderr,"Open error %#x\n",err); CFRelease(m); return 3; }
        IOHIDDeviceScheduleWithRunLoop(d,CFRunLoopGetCurrent(),kCFRunLoopDefaultMode);
        IOHIDDeviceRegisterInputReportCallback(d,buffer,sizeof(buffer),input,NULL);
        int rc = check(d, invert);
        if (gestureResult) *gestureResult = configureGesture(d, divert, featureIndex);
        IOHIDDeviceUnscheduleFromRunLoop(d,CFRunLoopGetCurrent(),kCFRunLoopDefaultMode);
        IOHIDDeviceClose(d,0);
        CFRelease(m);
        return rc;
    }
}

// The main run loop listens for button reports. HID++ commands run on the serial worker.
static NSUInteger generation;
static dispatch_queue_t worker;
static os_log_t logHandle;
static IOHIDDeviceRef gestureDevice;
static UInt8 gestureBuffer[64], gestureFeature;
static bool gestureHeld, gestureListening;

static bool gesturePressed(UInt8 index, const UInt8 *bytes, CFIndex length, bool *held) {
    if (!index || length < 12 || bytes[0] != 0x11 || bytes[1] != 0xff ||
        bytes[2] != index || bytes[3] != 0) return false;
    bool pressed = false;
    for (int i = 4; i < 12; i += 2)
        if (bytes[i] == 0 && bytes[i + 1] == gestureButton) pressed = true;
    bool newPress = pressed && !*held;
    *held = pressed;
    return newPress;
}

static void gestureInput(void *ctx, IOReturn status, void *sender, IOHIDReportType type,
                         uint32_t reportID, UInt8 *bytes, CFIndex length) {
    if (status || reportID != 0x11 ||
        !gesturePressed(gestureFeature, bytes, length, &gestureHeld)) return;
    os_log(logHandle, "Thumb button pressed");
    NSURL *url = [NSURL fileURLWithPath:@"/System/Applications/Mission Control.app"];
    NSWorkspaceOpenConfiguration *configuration = [NSWorkspaceOpenConfiguration configuration];
    [NSWorkspace.sharedWorkspace openApplicationAtURL:url configuration:configuration
                                    completionHandler:^(NSRunningApplication *app, NSError *error) {
        if (app) os_log(logHandle, "Mission Control opened");
        else os_log_error(logHandle, "Mission Control launch failed: %{public}@", error);
    }];
}

static void closeGestureDevice(void) {
    if (!gestureDevice) return;
    if (gestureListening) {
        IOHIDDeviceUnscheduleFromRunLoop(gestureDevice, CFRunLoopGetMain(), kCFRunLoopCommonModes);
        IOHIDDeviceClose(gestureDevice, 0);
    }
    CFRelease(gestureDevice);
    gestureDevice = NULL;
    gestureFeature = 0;
    gestureHeld = gestureListening = false;
}

static bool listenForGesture(void) {
    if (gestureListening || !gestureDevice) return gestureListening;
    IOReturn result = IOHIDDeviceOpen(gestureDevice, 0);
    if (result) {
        os_log_error(logHandle, "Thumb button listener could not open mouse: %{public}#x", result);
        return false;
    }
    IOHIDDeviceRegisterInputReportCallback(gestureDevice, gestureBuffer, sizeof(gestureBuffer),
                                           gestureInput, NULL);
    IOHIDDeviceScheduleWithRunLoop(gestureDevice, CFRunLoopGetMain(), kCFRunLoopCommonModes);
    gestureListening = true;
    return true;
}

static void attempt(NSUInteger ticket, unsigned retry, double delay) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay*NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (generation!=ticket) return;
        bool listening = listenForGesture();
        dispatch_async(worker, ^{
            UInt8 index = 0;
            int button = listening ? 1 : 3;
            int rc = run(1, 1, &index, listening ? &button : NULL);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (ticket!=generation) return;
                if (rc==0) os_log(logHandle, "Vertical wheel inversion confirmed");
                if (button==0 && gestureDevice) {
                    if (gestureFeature != index)
                        os_log(logHandle, "Thumb button diversion confirmed");
                    gestureFeature = index;
                }
                if (rc==2 || rc==4) {
                    os_log(logHandle,"No single compatible mouse or unsupported mode, result=%{public}d",rc);
                }
                if (button==4) os_log(logHandle, "Thumb button diversion is unsupported");
                if ((rc==0 || rc==2 || rc==4) &&
                    (button==0 || button==4 || rc==2)) return;
                // During reconnect, login or Secure Input the device may be unavailable.
                static const double delays[]={1,3,10,30,60,180};
                unsigned last=sizeof(delays)/sizeof(delays[0])-1;
                if (retry==0 || retry==last)
                    os_log(logHandle,"HID temporarily unavailable, wheel=%{public}d, thumb button=%{public}d, retry=%{public}u",rc,button,retry);
                attempt(ticket,MIN(retry+1,last),delays[retry]);
            });
        });
    });
}

static void scheduleCheck(const char *reason) {
    os_log(logHandle,"Check requested by %{public}s",reason);
    attempt(++generation,0,0.65);
}
static void connected(void *ctx, IOReturn status, void *sender, IOHIDDeviceRef d) {
    if (status) return;
    if (gestureDevice != d) {
        closeGestureDevice();
        CFRetain(d);
        gestureDevice = d;
    }
    scheduleCheck("Bluetooth device attachment");
}
static void disconnected(void *ctx, IOReturn status, void *sender, IOHIDDeviceRef d) {
    ++generation;
    if (gestureDevice == d) closeGestureDevice();
    os_log(logHandle,"Mouse detached");
}
static int watch(void) {
    logHandle=os_log_create("local.mxwheel.auto","watch");
    worker=dispatch_queue_create("local.mxwheel.auto.worker",DISPATCH_QUEUE_SERIAL);
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
    IOHIDManagerRef monitor=IOHIDManagerCreate(NULL,kIOHIDManagerOptionIndependentDevices);
    if (!monitor) return 1;
    IOHIDManagerSetDeviceMatching(monitor,(__bridge CFDictionaryRef)mouseMatch());
    IOHIDManagerRegisterDeviceMatchingCallback(monitor,connected,NULL);
    IOHIDManagerRegisterDeviceRemovalCallback(monitor,disconnected,NULL);
    IOHIDManagerSetDispatchQueue(monitor,dispatch_get_main_queue());
    IOHIDManagerActivate(monitor);
    NSNotificationCenter *center=NSWorkspace.sharedWorkspace.notificationCenter;
    for (NSString *name in @[NSWorkspaceDidWakeNotification,NSWorkspaceSessionDidBecomeActiveNotification,
                             NSWorkspaceScreensDidWakeNotification]) {
        [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                       usingBlock:^(NSNotification *note) { scheduleCheck(note.name.UTF8String); }];
    }
    scheduleCheck("launch");
    [NSApp run];
    closeGestureDevice();
    IOHIDManagerCancel(monitor);
    CFRelease(monitor);
    return 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc==2 && !strcmp(argv[1],"--test")) {
            for (int i=0;i<256;i++) {
                if (i==0 || i==2 || i==4 || i==6) {
                    if (desiredMode(i,true)!=(i|4) || desiredMode(i,false)!=(i&~4)) return 1;
                } else if (desiredMode(i,true)!=-1 || desiredMode(i,false)!=-1) return 1;
            }
            puts("PASS all 256 wheel modes, both directions");
            bool held = false;
            UInt8 press[20] = {0x11, 0xff, 7, 0, 0, 0x53, 0, gestureButton};
            UInt8 release[20] = {0x11, 0xff, 7, 0};
            UInt8 reply[20] = {0x11, 0xff, 7, 0x2b};
            if (gesturePressed(8, press, sizeof(press), &held) ||
                gesturePressed(7, press, 10, &held) ||
                gesturePressed(7, release, sizeof(release), &held) ||
                !gesturePressed(7, press, sizeof(press), &held) ||
                gesturePressed(7, press, sizeof(press), &held) ||
                gesturePressed(7, reply, sizeof(reply), &held) || !held ||
                gesturePressed(7, release, sizeof(release), &held) || held ||
                !gesturePressed(7, press, sizeof(press), &held)) return 1;
            puts("PASS thumb button reports, one action per press");
            return 0;
        }
        if (argc==2 && !strcmp(argv[1],"--check")) return run(-1, -1, NULL, NULL);
        if (argc==2 && !strcmp(argv[1],"--check-gesture")) {
            int button = 0;
            int rc = run(-1, -1, NULL, &button);
            return rc ?: button;
        }
        if (argc==2 && !strcmp(argv[1],"--watch")) return watch();
        if (argc==2 && !strcmp(argv[1],"--restore")) {
            int button = 0;
            int rc = run(0, 0, NULL, &button);
            return rc ?: button;
        }
        if (!CGPreflightListenEventAccess()) {
            CGRequestListenEventAccess();
            [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"]];
            return 3;
        }
        if (argc==2 && !strcmp(argv[1],"--authorize")) {
            puts("Input Monitoring granted");
            return 0;
        }
        return run(1, -1, NULL, NULL);
    }
}
