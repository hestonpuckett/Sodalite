#include "PuckFlixArtwork.h"
#include <math.h>
#include <stddef.h>
#include <stdint.h>

typedef struct { double at; uint32_t rgb; double alpha; } Stop;
static const double lengthInSeconds = 1.90;
double PFIntroDuration(void) { return lengthInSeconds; }

static inline double mix(double a, double b, double u) {return a+(b-a)*u;}
static double ease(double a, double b, double x) {
    double u=fmin(1.,fmax(0.,(x-a)/(b-a)));
    return u*u*u*(u*(6.*u-15.)+10.);
}
static void move(CGContextRef g, double x,double y){ CGContextMoveToPoint(g,x,y); }
static void line(CGContextRef g, double x,double y){ CGContextAddLineToPoint(g,x,y); }
static void quad(CGContextRef g,double a,double b,double x,double y){CGContextAddQuadCurveToPoint(g,a,b,x,y);}
static void curve(CGContextRef g,double a,double b,double c,double d,double x,double y){CGContextAddCurveToPoint(g,a,b,c,d,x,y);}
static void closePath(CGContextRef g){CGContextClosePath(g);}
#include "Glyphs.h"

static CGGradientRef gradient(CGColorSpaceRef space, const Stop *st, int count, double alpha){
    CGFloat colors[24], offsets[6];
    for(int j=0;j<count;++j){
        offsets[j]=st[j].at;
        colors[4*j+0]=((st[j].rgb>>16)&255)/255.;
        colors[4*j+1]=((st[j].rgb>>8)&255)/255.;
        colors[4*j+2]=(st[j].rgb&255)/255.;
        colors[4*j+3]=st[j].alpha*alpha;
    }
    return CGGradientCreateWithColorComponents(space,colors,offsets,count);
}
#define COUNT(st) ((int)(sizeof(st)/sizeof((st)[0])))
static void ramp(CGContextRef g,CGColorSpaceRef cs,const Stop *s,int n,double x,double y,double u,double v,double op){
    CGGradientRef gr=gradient(cs,s,n,op);
    CGContextDrawLinearGradient(g,gr,CGPointMake(x,y),CGPointMake(u,v),
              kCGGradientDrawsBeforeStartLocation|kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(gr);
}
static void halo(CGContextRef g,CGColorSpaceRef cs,const Stop *s,int n,double x,double y,double radius,double op){
    CGGradientRef gr=gradient(cs,s,n,op);
    CGContextDrawRadialGradient(g,gr,CGPointMake(x,y),0,CGPointMake(x,y),radius,kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(gr);
}
static void reflection(CGContextRef g,CGColorSpaceRef cs,double center,double width,double intensity) {
    if(intensity<.001) return;
    const Stop sheen[]={{0,0xeafaff,0},{.35,0xccf6ff,.35},{.55,0xffffff,1},{.77,0xd2edff,.16},{1,0xbfeeff,0}};
    ramp(g,cs,sheen,COUNT(sheen),center-width,118-width*.30,center+width,118+width*.30,intensity);
}
static void ribbon(CGContextRef g,CGColorSpaceRef cs,double thin,double light,double power){
    // The wider icon tail continuously settles into the narrower wordmark tail.
    const Stop tail[]={{0,0x171694,1},{.29,0x4843cf,1},{.66,0x775bff,1},{1,0xb17aff,1}};
    const Stop back[]={{0,0x30afff,.84},{1,0x4ea0ff,0}};
    double width=mix(81,64,thin);
    CGContextSaveGState(g);
    move(g,0,211);line(g,0,140);line(g,width,140);line(g,width,mix(183,193,thin));
    curve(g,width,mix(216,220,thin),mix(59,47,thin),240,mix(29,23,thin),240);
    curve(g,mix(12,9,thin),240,0,mix(229,228,thin),0,211);closePath(g);
    CGContextEOClip(g);
    ramp(g,cs,tail,COUNT(tail),26,163,50,239,1);
    halo(g,cs,back,COUNT(back),80,216,54,1);
    reflection(g,cs,light,76,power*.85);
    CGContextRestoreGState(g);

    const Stop face[]={{0,0xa475ff,1},{.21,0x786afc,1},{.48,0x4c93ff,1},{.75,0x2eb6ff,1},{1,0x12edff,1}};
    const Stop polish[]={{0,0xd7dbff,.52},{.64,0xacdeff,.13},{1,0xa5d4ff,0}};
    const Stop fold[]={{0,0xf2a0ff,.94},{.37,0xc69fff,.56},{1,0x969fff,0}};
    CGContextSaveGState(g);
    move(g,0,211);line(g,0,47);curve(g,0,19,20,0,49,0);line(g,107,0);
    curve(g,164,0,200,34,200,82);curve(g,200,130,164,164,107,164);
    curve(g,53,165,8,178,0,211);closePath(g);
    move(g,66,52);curve(g,66,45.1,72.3,41,78.9,44.4);line(g,139.5,74.9);
    curve(g,146.8,78.7,146.8,87.1,139.5,90.9);line(g,78.9,121.7);
    curve(g,72.3,125.1,66,121.1,66,114.1);closePath(g);
    CGContextEOClip(g);
    ramp(g,cs,face,COUNT(face),-5,114,188,68,1);
    halo(g,cs,polish,COUNT(polish),39,-12,110,1);
    halo(g,cs,fold,COUNT(fold),25,212,106,1);
    reflection(g,cs,light,76,power);
    CGContextRestoreGState(g);
}
typedef void (*DrawLetter)(CGContextRef);
typedef struct { DrawLetter path; double middle; double start; double finish; } Letter;
static const Letter letters[]={
    {letter_u,186.5,  4,182}, {letter_c,296, 65,279},
    {letter_k,407,168,386},   {letter_F,518.5,281,491},
    {letter_l,596.5,375,548}, {letter_i,645.5,429,604},
    {letter_x,729,492,658}
};
static void drawLetters(CGContextRef g,CGColorSpaceRef cs,double shift,double revealed,double gleam){
    const Stop ink[]={{0,0x9579ff,1},{.24,0x5795ff,1},{.56,0x32b3ff,1},{.85,0x17d5fc,1},{1,0x11eaf8,1}};
    for(int i=0;i<COUNT(letters);i++){
        Letter l=letters[i];
        double visibility=ease(l.start,l.finish,revealed);
        if(visibility<.00001) continue;
        double extra=1.-visibility;
        double mag=1.-.066*extra;
        CGContextSaveGState(g);
        CGContextTranslateCTM(g,shift+l.middle+14*extra,-74.7+92+13*extra);
        CGContextScaleCTM(g,mag,mag);
        CGContextTranslateCTM(g,-l.middle,-92);
        l.path(g);CGContextEOClip(g);
        ramp(g,cs,ink,COUNT(ink),115,147,738,0,visibility);
        double local=gleam-shift;
        if(fabs(local-l.middle)<212) reflection(g,cs,local-13,116,.235*visibility);
        CGContextRestoreGState(g);
    }
}
void PFDrawIntro(CGContextRef g,double w,double h,double seconds,int background){
    if(!(w>0 && h>0))return;
    double t=fmin(lengthInSeconds,fmax(0,seconds));
    double spread=ease(.25,1.335,t), settle=ease(.218,.94,t);
    double scale=fmin(.79*w,.85*h)/785.;
    double breath=.047*ease(.01,.295,t)*(1.-settle);
    double size=1.+.98*(1.-settle)+breath;
    double advance=658.*spread;
    double width=127.*size;
    double left=-(advance+width)*.5;
    double pScale=.635*size;
    double gleam=mix(-565,603,ease(.585,1.637,t));
    double light=t<.56 ? mix(-137,337,ease(-.02,.52,t)) : (gleam-left)/pScale;
    CGColorSpaceRef cs=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextSaveGState(g);
    if(background){
        // Keep the radial light centered as the layout changes orientation.
        const Stop sky[]={{0,0x162366,1},{.28,0x0c1543,1},{.59,0x060d2a,1},{1,0x03071a,1}};
        CGContextSaveGState(g);
        CGContextScaleCTM(g,w,h);
        halo(g,cs,sky,COUNT(sky),.5,.464,.698,1);
        CGContextRestoreGState(g);
    }
    CGContextTranslateCTM(g,w*.5,h*.5);
    CGContextScaleCTM(g,scale,scale);
    CGContextSaveGState(g);
    CGContextTranslateCTM(g,left,-120.*pScale+1.5*settle);
    CGContextScaleCTM(g,pScale,pScale);
    ribbon(g,cs,settle,light,t<.56?.28:.195);
    CGContextRestoreGState(g);
    drawLetters(g,cs,left+width-127.,advance,gleam);
    CGContextRestoreGState(g);
    CGColorSpaceRelease(cs);
}
