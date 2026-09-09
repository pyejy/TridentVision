# -*- coding: utf-8 -*-
"""Probe yolo26m.pt structure without torch: list classes & top-level keys."""
import zipfile, pickle, io, collections

PT = r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\yolov26\yolo26m.pt"

seen_classes = collections.Counter()

class Dummy:
    def __init__(self, *a, **k):
        pass
    def __setstate__(self, state):
        if isinstance(state, dict):
            self.__dict__.update(state)
        else:
            self.__dict__["_state"] = state
    def __reduce__(self):
        return (Dummy, ())

class DummyModule(Dummy):
    pass

def make_dummy_class(modname, clsname):
    seen_classes[f"{modname}.{clsname}"] += 1
    return type(clsname, (DummyModule,), {"__module__": modname})

class StorageRef:
    def __init__(self, stype, key, location, numel):
        self.stype = stype
        self.key = key
        self.location = location
        self.numel = numel
    def __repr__(self):
        return f"StorageRef({self.stype}, key={self.key}, numel={self.numel})"

def rebuild_tensor_v2(storage, storage_offset, size, stride, requires_grad, backward_hooks, metadata=None):
    return {
        "__tensor__": True,
        "storage": storage,
        "offset": storage_offset,
        "size": tuple(size),
        "stride": tuple(stride),
        "requires_grad": requires_grad,
    }

def rebuild_parameter(data, requires_grad, backward_hooks):
    return data

class Unpickler(pickle.Unpickler):
    def find_class(self, module, name):
        full = f"{module}.{name}"
        if full in ("torch._utils._rebuild_tensor_v2", "torch._utils._rebuild_tensor"):
            return rebuild_tensor_v2
        if full in ("torch._utils._rebuild_parameter", "torch._utils._rebuild_parameter_with_state"):
            return rebuild_parameter
        if full in ("collections.OrderedDict",):
            return collections.OrderedDict
        if "Storage" in name and module.startswith("torch"):
            # e.g. torch.FloatStorage -> return a marker class with name preserved
            return type(name, (), {"__module__": module})
        seen_classes[full] += 1
        return make_dummy_class(module, name)

    def persistent_load(self, pid):
        # pid = ('storage', storage_type, key, location, numel)
        assert isinstance(pid, tuple) and pid[0] == "storage", pid
        stype = pid[1]
        sname = getattr(stype, "__name__", str(stype))
        return StorageRef(sname, pid[2], pid[3], pid[4])

with zipfile.ZipFile(PT) as z:
    pkl_bytes = z.read("best/data.pkl")
    print("data.pkl size:", len(pkl_bytes))
    obj = Unpickler(io.BytesIO(pkl_bytes)).load()

print("top type:", type(obj))
if isinstance(obj, dict):
    print("top keys:", list(obj.keys()))
    for k, v in obj.items():
        print(f"  {k}: {type(v)}")
print("--- classes seen ---")
for c, n in seen_classes.most_common(50):
    print(f"{n:5d}  {c}")
