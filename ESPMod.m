// ESPMod.m
// VOLATILE: oyun güncellenince offsetleri yeniden bul. base = mach_header adresi, offsetler header'a göre.

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <mach/mach.h>
#import <mach-o/dyld.h>
#include <stdint.h>

static const uintptr_t kOffEntityList   = 0x0;   // base + X -> entity pointer dizisi
static const uintptr_t kOffEntityCount  = 0x0;   // base + X -> int
static const uintptr_t kOffEntityStride = 0x8;   // pointer boyutu
static const uintptr_t kOffPos          = 0x0;   // entity + X -> float x,y,z
static const uintptr_t kOffHP           = 0x0;   // entity + X -> int
static const uintptr_t kOffViewMatrix   = 0x0;   // base + X -> float[16] (column-major)

typedef struct { float x, y, z; int hp; } Entity;

static BOOL cfgESP = YES, cfgBox = YES, cfgLine = NO, cfgHP = YES;
static UIWindow *overlay;
static UIView *root, *menuPanel;
static CAShapeLayer *espLayer;
static CADisplayLink *link;
static UIButton *menuBtn;

@interface ESPHandler : NSObject
- (void)toggled:(UISwitch *)s;
- (void)menuTapped;
- (void)tick;
@end
static ESPHandler *handler;

// ---------- memory ----------

static uintptr_t baseAddr(void) { return (uintptr_t)_dyld_get_image_header(0); }

static BOOL safeRead(uintptr_t addr, void *dst, size_t len) {
    vm_size_t got = 0;
    return vm_read_overwrite(mach_task_self(), (vm_address_t)addr, len,
                             (vm_address_t)dst, &got) == KERN_SUCCESS && got == len;
}

static BOOL readMatrix(float *m) {
    return safeRead(baseAddr() + kOffViewMatrix, m, sizeof(float) * 16);
}

static int readEntities(Entity *out, int max) {
    if (!kOffEntityList) return 0;
    uintptr_t list = 0; int count = 0;
    if (!safeRead(baseAddr() + kOffEntityList, &list, sizeof list)) return 0;
    if (!safeRead(baseAddr() + kOffEntityCount, &count, sizeof count)) return 0;
    int n = count < max ? count : max, got = 0;
    for (int i = 0; i < n; i++) {
        uintptr_t ent = 0;
        if (!safeRead(list + i * kOffEntityStride, &ent, sizeof ent) || !ent) continue;
        Entity e = {0};
        if (!safeRead(ent + kOffPos, &e.x, sizeof(float) * 3)) continue;
        safeRead(ent + kOffHP, &e.hp, sizeof e.hp);
        out[got++] = e;
    }
    return got;
}

// ---------- math ----------

static BOOL w2s(const float *m, float x, float y, float z, CGSize sz, CGPoint *out, float *outW) {
    float w = m[3] * x + m[7] * y + m[11] * z + m[15];
    if (w < 0.01f) return NO;
    float cx = m[0] * x + m[4] * y + m[8]  * z + m[12];
    float cy = m[1] * x + m[5] * y + m[9]  * z + m[13];
    out->x = sz.width  * 0.5 * (1 + cx / w);
    out->y = sz.height * 0.5 * (1 - cy / w);
    *outW = w;
    return YES;
}

// ---------- draw ----------

static void drawESP(void) {
    if (!cfgESP) { espLayer.path = nil; return; }
    float m[16];
    if (!readMatrix(m)) return;

    Entity ents[64];
    int n = readEntities(ents, 64);
    CGSize sz = root.bounds.size;
    CGPoint feet = CGPointMake(sz.width / 2, sz.height);
    UIBezierPath *path = [UIBezierPath bezierPath];

    for (int i = 0; i < n; i++) {
        CGPoint p; float w;
        if (!w2s(m, ents[i].x, ents[i].y, ents[i].z, sz, &p, &w)) continue;

        CGFloat h  = 1400.0 / w;          // uzaklığa göre boy, kalibre et
        CGFloat wd = h * 0.5;
        CGRect box = CGRectMake(p.x - wd / 2, p.y - h, wd, h);

        if (cfgBox) [path appendPath:[UIBezierPath bezierPathWithRect:box]];

        if (cfgLine) {
            [path moveToPoint:feet];
            [path addLineToPoint:p];
        }

        if (cfgHP) {
            CGFloat f = fminf(fmaxf(ents[i].hp / 100.0f, 0.0f), 1.0f);
            CGRect bar = CGRectMake(box.origin.x - 5, box.origin.y + h * (1 - f), 3, h * f);
            [path appendPath:[UIBezierPath bezierPathWithRect:bar]];
        }
    }
    espLayer.path = path.CGPath;
}

// ---------- ui ----------

@implementation ESPHandler
- (void)toggled:(UISwitch *)s {
    switch (s.tag) {
        case 0: cfgESP  = s.on; break;
        case 1: cfgBox  = s.on; break;
        case 2: cfgLine = s.on; break;
        case 3: cfgHP   = s.on; break;
    }
}
- (void)menuTapped { menuPanel.hidden = !menuPanel.hidden; }
- (void)tick { drawESP(); }
@end

// dokunuşları alttaki oyuna geçirir, sadece kontroller yakalar
@interface PassView : UIView @end
@implementation PassView
- (UIView *)hitTest:(CGPoint)p withE
