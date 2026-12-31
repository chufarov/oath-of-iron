from io import RawIOBase
from urllib.request import Request, urlopen
import zipfile, shutil, pathlib, sys
URL="https://godot-releases.nbg1.your-objectstorage.com/4.8-stable/Godot_v4.8-stable_export_templates.tpz"
class Remote(RawIOBase):
    def __init__(self):
        self.p=0
        with urlopen(Request(URL+'?template=winmeta',headers={'Range':'bytes=0-0'}),timeout=30) as r:
            self.n=int(r.headers['Content-Range'].split('/')[-1])
    def seekable(self): return True
    def tell(self): return self.p
    def seek(self, pos, whence=0):
        self.p=pos if whence==0 else pos+(self.p if whence==1 else self.n)
        return self.p
    def read(self, n=-1):
        end=self.n if n<0 else min(self.n,self.p+n)
        if self.p>=end: return b''
        start=self.p
        span=f'{start}-{end-1}'
        req=Request(URL+'?slice='+span,headers={'Range':'bytes='+span})
        with urlopen(req,timeout=60) as r:
            assert r.status==206 and r.headers['Content-Range'].startswith('bytes '+span+'/'),(r.status,r.headers['Content-Range'])
            data=r.read()
        assert len(data)==end-start
        self.p=end
        return data
dest=pathlib.Path(sys.argv[1])
dest.mkdir(parents=True,exist_ok=True)
with zipfile.ZipFile(Remote()) as z:
    info=z.getinfo("templates/windows_release_x86_64.exe")
    print("Compressed template bytes:",info.compress_size,flush=True)
    # Fetch the complete compressed payload in one range, then validate CRC.
    raw=z.fp
    raw.seek(info.header_offset)
    import struct
    head=raw.read(30)
    a,b=struct.unpack_from('<HH',head,26)
    raw.seek(info.header_offset+30+a+b)
    import zlib
    data=zlib.decompress(raw.read(info.compress_size),-15)
    assert len(data)==info.file_size and (zlib.crc32(data)&0xffffffff)==info.CRC
    (dest/"windows_release_x86_64.exe").write_bytes(data)
