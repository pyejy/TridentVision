// ============================================================================
// yolo26_fixed.c — TridentVision M1: bit-accurate 定点 C 模型（RTL golden reference）
//
// 数据通路规范（与 export_fixed.py 的 numpy 整数黄金参考逐算子一致）：
//   激活 int16 存储（int8 层 ±127 / int16 层 ±32767，fq 语义不用 -128）
//   权重 int8 per-output-channel；累加 int64（模拟 DSP48 int48，溢出必报）
//   反量化：acc →×multM/shiftM→ Q6.13 中间域（int32，±268×8192）→ SiLU LUT
//           →×multY/shiftY→ 饱和截断到输出位宽
//   bias 在 Q13 域加（bias_q13 = round(b×8192)，不进累加器）
//   concat 多尺度：按输入通道分组（≤2 组）各自 multM/shiftM，Q13 域相加
//   舍入：--rhu 1 = round-half-up（默认，无偏）；0 = 算术右移 floor
//   LUT 插值内部保持 floor（表见 lut_tables.h，与 RTL 同源 .mem）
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

// ---------------------------------------------------------------- LUT（整数查表，语义见 export_fixed.py）
static inline i32 silu_q13(i32 x) {          // Q6.13 → Q6.13，域外 mux
    if (x > 196608) return x;                // > 24×8192 恒等
    if (x < -65536) return 0;                // < -8×8192 钳零
    i32 off = x + 65536;                     // [0, 262144]（x==196608 时溢出 1）
    if (off > 262143) off = 262143;          // 与 RTL silu_lut.v 的 clamp 对齐（修越界 UB）
    i32 idx = off >> 10, frac = off & 1023;  // 256 段 × 1024 码
    return SILU_Y[idx] + (i32)(((i64)frac * SILU_DY[idx]) >> 10);
}
static inline i32 sigmoid_z(i32 x412) {      // Q4.12 → Q0.16
    i64 off = (i64)x412 + 32768;
    if (off < 0) off = 0; if (off > 65535) off = 65535;
    i32 idx = (i32)(off >> 11), frac = (i32)(off & 2047);  // 32 段 × 2048 码
    return SIG_Y[idx] + (i32)(((i64)frac * SIG_DY[idx]) >> 11);
}
static inline i32 exp_q88(i32 d) {           // Q8.8 (≤0) → Q0.16
    if (d < -16384) d = -16384;
    if (d > 0) d = 0;
    i32 off = d + 16384;
    if (off > 16383) off = 16383;
    i32 idx = off >> 7, frac = off & 127;    // 128 段 × 128 码
    return EXP_Y[idx] + (i32)(((i64)frac * EXP_DY[idx]) >> 7);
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

// ---------------------------------------------------------------- bin 资产
#define MAX_GROUPS 4
typedef struct {
    char name[48];
    int kind;        // 0 conv / 1 dw / 2 plain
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
typedef struct {
    char name[48]; int heads, hd, kd;
    i32 multQK, multPV, multPE; int shiftQK, shiftPV, shiftPE;
    float s_qkv, s_pe, s_peadd;
} AttnRec;
typedef struct { u32 head; char box_point[48], cls_point[48]; i32 multL; int shiftL; float s_box, s_cls; } SigRec;

static ConvRec* g_convs = NULL; static int g_nconv = 0;
static AddRec*  g_adds = NULL;  static int g_nadd = 0;
static AttnRec* g_attn = NULL;  static int g_nattn = 0;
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
    g_nadd = hdr[3]; g_nattn = hdr[4]; g_nsig = hdr[5];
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
    g_attn = (AttnRec*)calloc(g_nattn, sizeof(AttnRec));
    for (int i = 0; i < g_nattn; i++) {
        AttnRec* t = &g_attn[i];
        fread(t->name, 1, 48, f);
        u32 d3[3]; fread(d3, 4, 3, f);
        t->heads = d3[0]; t->hd = d3[1]; t->kd = d3[2];
        fread(&t->multQK, 4, 1, f); fread(&t->shiftQK, 4, 1, f);
        fread(&t->multPV, 4, 1, f); fread(&t->shiftPV, 4, 1, f);
        fread(&t->multPE, 4, 1, f); fread(&t->shiftPE, 4, 1, f);
        fread(&t->s_qkv, 4, 1, f); fread(&t->s_pe, 4, 1, f); fread(&t->s_peadd, 4, 1, f);
    }
    for (int i = 0; i < g_nsig && i < 3; i++) {
        fread(&g_sig[i].head, 4, 1, f);
        fread(g_sig[i].box_point, 1, 48, f);
        fread(g_sig[i].cls_point, 1, 48, f);
        fread(&g_sig[i].multL, 4, 1, f); fread(&g_sig[i].shiftL, 4, 1, f);
        fread(&g_sig[i].s_box, 4, 1, f); fread(&g_sig[i].s_cls, 4, 1, f);
    }
    fclose(f);
    fprintf(stderr, "[bin] convs=%d adds=%d attn=%d sig=%d\n", g_nconv, g_nadd, g_nattn, g_nsig);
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
static AttnRec* find_attn(const char* name) {
    for (int i = 0; i < g_nattn; i++)
        if (strcmp(g_attn[i].name, name) == 0) return &g_attn[i];
    fprintf(stderr, "attn 未找到: %s\n", name); exit(1);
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
static Tensor* find_point(const char* name) {
    for (int i = 0; i < g_npts; i++)
        if (strcmp(g_pts[i].name, name) == 0) return &g_pts[i].t;
    return NULL;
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
                i64 dbg_acc = 0;
                for (int g = 0; g < r->n_groups; g++) {
                    i64 acc = 0;
                    if (r->kind == 1) {   // dw: C=1 per filter, o==通道
                        for (int ky = 0; ky < 3; ky++) {
                            int iy = oy + ky - 1;
                            if (iy < 0 || iy >= in->h) continue;
                            for (int kx = 0; kx < 3; kx++) {
                                int ix = ox + kx - 1;
                                if (ix < 0 || ix >= in->w) continue;
                                acc += (i64)wo[ky * 3 + kx] * t_at(in, o, iy, ix);
                            }
                        }
                    } else {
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
                    }
                    i64 a = acc < 0 ? -acc : acc;
                    if (a > g_max_acc) { g_max_acc = a; memcpy(g_max_acc_name, name, 48); }
                    y13 += shr(acc * r->multM[g * r->O + o], r->shiftM[g]);
                    if (g == 0) dbg_acc = acc;
                }
                y13 += r->bias_q13[o];
                if (getenv("DBG") && strcmp(name, "model.0") == 0 && o == 0 && oy == 0 && ox < 2)
                    fprintf(stderr, "[dbg] o=%d ox=%d acc=%lld multM=%d shM=%d bias=%d y13=%lld w0=%d in0=%d\n",
                            o, ox, (long long)dbg_acc, r->multM[o], r->shiftM[0], r->bias_q13[o],
                            (long long)y13, (int)r->w[0], (int)t_at(in, 0, 0, 0));
                if (y13 > INT32_MAX || y13 < INT32_MIN) { g_sat_clamp++; }
                i32 v13 = (i32)(y13 > INT32_MAX ? INT32_MAX : (y13 < INT32_MIN ? INT32_MIN : y13));
                if (r->act) v13 = silu_q13(v13);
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
static Tensor concat3(const Tensor* a, const Tensor* b, const Tensor* c) {
    Tensor out = t_alloc(a->c + b->c + c->c, a->h, a->w);
    size_t na = (size_t)a->c * a->h * a->w, nb = (size_t)b->c * b->h * b->w, nc = (size_t)c->c * c->h * c->w;
    memcpy(out.d, a->d, na * 2);
    memcpy(out.d + na, b->d, nb * 2);
    memcpy(out.d + na + nb, c->d, nc * 2);
    return out;
}
static Tensor slice_ch(const Tensor* in, int c0, int c1) {
    Tensor out = t_alloc(c1 - c0, in->h, in->w);
    size_t per = (size_t)in->h * in->w;
    for (int c = c0; c < c1; c++)
        memcpy(out.d + (size_t)(c - c0) * per, in->d + (size_t)c * per, per * 2);
    return out;
}

// ---------------------------------------------------------------- 注意力
// QK^T acc(i64) → A_q88 → 行max减 → exp LUT → inv=floor(2^32/Σe) → attn=(e×inv)>>16
// → PV acc(i64) → peadd = pv×multPV>>shPV + pe×multPE>>shPE → proj
static Tensor attention_fwd(const Tensor* x, const char* p) {
    char nm[64];
    snprintf(nm, 64, "%s.attn.qkv", p);
    Tensor qkv = conv_layer(x, nm);
    snprintf(nm, 64, "%s.attn", p);
    AttnRec* at = find_attn(nm);
    int C = x->c, H = x->h, W = x->w, N = H * W;
    int nh = at->heads, kd = at->kd, hd = at->hd;
    int ch = kd * 2 + hd;
    // pe: dw 卷积（输入 v，act=False）
    snprintf(nm, 64, "%s.attn.pe", p);
    // v 视图 = qkv 的每头 [2kd, 2kd+hd) 通道段 —— 物理布局 (nh*ch, N)，v 段连续
    // qkv.d 布局为 (nh*ch, H, W) 即 (nh*ch, N)
    Tensor pe_in = t_alloc(C, H, W);
    for (int h = 0; h < nh; h++)
        memcpy(pe_in.d + (size_t)h * hd * N, qkv.d + (size_t)(h * ch + 2 * kd) * N, (size_t)hd * N * 2);
    Tensor pe = conv_layer(&pe_in, nm);
    t_free(&pe_in);
    // 输出累加器（pv 域，peadd 位宽）
    Tensor peadd = t_alloc(C, H, W);
    i64* pv = (i64*)calloc((size_t)hd * N, sizeof(i64));
    i64* A = (i64*)calloc((size_t)N * N, sizeof(i64));
    i32* e = (i32*)calloc((size_t)N * N, sizeof(i32));
    i32* attnv = (i32*)calloc((size_t)N * N, sizeof(i32));
    for (int h = 0; h < nh; h++) {
        const i16* q = qkv.d + (size_t)h * ch * N;
        const i16* k = qkv.d + (size_t)(h * ch + kd) * N;
        const i16* v = qkv.d + (size_t)(h * ch + 2 * kd) * N;
        // A[n,n'] = Σ_kd q[n]·k[n']  (i64)
        for (int n = 0; n < N; n++)
            for (int np = 0; np < N; np++) {
                i64 acc = 0;
                for (int d = 0; d < kd; d++)
                    acc += (i64)q[(size_t)d * N + n] * k[(size_t)d * N + np];
                A[(size_t)n * N + np] = acc;
            }
        // A_q88 + 行 max
        for (int n = 0; n < N; n++) {
            i32 mx = INT32_MIN;
            i32* row = e + (size_t)n * N;
            for (int np = 0; np < N; np++) {
                i32 v88 = (i32)shr(A[(size_t)n * N + np] * at->multQK, at->shiftQK);
                row[np] = v88;
                if (v88 > mx) mx = v88;
            }
            i64 sume = 0;
            for (int np = 0; np < N; np++) {
                i32 ev = exp_q88(row[np] - mx);
                row[np] = ev;
                sume += ev;
            }
            i64 inv = ((i64)1 << 32) / sume;   // 倒数乘，floor
            for (int np = 0; np < N; np++)
                attnv[(size_t)n * N + np] = (i32)(((i64)row[np] * inv) >> 16);
            if (getenv("ATTN_DBG") && h == 2 && n == 4) {
                fprintf(stderr, "[C h2 r4] mx=%d sume=%lld inv=%lld\n  v88:", mx, (long long)sume, (long long)inv);
                for (int np = 0; np < N; np++) fprintf(stderr, " %d", (i32)shr(A[(size_t)n*N+np] * at->multQK, at->shiftQK));
                fprintf(stderr, "\n  e:");
                for (int np = 0; np < N; np++) fprintf(stderr, " %d", row[np]);
                fprintf(stderr, "\n  attnv:");
                for (int np = 0; np < N; np++) fprintf(stderr, " %d", attnv[(size_t)n * N + np]);
                fprintf(stderr, "\n");
            }
        }
        // pv[d,n] = Σ_n' attn[n,n']·v[d,n']  (i64)
        for (int d = 0; d < hd; d++)
            for (int n = 0; n < N; n++) {
                i64 acc = 0;
                for (int np = 0; np < N; np++)
                    acc += (i64)attnv[(size_t)n * N + np] * v[(size_t)d * N + np];
                pv[(size_t)d * N + n] = acc;
            }
        // peadd = pv×multPV>>shPV + pe×multPE>>shPE（peadd 为 int8 点：层 10/22 非敏感）
        for (int d = 0; d < hd; d++)
            for (int n = 0; n < N; n++) {
                size_t idx = (size_t)(h * hd + d) * N + n;
                i64 val = shr(pv[(size_t)d * N + n] * at->multPV, at->shiftPV) +
                          shr((i64)pe.d[idx] * at->multPE, at->shiftPE);
                peadd.d[idx] = clip_q(val, 8);   // peadd 为 int8 点（层 10/22 非敏感）
                if (getenv("ATTN_DBG") && h == 2 && d == 39 && n == 4)
                    fprintf(stderr, "[C h2 d39 n4] pv=%lld t1=%lld t2=%lld val=%lld clip=%d\n",
                            (long long)pv[(size_t)d*N+n], (long long)shr(pv[(size_t)d*N+n]*at->multPV, at->shiftPV),
                            (long long)shr((i64)pe.d[idx]*at->multPE, at->shiftPE), (long long)val, peadd.d[idx]);
            }
    }
    free(pv); free(A); free(e); free(attnv);
    t_free(&qkv); t_free(&pe);
    snprintf(nm, 64, "%s.attn.peadd", p);
    reg_point(nm, peadd);
    snprintf(nm, 64, "%s.attn.proj", p);
    return conv_layer(&peadd, nm);
}

// ---------------------------------------------------------------- 模块
static Tensor bottleneck_fwd(const Tensor* x, const char* p, int shortcut) {
    char nm[64];
    snprintf(nm, 64, "%s.cv1", p);
    Tensor y = conv_layer(x, nm);
    snprintf(nm, 64, "%s.cv2", p);
    Tensor y2 = conv_layer(&y, nm);
    t_free(&y);
    if (!shortcut) return y2;
    snprintf(nm, 64, "%s.add", p);
    Tensor out = add_point(x, &y2, nm);
    t_free(&y2);
    return out;
}

static int is_c3k(const char* mp) {   // c3k 内部模块集合（导出脚本同款静态判定）
    static const char* set[] = {"model.2.m.0","model.4.m.0","model.6.m.0","model.8.m.0",
                                "model.13.m.0","model.16.m.0","model.19.m.0", NULL};
    for (int i = 0; set[i]; i++) if (strcmp(set[i], mp) == 0) return 1;
    return 0;
}

static Tensor c3k_fwd(const Tensor* x, const char* p) {
    char nm[64];
    snprintf(nm, 64, "%s.cv1", p);
    Tensor a = conv_layer(x, nm);
    snprintf(nm, 64, "%s.m.0", p);
    Tensor a2 = bottleneck_fwd(&a, nm, 1);
    t_free(&a);
    snprintf(nm, 64, "%s.m.1", p);
    Tensor a3 = bottleneck_fwd(&a2, nm, 1);
    t_free(&a2);
    snprintf(nm, 64, "%s.cv2", p);
    Tensor b = conv_layer(x, nm);
    Tensor cat = concat2(&a3, &b);
    t_free(&a3); t_free(&b);
    snprintf(nm, 64, "%s.cv3", p);
    Tensor out = conv_layer(&cat, nm);
    t_free(&cat);
    return out;
}

static Tensor psablock_fwd(const Tensor* x, const char* p) {
    char nm[64];
    Tensor a = attention_fwd(x, p);
    snprintf(nm, 64, "%s.add_attn", p);
    Tensor x2 = add_point(x, &a, nm);
    t_free(&a);
    snprintf(nm, 64, "%s.ffn.0", p);
    Tensor y = conv_layer(&x2, nm);
    snprintf(nm, 64, "%s.ffn.1", p);
    Tensor y2 = conv_layer(&y, nm);
    t_free(&y);
    snprintf(nm, 64, "%s.add_ffn", p);
    Tensor out = add_point(&x2, &y2, nm);
    t_free(&x2); t_free(&y2);
    return out;
}

static Tensor c3k2_fwd(const Tensor* x, int li) {
    char p[32], nm[64];
    snprintf(p, 32, "model.%d", li);
    snprintf(nm, 64, "%s.cv1", p);
    Tensor y = conv_layer(x, nm);
    int c = y.c / 2;
    Tensor a = slice_ch(&y, 0, c);
    Tensor b = slice_ch(&y, c, 2 * c);
    t_free(&y);
    Tensor z;
    snprintf(nm, 64, "%s.m.0", p);
    if (is_c3k(nm)) {
        z = c3k_fwd(&b, nm);
    } else if (li == 22) {
        char nm2[64];
        snprintf(nm2, 64, "%s.0", nm);
        Tensor t = bottleneck_fwd(&b, nm2, 1);
        snprintf(nm2, 64, "%s.1", nm);
        z = psablock_fwd(&t, nm2);
        t_free(&t);
    } else {
        z = bottleneck_fwd(&b, nm, 1);
    }
    Tensor cat = concat3(&a, &b, &z);
    t_free(&a); t_free(&b); t_free(&z);
    snprintf(nm, 64, "%s.cv2", p);
    Tensor out = conv_layer(&cat, nm);
    t_free(&cat);
    return out;
}

static Tensor c2psa_fwd(const Tensor* x, int li) {
    char p[32], nm[64];
    snprintf(p, 32, "model.%d", li);
    snprintf(nm, 64, "%s.cv1", p);
    Tensor y = conv_layer(x, nm);
    int c = y.c / 2;
    Tensor a = slice_ch(&y, 0, c);
    Tensor b = slice_ch(&y, c, 2 * c);
    t_free(&y);
    snprintf(nm, 64, "%s.m.0", p);
    Tensor z = psablock_fwd(&b, nm);
    t_free(&b);
    Tensor cat = concat2(&a, &z);
    t_free(&a); t_free(&z);
    snprintf(nm, 64, "%s.cv2", p);
    Tensor out = conv_layer(&cat, nm);
    t_free(&cat);
    return out;
}

static Tensor sppf_fwd(const Tensor* x, int li) {
    char p[32], nm[64];
    snprintf(p, 32, "model.%d", li);
    snprintf(nm, 64, "%s.cv1", p);
    Tensor y0 = conv_layer(x, nm);
    Tensor y1 = maxpool5(&y0);
    Tensor y2 = maxpool5(&y1);
    Tensor y3 = maxpool5(&y2);
    // cat(y0,y1,y2,y3): 手工四段拼接
    Tensor cat = t_alloc(y0.c * 4, y0.h, y0.w);
    size_t per = (size_t)y0.c * y0.h * y0.w;
    memcpy(cat.d, y0.d, per * 2);
    memcpy(cat.d + per, y1.d, per * 2);
    memcpy(cat.d + per * 2, y2.d, per * 2);
    memcpy(cat.d + per * 3, y3.d, per * 2);
    t_free(&y0); t_free(&y1); t_free(&y2); t_free(&y3);
    snprintf(nm, 64, "%s.cv2", p);
    Tensor y = conv_layer(&cat, nm);
    t_free(&cat);
    snprintf(nm, 64, "%s.add", p);
    Tensor out = add_point(x, &y, nm);
    t_free(&y);
    return out;
}

// ---------------------------------------------------------------- 检测头 + 整数后处理
typedef struct { float x1, y1, x2, y2, score; int cls; } Det;

// 稳定序：值降序、原始索引升序（与 numpy stable argsort 一致）
typedef struct { i32 v; u32 i; } SortEnt;
static int cmp_ent(const void* a, const void* b) {
    i32 d = ((const SortEnt*)b)->v - ((const SortEnt*)a)->v;
    if (d) return d;
    return (int)(((const SortEnt*)a)->i - ((const SortEnt*)b)->i);
}

static int detect_fwd(const Tensor* f0, const Tensor* f1, const Tensor* f2,
                      int H, int W, Det* dets, int max_det) {
    const Tensor* feats[3] = {f0, f1, f2};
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
        snprintf(nm, 64, "model.23.one2one_cv3.%d.0.0", i);
        Tensor z = conv_layer(f, nm);
        snprintf(nm, 64, "model.23.one2one_cv3.%d.0.1", i);
        Tensor z2 = conv_layer(&z, nm);
        t_free(&z);
        snprintf(nm, 64, "model.23.one2one_cv3.%d.1.0", i);
        z = conv_layer(&z2, nm);
        t_free(&z2);
        snprintf(nm, 64, "model.23.one2one_cv3.%d.1.1", i);
        z2 = conv_layer(&z, nm);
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

// ---------------------------------------------------------------- 完整前向
static int forward_fixed(const Tensor* img, Det* dets, int max_det) {
    reg_point("input", *img);
    Tensor y0 = conv_layer(img, "model.0");
    Tensor y1 = conv_layer(&y0, "model.1");
    t_free(&y0);
    Tensor x2 = c3k2_fwd(&y1, 2);
    t_free(&y1);
    Tensor y3 = conv_layer(&x2, "model.3");
    t_free(&x2);
    Tensor x4 = c3k2_fwd(&y3, 4);
    t_free(&y3);
    Tensor y5 = conv_layer(&x4, "model.5");
    Tensor x6 = c3k2_fwd(&y5, 6);
    t_free(&y5);
    Tensor y7 = conv_layer(&x6, "model.7");
    Tensor x8 = c3k2_fwd(&y7, 8);
    t_free(&y7);
    Tensor x9 = sppf_fwd(&x8, 9);
    t_free(&x8);
    Tensor x10 = c2psa_fwd(&x9, 10);
    t_free(&x9);
    Tensor up = upsample2x(&x10);
    Tensor i13 = concat2(&up, &x6);
    t_free(&up);
    Tensor x13 = c3k2_fwd(&i13, 13);
    t_free(&i13);
    Tensor up2 = upsample2x(&x13);
    Tensor i16 = concat2(&up2, &x4);
    t_free(&up2); t_free(&x4);
    Tensor x16 = c3k2_fwd(&i16, 16);
    t_free(&i16);
    Tensor x17 = conv_layer(&x16, "model.17");
    Tensor i19 = concat2(&x17, &x13);
    t_free(&x17); t_free(&x13);
    Tensor x19 = c3k2_fwd(&i19, 19);
    t_free(&i19);
    Tensor x20 = conv_layer(&x19, "model.20");
    Tensor i22 = concat2(&x20, &x10);
    t_free(&x20); t_free(&x10);
    Tensor x22 = c3k2_fwd(&i22, 22);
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
    // 解析 shape (a, b, c)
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

// ---------------------------------------------------------------- letterbox（推理模式；float resample + uint8 取整）
static void letterbox_u8(const unsigned char* img, int w0, int h0, Tensor* out,
                         float* r_out, int* left_out, int* top_out, int S) {
    float r = (float)S / (w0 > h0 ? w0 : h0);
    int nw = (int)roundf(w0 * r), nh = (int)roundf(h0 * r);
    float dw = (S - nw) / 2.0f, dh = (S - nh) / 2.0f;
    int left = (int)roundf(dw - 0.1f), top = (int)roundf(dh - 0.1f);
    *r_out = r; *left_out = left; *top_out = top;
    for (int y = 0; y < S; y++)
        for (int x = 0; x < S; x++) {
            int px = x - left, py = y - top;
            float u = (px + 0.5f) / r - 0.5f, v = (py + 0.5f) / r - 0.5f;
            int rgb[3] = {114, 114, 114};
            if (u >= -0.5f && v >= -0.5f && u < w0 - 0.5f && v < h0 - 0.5f) {
                if (u < 0) u = 0; if (v < 0) v = 0;
                if (u > w0 - 1) u = (float)(w0 - 1);
                if (v > h0 - 1) v = (float)(h0 - 1);
                int x0 = (int)u, y0 = (int)v;
                int x1 = x0 + 1 < w0 ? x0 + 1 : w0 - 1;
                int y1 = y0 + 1 < h0 ? y0 + 1 : h0 - 1;
                float fx = u - x0, fy = v - y0;
                for (int c = 0; c < 3; c++) {
                    float p00 = img[((size_t)y0 * w0 + x0) * 3 + c];
                    float p01 = img[((size_t)y0 * w0 + x1) * 3 + c];
                    float p10 = img[((size_t)y1 * w0 + x0) * 3 + c];
                    float p11 = img[((size_t)y1 * w0 + x1) * 3 + c];
                    float val = (p00 * (1 - fx) + p01 * fx) * (1 - fy) + (p10 * (1 - fx) + p11 * fx) * fy;
                    rgb[c] = (int)lroundf(val);   // uint8 取整（对齐 golden_np 的 PIL uint8 网格）
                }
            }
            for (int c = 0; c < 3; c++)
                t_set(out, c, y, x, (i16)rgb[c]);
        }
}

// ---------------------------------------------------------------- selftest / dump / 推理
#define STB_IMAGE_IMPLEMENTATION
#define STB_IMAGE_WRITE_IMPLEMENTATION
#include "stb_image.h"
#include "stb_image_write.h"

// 与 golden_int/<tag>/*.npy 逐点对拍；返回 >2 LSB 的点数
static int selftest_tag(const char* tag, Tensor* input) {
    char dir[256], path[320];
    snprintf(dir, 256, "golden_int/%s", tag);
    printf("[selftest] %s: 输入 %dx%dx%d\n", tag, input->c, input->h, input->w);
    Det dets[300];
    g_npts = 0;
    int ndet = forward_fixed(input, dets, 300);
    // 逐点对比
    int n_tot = 0, n_bitexact = 0, n_le1 = 0, n_bad = 0;
    i64 hist[3] = {0, 0, 0};   // 0 / ±1 / ±2
    for (int i = 0; i < g_npts; i++) {
        snprintf(path, 320, "%s/%s.npy", dir, g_pts[i].name);
        FILE* f = fopen(path, "rb");
        if (!f) { printf("  [miss] %s 无黄金文件\n", g_pts[i].name); continue; }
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
    const char* img_path = NULL;
    const char* npy_in = NULL;
    const char* dump_dir = NULL;
    int do_selftest = 0, do_dump = 0, imgsz = 640;
    const char* selftest_tag_name = NULL;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--selftest") == 0) do_selftest = 1;
        else if (strcmp(argv[i], "--tag") == 0) selftest_tag_name = argv[++i];
        else if (strcmp(argv[i], "--dump-points") == 0) dump_dir = argv[++i];
        else if (strcmp(argv[i], "--dump") == 0) do_dump = 1;
        else if (strcmp(argv[i], "--rhu") == 0) g_rhu = atoi(argv[++i]);
        else if (strcmp(argv[i], "--imgsz") == 0) imgsz = atoi(argv[++i]);
        else if (strcmp(argv[i], "--input-npy") == 0) npy_in = argv[++i];
        else img_path = argv[i];
    }
    load_bin("yolo26m_int8.bin");
    fprintf(stderr, "[cfg] rhu=%d\n", g_rhu);

    if (do_dump) { dump_tb96(); return 0; }

    if (do_selftest) {
        int bad = 0;
        if (!selftest_tag_name || strcmp(selftest_tag_name, "tb96") == 0) {
            Tensor in = hex_load("tb_vectors/input.hex", 3, 96, 96);
            bad += selftest_tag("tb96", &in);
        }
        if (!selftest_tag_name || strcmp(selftest_tag_name, "bus") == 0) {
            Tensor in = npy_load("golden_int/bus/input.npy");
            bad += selftest_tag("bus", &in);
        }
        if (selftest_tag_name && strcmp(selftest_tag_name, "tb96") != 0 &&
            strcmp(selftest_tag_name, "bus") != 0) {
            char p[320];
            snprintf(p, 320, "golden_int/%s/input.npy", selftest_tag_name);
            Tensor in = npy_load(p);
            bad += selftest_tag(selftest_tag_name, &in);
        }
        printf("[selftest] %s\n", bad == 0 ? "全部通过（0 个 >2 LSB）" : "存在超差点，见上");
        return bad ? 1 : 0;
    }

    if (npy_in) {
        Tensor in = npy_load(npy_in);
        Det dets[300];
        g_npts = 0;
        int n = forward_fixed(&in, dets, 300);
        if (dump_dir) {   // --dump-points <dir>：导出全部注册点（bisect 板端分叉用）
            char mdir[320]; snprintf(mdir, 320, "mkdir \"%s\"", dump_dir); system(mdir);
            for (int i = 0; i < g_npts; i++) {
                char path[320];
                snprintf(path, 320, "%s/%s.hex", dump_dir, g_pts[i].name);
                FILE* f = fopen(path, "w");
                Tensor* t = &g_pts[i].t;
                for (size_t j = 0; j < (size_t)t->c * t->h * t->w; j++)
                    fprintf(f, "%04X\n", (unsigned short)t->d[j]);
                fclose(f);
            }
            printf("[dump-points] %d 个点 → %s/*.hex\n", g_npts, dump_dir);
        }
        // top5 无阈值版（决定性实验：需要 <0.25 的顶部分数与 person 最高分）
        int topn = n < 8 ? n : 8;
        for (int i = 0; i < topn; i++)
            printf("top%d cls=%d score=%.4f box=[%.1f %.1f %.1f %.1f]\n",
                   i, dets[i].cls, dets[i].score, dets[i].x1, dets[i].y1, dets[i].x2, dets[i].y2);
        float bp = -1; int bi = -1;
        for (int i = 0; i < n; i++) if (dets[i].cls == 0 && dets[i].score > bp) { bp = dets[i].score; bi = i; }
        if (bi >= 0) printf("person_best cls=0 score=%.4f box=[%.1f %.1f %.1f %.1f]\n",
                            dets[bi].score, dets[bi].x1, dets[bi].y1, dets[bi].x2, dets[bi].y2);
        printf("共 %d dets（模型空间坐标）\n", n);
        return 0;
    }

    if (img_path) {
        int w0, h0, ch;
        unsigned char* px = stbi_load(img_path, &w0, &h0, &ch, 3);
        if (!px) { fprintf(stderr, "stbi_load 失败: %s\n", img_path); return 1; }
        Tensor in = t_alloc(3, imgsz, imgsz);
        float r; int left, top;
        letterbox_u8(px, w0, h0, &in, &r, &left, &top, imgsz);
        Det dets[300];
        int n = forward_fixed(&in, dets, 300);
        int shown = 0;
        for (int i = 0; i < n; i++) {
            if (dets[i].score < 0.25f) continue;
            float x1 = (dets[i].x1 - left) / r, x2 = (dets[i].x2 - left) / r;
            float y1 = (dets[i].y1 - top) / r, y2 = (dets[i].y2 - top) / r;
            if (shown++ < 20)
                printf("det cls=%d score=%.4f box=[%.1f %.1f %.1f %.1f]（原图坐标）\n",
                       dets[i].cls, dets[i].score, x1, y1, x2, y2);
        }
        printf("共 %d dets\n", n);
        stbi_image_free(px);
        return 0;
    }

    printf("用法: yolo26_fixed [--selftest [--tag tb96|bus|bus_640x480]] [--dump] [--rhu 0|1]\n");
    printf("      yolo26_fixed <image.jpg> [--imgsz 640]\n");
    printf("      yolo26_fixed --input-npy golden_int/bus/input.npy\n");
    return 0;
}
