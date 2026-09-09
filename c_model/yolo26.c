// ============================================================================
// yolo26.c — YOLO26m 纯 C (C99) 从零推理实现
//
// 仅使用 C 标准库 + stb_image/stb_image_write（公域图片编解码工具库，非计算库）。
// 不链接任何 DL/BLAS 库：卷积(im2col+手写分块GEMM)、BN折叠、SiLU、depthwise 卷积、
// maxpool、最近邻上采样、多头注意力、top-k、letterbox 双线性缩放全部手写。
//
// 权重：yolo26m.bin（自定义格式，magic=0x593236，见 export_weights.py）。
// 数学与 numpy 黄金参考 golden_np.py 逐层对应；关键对应关系在各函数注释标明。
//
// 用法：
//   yolo26.exe            —— 先 --selftest 再对 bus.jpg / zidane.jpg 端到端推理
//   yolo26.exe --selftest —— 读 intermediates/input.npy，逐层与 npy 基准对比
//   yolo26.exe <img.jpg>  —— 单图推理，打印检测清单并输出 <name>_pred_c.jpg
// ============================================================================
#define _CRT_SECURE_NO_WARNINGS
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <math.h>
#include <float.h>
#include <time.h>

#define STB_IMAGE_IMPLEMENTATION
#define STBI_FAILURE_USERMSG
#include "stb_image.h"
#define STB_IMAGE_WRITE_IMPLEMENTATION
#include "stb_image_write.h"

#define PI_F 3.14159265358979f

// ----------------------------------------------------------------------------
// 计时
// ----------------------------------------------------------------------------
static double now_sec(void) { return (double)clock() / CLOCKS_PER_SEC; }

// ----------------------------------------------------------------------------
// CHW 张量（与 numpy 版布局一致：channel, height, width，C 顺序）
// ----------------------------------------------------------------------------
typedef struct { int c, h, w; float* d; } Tensor;

static Tensor tensor_new(int c, int h, int w) {
    Tensor t; t.c = c; t.h = h; t.w = w;
    t.d = (float*)malloc((size_t)c * h * w * sizeof(float));
    if (!t.d) { fprintf(stderr, "OOM %dx%dx%d\n", c, h, w); exit(1); }
    return t;
}
static void tensor_free(Tensor* t) { if (t->d) { free(t->d); t->d = NULL; } }

// ============================================================================
// 一、yolo26m.bin 权重加载
//   格式: u32 magic=0x593236 | u32 n_tensors |
//         ×n: u16 name_len | name | u32 ndim | u32 dims[ndim] | fp32 raw(C序)
// ============================================================================
typedef struct {
    char name[96];
    int ndim;
    int dims[4];
    size_t numel;
    float* data;
} WT;

static WT  g_w[1024];
static int g_nw = 0;

static const WT* wt_find(const char* name) {
    for (int i = 0; i < g_nw; i++)
        if (strcmp(g_w[i].name, name) == 0) return &g_w[i];
    fprintf(stderr, "weight not found: %s\n", name); exit(1);
}

static void load_bin(const char* path) {
    FILE* f = fopen(path, "rb");
    if (!f) { fprintf(stderr, "cannot open %s\n", path); exit(1); }
    uint32_t magic, n;
    fread(&magic, 4, 1, f); fread(&n, 4, 1, f);
    if (magic != 0x593236u) { fprintf(stderr, "bad magic %08x\n", magic); exit(1); }
    for (uint32_t i = 0; i < n; i++) {
        WT* t = &g_w[g_nw++];
        uint16_t nl; fread(&nl, 2, 1, f);
        fread(t->name, 1, nl, f); t->name[nl] = 0;
        uint32_t nd; fread(&nd, 4, 1, f);
        t->ndim = (int)nd;
        t->numel = 1;
        for (int j = 0; j < (int)nd; j++) {
            uint32_t dd; fread(&dd, 4, 1, f);
            t->dims[j] = (int)dd; t->numel *= dd;
        }
        t->data = (float*)malloc(t->numel * 4);
        fread(t->data, 4, t->numel, f);
    }
    fclose(f);
    printf("weights: %d tensors loaded from %s\n", g_nw, path);
}

// ============================================================================
// 二、Conv 定义与 BN 折叠
//
// BN 折叠数学（与黄金参考 golden_np.py 中 bn() 完全等价）：
//   黄金参考前向:  y = SiLU( (x - mean) * (1/sqrt(var+1e-5)) * gamma + beta )
//   令 s = gamma / sqrt(var + 1e-5)，则
//        y = SiLU( (W*x) * s + (beta - mean*s) )
//   即折叠后 W'[o] = W[o]*s[o]，b'[o] = beta[o] - mean[o]*s[o]。
//   act=False 的层（SPPF.cv1、Attention 的 qkv/proj/pe、ffn.1）跳过 SiLU。
// ============================================================================
typedef struct {
    int O, C, kh, kw, stride, pad, act;   // act: 1=SiLU, 0=无激活
    float* w;                              // 折叠后 (O, C*kh*kw)，torch reshape 同序
    float* b;                              // 折叠后偏置 (O)
} Conv;

static Conv* conv_new(int O, int C, int kh, int kw, int stride, int pad, int act) {
    Conv* cv = (Conv*)calloc(1, sizeof(Conv));
    cv->O = O; cv->C = C; cv->kh = kh; cv->kw = kw;
    cv->stride = stride; cv->pad = pad; cv->act = act;
    cv->w = (float*)malloc((size_t)O * C * kh * kw * 4);
    cv->b = (float*)malloc((size_t)O * 4);
    return cv;
}

// 加载 "Conv" 模块（conv 无 bias + BN + 可选 SiLU）并折叠 BN
static Conv* get_conv_bn(const char* prefix, int k, int s, int act) {
    char nm[160];
    snprintf(nm, sizeof nm, "%s.conv.weight", prefix);
    const WT* w = wt_find(nm);
    snprintf(nm, sizeof nm, "%s.bn.weight", prefix);    const WT* g = wt_find(nm);
    snprintf(nm, sizeof nm, "%s.bn.bias", prefix);      const WT* be = wt_find(nm);
    snprintf(nm, sizeof nm, "%s.bn.running_mean", prefix); const WT* m = wt_find(nm);
    snprintf(nm, sizeof nm, "%s.bn.running_var", prefix);  const WT* v = wt_find(nm);
    int O = w->dims[0], C = w->dims[1], kh = w->dims[2], kw = w->dims[3];
    Conv* cv = conv_new(O, C, kh, kw, s, k / 2, act);
    size_t sz = (size_t)O * C * kh * kw;
    for (int o = 0; o < O; o++) {
        float sc = g->data[o] / sqrtf(v->data[o] + 1e-5f);
        const float* src = w->data + (size_t)o * C * kh * kw;
        float* dst = cv->w + (size_t)o * C * kh * kw;
        for (size_t i = 0; i < (size_t)C * kh * kw; i++) dst[i] = src[i] * sc;
        cv->b[o] = be->data[o] - m->data[o] * sc;
    }
    (void)sz;
    return cv;
}

// 加载裸 Conv2d（有 bias、无 BN 无激活，检测头最后一层）
static Conv* get_conv_plain(const char* prefix, int act) {
    char nm[160];
    snprintf(nm, sizeof nm, "%s.weight", prefix); const WT* w = wt_find(nm);
    snprintf(nm, sizeof nm, "%s.bias", prefix);   const WT* b = wt_find(nm);
    int O = w->dims[0], C = w->dims[1], kh = w->dims[2], kw = w->dims[3];
    Conv* cv = conv_new(O, C, kh, kw, 1, kh / 2, act);
    memcpy(cv->w, w->data, (size_t)O * C * kh * kw * 4);
    memcpy(cv->b, b->data, (size_t)O * 4);
    return cv;
}

// ============================================================================
// 三、卷积前向：im2col + 手写分块 GEMM
//   out(O,OH,OW) = bias[o] + sum_{c,ky,kx} W'[o,(c,ky,kx)] * col[(c,ky,kx),(oy,ox)]
//   列序 (c,ky,kx) 与 torch 权重展平一致（同 golden_np.py 的 im2col）。
// ============================================================================
static void im2col(const Tensor* x, int kh, int kw, int stride, int pad,
                   float* col, int OH, int OW) {
    int C = x->c, H = x->h, W = x->w;
    int P = OH * OW;
    for (int c = 0; c < C; c++) {
        const float* xc = x->d + (size_t)c * H * W;
        for (int ky = 0; ky < kh; ky++)
            for (int kx = 0; kx < kw; kx++) {
                float* row = col + ((size_t)(c * kh + ky) * kw + kx) * P;
                int p = 0;
                for (int oy = 0; oy < OH; oy++) {
                    int iy = oy * stride + ky - pad;
                    const float* xr = (iy >= 0 && iy < H) ? xc + (size_t)iy * W : NULL;
                    for (int ox = 0; ox < OW; ox++, p++) {
                        int ix = ox * stride + kx - pad;
                        row[p] = (xr && ix >= 0 && ix < W) ? xr[ix] : 0.0f;
                    }
                }
            }
    }
}

// 分块 GEMM：out(O×P) = bias + w(O×K) @ col(K×P)
// 最内层 p 连续，可被编译器自动向量化；块大小面向 L1/L2 缓存。
static void gemm_bias(float* out, const float* w, const float* col,
                      int O, int K, int P, const float* bias) {
    for (int o = 0; o < O; o++) {
        float* orow = out + (size_t)o * P;
        for (int p = 0; p < P; p++) orow[p] = bias[o];
    }
    const int OB = 32, PB = 512, KB = 256;
    int o0;
#ifdef _OPENMP
#pragma omp parallel for schedule(static)
#endif
    for (o0 = 0; o0 < O; o0 += OB) {
        int oe = o0 + OB < O ? o0 + OB : O;
        for (int p0 = 0; p0 < P; p0 += PB) {
            int pe = p0 + PB < P ? p0 + PB : P;
            for (int k0 = 0; k0 < K; k0 += KB) {
                int ke = k0 + KB < K ? k0 + KB : K;
                for (int o = o0; o < oe; o++) {
                    const float* wr = w + (size_t)o * K;
                    float* orow = out + (size_t)o * P;
                    for (int k = k0; k < ke; k++) {
                        float wv = wr[k];
                        const float* cr = col + (size_t)k * P;
                        for (int p = p0; p < pe; p++) orow[p] += wv * cr[p];
                    }
                }
            }
        }
    }
}

static inline float silu_f(float x) {
    // 只钳 exp 的输入：x>80 时 sigmoid 饱和为 1，silu(x)=x（同 numpy 的 clip 语义）
    float e = x > 80.f ? 80.f : (x < -80.f ? -80.f : x);
    return x / (1.0f + expf(-e));
}

static Tensor conv_forward(const Conv* cv, const Tensor* x) {
    int OH = (x->h + 2 * cv->pad - cv->kh) / cv->stride + 1;
    int OW = (x->w + 2 * cv->pad - cv->kw) / cv->stride + 1;
    int K = cv->C * cv->kh * cv->kw, P = OH * OW;
    Tensor out = tensor_new(cv->O, OH, OW);
    const float* col;
    float* colbuf = NULL;
    if (cv->kh == 1 && cv->kw == 1 && cv->stride == 1 && cv->pad == 0) {
        col = x->d;                        // 1x1 conv 免 im2col 拷贝
    } else {
        colbuf = (float*)malloc((size_t)K * P * 4);
        im2col(x, cv->kh, cv->kw, cv->stride, cv->pad, colbuf, OH, OW);
        col = colbuf;
    }
    gemm_bias(out.d, cv->w, col, cv->O, K, P, cv->b);
    if (colbuf) free(colbuf);
    if (cv->act) {
        size_t n = (size_t)cv->O * P;
        for (size_t i = 0; i < n; i++) out.d[i] = silu_f(out.d[i]);
    }
    return out;
}

// depthwise 3x3 s1 p1（BN 已折叠进 per-channel 权重/偏置）
// 对应 golden_np.py 的 dwconv_bn3：9 次移位乘加。
typedef struct { int C, act; float* w; float* b; } DWConv;  // w:(C,9) b:(C)

static DWConv* get_dwconv_bn(const char* prefix, int act) {
    char nm[160];
    snprintf(nm, sizeof nm, "%s.conv.weight", prefix);
    const WT* w = wt_find(nm);   // (C,1,3,3)
    snprintf(nm, sizeof nm, "%s.bn.weight", prefix);    const WT* g = wt_find(nm);
    snprintf(nm, sizeof nm, "%s.bn.bias", prefix);      const WT* be = wt_find(nm);
    snprintf(nm, sizeof nm, "%s.bn.running_mean", prefix); const WT* m = wt_find(nm);
    snprintf(nm, sizeof nm, "%s.bn.running_var", prefix);  const WT* v = wt_find(nm);
    int C = w->dims[0];
    DWConv* dw = (DWConv*)calloc(1, sizeof(DWConv));
    dw->C = C; dw->act = act;
    dw->w = (float*)malloc((size_t)C * 9 * 4);
    dw->b = (float*)malloc((size_t)C * 4);
    for (int c = 0; c < C; c++) {
        float sc = g->data[c] / sqrtf(v->data[c] + 1e-5f);
        for (int i = 0; i < 9; i++) dw->w[c * 9 + i] = w->data[c * 9 + i] * sc;
        dw->b[c] = be->data[c] - m->data[c] * sc;
    }
    return dw;
}

static Tensor dwconv3_forward(const DWConv* dw, const Tensor* x) {
    int C = x->c, H = x->h, W = x->w;
    Tensor out = tensor_new(C, H, W);
    for (int c = 0; c < C; c++) {
        const float* xc = x->d + (size_t)c * H * W;
        float* oc = out.d + (size_t)c * H * W;
        const float* k = dw->w + c * 9;
        float bias = dw->b[c];
        for (int y = 0; y < H; y++)
            for (int xx = 0; xx < W; xx++) {
                float acc = bias;
                int t = 0;
                for (int ky = 0; ky < 3; ky++) {
                    int iy = y + ky - 1;
                    if (iy < 0 || iy >= H) { t += 3; continue; }
                    for (int kx = 0; kx < 3; kx++, t++) {
                        int ix = xx + kx - 1;
                        if (ix < 0 || ix >= W) continue;
                        acc += k[t] * xc[(size_t)iy * W + ix];
                    }
                }
                oc[(size_t)y * W + xx] = dw->act ? silu_f(acc) : acc;
            }
    }
    return out;
}

// 5x5 maxpool s1 p2（SPPF 用），边界为 -inf 即忽略
static Tensor maxpool5_forward(const Tensor* x) {
    int C = x->c, H = x->h, W = x->w;
    Tensor out = tensor_new(C, H, W);
    for (int c = 0; c < C; c++) {
        const float* xc = x->d + (size_t)c * H * W;
        float* oc = out.d + (size_t)c * H * W;
        for (int y = 0; y < H; y++)
            for (int xx = 0; xx < W; xx++) {
                float mx = -FLT_MAX;
                for (int ky = 0; ky < 5; ky++) {
                    int iy = y + ky - 2;
                    if (iy < 0 || iy >= H) continue;
                    for (int kx = 0; kx < 5; kx++) {
                        int ix = xx + kx - 2;
                        if (ix < 0 || ix >= W) continue;
                        float val = xc[(size_t)iy * W + ix];
                        if (val > mx) mx = val;
                    }
                }
                oc[(size_t)y * W + xx] = mx;
            }
    }
    return out;
}

// 最近邻 2x 上采样
static Tensor upsample2x_forward(const Tensor* x) {
    int C = x->c, H = x->h, W = x->w;
    Tensor out = tensor_new(C, H * 2, W * 2);
    for (int c = 0; c < C; c++) {
        const float* xc = x->d + (size_t)c * H * W;
        float* oc = out.d + (size_t)c * H * 2 * W * 2;
        for (int y = 0; y < H * 2; y++) {
            const float* xr = xc + (size_t)(y / 2) * W;
            float* orow = oc + (size_t)y * W * 2;
            for (int xx = 0; xx < W; xx++) { orow[xx * 2] = xr[xx]; orow[xx * 2 + 1] = xr[xx]; }
        }
    }
    return out;
}

// 通道维拼接
static Tensor concat2(const Tensor* a, const Tensor* b) {
    Tensor out = tensor_new(a->c + b->c, a->h, a->w);
    size_t na = (size_t)a->c * a->h * a->w, nb = (size_t)b->c * b->h * b->w;
    memcpy(out.d, a->d, na * 4);
    memcpy(out.d + na, b->d, nb * 4);
    return out;
}

// ============================================================================
// 四、模块前向（结构严格按 golden_np.py；层 2/4 内部为 C3k 的实测已确认）
//   权重对象在首次使用时惰性构造并缓存。
// ============================================================================
static Conv* C_(const char* prefix, int k, int s, int act) {
    // 简单缓存：按 prefix 字符串复用
    static Conv* cache[256]; static char keys[256][160]; static int nk = 0;
    for (int i = 0; i < nk; i++) if (strcmp(keys[i], prefix) == 0) return cache[i];
    Conv* cv = get_conv_bn(prefix, k, s, act);
    strcpy(keys[nk], prefix); cache[nk] = cv; nk++;
    return cv;
}

// Bottleneck: cv1 3x3 + cv2 3x3，残差相加（本网络所有 Bottleneck c1==c2，shortcut=True）
// 注意层 22 m.0.0 的 Bottleneck 隐藏通道=128（e=0.5），C3k 内部 Bottleneck e=1.0，
// 均由权重形状自动决定，无需硬编码。
static Tensor bottleneck_f(const Tensor* x, const char* p) {
    char nm[176];
    snprintf(nm, sizeof nm, "%s.cv1", p); Tensor y = conv_forward(C_(nm, 3, 1, 1), x);
    snprintf(nm, sizeof nm, "%s.cv2", p); Tensor y2 = conv_forward(C_(nm, 3, 1, 1), &y);
    size_t n = (size_t)x->c * x->h * x->w;
    for (size_t i = 0; i < n; i++) y2.d[i] += x->d[i];
    tensor_free(&y);
    return y2;
}

// C3k: cv3(cat(m(cv1(x)), cv2(x)))，m = 2 个 Bottleneck
static Tensor c3k_f(const Tensor* x, const char* p) {
    char nm[176];
    snprintf(nm, sizeof nm, "%s.cv1", p); Tensor a = conv_forward(C_(nm, 1, 1, 1), x);
    snprintf(nm, sizeof nm, "%s.m.0", p); Tensor a1 = bottleneck_f(&a, nm); tensor_free(&a);
    snprintf(nm, sizeof nm, "%s.m.1", p); Tensor a2 = bottleneck_f(&a1, nm); tensor_free(&a1);
    snprintf(nm, sizeof nm, "%s.cv2", p); Tensor b = conv_forward(C_(nm, 1, 1, 1), x);
    Tensor cat = concat2(&a2, &b);
    tensor_free(&a2); tensor_free(&b);
    snprintf(nm, sizeof nm, "%s.cv3", p); Tensor out = conv_forward(C_(nm, 1, 1, 1), &cat);
    tensor_free(&cat);
    return out;
}

// Attention（对应 golden_np.py 的 attention()）
//   dim=C, heads = max(C//64,1)，head_dim=C/heads，key_dim=head_dim/2，scale=key_dim^-0.5
//   qkv: 1x1 conv（无激活）→ 通道按 (head, [kd q | kd k | hd v]) 重排
//   attn[j][i] = softmax_i( sum_d q[d][j]*k[d][i]*scale )
//   out[d][j]  = sum_i v[d][i]*attn[j][i]  （= numpy 的 v @ attn.T）
//   out += pe(v)（depthwise 3x3，无激活）；再 proj（1x1，无激活）
static Tensor attention_f(const Tensor* x, const char* p) {
    char nm[176];
    int C = x->c, H = x->h, W = x->w, N = H * W;
    int heads = C / 64 > 1 ? C / 64 : 1;
    int hd = C / heads, kd = (int)(hd * 0.5f);
    float scale = 1.0f / sqrtf((float)kd);

    snprintf(nm, sizeof nm, "%s.attn.qkv", p);
    Tensor qkv = conv_forward(C_(nm, 1, 1, 0), x);   // (heads*(2kd+hd), H, W)
    int band = 2 * kd + hd;

    // out = v @ attn^T，逐 head 计算
    Tensor out = tensor_new(C, H, W);
    float* attn = (float*)malloc((size_t)N * N * 4);
    for (int h = 0; h < heads; h++) {
        const float* q = qkv.d + ((size_t)h * band) * N;
        const float* k = qkv.d + ((size_t)h * band + kd) * N;
        const float* v = qkv.d + ((size_t)h * band + 2 * kd) * N;
        // attn[j][i] = sum_d q[d][j] * k[d][i] * scale
        for (int j = 0; j < N; j++) {
            float* aj = attn + (size_t)j * N;
            for (int i = 0; i < N; i++) {
                float acc = 0.f;
                for (int d = 0; d < kd; d++) acc += q[(size_t)d * N + j] * k[(size_t)d * N + i];
                aj[i] = acc * scale;
            }
            // softmax 行归一（减最大值防爆）
            float mx = aj[0];
            for (int i = 1; i < N; i++) if (aj[i] > mx) mx = aj[i];
            float sum = 0.f;
            for (int i = 0; i < N; i++) { aj[i] = expf(aj[i] - mx); sum += aj[i]; }
            float inv = 1.0f / sum;
            for (int i = 0; i < N; i++) aj[i] *= inv;
        }
        // out[h*hd+d][j] = sum_i v[d][i] * attn[j][i]
        for (int d = 0; d < hd; d++) {
            const float* vd = v + (size_t)d * N;
            float* od = out.d + ((size_t)h * hd + d) * N;
            for (int j = 0; j < N; j++) {
                const float* aj = attn + (size_t)j * N;
                float acc = 0.f;
                for (int i = 0; i < N; i++) acc += vd[i] * aj[i];
                od[j] = acc;
            }
        }
    }
    free(attn);

    // v 重排为 (C,H,W) 做 depthwise pe：v_dense[h*hd+d] = qkv[h*band+2kd+d]
    Tensor vden = tensor_new(C, H, W);
    for (int h = 0; h < heads; h++)
        memcpy(vden.d + (size_t)h * hd * N,
               qkv.d + ((size_t)h * band + 2 * kd) * N, (size_t)hd * N * 4);
    tensor_free(&qkv);
    snprintf(nm, sizeof nm, "%s.attn.pe", p);
    static DWConv* pe_cache[8]; static char pe_keys[8][176]; static int pnk = 0;
    DWConv* pe = NULL;
    for (int i = 0; i < pnk; i++) if (strcmp(pe_keys[i], nm) == 0) pe = pe_cache[i];
    if (!pe) { pe = get_dwconv_bn(nm, 0); strcpy(pe_keys[pnk], nm); pe_cache[pnk] = pe; pnk++; }
    Tensor peout = dwconv3_forward(pe, &vden);
    tensor_free(&vden);
    size_t n = (size_t)C * H * W;
    for (size_t i = 0; i < n; i++) out.d[i] += peout.d[i];
    tensor_free(&peout);
    snprintf(nm, sizeof nm, "%s.attn.proj", p);
    Tensor res = conv_forward(C_(nm, 1, 1, 0), &out);
    tensor_free(&out);
    return res;
}

// PSABlock: x = x + attn(x); x = x + ffn(x); ffn = 1x1(SiLU) + 1x1(无激活)
static Tensor psablock_f(const Tensor* x, const char* p) {
    char nm[176];
    Tensor a = attention_f(x, p);
    size_t n = (size_t)x->c * x->h * x->w;
    for (size_t i = 0; i < n; i++) a.d[i] += x->d[i];
    snprintf(nm, sizeof nm, "%s.ffn.0", p); Tensor f1 = conv_forward(C_(nm, 1, 1, 1), &a);
    snprintf(nm, sizeof nm, "%s.ffn.1", p); Tensor f2 = conv_forward(C_(nm, 1, 1, 0), &f1);
    tensor_free(&f1);
    for (size_t i = 0; i < n; i++) f2.d[i] += a.d[i];
    tensor_free(&a);
    return f2;
}

// C3k2: y=cv1(x) 切两半；ys=[a, b, m(b)]；cv2(cat)
//   层 2/4/6/8/13/16/19：m = C3k（实测）；层 22：m = Bottleneck + PSABlock。
static Tensor c3k2_f(const Tensor* x, int li, int with_attn) {
    char p[64], nm[176];
    snprintf(p, sizeof p, "model.%d", li);
    snprintf(nm, sizeof nm, "%s.cv1", p);
    Tensor y = conv_forward(C_(nm, 1, 1, 1), x);
    int c = y.c / 2, H = y.h, W = y.w;
    size_t half = (size_t)c * H * W;
    Tensor b; b.c = c; b.h = H; b.w = W; b.d = y.d + half;   // 视图，勿 free
    Tensor z;
    if (with_attn) {
        snprintf(nm, sizeof nm, "%s.m.0.0", p); Tensor t = bottleneck_f(&b, nm);
        snprintf(nm, sizeof nm, "%s.m.0.1", p); z = psablock_f(&t, nm); tensor_free(&t);
    } else {
        snprintf(nm, sizeof nm, "%s.m.0", p); z = c3k_f(&b, nm);
    }
    Tensor cat = tensor_new(3 * c, H, W);
    memcpy(cat.d, y.d, half * 4);
    memcpy(cat.d + half, y.d + half, half * 4);
    memcpy(cat.d + 2 * half, z.d, half * 4);
    tensor_free(&z);
    tensor_free(&y);
    snprintf(nm, sizeof nm, "%s.cv2", p);
    Tensor out = conv_forward(C_(nm, 1, 1, 1), &cat);
    tensor_free(&cat);
    return out;
}

// SPPF(512,512,k=5,n=3,shortcut=True)：cv1 无激活；3 次 maxpool；cv2(SiLU)；out += x
static Tensor sppf_f(const Tensor* x, int li) {
    char p[64], nm[176];
    snprintf(p, sizeof p, "model.%d", li);
    snprintf(nm, sizeof nm, "%s.cv1", p);
    Tensor y0 = conv_forward(C_(nm, 1, 1, 0), x);
    Tensor y1 = maxpool5_forward(&y0);
    Tensor y2 = maxpool5_forward(&y1);
    Tensor y3 = maxpool5_forward(&y2);
    Tensor cat = tensor_new(y0.c * 4, y0.h, y0.w);
    size_t n = (size_t)y0.c * y0.h * y0.w;
    memcpy(cat.d, y0.d, n * 4);
    memcpy(cat.d + n, y1.d, n * 4);
    memcpy(cat.d + 2 * n, y2.d, n * 4);
    memcpy(cat.d + 3 * n, y3.d, n * 4);
    tensor_free(&y0); tensor_free(&y1); tensor_free(&y2); tensor_free(&y3);
    snprintf(nm, sizeof nm, "%s.cv2", p);
    Tensor out = conv_forward(C_(nm, 1, 1, 1), &cat);
    tensor_free(&cat);
    size_t nx = (size_t)x->c * x->h * x->w;
    for (size_t i = 0; i < nx; i++) out.d[i] += x->d[i];
    return out;
}

// C2PSA(512,512,n=1,e=0.5)：cv1(SiLU) → split → b=PSABlock(b) → cv2(cat)
static Tensor c2psa_f(const Tensor* x, int li) {
    char p[64], nm[176];
    snprintf(p, sizeof p, "model.%d", li);
    snprintf(nm, sizeof nm, "%s.cv1", p);
    Tensor y = conv_forward(C_(nm, 1, 1, 1), x);
    int c = y.c / 2, H = y.h, W = y.w;
    size_t half = (size_t)c * H * W;
    Tensor b; b.c = c; b.h = H; b.w = W; b.d = y.d + half;
    snprintf(nm, sizeof nm, "%s.m.0", p);
    Tensor zb = psablock_f(&b, nm);
    Tensor cat = tensor_new(2 * c, H, W);
    memcpy(cat.d, y.d, half * 4);
    memcpy(cat.d + half, zb.d, half * 4);
    tensor_free(&zb); tensor_free(&y);
    snprintf(nm, sizeof nm, "%s.cv2", p);
    Tensor out = conv_forward(C_(nm, 1, 1, 1), &cat);
    tensor_free(&cat);
    return out;
}

// ============================================================================
// 五、Detect 头（one2one 分支，reg_max=1 无 DFL；对应 golden_np.py detect_head）
//   box: Conv3x3(SiLU) + Conv3x3(SiLU) + Conv2d 1x1(bias, 无BN无激活) → (4,H,W)
//   cls: DWConv3x3(SiLU) + Conv1x1(SiLU) ×2 组 + Conv2d 1x1(bias) → (80,H,W)
// ============================================================================
typedef struct {
    // 三尺度特征 (P3,P4,P5) 与检测输出
    Tensor p3, p4, p5;
    float* boxes;   // (4, 8400) l,t,r,b
    float* logits;  // (80, 8400)
} DetectOut;

static DetectOut g_det;

static void detect_head(const Tensor* f3, const Tensor* f4, const Tensor* f5) {
    const Tensor* feats[3] = { f3, f4, f5 };
    int sizes[3] = { f3->h * f3->w, f4->h * f4->w, f5->h * f5->w };
    int NA = sizes[0] + sizes[1] + sizes[2];   // 8400
    g_det.boxes = (float*)malloc((size_t)4 * NA * 4);
    g_det.logits = (float*)malloc((size_t)80 * NA * 4);
    int off = 0;
    for (int i = 0; i < 3; i++) {
        char bp[96], cp[96], nm[176];
        snprintf(bp, sizeof bp, "model.23.one2one_cv2.%d", i);
        snprintf(nm, sizeof nm, "%s.0", bp); Tensor y = conv_forward(C_(nm, 3, 1, 1), feats[i]);
        snprintf(nm, sizeof nm, "%s.1", bp); Tensor y2 = conv_forward(C_(nm, 3, 1, 1), &y);
        tensor_free(&y);
        snprintf(nm, sizeof nm, "%s.2", bp); Conv* bl = get_conv_plain(nm, 0);
        Tensor yb = conv_forward(bl, &y2);
        tensor_free(&y2);
        memcpy(g_det.boxes + (size_t)0 * NA + off, yb.d + (size_t)0 * sizes[i], (size_t)sizes[i] * 4);
        memcpy(g_det.boxes + (size_t)1 * NA + off, yb.d + (size_t)1 * sizes[i], (size_t)sizes[i] * 4);
        memcpy(g_det.boxes + (size_t)2 * NA + off, yb.d + (size_t)2 * sizes[i], (size_t)sizes[i] * 4);
        memcpy(g_det.boxes + (size_t)3 * NA + off, yb.d + (size_t)3 * sizes[i], (size_t)sizes[i] * 4);
        tensor_free(&yb);

        snprintf(cp, sizeof cp, "model.23.one2one_cv3.%d", i);
        snprintf(nm, sizeof nm, "%s.0.0", cp);
        static DWConv* dw1[3] = { 0 }, * dw2[3] = { 0 };
        if (!dw1[i]) dw1[i] = get_dwconv_bn(nm, 1);
        Tensor z = dwconv3_forward(dw1[i], feats[i]);
        snprintf(nm, sizeof nm, "%s.0.1", cp); Tensor z1 = conv_forward(C_(nm, 1, 1, 1), &z);
        tensor_free(&z);
        snprintf(nm, sizeof nm, "%s.1.0", cp);
        if (!dw2[i]) dw2[i] = get_dwconv_bn(nm, 1);
        Tensor z2 = dwconv3_forward(dw2[i], &z1);
        tensor_free(&z1);
        snprintf(nm, sizeof nm, "%s.1.1", cp); Tensor z3 = conv_forward(C_(nm, 1, 1, 1), &z2);
        tensor_free(&z2);
        snprintf(nm, sizeof nm, "%s.2", cp); Conv* cl = get_conv_plain(nm, 0);
        Tensor zc = conv_forward(cl, &z3);
        tensor_free(&z3);
        memcpy(g_det.logits + (size_t)80 * 0 + (size_t)0, zc.d, 0); // 占位无操作
        for (int cch = 0; cch < 80; cch++)
            memcpy(g_det.logits + (size_t)cch * NA + off, zc.d + (size_t)cch * sizes[i], (size_t)sizes[i] * 4);
        tensor_free(&zc);
        off += sizes[i];
    }
}

// anchor 生成（行优先，y 外 x 内，格心 +0.5；strides 8/16/32，同 golden_np make_anchors）
static void make_anchors(float* ax, float* ay, float* st) {
    int fs[3] = { 80, 40, 20 }; float sv[3] = { 8.f, 16.f, 32.f };
    int a = 0;
    for (int i = 0; i < 3; i++)
        for (int y = 0; y < fs[i]; y++)
            for (int x = 0; x < fs[i]; x++, a++) {
                ax[a] = x + 0.5f; ay[a] = y + 0.5f; st[a] = sv[i];
            }
}

// ============================================================================
// 六、解码 + sigmoid + 双重 top-k（对应 golden_np.py postprocess_topk）
//   1) 每个 anchor 取 80 类最大分 → 8400 取 top-300 anchor
//   2) 收集这些 anchor 的 80 类分 → flatten(300×80) 取 top-300
// ============================================================================
typedef struct { float s; int i; } ScoreIdx;
static int cmp_desc(const void* a, const void* b) {
    float d = ((const ScoreIdx*)b)->s - ((const ScoreIdx*)a)->s;
    return (d > 0) - (d < 0);
}

typedef struct { float x1, y1, x2, y2, score, cls; } Det;

// selftest 用：等分项稳定化排序（score 降序，cls/x1 升序兜底）
static int cmp_det(const void* a, const void* b) {
    const Det* x = (const Det*)a; const Det* y = (const Det*)b;
    if (x->score != y->score) return x->score < y->score ? 1 : -1;
    if (x->cls != y->cls) return x->cls < y->cls ? -1 : 1;
    if (x->x1 != y->x1) return x->x1 < y->x1 ? -1 : 1;
    return 0;
}

// dets640: 输出 300 个 [x1,y1,x2,y2,score,cls]（640 letterbox 坐标，按分降序）
static int postprocess_topk(const float* boxes, const float* logits, Det* dets, int max_det) {
    const int NA = 8400, NC = 80;
    // sigmoid 转置为 (8400,80)
    float* sT = (float*)malloc((size_t)NA * NC * 4);
    for (int a = 0; a < NA; a++)
        for (int c = 0; c < NC; c++) {
            float v = logits[(size_t)c * NA + a];
            if (v > 80.f) v = 80.f; else if (v < -80.f) v = -80.f;
            sT[(size_t)a * NC + c] = 1.0f / (1.0f + expf(-v));
        }
    // 每 anchor 最大类分
    ScoreIdx* am = (ScoreIdx*)malloc((size_t)NA * sizeof(ScoreIdx));
    for (int a = 0; a < NA; a++) {
        float mx = sT[(size_t)a * NC];
        for (int c = 1; c < NC; c++) {
            float v = sT[(size_t)a * NC + c];
            if (v > mx) mx = v;
        }
        am[a].s = mx; am[a].i = a;
    }
    qsort(am, NA, sizeof(ScoreIdx), cmp_desc);
    int k = max_det < NA ? max_det : NA;
    // flatten top-k anchor 的 80 类分
    ScoreIdx* fl = (ScoreIdx*)malloc((size_t)k * NC * sizeof(ScoreIdx));
    for (int j = 0; j < k; j++)
        for (int c = 0; c < NC; c++) {
            fl[(size_t)j * NC + c].s = sT[(size_t)am[j].i * NC + c];
            fl[(size_t)j * NC + c].i = j * NC + c;   // j: 在 am 中的位置
        }
    qsort(fl, (size_t)k * NC, sizeof(ScoreIdx), cmp_desc);
    // anchor/stride 表
    float* ax = (float*)malloc(NA * 4); float* ay = (float*)malloc(NA * 4); float* st = (float*)malloc(NA * 4);
    make_anchors(ax, ay, st);
    for (int j = 0; j < k; j++) {
        int aa = am[fl[j].i / NC].i;      // 原 anchor 下标
        int cc = fl[j].i % NC;
        float l = boxes[(size_t)0 * NA + aa], t = boxes[(size_t)1 * NA + aa];
        float r = boxes[(size_t)2 * NA + aa], b = boxes[(size_t)3 * NA + aa];
        dets[j].x1 = (ax[aa] - l) * st[aa];
        dets[j].y1 = (ay[aa] - t) * st[aa];
        dets[j].x2 = (ax[aa] + r) * st[aa];
        dets[j].y2 = (ay[aa] + b) * st[aa];
        dets[j].score = fl[j].s;
        dets[j].cls = (float)cc;
    }
    free(sT); free(am); free(fl); free(ax); free(ay); free(st);
    return k;
}

// ============================================================================
// 七、letterbox 预处理（与 golden_np.py / PIL BILINEAR 对齐）
//   PIL resize(BILINEAR) 为可分离三角核重采样，降采样时核宽按 1/scale 加宽
//   （抗锯齿）。两遍实现：先行后列，浮点累加，与 Pillow 定点实现差 ≤1 灰度级。
// ============================================================================
typedef struct { int w, h; unsigned char* px; } ImgU8;  // RGB 三通道 HWC

static float tri_filter(float x) {  // 三角核，support=1.0
    if (x < 0) x = -x;
    return x <= 1.0f ? 1.0f - x : 0.0f;
}

// 一维重采样：dir=0 水平（W 变），dir=1 垂直（H 变）。in/out 为 HWC float。
static void resample1d(const float* in, int iw, int ih, int ow, int oh,
                       float* out, int horizontal) {
    int inSize = horizontal ? iw : ih;
    int outSize = horizontal ? ow : oh;
    float scale = (float)inSize / (float)outSize;        // >1 为降采样
    float filterscale = scale > 1.0f ? scale : 1.0f;
    float support = 1.0f * filterscale;                  // 双线性基础 support=1
    float ss = 1.0f / filterscale;
    float* k = (float*)malloc((size_t)inSize * 4);
    for (int xo = 0; xo < outSize; xo++) {
        float center = (xo + 0.5f) * scale;
        int xmin = (int)(center - support + 0.5f); if (xmin < 0) xmin = 0;
        int xmax = (int)(center + support + 0.5f); if (xmax > inSize) xmax = inSize;
        float ww = 0.f;
        for (int x = xmin; x < xmax; x++) {
            float w = tri_filter((x - center + 0.5f) * ss);
            k[x - xmin] = w; ww += w;
        }
        if (ww != 0.f) for (int x = 0; x < xmax - xmin; x++) k[x] /= ww;
        if (horizontal) {
            for (int y = 0; y < ih; y++) {
                const float* row = in + (size_t)y * iw * 3;
                float* orow = out + (size_t)y * ow * 3;
                for (int ch = 0; ch < 3; ch++) {
                    float acc = 0.f;
                    for (int x = xmin; x < xmax; x++) acc += row[(size_t)x * 3 + ch] * k[x - xmin];
                    orow[(size_t)xo * 3 + ch] = acc;
                }
            }
        } else {
            for (int x = 0; x < iw; x++) {
                float* ocol = out + (size_t)xo * iw * 3 + (size_t)x * 3;
                for (int ch = 0; ch < 3; ch++) {
                    float acc = 0.f;
                    for (int y = xmin; y < xmax; y++)
                        acc += in[((size_t)y * iw + x) * 3 + ch] * k[y - xmin];
                    ocol[ch] = acc;
                }
            }
        }
    }
    free(k);
}

// letterbox：r=min(640/h,640/w)（允许放大）；round(dw∓0.1) 分两侧；填 114。
// 返回网络输入张量 (3,640,640) /255，并回填反映射所需 meta。
typedef struct { float r, left, top; int w0, h0; } LBMeta;

static Tensor letterbox(const ImgU8* img, int imgsz, LBMeta* meta) {
    int w0 = img->w, h0 = img->h;
    float r = (float)imgsz / h0 < (float)imgsz / w0 ? (float)imgsz / h0 : (float)imgsz / w0;
    int nw = (int)floorf(w0 * r + 0.5f), nh = (int)floorf(h0 * r + 0.5f);
    float dw = (imgsz - nw) / 2.0f, dh = (imgsz - nh) / 2.0f;
    int left = (int)floorf(dw - 0.1f + 0.5f), top = (int)floorf(dh - 0.1f + 0.5f);
    meta->r = r; meta->left = (float)left; meta->top = (float)top; meta->w0 = w0; meta->h0 = h0;

    float* fs = (float*)malloc((size_t)w0 * h0 * 3 * 4);
    for (int i = 0; i < w0 * h0 * 3; i++) fs[i] = (float)img->px[i];
    float* tmp = (float*)malloc((size_t)h0 * nw * 3 * 4);
    resample1d(fs, w0, h0, nw, h0, tmp, 1);              // 水平
    float* rsz = (float*)malloc((size_t)nw * nh * 3 * 4);
    resample1d(tmp, nw, h0, nw, nh, rsz, 0);             // 垂直
    free(fs); free(tmp);

    Tensor x = tensor_new(3, imgsz, imgsz);
    size_t HW = (size_t)imgsz * imgsz;
    for (size_t i = 0; i < 3 * HW; i++) x.d[i] = 114.0f / 255.0f;
    for (int y = 0; y < nh; y++)
        for (int xx = 0; xx < nw; xx++) {
            int dy = y + top, dx = xx + left;
            if (dy < 0 || dy >= imgsz || dx < 0 || dx >= imgsz) continue;
            for (int ch = 0; ch < 3; ch++) {
                float v = rsz[((size_t)y * nw + xx) * 3 + ch];
                if (v < 0) v = 0; if (v > 255) v = 255;
                x.d[(size_t)ch * HW + (size_t)dy * imgsz + dx] = v / 255.0f;
            }
        }
    free(rsz);
    return x;
}

// 坐标反映射：x_orig=(x-left)/r 并裁剪（对应 golden_np.py unmap_boxes）
static void unmap_dets(Det* dets, int n, const LBMeta* m) {
    for (int i = 0; i < n; i++) {
        dets[i].x1 = (dets[i].x1 - m->left) / m->r;
        dets[i].x2 = (dets[i].x2 - m->left) / m->r;
        dets[i].y1 = (dets[i].y1 - m->top) / m->r;
        dets[i].y2 = (dets[i].y2 - m->top) / m->r;
        if (dets[i].x1 < 0) dets[i].x1 = 0; if (dets[i].x1 > m->w0 - 1) dets[i].x1 = (float)(m->w0 - 1);
        if (dets[i].x2 < 0) dets[i].x2 = 0; if (dets[i].x2 > m->w0 - 1) dets[i].x2 = (float)(m->w0 - 1);
        if (dets[i].y1 < 0) dets[i].y1 = 0; if (dets[i].y1 > m->h0 - 1) dets[i].y1 = (float)(m->h0 - 1);
        if (dets[i].y2 < 0) dets[i].y2 = 0; if (dets[i].y2 > m->h0 - 1) dets[i].y2 = (float)(m->h0 - 1);
    }
}

// ============================================================================
// 八、npy v1.0 读取（自检用）：magic \x93NUMPY | ver | u16 hlen | dict | raw
// ============================================================================
typedef struct { int ndim; int dims[4]; size_t numel; float* data; } Npy;

static int npy_load(const char* path, Npy* t) {
    FILE* f = fopen(path, "rb");
    if (!f) return 0;
    unsigned char hdr[8];
    fread(hdr, 1, 8, f);
    if (hdr[0] != 0x93 || memcmp(hdr + 1, "NUMPY", 5) != 0) { fclose(f); return 0; }
    uint16_t hl; fread(&hl, 2, 1, f);
    char* dict = (char*)malloc(hl + 1); fread(dict, 1, hl, f); dict[hl] = 0;
    if (!strstr(dict, "'<f4'")) { fprintf(stderr, "%s: not <f4\n", path); fclose(f); return 0; }
    char* p = strchr(dict, '(');
    t->ndim = 0; t->numel = 1;
    while (p && *p && *p != ')') {
        if (*p >= '0' && *p <= '9') {
            t->dims[t->ndim++] = (int)strtol(p, &p, 10);
        } else p++;
    }
    for (int i = 0; i < t->ndim; i++) t->numel *= t->dims[i];
    t->data = (float*)malloc(t->numel * 4);
    fread(t->data, 4, t->numel, f);
    fclose(f); free(dict);
    return 1;
}

// ============================================================================
// 九、整网前向（taps 记录中间层供 selftest 对比，命名与 golden_np.py 一致）
// ============================================================================
typedef struct { char name[64]; Tensor t; } Tap;
static Tap g_taps[64];
static int g_ntaps = 0;
static int g_record = 0;

static void tap(const char* name, Tensor t) {
    if (!g_record) return;
    strcpy(g_taps[g_ntaps].name, name);
    g_taps[g_ntaps].t = t;
    g_ntaps++;
}


// 释放 selftest 期间 taps 占用的张量（按指针去重，L16/L23_in_0 等重复引用只释放一次。
// 注意：不能把已释放槽位置 NULL，否则后续重复指针找不到首次记录导致二次释放。）
static void free_all_taps(void) {
    for (int i = 0; i < g_ntaps; i++) {
        float* p = g_taps[i].t.d;
        if (!p) continue;
        int dup = 0;
        for (int j = 0; j < i; j++) if (g_taps[j].t.d == p) { dup = 1; break; }
        if (!dup) free(p);
    }
}

// 整网前向。g_record=1 时中间层由 free_all_taps() 统一释放；
// g_record=0 时随用随放，降低内存占用。
static void forward_all(const Tensor* input) {
    g_ntaps = 0;
    Tensor x = tensor_new(input->c, input->h, input->w);
    memcpy(x.d, input->d, (size_t)input->c * input->h * input->w * 4);
    tap("input", x);
    Tensor L0 = conv_forward(C_("model.0", 3, 2, 1), &x);   tap("L0_out", L0);
    Tensor L1 = conv_forward(C_("model.1", 3, 2, 1), &L0);  tap("L1_out", L1);
    Tensor L2 = c3k2_f(&L1, 2, 0);                          tap("L2_out", L2);
    Tensor L3 = conv_forward(C_("model.3", 3, 2, 1), &L2);  tap("L3_out", L3);
    Tensor L4 = c3k2_f(&L3, 4, 0);                          tap("L4_out", L4);
    Tensor L5 = conv_forward(C_("model.5", 3, 2, 1), &L4);  tap("L5_out", L5);
    Tensor L6 = c3k2_f(&L5, 6, 0);                          tap("L6_out", L6);
    Tensor L7 = conv_forward(C_("model.7", 3, 2, 1), &L6);  tap("L7_out", L7);
    Tensor L8 = c3k2_f(&L7, 8, 0);                          tap("L8_out", L8);
    Tensor L9 = sppf_f(&L8, 9);                             tap("L9_out", L9);
    Tensor L10 = c2psa_f(&L9, 10);                          tap("L10_out", L10);

    Tensor u = upsample2x_forward(&L10);
    Tensor c13 = concat2(&u, &L6); tensor_free(&u);
    Tensor L13 = c3k2_f(&c13, 13, 0); tap("L13_out", L13); tensor_free(&c13);

    u = upsample2x_forward(&L13);
    Tensor c16 = concat2(&u, &L4); tensor_free(&u);
    Tensor L16 = c3k2_f(&c16, 16, 0); tap("L16_out", L16); tensor_free(&c16);

    Tensor x17 = conv_forward(C_("model.17", 3, 2, 1), &L16);
    Tensor c19 = concat2(&x17, &L13); tensor_free(&x17);
    Tensor L19 = c3k2_f(&c19, 19, 0); tap("L19_out", L19); tensor_free(&c19);

    Tensor x20 = conv_forward(C_("model.20", 3, 2, 1), &L19);
    Tensor c22 = concat2(&x20, &L10); tensor_free(&x20);
    Tensor L22 = c3k2_f(&c22, 22, 1); tap("L22_out", L22); tensor_free(&c22);

    tap("L23_in_0", L16); tap("L23_in_1", L19); tap("L23_in_2", L22);
    detect_head(&L16, &L19, &L22);

    // 记录检测头各尺度输出（selftest 对比 L23_box_i / L23_cls_i 用）
    if (g_record) {
        int NA = 8400, off = 0;
        int szs[3] = { 6400, 1600, 400 };
        for (int i = 0; i < 3; i++) {
            Tensor tb; tb.c = 4; tb.h = 1; tb.w = szs[i];
            tb.d = (float*)malloc((size_t)4 * szs[i] * 4);
            for (int rr = 0; rr < 4; rr++)
                memcpy(tb.d + (size_t)rr * szs[i], g_det.boxes + (size_t)rr * NA + off, (size_t)szs[i] * 4);
            char nb[24]; snprintf(nb, 24, "L23_box_%d", i); tap(nb, tb);
            Tensor tc; tc.c = 80; tc.h = 1; tc.w = szs[i];
            tc.d = (float*)malloc((size_t)80 * szs[i] * 4);
            for (int rr = 0; rr < 80; rr++)
                memcpy(tc.d + (size_t)rr * szs[i], g_det.logits + (size_t)rr * NA + off, (size_t)szs[i] * 4);
            snprintf(nb, 24, "L23_cls_%d", i); tap(nb, tc);
            off += szs[i];
        }
        return;   // selftest 模式：中间层由 free_all_taps() 释放
    }
    // 正常模式：释放全部中间层
    tensor_free(&x);
    tensor_free(&L0); tensor_free(&L1); tensor_free(&L2); tensor_free(&L3);
    tensor_free(&L4); tensor_free(&L5); tensor_free(&L6); tensor_free(&L7);
    tensor_free(&L8); tensor_free(&L9); tensor_free(&L10);
    tensor_free(&L13); tensor_free(&L16); tensor_free(&L19); tensor_free(&L22);
}

// ============================================================================
// 十、selftest：读 intermediates/input.npy 前向，逐层与 npy 基准对比
// ============================================================================
static const Tensor* tap_find(const char* name) {
    for (int i = 0; i < g_ntaps; i++)
        if (strcmp(g_taps[i].name, name) == 0) return &g_taps[i].t;
    return NULL;
}

static int g_fail = 0;

// 对比 tap 张量与 npy：max/mean abs diff；tol<=0 只打印不判定
static void cmp_one(const char* name, const float* ref_unused, const float* got, size_t n,
                    const Npy* np, double tol) {
    (void)ref_unused;
    if (np->numel != n) {
        printf("  %-24s SIZE MISMATCH npy=%zu c=%zu\n", name, np->numel, n);
        g_fail = 1; (void)got; return;
    }
    double mad = 0, maxd = 0, maxrel = 0;
    size_t argmax = 0;
    for (size_t i = 0; i < n; i++) {
        double d = fabs((double)got[i] - (double)np->data[i]);
        mad += d;
        if (d > maxd) { maxd = d; argmax = i; }
        double den = fabs((double)np->data[i]) > 1.0 ? fabs((double)np->data[i]) : 1.0;
        if (d / den > maxrel) maxrel = d / den;
    }
    mad /= (double)n;
    const char* verdict = "";
    if (tol > 0) {
        int ok = maxd <= tol;
        verdict = ok ? " OK" : " **FAIL**";
        if (!ok) g_fail = 1;
    }
    printf("  %-24s max=%9.3e mean=%9.3e maxrel=%9.3e%s  [@%zu npy=%.6f c=%.6f]\n",
           name, maxd, mad, maxrel, verdict, argmax, np->data[argmax], got[argmax]);
}

static void cmp_tap(const char* name, double tol) {
    char path[256];
    snprintf(path, sizeof path, "intermediates/%s.npy", name);
    Npy np;
    if (!npy_load(path, &np)) { printf("  %-24s (npy missing, skip)\n", name); return; }
    const Tensor* t = tap_find(name);
    if (!t) { printf("  %-24s (tap missing, skip)\n", name); free(np.data); return; }
    size_t n = (size_t)t->c * t->h * t->w;
    cmp_one(name, NULL, t->d, n, &np, tol);
    free(np.data);
}

static void cmp_buf(const char* name, const float* buf, size_t n, double tol) {
    char path[256];
    snprintf(path, sizeof path, "intermediates/%s.npy", name);
    Npy np;
    if (!npy_load(path, &np)) { printf("  %-24s (npy missing, skip)\n", name); return; }
    cmp_one(name, NULL, buf, n, &np, tol);
    free(np.data);
}

// 由 boxes/logits 生成解码产物（供 selftest 与推理共用）：
//   boxes_xyxy (8400*4, 640 空间)，scoresT (8400*80, sigmoid 后)
static void decode_all(const float* boxes, const float* logits,
                       float* boxes_xyxy, float* scoresT) {
    const int NA = 8400, NC = 80;
    float* ax = (float*)malloc(NA * 4); float* ay = (float*)malloc(NA * 4); float* st = (float*)malloc(NA * 4);
    make_anchors(ax, ay, st);
    for (int a = 0; a < NA; a++) {
        float l = boxes[(size_t)0 * NA + a], t = boxes[(size_t)1 * NA + a];
        float r = boxes[(size_t)2 * NA + a], b = boxes[(size_t)3 * NA + a];
        boxes_xyxy[(size_t)a * 4 + 0] = (ax[a] - l) * st[a];
        boxes_xyxy[(size_t)a * 4 + 1] = (ay[a] - t) * st[a];
        boxes_xyxy[(size_t)a * 4 + 2] = (ax[a] + r) * st[a];
        boxes_xyxy[(size_t)a * 4 + 3] = (ay[a] + b) * st[a];
        for (int c = 0; c < NC; c++) {
            float v = logits[(size_t)c * NA + a];
            if (v > 80.f) v = 80.f; else if (v < -80.f) v = -80.f;
            scoresT[(size_t)a * NC + c] = 1.0f / (1.0f + expf(-v));
        }
    }
    free(ax); free(ay); free(st);
}

static int selftest(void) {
    printf("== selftest: load intermediates/input.npy ==\n");
    Npy inp;
    if (!npy_load("intermediates/input.npy", &inp) || inp.ndim != 3) {
        fprintf(stderr, "cannot load intermediates/input.npy\n");
        return 1;
    }
    Tensor x; x.c = inp.dims[0]; x.h = inp.dims[1]; x.w = inp.dims[2]; x.d = inp.data;
    g_record = 1;
    double t0 = now_sec();
    forward_all(&x);
    printf("forward: %.2f s\n\n", now_sec() - t0);

    printf("feature maps (tol max abs 2e-3):\n");
    cmp_tap("input", 0);
    const char* layers[] = { "L0_out","L1_out","L2_out","L3_out","L4_out","L5_out",
        "L6_out","L7_out","L8_out","L9_out","L10_out","L13_out","L16_out","L19_out","L22_out",
        "L23_in_0","L23_in_1","L23_in_2" };
    for (int i = 0; i < (int)(sizeof(layers) / sizeof(char*)); i++) cmp_tap(layers[i], 2e-3);
    printf("\ndetect head raw outputs (logits 容忍 5e-3，深层漂移正常):\n");
    cmp_tap("L23_box_0", 5e-3); cmp_tap("L23_box_1", 5e-3); cmp_tap("L23_box_2", 5e-3);
    cmp_tap("L23_cls_0", 5e-3); cmp_tap("L23_cls_1", 5e-3); cmp_tap("L23_cls_2", 5e-3);

    const int NA = 8400;
    float* bxy = (float*)malloc((size_t)NA * 4 * 4);
    float* sT = (float*)malloc((size_t)NA * 80 * 4);
    decode_all(g_det.boxes, g_det.logits, bxy, sT);
    printf("\ndecoded tensors (scores tol 1e-3, boxes tol 5e-2 px):\n");
    cmp_buf("decode_boxes_xyxy_640", bxy, (size_t)NA * 4, 5e-2);
    cmp_buf("decode_scores_640", sT, (size_t)NA * 80, 1e-3);

    Det* dets = (Det*)malloc(300 * sizeof(Det));
    int ndet = postprocess_topk(g_det.boxes, g_det.logits, dets, 300);
    printf("\ntop-300 detections (640 space, score tol 1e-3, box tol 0.5 px):\n");
    {
        // 等分项排序顺序可能与 numpy argpartition 不同 → 两侧按 (score,cls,x1) 重排后逐行比
        Npy np;
        if (npy_load("intermediates/dets640_top300.npy", &np)) {
            int n = ndet < (int)(np.numel / 6) ? ndet : (int)(np.numel / 6);
            Det* ref = (Det*)malloc((size_t)n * sizeof(Det));
            Det* got = (Det*)malloc((size_t)n * sizeof(Det));
            for (int i = 0; i < n; i++) {
                const float* r = np.data + (size_t)i * 6;
                ref[i].x1 = r[0]; ref[i].y1 = r[1]; ref[i].x2 = r[2]; ref[i].y2 = r[3];
                ref[i].score = r[4]; ref[i].cls = r[5];
                got[i] = dets[i];
            }
            qsort(ref, n, sizeof(Det), cmp_det);
            qsort(got, n, sizeof(Det), cmp_det);
            double maxs = 0, maxb = 0;
            for (int i = 0; i < n; i++) {
                double ds = fabs(got[i].score - ref[i].score);
                double dc = fabs(got[i].cls - ref[i].cls);
                double db = 0, d1;
                d1 = fabs(got[i].x1 - ref[i].x1); if (d1 > db) db = d1;
                d1 = fabs(got[i].y1 - ref[i].y1); if (d1 > db) db = d1;
                d1 = fabs(got[i].x2 - ref[i].x2); if (d1 > db) db = d1;
                d1 = fabs(got[i].y2 - ref[i].y2); if (d1 > db) db = d1;
                if (ds > maxs) maxs = ds;
                if (db > maxb) maxb = db;
                if (dc > 0.5) { printf("  row %d CLASS mismatch c=%g npy=%g (s=%.4g/%.4g)\n",
                                       i, got[i].cls, ref[i].cls, got[i].score, ref[i].score); g_fail = 1; }
            }
            printf("  %-24s score_max=%.3e box_max=%.3e (n=%d)%s\n",
                   "dets640_top300", maxs, maxb, n,
                   (maxs <= 1e-3 && maxb <= 0.5) ? " OK" : " **FAIL**");
            if (!(maxs <= 1e-3 && maxb <= 0.5)) g_fail = 1;
            free(np.data); free(ref); free(got);
        }
    }
    // 原图坐标（bus.jpg letterbox 参数：r=640/1080, left=80, top=0，见 meta.json）
    {
        LBMeta m = { 640.0f / 1080.0f, 80.0f, 0.0f, 810, 1080 };
        Det* d2 = (Det*)malloc(300 * sizeof(Det));
        memcpy(d2, dets, 300 * sizeof(Det));
        unmap_dets(d2, ndet, &m);
        Npy np;
        if (npy_load("intermediates/dets_orig_coords.npy", &np)) {
            int n = ndet < (int)(np.numel / 6) ? ndet : (int)(np.numel / 6);
            Det* ref = (Det*)malloc((size_t)n * sizeof(Det));
            Det* got = (Det*)malloc((size_t)n * sizeof(Det));
            for (int i = 0; i < n; i++) {
                const float* r = np.data + (size_t)i * 6;
                ref[i].x1 = r[0]; ref[i].y1 = r[1]; ref[i].x2 = r[2]; ref[i].y2 = r[3];
                ref[i].score = r[4]; ref[i].cls = r[5];
                got[i] = d2[i];
            }
            qsort(ref, n, sizeof(Det), cmp_det);
            qsort(got, n, sizeof(Det), cmp_det);
            double maxb = 0, maxs = 0;
            for (int i = 0; i < n; i++) {
                double db = 0, d1;
                d1 = fabs(got[i].x1 - ref[i].x1); if (d1 > db) db = d1;
                d1 = fabs(got[i].y1 - ref[i].y1); if (d1 > db) db = d1;
                d1 = fabs(got[i].x2 - ref[i].x2); if (d1 > db) db = d1;
                d1 = fabs(got[i].y2 - ref[i].y2); if (d1 > db) db = d1;
                double ds = fabs(got[i].score - ref[i].score);
                if (db > maxb) maxb = db;
                if (ds > maxs) maxs = ds;
            }
            printf("  %-24s score_max=%.3e box_max=%.3e (n=%d)%s\n",
                   "dets_orig_coords", maxs, maxb, n,
                   (maxs <= 1e-3 && maxb <= 1.0) ? " OK" : " **FAIL**");
            if (!(maxs <= 1e-3 && maxb <= 1.0)) g_fail = 1;
            free(np.data); free(ref); free(got);
        }
        free(d2);
    }
    printf("\nselftest %s\n", g_fail ? "FAILED" : "PASSED");
#ifdef SKIP_FREE
    printf("(SKIP_FREE: 跳过清理)\n");
    (void)dets; (void)bxy; (void)sT; (void)inp;
#else
    free(dets); free(bxy); free(sT);
    free_all_taps();
    free(inp.data);
    free(g_det.boxes); free(g_det.logits);
#endif
    return g_fail;
}

// ============================================================================
// 十一、端到端：jpg → letterbox → 前向 → top-300 → 原图坐标 → 画框输出
// ============================================================================
static const char* COCO80[80] = {
 "person","bicycle","car","motorcycle","airplane","bus","train","truck","boat",
 "traffic light","fire hydrant","stop sign","parking meter","bench","bird","cat","dog","horse",
 "sheep","cow","elephant","bear","zebra","giraffe","backpack","umbrella","handbag","tie",
 "suitcase","frisbee","skis","snowboard","sports ball","kite","baseball bat","baseball glove",
 "skateboard","surfboard","tennis racket","bottle","wine glass","cup","fork","knife","spoon",
 "bowl","banana","apple","sandwich","orange","broccoli","carrot","hot dog","pizza","donut",
 "cake","chair","couch","potted plant","bed","dining table","toilet","tv","laptop","mouse",
 "remote","keyboard","cell phone","microwave","oven","toaster","sink","refrigerator","book",
 "clock","vase","scissors","teddy bear","hair drier","toothbrush"};

static void draw_rect(ImgU8* im, int x1, int y1, int x2, int y2,
                      unsigned char R, unsigned char G, unsigned char B, int th) {
    if (x1 < 0) x1 = 0; if (y1 < 0) y1 = 0;
    if (x2 > im->w - 1) x2 = im->w - 1; if (y2 > im->h - 1) y2 = im->h - 1;
    for (int t = 0; t < th; t++) {
        for (int x = x1; x <= x2; x++) {
            if (y1 + t <= im->h - 1) { unsigned char* p = im->px + ((size_t)(y1 + t) * im->w + x) * 3; p[0] = R; p[1] = G; p[2] = B; }
            if (y2 - t >= 0)        { unsigned char* p = im->px + ((size_t)(y2 - t) * im->w + x) * 3; p[0] = R; p[1] = G; p[2] = B; }
        }
        for (int y = y1; y <= y2; y++) {
            if (x1 + t <= im->w - 1) { unsigned char* p = im->px + ((size_t)y * im->w + x1 + t) * 3; p[0] = R; p[1] = G; p[2] = B; }
            if (x2 - t >= 0)        { unsigned char* p = im->px + ((size_t)y * im->w + x2 - t) * 3; p[0] = R; p[1] = G; p[2] = B; }
        }
    }
}

static int run_image(const char* path, const char* out_path) {
    int w, h, ch;
    unsigned char* px = stbi_load(path, &w, &h, &ch, 3);
    if (!px) { fprintf(stderr, "stbi_load failed: %s (%s)\n", path, stbi_failure_reason()); return 1; }
    ImgU8 im = { w, h, px };
    LBMeta meta;
    Tensor x = letterbox(&im, 640, &meta);

    g_record = 0;
    double t0 = now_sec();
    forward_all(&x);
    double t1 = now_sec();
    Det* dets = (Det*)malloc(300 * sizeof(Det));
    int ndet = postprocess_topk(g_det.boxes, g_det.logits, dets, 300);
    double t2 = now_sec();
    unmap_dets(dets, ndet, &meta);

    printf("\n=== %s (%dx%d) forward %.2f s + post %.2f s ===\n", path, w, h, t1 - t0, t2 - t1);
    printf("%4s %-14s %6s  x1     y1     x2     y2\n", "cls", "name", "conf");
    int shown = 0;
    for (int i = 0; i < ndet; i++) {
        if (dets[i].score < 0.25f) break;   // 已按分降序
        int ci = (int)dets[i].cls;
        printf("%4d %-14s %6.3f  %6.1f %6.1f %6.1f %6.1f\n",
               ci, COCO80[ci], dets[i].score, dets[i].x1, dets[i].y1, dets[i].x2, dets[i].y2);
        unsigned char R = 255, G = 200, B = 40;
        if (ci == 5) { R = 255; G = 56; B = 56; }          // bus 红
        else if (ci == 0) { R = 56; G = 168; B = 255; }    // person 蓝
        draw_rect(&im, (int)dets[i].x1, (int)dets[i].y1, (int)dets[i].x2, (int)dets[i].y2, R, G, B, 3);
        shown++;
    }
    printf("%d dets conf>=0.25\n", shown);
    if (out_path) {
        stbi_write_jpg(out_path, w, h, 3, px, 90);
        printf("annotated: %s\n", out_path);
    }
    free(dets); free(x.d);
    free(g_det.boxes); free(g_det.logits);
    stbi_image_free(px);
    return 0;
}

int main(int argc, char** argv) {
    setvbuf(stdout, NULL, _IONBF, 0);   // 无缓冲，便于崩溃定位
    const char* bin = "yolo26m.bin";
    double t0 = now_sec();
    load_bin(bin);
    printf("load: %.2f s\n", now_sec() - t0);

    if (argc > 1 && strcmp(argv[1], "--selftest") == 0)
        return selftest();
    if (argc > 1) {
        // 输出文件名取输入的 basename，落在当前工作目录
        const char* base = argv[1];
        for (const char* p = argv[1]; *p; p++)
            if (*p == '/' || *p == '\\') base = p + 1;
        char out[512];
        snprintf(out, sizeof out, "%s", base);
        char* dot = strrchr(out, '.');
        if (dot) *dot = 0;
        strncat(out, "_pred_c.jpg", sizeof(out) - strlen(out) - 1);
        return run_image(argv[1], out);
    }
    int rc = selftest();
    run_image("../yolov26/ultralytics-main/ultralytics/assets/bus.jpg", "bus_pred_c.jpg");
    run_image("../yolov26/ultralytics-main/ultralytics/assets/zidane.jpg", "zidane_pred_c.jpg");
    return rc;
}
