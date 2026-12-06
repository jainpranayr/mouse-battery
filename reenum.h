// Re-enumerate a USB device (same as unplug/replug). Works without root.
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>

static inline int reenumerateUSB(int vid, int pid) {
    CFMutableDictionaryRef m = IOServiceMatching("IOUSBHostDevice");
    CFNumberRef v = CFNumberCreate(NULL, kCFNumberIntType, &vid), p = CFNumberCreate(NULL, kCFNumberIntType, &pid);
    CFDictionarySetValue(m, CFSTR("idVendor"), v);
    CFDictionarySetValue(m, CFSTR("idProduct"), p);
    CFRelease(v); CFRelease(p);
    io_service_t s = IOServiceGetMatchingService(kIOMainPortDefault, m); // consumes m
    if (!s) return -1;
    IOCFPlugInInterface **pi = NULL; SInt32 score;
    kern_return_t kr = IOCreatePlugInInterfaceForService(s, kIOUSBDeviceUserClientTypeID, kIOCFPlugInInterfaceID, &pi, &score);
    IOObjectRelease(s);
    if (kr || !pi) return kr ? kr : -1;
    IOUSBDeviceInterface650 **dev = NULL;
    (*pi)->QueryInterface(pi, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID650), (LPVOID *)&dev);
    IODestroyPlugInInterface(pi);
    if (!dev) return -1;
    kr = (*dev)->USBDeviceOpen(dev);
    if (!kr) { kr = (*dev)->USBDeviceReEnumerate(dev, 0); (*dev)->USBDeviceClose(dev); }
    (*dev)->Release(dev);
    return kr;
}
