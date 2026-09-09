# gen_real_inject.py — 真实帧注入增强（v2.2）
# 3 帧实拍 → 每帧 130 个增强样本（仿射+光度+眩光）+ 90 张木纹硬负样本
# 输出并入 datasets/colorblocks2/train2017（json 先备份）
import json, random, shutil
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

PROJ = Path(__file__).resolve().parent.parent
BANK_DIR = PROJ.parent / "TridentVision_ResNET18" / "vivado_project" / "stage3_hdmi"
DS = PROJ / "datasets" / "colorblocks2"
IMG_DIR = DS / "train2017"
ANN = DS / "annotations" / "instances_train2017.json"

random.seed(20260808)
np.random.seed(20260808)

# cat: 1 red / 2 orange / 3 yellow / 4 green / 5 cyan / 6 blue / 7 pink
BASE_LABELS = [  # (cat, x1, y1, x2, y2)  640×480
    (7, 250, 77, 295, 145),   # pink
    (2, 297, 78, 337, 145),   # orange
    (3, 252, 117, 335, 202),  # yellow
    (1, 202, 195, 287, 347),  # red
    (5, 287, 195, 378, 362),  # cyan
    (6, 345, 297, 380, 365),  # blue
    (4, 373, 294, 508, 352),  # green
]
W, H = 640, 480
AUG_PER_FRAME = 130
N_WOOD_NEG = 90

# 木纹取样区（严格避色块：色块并集 x202-508/y77-365；避右下角手指 x>505,y>385）
WOOD_RECTS = [(130, 100, 195, 425),   # 左木带（red 左顶点 202，留 7px 边距）
              (285, 45, 425, 72),     # 图标条（负样本：白图标）
              (350, 82, 530, 180),    # 右上眩光木区
              (245, 375, 500, 425)]   # 底部木带（blue 底 365，留 10px）


def affine_img_labels(im, labels):
    s = random.uniform(0.90, 1.10)
    dx = random.uniform(-18, 18)
    dy = random.uniform(-14, 14)
    cx, cy = W / 2, H / 2
    # PIL 逆向仿射：out(x,y)=in(a x + b y + c, d x + e y + f)
    a = 1 / s
    b_ = 0.0
    c = cx - (cx + dx) / s
    d = 0.0
    e = 1 / s
    f = cy - (cy + dy) / s
    out = im.transform((W, H), Image.AFFINE, (a, b_, c, d, e, f),
                       resample=Image.BILINEAR)
    nl = []
    for cat, x1, y1, x2, y2 in labels:
        nx1 = (x1 - cx) * s + cx + dx
        ny1 = (y1 - cy) * s + cy + dy
        nx2 = (x2 - cx) * s + cx + dx
        ny2 = (y2 - cy) * s + cy + dy
        nx1, ny1 = max(0, nx1), max(0, ny1)
        nx2, ny2 = min(W - 1, nx2), min(H - 1, ny2)
        if nx2 - nx1 >= 6 and ny2 - ny1 >= 6:
            nl.append((cat, nx1, ny1, nx2, ny2))
    return out, nl


def photometric(im):
    im = ImageEnhance.Brightness(im).enhance(random.uniform(0.65, 1.35))
    im = ImageEnhance.Contrast(im).enhance(random.uniform(0.85, 1.20))
    sig = random.uniform(0, 6)
    if sig > 0.5:
        a = np.asarray(im).astype(np.float32)
        a += np.random.normal(0, sig, a.shape)
        im = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))
    return im


def add_glare(im):
    if random.random() > 0.35:
        return im
    ov = Image.new("RGBA", im.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    gx = random.randint(150, 550)
    gy = random.randint(30, 200)
    rx = random.randint(40, 160)
    ry = random.randint(15, 60)
    alpha = int(255 * random.uniform(0.10, 0.30))
    d.ellipse([gx - rx, gy - ry, gx + rx, gy + ry], fill=(255, 255, 255, alpha))
    ov = ov.filter(ImageFilter.GaussianBlur(radius=random.randint(6, 20)))
    base = im.convert("RGBA")
    base.alpha_composite(ov)
    return base.convert("RGB")


def gen_wood_neg(banks):
    # 拼木纹块成整帧负样本
    canvas = Image.new("RGB", (W, H))
    for ty in range(0, H, 80):
        for tx in range(0, W, 80):
            im = random.choice(banks)
            r = random.choice(WOOD_RECTS)
            pw = random.randint(20, min(200, r[2] - r[0], r[3] - r[1]))
            px = random.randint(r[0], r[2] - pw)
            py = random.randint(r[1], r[3] - pw)
            patch = im.crop((px, py, px + pw, py + pw)).resize((80, 80))
            if random.random() < 0.5:
                patch = patch.transpose(Image.FLIP_LEFT_RIGHT)
            canvas.paste(patch, (tx, ty))
    canvas = photometric(canvas)
    canvas = add_glare(canvas)
    return canvas, []


def main():
    banks = [Image.open(BANK_DIR / f"bank{i}.png").convert("RGB") for i in range(3)]
    shutil.copy(ANN, ANN.with_suffix(".json.bak_v21"))
    j = json.load(open(ANN))
    img_id = max(i["id"] for i in j["images"])
    ann_id = max(a["id"] for a in j["annotations"])
    n_pos, n_neg = 0, 0

    for fidx, im0 in enumerate(banks):
        for k in range(AUG_PER_FRAME):
            im, labels = affine_img_labels(im0, BASE_LABELS)
            im = photometric(im)
            im = add_glare(im)
            if not labels:
                continue
            img_id += 1
            fn = f"real_{fidx}_{k:04d}.png"
            im.save(IMG_DIR / fn)
            j["images"].append({"id": img_id, "file_name": fn, "width": W, "height": H})
            for cat, x1, y1, x2, y2 in labels:
                ann_id += 1
                w_, h_ = x2 - x1, y2 - y1
                j["annotations"].append({
                    "id": ann_id, "image_id": img_id, "category_id": cat,
                    "bbox": [round(x1, 1), round(y1, 1), round(w_, 1), round(h_, 1)],
                    "area": round(w_ * h_, 1), "iscrowd": 0})
            n_pos += 1

    for k in range(N_WOOD_NEG):
        im, _ = gen_wood_neg(banks)
        img_id += 1
        fn = f"realneg_{k:04d}.png"
        im.save(IMG_DIR / fn)
        j["images"].append({"id": img_id, "file_name": fn, "width": W, "height": H})
        n_neg += 1

    json.dump(j, open(ANN, "w"))
    print(f"[inject] 正样本 {n_pos}（{n_pos*7} 框上限） 负样本 {n_neg} → {ANN}")
    print(f"[inject] 总图 {len(j['images'])} 总框 {len(j['annotations'])}")


if __name__ == "__main__":
    main()
