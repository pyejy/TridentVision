# -*- coding: utf-8 -*-
"""
export_weights.py — parse yolo26m.pt WITHOUT torch, dump all tensors,
save yolo26m_weights.npz (numpy inference) and yolo26m.bin (for the C port).

.bin format (little-endian):
  u32 magic = 0x593236 ('Y26')
  u32 n_tensors
  repeated n_tensors times:
    u16 name_len | name bytes (utf-8)
    u32 ndim
    u32 dims[ndim]
    fp32 raw data, C order
"""
import zipfile, pickle, io, json, struct, sys, collections
import numpy as np

PT = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\yolov26\yolo26m.pt"
OUT_DIR = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\yolo26_c"

# ----------------------------------------------------------------------------
# pickle machinery
# ----------------------------------------------------------------------------

class Dummy:
    """Generic stand-in for any pickled class instance."""
    def __init__(self, *a, **k):
        self._init_args = a
    def __setstate__(self, state):
        if isinstance(state, dict):
            self.__dict__.update(state)
        else:
            self.__dict__["_state"] = state

def _make_dummy(modname, clsname):
    return type(clsname, (Dummy,), {"__module__": modname})

class StorageRef:
    __slots__ = ("stype", "key", "location", "numel")
    def __init__(self, stype, key, location, numel):
        self.stype, self.key, self.location, self.numel = stype, key, location, numel
    def __repr__(self):
        return f"StorageRef({self.stype},{self.key},numel={self.numel})"

def rebuild_tensor_v2(storage, storage_offset, size, stride, requires_grad,
                      backward_hooks, metadata=None):
    return {"__tensor__": True, "storage": storage, "offset": int(storage_offset),
            "size": tuple(int(s) for s in size), "stride": tuple(int(s) for s in stride)}

def rebuild_parameter(data, requires_grad=False, backward_hooks=None):
    return data

def rebuild_tensor(storage, storage_offset, size, stride):
    return rebuild_tensor_v2(storage, storage_offset, size, stride, False, None)

class CkptUnpickler(pickle.Unpickler):
    def find_class(self, module, name):
        full = f"{module}.{name}"
        if full == "torch._utils._rebuild_tensor_v2":
            return rebuild_tensor_v2
        if full in ("torch._utils._rebuild_tensor", "torch._utils._rebuild_tensor_v3"):
            return rebuild_tensor_v2 if full.endswith("v3") else rebuild_tensor
        if full in ("torch._utils._rebuild_parameter",
                    "torch._utils._rebuild_parameter_with_state"):
            return rebuild_parameter
        if full == "collections.OrderedDict":
            return collections.OrderedDict
        if "Storage" in name:
            return type(name, (), {"__module__": module})
        return _make_dummy(module, name)

    def persistent_load(self, pid):
        assert isinstance(pid, tuple) and pid[0] == "storage", pid
        return StorageRef(getattr(pid[1], "__name__", str(pid[1])), pid[2], pid[3], pid[4])

# ----------------------------------------------------------------------------
# storage materialization
# ----------------------------------------------------------------------------

DTYPE_MAP = {
    "FloatStorage": np.float32, "HalfStorage": np.float16, "DoubleStorage": np.float64,
    "LongStorage": np.int64, "IntStorage": np.int32, "ShortStorage": np.int16,
    "CharStorage": np.int8, "ByteStorage": np.uint8, "BoolStorage": np.bool_,
    "BFloat16Storage": np.uint16,  # raw; unlikely
}

def load_storages(zf, prefix="best"):
    return {n.rsplit("/", 1)[-1]: zf.read(n) for n in zf.namelist()
            if n.startswith(prefix + "/data/")}

def materialize(tref, storages):
    st = tref["storage"]
    dtype = np.dtype(DTYPE_MAP[st.stype])
    base = np.frombuffer(storages[st.key], dtype=dtype)
    itemsize = dtype.itemsize
    off = tref["offset"]
    size, stride = tref["size"], tref["stride"]
    if len(size) == 0:
        return np.array(base[off]).astype(np.float32)
    view = np.lib.stride_tricks.as_strided(
        base[off:], shape=size, strides=[s * itemsize for s in stride])
    return np.ascontiguousarray(view)

# ----------------------------------------------------------------------------
# module tree walk
# ----------------------------------------------------------------------------

def walk(mod, prefix, params, buffers):
    for name, p in getattr(mod, "_parameters", {}).items():
        if p is not None:
            params[prefix + name] = p
    for name, b in getattr(mod, "_buffers", {}).items():
        if b is not None:
            buffers[prefix + name] = b
    for name, sub in getattr(mod, "_modules", {}).items():
        walk(sub, prefix + name + ".", params, buffers)

def main():
    zf = zipfile.ZipFile(PT)
    obj = CkptUnpickler(io.BytesIO(zf.read("best/data.pkl"))).load()
    det_model = obj["model"]
    params, buffers = {}, {}
    walk(det_model, "", params, buffers)

    storages = load_storages(zf)
    print(f"param tensors: {len(params)}, buffer tensors: {len(buffers)}, storages: {len(storages)}")

    inventory = []
    total_param_numel = 0
    arrays = {}   # name -> np array (fp32)
    for name in sorted(set(params) | set(buffers)):
        tref = params.get(name) or buffers.get(name)
        arr = materialize(tref, storages)
        kind = "param" if name in params else "buffer"
        numel = int(arr.size)
        if kind == "param":
            total_param_numel += numel
        inventory.append({"name": name, "kind": kind, "shape": list(arr.shape),
                          "dtype": str(arr.dtype), "numel": numel})
        arrays[name] = arr.astype(np.float32) if arr.dtype != np.float32 else arr

    print(f"TOTAL PARAM NUMEL = {total_param_numel}  (nominal 21,896,248)")
    for it in inventory:
        print(f"{it['kind']:6s} {str(it['shape']):24s} {it['numel']:>10d}  {it['name']}")

    with open(OUT_DIR + r"\weight_inventory.json", "w", encoding="utf-8") as f:
        json.dump({"total_param_numel": total_param_numel, "tensors": inventory}, f,
                  ensure_ascii=False, indent=1)

    # ---- inference subset: drop one2many head (model.23.cv2/cv3), drop counters
    skip = lambda n: (n.startswith("model.23.cv2.") or n.startswith("model.23.cv3.")
                      or n.endswith("num_batches_tracked"))
    infer = {n: a for n, a in arrays.items() if not skip(n)}
    n_skip = len(arrays) - len(infer)
    print(f"\nexport tensors: {len(infer)} (skipped {n_skip}: one2many cv2/cv3 + num_batches_tracked)")

    np.savez(OUT_DIR + r"\yolo26m_weights.npz", **infer)

    with open(OUT_DIR + r"\yolo26m.bin", "wb") as f:
        f.write(struct.pack("<II", 0x593236, len(infer)))
        for name, arr in infer.items():
            nb = name.encode("utf-8")
            a = np.ascontiguousarray(arr, dtype=np.float32)
            f.write(struct.pack("<H", len(nb)))
            f.write(nb)
            f.write(struct.pack("<I", a.ndim))
            f.write(struct.pack(f"<{a.ndim}I", *a.shape))
            f.write(a.tobytes(order="C"))
    print("saved yolo26m_weights.npz / yolo26m.bin / weight_inventory.json")

if __name__ == "__main__":
    main()
