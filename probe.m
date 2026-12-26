#import <Cocoa/Cocoa.h>

static NSMutableArray *calls;

@interface Probe : NSView
{
@public
  BOOL noDefaultClip;
  NSColor *color;
  CGFloat spill;
  NSString *tag_;
}
@end

@implementation Probe
- (BOOL) wantsDefaultClipping { return !noDefaultClip; }
- (void) drawRect: (NSRect)r
{
  CGRect clip = CGContextGetClipBoundingBox([[NSGraphicsContext currentContext] CGContext]);
  [calls addObject: [NSString stringWithFormat: @"%@ dirty=%@ clip=%@ visible=%@",
    tag_, NSStringFromRect(r), NSStringFromRect(NSRectFromCGRect(clip)),
    NSStringFromRect([self visibleRect])]];
  [color set];
  NSRectFill(NSInsetRect([self bounds], -spill, -spill));
}
@end

static Probe *make(NSRect f, NSColor *c, CGFloat spill, NSString *tag)
{
  Probe *v = [[Probe alloc] initWithFrame: f];
  v->color = c; v->spill = spill; v->tag_ = tag;
  return v;
}

static void pump(NSWindow *w)
{
  [w displayIfNeeded];
  [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
  [w displayIfNeeded];
}

static void report(const char *what)
{
  printf("  %s:%s\n", what, [calls count] ? "" : " (no drawRect)");
  for (NSString *s in calls) printf("    %s\n", [s UTF8String]);
  [calls removeAllObjects];
}

static void pixel(NSView *v, NSBitmapImageRep *rep, CGFloat x, CGFloat y, const char *what)
{
  CGFloat s = [rep pixelsWide] / [v bounds].size.width;
  NSColor *c = [[rep colorAtX: x * s y: ([v bounds].size.height - y) * s]
    colorUsingColorSpace: [NSColorSpace deviceRGBColorSpace]];
  printf("  pixel %s: r=%.1f g=%.1f b=%.1f\n", what,
    [c redComponent], [c greenComponent], [c blueComponent]);
}

int main(void)
{
  @autoreleasepool
    {
      calls = [NSMutableArray array];
      [NSApplication sharedApplication];
      [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];

      printf("defaults:");
      for (NSString *n in @[@"NSView", @"NSClipView", @"NSScrollView", @"NSButton",
             @"NSTextField", @"NSTableView", @"NSBox", @"NSScroller", @"NSSlider"])
        {
          NSView *v = [[NSClassFromString(n) alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)];
          printf(" %s=%d", [n UTF8String], [v clipsToBounds]);
        }
      printf("\n");

      for (int i = 0; i < 4; i++)
        {
          BOOL clips = !(i & 1), noDef = (i & 2) != 0;
          NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 200)
            styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
          [w setReleasedWhenClosed: NO];
          Probe *p = make(NSMakeRect(0, 0, 200, 200), [NSColor whiteColor], 0, @"parent");
          Probe *c = make(NSMakeRect(50, 50, 50, 50), [NSColor redColor], 20, @"child");
          Probe *g = make(NSMakeRect(60, 10, 30, 30), [NSColor blueColor], 0, @"grandchild");
          c->noDefaultClip = noDef;
          [c setClipsToBounds: clips];
          [c addSubview: g];
          [p addSubview: c];
          [w setContentView: p];
          [w orderFrontRegardless];
          printf("\nclipsToBounds=%d wantsDefaultClipping=%d layer=%d\n",
            clips, !noDef, [c layer] != nil);
          pump(w);
          report("first display");

          NSBitmapImageRep *rep = [p bitmapImageRepForCachingDisplayInRect: [p bounds]];
          [p cacheDisplayInRect: [p bounds] toBitmapImageRep: rep];
          [calls removeAllObjects];
          pixel(p, rep, 40, 75, "child overflow (own drawing)");
          pixel(p, rep, 125, 75, "grandchild outside child");
          printf("  hitTest grandchild outside: %s\n",
            [p hitTest: NSMakePoint(125, 75)] == g ? "grandchild" :
            [p hitTest: NSMakePoint(125, 75)] == p ? "parent" : "other");

          [c setNeedsDisplayInRect: NSMakeRect(-15, 10, 10, 10)];
          pump(w); report("child setNeedsDisplayInRect outside bounds");
          [c setNeedsDisplay: YES];
          pump(w); report("child setNeedsDisplay");
          [p setNeedsDisplayInRect: NSMakeRect(35, 60, 10, 10)];
          pump(w); report("parent invalidates only child's overflow area");
          [c setFrameOrigin: NSMakePoint(120, 120)];
          pump(w); report("after moving child");
          [c removeFromSuperview];
          pump(w); report("after removing child");
          [w close];
        }

      printf("\narchiving\n");
      for (int b = 0; b < 2; b++)
        {
          NSView *v = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
          [v setClipsToBounds: b];
          NSData *d = [NSKeyedArchiver archivedDataWithRootObject: v
            requiringSecureCoding: NO error: NULL];
          NSView *u = [NSKeyedUnarchiver unarchivedObjectOfClass: [NSView class]
            fromData: d error: NULL];
          NSDictionary *pl = [NSPropertyListSerialization propertyListWithData: d
            options: 0 format: NULL error: NULL];
          NSMutableSet *keys = [NSMutableSet set];
          for (id o in pl[@"$objects"])
            if ([o isKindOfClass: [NSDictionary class]]) [keys addObjectsFromArray: [o allKeys]];
          printf("  set=%d unarchived=%d keys=%s\n", b, [u clipsToBounds],
            [[[[keys allObjects] sortedArrayUsingSelector: @selector(compare:)]
              componentsJoinedByString: @" "] UTF8String]);
        }
    }
  return 0;
}
