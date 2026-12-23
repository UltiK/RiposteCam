"""Entraîne le réseau du mode photo sur les vues de synthèse et l'exporte en ONNX.

Usage : python tools/photo_mode/train.py data/rendus --minutes 30
"""
import argparse
import json
import time
from pathlib import Path

import cv2
import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

cv2.setNumThreads(0)  # sinon les processus de chargement, créés par fork, se bloquent

SIZE, HM, NKP = 192, 48, 10


def block(i, o, stride=1):
    return nn.Sequential(nn.Conv2d(i, o, 3, stride, 1, bias=False), nn.BatchNorm2d(o), nn.ReLU(inplace=True))


class Net(nn.Module):
    """U-Net compact : positions par barycentre de carte de chaleur, incertitude par point, présence de l'arme."""

    def __init__(self):
        super().__init__()
        self.s1 = nn.Sequential(block(3, 16, 2), block(16, 24))
        self.s2 = nn.Sequential(block(24, 40, 2), block(40, 40))
        self.s3 = nn.Sequential(block(40, 72, 2), block(72, 72))
        self.s4 = nn.Sequential(block(72, 112, 2), block(112, 112), block(112, 112))
        self.u3, self.u2 = block(112 + 72, 72), block(72 + 40, 56)
        self.hm = nn.Conv2d(56, NKP, 1)
        self.head = nn.Sequential(nn.Linear(112 * 9, 96), nn.ReLU(), nn.Linear(96, NKP + 1))
        g = (torch.arange(HM) + 0.5) * SIZE / HM - 0.5
        self.register_buffer("gx", g.repeat(HM))
        self.register_buffer("gy", g.repeat_interleave(HM))

    def forward(self, x):
        a = self.s2(self.s1(x * 2 - 1))
        b = self.s3(a)
        c = self.s4(b)
        u = self.u3(torch.cat([F.interpolate(c, scale_factor=2.0, mode="nearest"), b], 1))
        u = self.u2(torch.cat([F.interpolate(u, scale_factor=2.0, mode="nearest"), a], 1))
        logits = self.hm(u).flatten(2)
        p = logits.softmax(-1)
        xy = torch.stack([(p * self.gx).sum(-1), (p * self.gy).sum(-1)], -1)
        h = self.head(F.avg_pool2d(c, 4).flatten(1))
        return xy, h[:, :NKP], h[:, NKP], logits


class Views(torch.utils.data.Dataset):
    def __init__(self, folder, ids, train):
        self.train, imgs, meta = train, [], []
        for i in ids:
            sheet = cv2.imread(f"{folder}/{i}.jpg")
            for k, m in enumerate(json.load(open(f"{folder}/{i}.json"))):
                y, x = k // 8 * SIZE, k % 8 * SIZE
                imgs.append(sheet[y:y + SIZE, x:x + SIZE].copy())
                meta.append(m)
        self.imgs, self.meta = np.stack(imgs), meta
        # Vraies photos sans arme. Les numéros >= 1350 sont réservés à la mesure des fausses détections.
        self.decors = [cv2.imread(str(p)) for p in sorted(Path(folder).parent.glob("decors/*.jpg")) if int(p.stem) < 1350]

        # Vraies photos de pistolets : présence seulement, sans points clés. Les 80 dernières servent au test.
        box = Path(folder).parent / "pistolets" / "boites.json"
        guns = sorted(json.loads(box.read_text()).items())[:-80] if box.exists() else []
        self.guns = []
        for name, boxes in guns:
            im = cv2.imread(str(box.parent / f"{name}.jpg"))
            for b in boxes:
                c, h = ((b[0] + b[2]) / 2, (b[1] + b[3]) / 2), 1.6 * max(b[2] - b[0], b[3] - b[1])
                x0, y0 = int(max(0, c[0] - h)), int(max(0, c[1] - h))
                part = im[y0:int(c[1] + h), x0:int(c[0] + h)]
                k = min(1.0, 480 / max(part.shape[:2]))
                self.guns.append((cv2.resize(part, None, fx=k, fy=k, interpolation=cv2.INTER_AREA),
                                  ((c[0] - x0) * k, (c[1] - y0) * k), h / 1.6 * k))

    def positive(self, r):
        im, c, size = self.guns[r.integers(len(self.guns))]
        s = size * r.uniform(0.9, 2.2)
        k = SIZE / s * np.float32([-1 if r.random() < 0.5 else 1, 1])
        x, y = c[0] + r.uniform(-.15, .15) * size, c[1] + r.uniform(-.15, .15) * size
        M = np.float32([[k[0], 0, SIZE / 2 - k[0] * x], [0, k[1], SIZE / 2 - k[1] * y]])
        return cv2.warpAffine(im, M, (SIZE, SIZE), flags=cv2.INTER_AREA, borderMode=cv2.BORDER_REPLICATE)

    def negative(self, r):
        im = self.decors[r.integers(len(self.decors))]
        s = int(r.uniform(48, min(im.shape[:2])))
        y, x = r.integers(0, im.shape[0] - s + 1), r.integers(0, im.shape[1] - s + 1)
        return cv2.resize(im[y:y + s, x:x + s], (SIZE, SIZE), interpolation=cv2.INTER_AREA if s > SIZE else cv2.INTER_LINEAR)

    def __len__(self):
        return len(self.meta)

    def __getitem__(self, i):
        m, im = self.meta[i], self.imgs[i]
        r = np.random.default_rng(None if self.train else i)
        u = r.random()
        if self.guns and u < 0.18:
            m, im = {"neg": False, "d": 0.7, "side": 0.32, "pts": [[-9, -9]] * NKP}, self.positive(r)
        elif self.decors and u < 0.36:
            m, im = {"neg": True, "d": r.uniform(0.7, 3), "side": 0.32, "pts": [[0, 0]] * NKP}, self.negative(r)
        # Résolution réelle d'une webcam 1080p à cette distance, puis défauts d'image.
        native = int(np.clip(1371 / m["d"] * m["side"] * r.uniform(0.8, 1.6), 48, SIZE))
        im = cv2.resize(cv2.resize(im, (native, native), interpolation=cv2.INTER_AREA), (SIZE, SIZE), interpolation=cv2.INTER_LINEAR)
        if r.random() < 0.35:
            n = int(r.integers(3, 10))
            k = np.zeros((n, n), np.float32)
            a = r.uniform(0, np.pi)
            cv2.line(k, (int(n / 2 - n / 2 * np.cos(a)), int(n / 2 - n / 2 * np.sin(a))),
                     (int(n / 2 + n / 2 * np.cos(a)), int(n / 2 + n / 2 * np.sin(a))), 1)
            im = cv2.filter2D(im, -1, k / max(k.sum(), 1))
        f = im.astype(np.float32) / 255
        f = np.clip(f, 0, 1) ** r.uniform(0.6, 1.7) * r.uniform(0.7, 1.25, 3).astype(np.float32) + r.uniform(-0.08, 0.08)
        f += cv2.resize(r.normal(0, r.uniform(0, 0.05), (SIZE // 2, SIZE // 2, 3)).astype(np.float32), (SIZE, SIZE))
        if r.random() < 0.3:  # occultation partielle
            x, y, w, h = r.integers(0, SIZE - 30), r.integers(0, SIZE - 30), r.integers(8, 40), r.integers(8, 40)
            f[y:y + h, x:x + w] = r.uniform(0, 1, 3)
        f = np.clip(f, 0, 1)
        if r.random() < 0.5:
            f = cv2.imdecode(cv2.imencode(".jpg", (f * 255).astype(np.uint8), [1, int(r.integers(35, 95))])[1], 1).astype(np.float32) / 255
        pts = np.array(m["pts"], np.float32)
        if self.train and pts.min() > -9 and r.random() < 0.6:  # rotation et échelle supplémentaires
            M = cv2.getRotationMatrix2D((96, 96), r.uniform(-12, 12), r.uniform(0.85, 1.15)).astype(np.float32)
            f = cv2.warpAffine(f, M, (SIZE, SIZE), borderMode=cv2.BORDER_REFLECT)
            pts = pts @ M[:, :2].T + M[:, 2]
        return (torch.from_numpy(f[:, :, ::-1].copy().transpose(2, 0, 1).astype(np.float32)), torch.from_numpy(pts),
                torch.tensor(0.0 if m["neg"] else 1.0))


def loss_fn(out, pts, present):
    xy, logs, pres, logits = out
    ok = ((pts > 2) & (pts < SIZE - 3)).all(-1).float() * present[:, None]
    n = ok.sum().clamp(min=1)
    g = (torch.arange(HM) + 0.5) * SIZE / HM - 0.5
    d2 = (pts[..., 0, None] - g) ** 2, (pts[..., 1, None] - g) ** 2
    t = (d2[1][..., :, None] + d2[0][..., None, :]).flatten(2)
    t = (-t / (2 * 3.5 ** 2)).softmax(-1)
    ce = -(t * logits.log_softmax(-1)).sum(-1)
    e = (xy - pts).abs().sum(-1)
    nll = e / torch.exp(logs.clamp(-3, 5)) + logs.clamp(-3, 5) * 2
    return ((ce + 0.15 * e + 0.3 * nll) * ok).sum() / n + F.binary_cross_entropy_with_logits(pres, present)


def evaluate(net, dl):
    net.eval()
    errs, good = [], []
    with torch.no_grad():
        for x, p, y in dl:
            xy, _, pr, _ = net(x)
            ok = ((p > 2) & (p < SIZE - 3)).all(-1) & (y[:, None] > 0)
            errs.append((xy - p).norm(dim=-1)[ok])
            good.append(((pr > 0) == (y > 0)).float())
    e = torch.cat(errs)
    return e.median().item(), e.quantile(0.95).item(), torch.cat(good).mean().item()


def main():
    a = argparse.ArgumentParser()
    a.add_argument("folder")
    a.add_argument("--minutes", type=float, default=30)
    a.add_argument("--out", default="src/ripostecam/models/m9.onnx")
    a.add_argument("--resume")
    a = a.parse_args()
    ids = sorted(int(p.stem) for p in Path(a.folder).glob("*.json"))
    val, tr = ids[:12], ids[12:]
    torch.set_num_threads(3)
    dl = torch.utils.data.DataLoader(Views(a.folder, tr, True), 48, shuffle=True, num_workers=2, drop_last=True,
                                     persistent_workers=True, worker_init_fn=lambda _: cv2.setNumThreads(1))
    dv = torch.utils.data.DataLoader(Views(a.folder, val, False), 64)
    net = Net()
    print(f"{len(dl.dataset)} vues, {sum(p.numel() for p in net.parameters()) / 1e6:.2f} M paramètres", flush=True)
    if a.resume:
        net.load_state_dict(torch.load(a.resume))
    opt = torch.optim.AdamW(net.parameters(), 2e-3, weight_decay=1e-4)
    t0, step, budget = time.time(), 0, a.minutes * 60
    while time.time() - t0 < budget:
        net.train()
        for x, p, y in dl:
            frac = min(1.0, (time.time() - t0) / budget)
            for g in opt.param_groups:
                g["lr"] = 2e-3 * min(1, (step + 1) / 200) * (0.5 + 0.5 * np.cos(np.pi * frac)) + 1e-5
            loss = loss_fn(net(x), p, y)
            opt.zero_grad()
            loss.backward()
            nn.utils.clip_grad_norm_(net.parameters(), 5.0)
            opt.step()
            step += 1
            if step % 100 == 0:
                print(f"{(time.time() - t0) / 60:.1f} min, pas {step}, perte {loss.item():.2f}", flush=True)
            if frac >= 1:
                break
        print("validation : médiane %.2f px, p95 %.2f px, présence %.3f" % evaluate(net, dv), flush=True)
        torch.save(net.state_dict(), Path(a.folder).parent / "m9.pt")
        export(net, a.out)


def export(net, out):
    Path(out).parent.mkdir(parents=True, exist_ok=True)
    net.eval()

    class Runtime(nn.Module):
        def __init__(self):
            super().__init__()
            self.n = net

        def forward(self, x):
            xy, logs, pres, _ = self.n(x)
            return xy, torch.exp(logs.clamp(-3, 5)), torch.sigmoid(pres)

    torch.onnx.export(Runtime(), torch.zeros(1, 3, SIZE, SIZE), out, input_names=["image"],
                      output_names=["xy", "sigma", "present"], opset_version=17, dynamo=False)


if __name__ == "__main__":
    main()
