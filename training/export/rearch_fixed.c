// ============================================================================
// rearch_fixed.c — REARCH-v1 bit-accurate 定点 C 模型（RTL golden reference）
// 改编自 yolo26_c/yolo26_fixed.c（V1.0），数据通路规范逐算子一致：
//   激活全 int16（±32767）；权重 int8 per-output-channel；累加 int64（模拟 DSP48 int48）
//   acc →×multM/shiftM→ Q6.13 中间域（+bias_q13）→ **ReLU（clamp≥0，无 LUT）**
//         →×multY/shiftY→ 饱和 int16；RHU 全局舍入（--rhu 0 = floor）
//   concat 多尺度：输入通道分组（≤2 组）各自 multM/shiftM，Q13 域相加
// 架构差异（vs V1.0）：C3FPGA×9（cv1/cv2 1×1 + Bottleneck 双3×3 + ADD + cv3 1×1）、
//   SPPF n=1（cv1 act=0 → 1×pool5 → 2路cat → cv2 → 残差ADD）、检测头 cv3 普通 3×3、
//   无 attention / dw / SiLU。sigmoid LUT（检测头）沿用 V1.0 标定表。
// bin：rearch_int8.bin（Y26F v1，attns 段为 0；parser 与 V1.0 相同）
// ============================================================================
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <math.h>
#include "lut_tables.h"

typedef int16_t i16;
typedef int32_t i32;
typedef int64_t i64;
typedef uint8_t  u8;
typedef uint32_t u32;

// ---------------------------------------------------------------- 舍入
static int g_rhu = 1;
static inline i64 shr(i64 a, int sh) {
    if (sh <= 0) return a << (-sh);
    if (g_rhu) return (a + ((i64)1 << (sh - 1))) >> sh;
    return a >> sh;   // MSVC/gcc 对负数 i64 为算术右移（floor）
}

// ---------------------------------------------------------------- sigmoid LUT（Q4.12 → Q0.16，与 RTL 同源）
static inline i32 sigmoid_z(i32 x412) {
    i64 off = (i64)x412 + 32768;
    if (off < 0) off = 0; if (off > 65535) off = 65535;
    i32 idx = (i32)(off >> 11), frac = (i32)(off & 2047);  // 32 段 × 2048 码
    return SIG_Y[idx] + (i32)(((i64)frac * SIG_DY[idx]) >> 11);
}

// ---------------------------------------------------------------- 张量
typedef struct { i16* d; int c, h, w; } Tensor;
static Tensor t_alloc(int c, int h, int w) {
    Tensor t; t.c = c; t.h = h; t.w = w;
    t.d = (i16*)calloc((size_t)c * h * w, sizeof(i16));
    return t;
}
// 已注册（点表持有）的张量指针表：t_free 跳过这些，避免悬垂
#define MAX_POINTS 160
static const i16* g_reg_ptrs[MAX_POINTS];
static int g_reg_n = 0;
static void t_free(Tensor* t) {
    if (t->d) {
        int reg = 0;
        for (int i = 0; i < g_reg_n; i++)
            if (g_reg_ptrs[i] == t->d) { reg = 1; break; }
        if (!reg) free(t->d);
    }
    t->d = NULL;
}
static inline i16 t_at(const Tensor* t, int c, int y, int x) {
    return t->d[((size_t)c * t->h + y) * t->w + x];
}
static inline void t_set(Tensor* t, int c, int y, int x, i16 v) {
    t->d[((size_t)c * t->h + y) * t->w + x] = v;
}

// ---------------------------------------------------------------- bin 资产（Y26F v1；attn 段保留解析、REARCH 为 0）
#define MAX_GROUPS 4
typedef struct {
    char name[48];
    int kind;        // 0 conv / 2 plain（REARCH 无 dw=1）
    int act, out_bits;
    int O, C, kh, kw, sh, sw, pad;
    float out_scale;
    i32 multY; int shiftY;
    int n_groups;
    u32 ch0[MAX_GROUPS], ch1[MAX_GROUPS];
    i32 shiftM[MAX_GROUPS];
    float sx[MAX_GROUPS];
    i32* multM;      // n_groups × O
    i32* bias_q13;   // O
    int8_t* w;       // O×C×kh×kw
} ConvRec;

typedef struct { char name[48]; int bits; float scale; i32 multA, multB; int shiftA, shiftB; } AddRec;
typedef struct { u32 head; char box_point[48], cls_point[48]; i32 multL; int shiftL; float s_box, s_cls; } SigRec;

static ConvRec* g_convs = NULL; static int g_nconv = 0;
static AddRec*  g_adds = NULL;  static int g_nadd = 0;
static SigRec   g_sig[3];       static int g_nsig = 0;

static void load_bin(const char* path) {
    FILE* f = fopen(path, "rb");
    if (!f) { fprintf(stderr, "无法打开 %s\n", path); exit(1); }
    u8 magic[4]; u32 hdr[7];
    fread(magic, 1, 4, f);
    fread(hdr, 4, 7, f);
    if (memcmp(magic, "Y26F", 4) != 0) { fprintf(stderr, "magic 错误\n"); exit(1); }
    g_nconv = hdr[1];
    u32 n_point = hdr[2];
    g_nadd = hdr[3];
    u32 n_attn = hdr[4];   // REARCH 恒 0（段保留，parser 零改）
    g_nsig = hdr[5];
    g_convs = (ConvRec*)calloc(g_nconv, sizeof(ConvRec));
    for (int i = 0; i < g_nconv; i++) {
        ConvRec* r = &g_convs[i];
        fread(r->name, 1, 48, f);
        u8 b4[4]; fread(b4, 1, 4, f);
        r->kind = b4[0]; r->act = b4[1]; r->n_groups = b4[2]; r->out_bits = b4[3];
        u32 d7[7]; fread(d7, 4, 7, f);
        r->O = d7[0]; r->C = d7[1]; r->kh = d7[2]; r->kw = d7[3];
        r->sh = d7[4]; r->sw = d7[5]; r->pad = d7[6];
        fread(&r->out_scale, 4, 1, f);
        fread(&r->multY, 4, 1, f);
        fread(&r->shiftY, 4, 1, f);
        for (int g = 0; g < r->n_groups; g++) {
            fread(&r->ch0[g], 4, 1, f);
            fread(&r->ch1[g], 4, 1, f);
            fread(&r->shiftM[g], 4, 1, f);
            fread(&r->sx[g], 4, 1, f);
        }
        r->multM = (i32*)malloc((size_t)r->n_groups * r->O * 4);
        fread(r->multM, 4, (size_t)r->n_groups * r->O, f);
        r->bias_q13 = (i32*)malloc((size_t)r->O * 4);
        fread(r->bias_q13, 4, r->O, f);
        size_t nw = (size_t)r->O * r->C * r->kh * r->kw;
        r->w = (int8_t*)malloc(nw);
        fread(r->w, 1, nw, f);
    }
    for (u32 i = 0; i < n_point; i++) {   // POINT 表（参考信息，跳过）
        u8 skip[56]; fread(skip, 1, 56, f);
    }
    g_adds = (AddRec*)calloc(g_nadd, sizeof(AddRec));
    for (int i = 0; i < g_nadd; i++) {
        AddRec* a = &g_adds[i];
        fread(a->name, 1, 48, f);
        u8 b; fread(&b, 1, 1, f); a->bits = b;
        fseek(f, 3, SEEK_CUR);
        fread(&a->scale, 4, 1, f);
        fread(&a->multA, 4, 1, f); fread(&a->shiftA, 4, 1, f);
        fread(&a->multB, 4, 1, f); fread(&a->shiftB, 4, 1, f);
    }
    for (u32 i = 0; i < n_attn; i++) {     // attn 记录（REARCH 无；保持格式解析）
        u8 skip[48 + 36 + 12]; fread(skip, 1, sizeof(skip), f);
    }
    for (int i = 0; i < g_nsig && i < 3; i++) {
        fread(&g_sig[i].head, 4, 1, f);
        fread(g_sig[i].box_point, 1, 48, f);
        fread(g_sig[i].cls_point, 1, 48, f);
        fread(&g_sig[i].multL, 4, 1, f); fread(&g_sig[i].shiftL, 4, 1, f);
        fread(&g_sig[i].s_box, 4, 1, f); fread(&g_sig[i].s_cls, 4, 1, f);
    }
    fclose(f);
    fprintf(stderr, "[bin] convs=%d adds=%d attn=%d sig=%d\n", g_nconv, g_nadd, (int)n_attn, g_nsig);
}

static ConvRec* find_conv(const char* name) {
    for (int i = 0; i < g_nconv; i++)
        if (strcmp(g_convs[i].name, name) == 0) return &g_convs[i];
    fprintf(stderr, "conv 未找到: %s\n", name); exit(1);
    return NULL;
}
static AddRec* find_add(const char* name) {
    for (int i = 0; i < g_nadd; i++)
        if (strcmp(g_adds[i].name, name) == 0) return &g_adds[i];
    fprintf(stderr, "add 未找到: %s\n", name); exit(1);
    return NULL;
}

// ---------------------------------------------------------------- 点注册（--dump / --selftest 用）
typedef struct { char name[48]; Tensor t; } NamedTensor;
static NamedTensor g_pts[MAX_POINTS];
static int g_npts = 0;
static void reg_point(const char* name, Tensor t) {
    if (g_npts >= MAX_POINTS) { fprintf(stderr, "点表溢出\n"); exit(1); }
    strncpy(g_pts[g_npts].name, name, 47);
    g_pts[g_npts].t = t;
    g_npts++;
    g_reg_ptrs[g_reg_n++] = t.d;   // 点表持有，防止 t_free 释放造成悬垂
}

// ---------------------------------------------------------------- 溢出统计
static i64 g_max_acc = 0;
static char g_max_acc_name[48] = "";
static i64 g_sat_clamp = 0;   // y13 超 int32 钳位计数（应为 0）

// ---------------------------------------------------------------- 卷积引擎
static inline i16 clip_q(i64 v, int bits) {
    i64 q = (bits == 16) ? 32767 : 127;
    if (v > q) return (i16)q;
    if (v < -q) return (i16)-q;
    return (i16)v;
}

static Tensor conv_layer(const Tensor* in, const char* name) {
    ConvRec* r = find_conv(name);
    int Ho = (in->h + 2 * r->pad - r->kh) / r->sh + 1;
    int Wo = (in->w + 2 * r->pad - r->kw) / r->sw + 1;
    Tensor out = t_alloc(r->O, Ho, Wo);
    for (int o = 0; o < r->O; o++) {
        const int8_t* wo = r->w + (size_t)o * r->C * r->kh * r->kw;
        for (int oy = 0; oy < Ho; oy++) {
            for (int ox = 0; ox < Wo; ox++) {
                i64 y13 = 0;
                for (int g = 0; g < r->n_groups; g++) {
                    i64 acc = 0;
                    for (u32 c = r->ch0[g]; c < r->ch1[g]; c++) {
                        const int8_t* wc = wo + (size_t)c * r->kh * r->kw;
                        for (int ky = 0; ky < r->kh; ky++) {
                            int iy = oy * r->sh + ky - r->pad;
                            if (iy < 0 || iy >= in->h) continue;
                            for (int kx = 0; kx < r->kw; kx++) {
                                int ix = ox * r->sw + kx - r->pad;
                                if (ix < 0 || ix >= in->w) continue;
                                acc += (i64)wc[ky * r->kw + kx] * t_at(in, c, iy, ix);
                            }
                        }
                    }
                    i64 a = acc < 0 ? -acc : acc;
                    if (a > g_max_acc) { g_max_acc = a; memcpy(g_max_acc_name, name, 48); }
                    y13 += shr(acc * r->multM[g * r->O + o], r->shiftM[g]);
                }
                y13 += r->bias_q13[o];
                if (y13 > INT32_MAX || y13 < INT32_MIN) { g_sat_clamp++; }
                i32 v13 = (i32)(y13 > INT32_MAX ? INT32_MAX : (y13 < INT32_MIN ? INT32_MIN : y13));
                if (r->act && v13 < 0) v13 = 0;   // ReLU（Q13 域 clamp≥0，无 LUT）
                t_set(&out, o, oy, ox, clip_q(shr((i64)v13 * r->multY, r->shiftY), r->out_bits));
            }
        }
    }
    reg_point(name, out);
    return out;
}

static Tensor add_point(const Tensor* a, const Tensor* b, const char* name) {
    AddRec* r = find_add(name);
    Tensor out = t_alloc(a->c, a->h, a->w);
    size_t n = (size_t)a->c * a->h * a->w;
    for (size_t i = 0; i < n; i++)
        out.d[i] = clip_q(shr((i64)a->d[i] * r->multA, r->shiftA) +
                          shr((i64)b->d[i] * r->multB, r->shiftB), r->bits);
    reg_point(name, out);
    return out;
}

static Tensor maxpool5(const Tensor* in) {
    Tensor out = t_alloc(in->c, in->h, in->w);
    for (int c = 0; c < in->c; c++)
        for (int y = 0; y < in->h; y++)
            for (int x = 0; x < in->w; x++) {
                i32 m = -32768;   // 常量填充（对齐 -inf）
                for (int ky = 0; ky < 5; ky++) {
                    int iy = y + ky - 2;
                    if (iy < 0 || iy >= in->h) continue;
                    for (int kx = 0; kx < 5; kx++) {
                        int ix = x + kx - 2;
                        if (ix < 0 || ix >= in->w) continue;
                        i32 v = t_at(in, c, iy, ix);
                        if (v > m) m = v;
                    }
                }
                t_set(&out, c, y, x, (i16)m);
            }
    return out;
}

static Tensor upsample2x(const Tensor* in) {
    Tensor out = t_alloc(in->c, in->h * 2, in->w * 2);
    for (int c = 0; c < in->c; c++)
        for (int y = 0; y < in->h * 2; y++)
            for (int x = 0; x < in->w * 2; x++)
                t_set(&out, c, y, x, t_at(in, c, y / 2, x / 2));
    return out;
}

static Tensor concat2(const Tensor* a, const Tensor* b) {
    Tensor out = t_alloc(a->c + b->c, a->h, a->w);
    size_t na = (size_t)a->c * a->h * a->w, nb = (size_t)b->c * b->h * b->w;
    memcpy(out.d, a->d, na * 2);
    memcpy(out.d + na, b->d, nb * 2);
    return out;
}

// ---------------------------------------------------------------- 模块（REARCH：C3FPGA / SPPF n=1）
static Tensor bottleneck_fwd(const Tensor* x, const char* p) {   // shortcut 恒 True
    char nm[64];
    snprintf(nm, 64, "%s.cv1", p);
    Tensor y = conv_layer(x, nm);
    snprintf(nm, 64, "%s.cv2", p);
    Tensor y2 = conv_layer(&y, nm);
    t_free(&y);
    snprintf(nm, 64, "%s.add", p);
    Tensor out = add_point(x, &y2, nm);
    t_free(&y2);
    return out;
}

static Tensor c3fpga_fwd(const Tensor* x, int li) {
    // cv1 1×1 → m.0 Bottleneck；cv2 1×1 旁路；cat[m, cv2] → cv3 1×1
    char p[32], nm[64];
    snprintf(p, 32, "model.%d", li);
    snprintf(nm, 64, "%s.cv1", p);
    Tensor a = conv_layer(x, nm);
    snprintf(nm, 64, "%s.m.0", p);
    Tensor z = bottleneck_fwd(&a, nm);
    t_free(&a);
    snprintf(nm, 64, "%s.cv2", p);
    Tensor b = conv_layer(x, nm);
    Tensor cat = concat2(&z, &b);
    t_free(&z); t_free(&b);
    snprintf(nm, 64, "%s.cv3", p);
    Tensor out = conv_layer(&cat, nm);
    t_free(&cat);
    return out;
}

static Tensor sppf_fwd(const Tensor* x) {
    // model.9：cv1 1×1(act=0) → 1×pool5 → cat[y0,y1] → cv2 1×1 → 残差 ADD
    Tensor y0 = conv_layer(x, "model.9.cv1");
    Tensor y1 = maxpool5(&y0);
    Tensor cat = concat2(&y0, &y1);
    t_free(&y0); t_free(&y1);
    Tensor y = conv_layer(&cat, "model.9.cv2");
    t_free(&cat);
    Tensor out = add_point(x, &y, "model.9.add");
    t_free(&y);
    return out;
}

// ---------------------------------------------------------------- 检测头 + 整数后处理（沿用 V1.0 口径）
typedef struct { float x1, y1, x2, y2, score; int cls; } Det;

// 稳定序：值降序、原始索引升序（与 numpy stable argsort 一致）
typedef struct { i32 v; u32 i; } SortEnt;
static int cmp_ent(const void* a, const void* b) {
    i32 d = ((const SortEnt*)b)->v - ((const SortEnt*)a)->v;
    if (d) return d;
    return (int)(((const SortEnt*)a)->i - (int)((const SortEnt*)b)->i);
}

static int detect_fwd(const Tensor* f0, const Tensor* f1, const Tensor* f2,
                      int H, int W, Det* dets, int max_det) {
    const Tensor* feats[3] = { f0, f1, f2 };
    int hs[3], ws[3];
    // 1) 三个头：box 分支保留 float l/t/r/b；cls 分支走 sigmoid LUT → z Q0.16
    int M = (H / 8) * (W / 8) + (H / 16) * (W / 16) + (H / 32) * (W / 32);
    float* boxes = (float*)malloc((size_t)M * 4 * sizeof(float));   // l,t,r,b
    i32* zall = (i32*)malloc((size_t)M * 80 * sizeof(i32));         // (cls, M) 布局: zall[c*M+a]
    u32 m_off = 0;
    char nm[64];
    for (int i = 0; i < 3; i++) {
        const Tensor* f = feats[i];
        hs[i] = f->h; ws[i] = f->w;
        snprintf(nm, 64, "model.23.one2one_cv2.%d.0", i);
        Tensor y = conv_layer(f, nm);
        snprintf(nm, 64, "model.23.one2one_cv2.%d.1", i);
        Tensor y2 = conv_layer(&y, nm);
        t_free(&y);
        snprintf(nm, 64, "model.23.one2one_cv2.%d.2", i);
        Tensor y3 = conv_layer(&y2, nm);
        t_free(&y2);
        // box float 解码（MicroBlaze 软做）
        int n = y3.h * y3.w;
        for (int j = 0; j < 4; j++)
            for (int a = 0; a < n; a++)
                boxes[(size_t)(m_off + a) * 4 + j] = y3.d[(size_t)j * n + a] * g_sig[i].s_box;
        t_free(&y3);
        snprintf(nm, 64, "model.23.one2one_cv3.%d.0", i);
        Tensor z = conv_layer(f, nm);
        snprintf(nm, 64, "model.23.one2one_cv3.%d.1", i);
        Tensor z2 = conv_layer(&z, nm);
        t_free(&z);
        snprintf(nm, 64, "model.23.one2one_cv3.%d.2", i);
        z = conv_layer(&z2, nm);
        t_free(&z2);
        n = z.h * z.w;
        for (int c = 0; c < 80; c++)
            for (int a = 0; a < n; a++) {
                i32 X = (i32)shr((i64)z.d[(size_t)c * n + a] * g_sig[i].multL, g_sig[i].shiftL);
                zall[(size_t)c * M + m_off + a] = sigmoid_z(X);
            }
        t_free(&z);
        m_off += n;
    }
    // 2) anchors（矩形）
    float* anch = (float*)malloc((size_t)M * 2 * sizeof(float));
    float* strd = (float*)malloc((size_t)M * sizeof(float));
    u32 off = 0;
    for (int i = 0; i < 3; i++) {
        int st = 8 << i;
        for (int y = 0; y < hs[i]; y++)
            for (int x = 0; x < ws[i]; x++) {
                anch[(off + (u32)(y * ws[i] + x)) * 2] = x + 0.5f;
                anch[(off + (u32)(y * ws[i] + x)) * 2 + 1] = y + 0.5f;
                strd[off + (u32)(y * ws[i] + x)] = (float)st;
            }
        off += (u32)(hs[i] * ws[i]);
    }
    // 3) top-k：per-anchor max → top-300 anchor → 展平 → top-300
    int k = M < max_det ? M : max_det;
    SortEnt* am = (SortEnt*)malloc((size_t)M * sizeof(SortEnt));
    for (u32 a = 0; a < (u32)M; a++) {
        i32 mx = zall[a];
        for (int c = 1; c < 80; c++)
            if (zall[(size_t)c * M + a] > mx) mx = zall[(size_t)c * M + a];
        am[a].v = mx; am[a].i = a;
    }
    qsort(am, M, sizeof(SortEnt), cmp_ent);
    SortEnt* flat = (SortEnt*)malloc((size_t)k * 80 * sizeof(SortEnt));
    for (int i = 0; i < k; i++)
        for (int c = 0; c < 80; c++) {
            flat[(size_t)i * 80 + c].v = zall[(size_t)c * M + am[i].i];
            flat[(size_t)i * 80 + c].i = (u32)(i * 80 + c);
        }
    qsort(flat, (size_t)k * 80, sizeof(SortEnt), cmp_ent);
    int k2 = k * 80 < max_det ? k * 80 : max_det;
    for (int i = 0; i < k2; i++) {
        u32 ai = flat[i].i / 80, ci = flat[i].i % 80;
        u32 a = am[ai].i;
        float l = boxes[(size_t)a * 4], t = boxes[(size_t)a * 4 + 1];
        float r = boxes[(size_t)a * 4 + 2], b = boxes[(size_t)a * 4 + 3];
        dets[i].x1 = (anch[a * 2] - l) * strd[a];
        dets[i].y1 = (anch[a * 2 + 1] - t) * strd[a];
        dets[i].x2 = (anch[a * 2] + r) * strd[a];
        dets[i].y2 = (anch[a * 2 + 1] + b) * strd[a];
        dets[i].score = flat[i].v / 65536.0f;
        dets[i].cls = (int)ci;
    }
    free(boxes); free(zall); free(anch); free(strd); free(am); free(flat);
    return k2;
}

// ---------------------------------------------------------------- 完整前向（REARCH-v1 序列，镜像 yaml）
static int forward_fixed(const Tensor* img, Det* dets, int max_det) {
    reg_point("input", *img);
    Tensor y0 = conv_layer(img, "model.0");
    Tensor y1 = conv_layer(&y0, "model.1");
    t_free(&y0);
    Tensor x2 = c3fpga_fwd(&y1, 2);
    t_free(&y1);
    Tensor y3 = conv_layer(&x2, "model.3");
    t_free(&x2);
    Tensor x4 = c3fpga_fwd(&y3, 4);
    t_free(&y3);
    Tensor y5 = conv_layer(&x4, "model.5");
    Tensor x6 = c3fpga_fwd(&y5, 6);
    t_free(&y5);
    Tensor y7 = conv_layer(&x6, "model.7");
    Tensor x8 = c3fpga_fwd(&y7, 8);
    t_free(&y7);
    Tensor x9 = sppf_fwd(&x8);
    t_free(&x8);
    Tensor x10 = c3fpga_fwd(&x9, 10);
    t_free(&x9);
    Tensor up = upsample2x(&x10);
    Tensor i13 = concat2(&up, &x6);
    t_free(&up);
    Tensor x13 = c3fpga_fwd(&i13, 13);
    t_free(&i13);
    Tensor up2 = upsample2x(&x13);
    Tensor i16 = concat2(&up2, &x4);
    t_free(&up2); t_free(&x4);
    Tensor x16 = c3fpga_fwd(&i16, 16);
    t_free(&i16);
    Tensor x17 = conv_layer(&x16, "model.17");
    Tensor i19 = concat2(&x17, &x13);
    t_free(&x17); t_free(&x13);
    Tensor x19 = c3fpga_fwd(&i19, 19);
    t_free(&i19);
    Tensor x20 = conv_layer(&x19, "model.20");
    Tensor i22 = concat2(&x20, &x10);
    t_free(&x20); t_free(&x10);
    Tensor x22 = c3fpga_fwd(&i22, 22);
    t_free(&i22);
    int n = detect_fwd(&x16, &x19, &x22, img->h, img->w, dets, max_det);
    t_free(&x16); t_free(&x19); t_free(&x22);
    return n;
}

// ---------------------------------------------------------------- npy 读取（int16, C 序）
static Tensor npy_load(const char* path) {
    FILE* f = fopen(path, "rb");
    if (!f) { fprintf(stderr, "无法打开 %s\n", path); exit(1); }
    u8 mg[8]; fread(mg, 1, 8, f);
    if (memcmp(mg, "\x93NUMPY", 6) != 0) { fprintf(stderr, "%s 非 npy\n", path); exit(1); }
    u32 hlen;
    if (mg[6] == 1) { uint16_t l; fread(&l, 2, 1, f); hlen = l; }
    else { fread(&hlen, 4, 1, f); }
    char* hdr = (char*)malloc(hlen + 1);
    fread(hdr, 1, hlen, f); hdr[hlen] = 0;
    int c = 0, h = 0, w = 0;
    if (strstr(hdr, "<i2") == NULL) { fprintf(stderr, "%s 非 int16\n", path); exit(1); }
    char* sp = strchr(hdr, '(');
    int dims[4], nd = 0;
    if (sp) {
        char* p = sp + 1;
        while (*p && *p != ')' && nd < 4) {
            while (*p == ' ' || *p == ',') p++;
            if (*p == ')') break;
            dims[nd++] = atoi(p);
            while (*p >= '0' && *p <= '9') p++;
        }
    }
    if (nd == 3) { c = dims[0]; h = dims[1]; w = dims[2]; }
    else if (nd == 2) { c = 1; h = dims[0]; w = dims[1]; }
    else { fprintf(stderr, "%s shape 不支持 nd=%d\n", path, nd); exit(1); }
    free(hdr);
    Tensor t = t_alloc(c, h, w);
    fread(t.d, 2, (size_t)c * h * w, f);
    fclose(f);
    return t;
}

// ---------------------------------------------------------------- hex 输入（tb96）
static Tensor hex_load(const char* path, int c, int h, int w) {
    FILE* f = fopen(path, "r");
    if (!f) { fprintf(stderr, "无法打开 %s\n", path); exit(1); }
    Tensor t = t_alloc(c, h, w);
    char line[64];
    size_t i = 0;
    while (i < (size_t)c * h * w && fgets(line, 64, f)) {
        if (line[0] == '\n' || line[0] == '\r') continue;
        t.d[i++] = (i16)strtol(line, NULL, 16);
    }
    fclose(f);
    if (i != (size_t)c * h * w) { fprintf(stderr, "%s 长度不足 %zu/%d\n", path, i, c * h * w); exit(1); }
    return t;
}

// ---------------------------------------------------------------- selftest / dump / 推理
// 与 golden_int/<tag>/*.npy 逐点对拍；返回 >2 LSB 的点数
static int selftest_tag(const char* tag, Tensor* input) {
    char dir[256], path[320];
    snprintf(dir, 256, "golden_int/%s", tag);
    printf("[selftest] %s: 输入 %dx%dx%d\n", tag, input->c, input->h, input->w);
    Det dets[300];
    g_npts = 0;
    int ndet = forward_fixed(input, dets, 300);
    // 逐点对比
    int n_tot = 0, n_bitexact = 0, n_bad = 0;
    i64 hist[3] = { 0, 0, 0 };   // 0 / ±1 / ±2
    for (int i = 0; i < g_npts; i++) {
        snprintf(path, 320, "%s/%s.npy", dir, g_pts[i].name);
        FILE* f = fopen(path, "rb");
        if (!f) { printf("  [miss] %s 无黄金文件\n", g_pts[i].name); n_bad++; continue; }
        fclose(f);
        Tensor g = npy_load(path);
        Tensor* t = &g_pts[i].t;
        if (g.c != t->c || g.h != t->h || g.w != t->w) {
            printf("  [shape] %s: C %dx%dx%d vs 黄金 %dx%dx%d\n",
                   g_pts[i].name, t->c, t->h, t->w, g.c, g.h, g.w);
            n_bad++;
            t_free(&g);
            continue;
        }
        size_t n = (size_t)g.c * g.h * g.w;
        int exact = 1;
        for (size_t j = 0; j < n; j++) {
            int d = t->d[j] - g.d[j];
            if (d == 0) hist[0]++;
            else if (d >= -1 && d <= 1) { hist[1]++; exact = 0; }
            else if (d >= -2 && d <= 2) { hist[2]++; exact = 0; }
            else { n_bad++; exact = 0; }
        }
        n_tot++;
        if (exact) n_bitexact++;
        t_free(&g);
    }
    double tot = (double)(hist[0] + hist[1] + hist[2]);
    printf("  点: %d/%d bit-exact；元素: 0误差 %.4f%%  ±1 %.4f%%  ±2 %.4f%%  >2: %lld\n",
           n_bitexact, n_tot, 100.0 * hist[0] / tot, 100.0 * hist[1] / tot,
           100.0 * hist[2] / tot, (long long)n_bad);
    printf("  dets: %d；max|acc|=%lld (%s)；y13 超 int32 钳位: %lld\n",
           ndet, (long long)g_max_acc, g_max_acc_name, (long long)g_sat_clamp);
    // 打印前 8 个检出（模型空间坐标）
    for (int i = 0; i < (ndet < 8 ? ndet : 8); i++)
        if (dets[i].score >= 0.25f)
            printf("    det[%d] cls=%d score=%.4f box=[%.1f %.1f %.1f %.1f]\n",
                   i, dets[i].cls, dets[i].score, dets[i].x1, dets[i].y1, dets[i].x2, dets[i].y2);
    return n_bad;
}

static int dump_tb96(void) {
    Tensor in = hex_load("tb_vectors/input.hex", 3, 96, 96);
    Det dets[300];
    g_npts = 0;
    forward_fixed(&in, dets, 300);
    for (int i = 0; i < g_npts; i++) {
        char path[320];
        snprintf(path, 320, "tb_vectors/%s.hex", g_pts[i].name);
        FILE* f = fopen(path, "w");
        Tensor* t = &g_pts[i].t;
        for (size_t j = 0; j < (size_t)t->c * t->h * t->w; j++)
            fprintf(f, "%04X\n", (unsigned short)t->d[j]);
        fclose(f);
    }
    printf("[dump] %d 个点 → tb_vectors/*.hex（int16, 4位hex, CHW 序, 地址=(c*H+y)*W+x）\n", g_npts);
    return 0;
}

int main(int argc, char** argv) {
    const char* bin_path = "rearch_int8.bin";
    const char* npy_in = NULL;
    int do_selftest = 0, do_dump = 0;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--selftest") == 0) do_selftest = 1;
        else if (strcmp(argv[i], "--dump") == 0) do_dump = 1;
        else if (strcmp(argv[i], "--rhu") == 0) g_rhu = atoi(argv[++i]);
        else if (strcmp(argv[i], "--bin") == 0) bin_path = argv[++i];
        else if (strcmp(argv[i], "--input-npy") == 0) npy_in = argv[++i];
        else { fprintf(stderr, "未知参数: %s\n", argv[i]); return 2; }
    }
    load_bin(bin_path);
    fprintf(stderr, "[cfg] rhu=%d\n", g_rhu);

    if (do_dump && !npy_in) { dump_tb96(); return 0; }

    if (do_selftest) {
        Tensor in = hex_load("tb_vectors/input.hex", 3, 96, 96);
        int bad = selftest_tag("tb96", &in);
        printf("[selftest] %s\n", bad == 0 ? "全部通过（0 个 >2 LSB）" : "存在超差点，见上");
        return bad ? 1 : 0;
    }

    if (npy_in && do_dump) {
        Tensor in = npy_load(npy_in);
        Det dets[300];
        g_npts = 0;
        forward_fixed(&in, dets, 300);
        system("mkdir -p golden_live");
        for (int i = 0; i < g_npts; i++) {
            char path[320];
            snprintf(path, 320, "golden_live/%s.npy", g_pts[i].name);
            FILE* f = fopen(path, "wb");
            Tensor* t = &g_pts[i].t;
            char hdr[256];
            int hl = snprintf(hdr, 256, "{'descr': '<i2', 'fortran_order': False, 'shape': (%d, %d, %d), }",
                              t->c, t->h, t->w);
            int pad = (16 - ((10 + hl + 1) % 16)) % 16;
            for (int q = 0; q < pad; q++) hdr[hl++] = ' ';
            hdr[hl++] = 10;
            unsigned char mg8[8] = {0x93, 78, 85, 77, 80, 89, 1, 0};
            fwrite(mg8, 1, 8, f);
            fwrite("NUMPY", 1, 6, f);
            fputc(1, f); fputc(0, f);
            unsigned short hlen = (unsigned short)hl;
            fwrite(&hlen, 2, 1, f);
            fwrite(hdr, 1, hl, f);
            fwrite(t->d, 2, (size_t)t->c * t->h * t->w, f);
            fclose(f);
        }
        printf("[dump-live] %d pts -> golden_live/*.npy\n", g_npts);
        return 0;
    }
    if (npy_in) {
        Tensor in = npy_load(npy_in);
        Det dets[300];
        int n = forward_fixed(&in, dets, 300);
        int shown = 0;
        for (int i = 0; i < n; i++)
            if (dets[i].score >= 0.25f && shown++ < 20)
                printf("det cls=%d score=%.4f box=[%.1f %.1f %.1f %.1f]\n",
                       dets[i].cls, dets[i].score, dets[i].x1, dets[i].y1, dets[i].x2, dets[i].y2);
        printf("共 %d dets（模型空间坐标）\n", n);
        printf("[live] max|acc|=%lld (%s)；y13 超 int32 钳位: %lld\n",
               (long long)g_max_acc, g_max_acc_name, (long long)g_sat_clamp);
        return 0;
    }

    printf("用法: rearch_fixed [--bin rearch_int8.bin] --selftest | --dump | --input-npy X.npy [--rhu 0|1]\n");
    return 0;
}
