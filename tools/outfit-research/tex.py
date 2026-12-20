# SPDX-License-Identifier: AGPL-3.0-only
# tex.py - decode a cooked UE 4.26 Texture2D (DXT1/DXT5/BC5/BC7/B8G8R8A8) to PNG. Usage: python tex.py <path without ext> <out.png> [mip]
import struct,sys,os,io
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from names import names
from dt import R,props
from PIL import Image
def read(base,want=0):
    ua=open(base+'.uasset','rb').read();N,_=names(ua);r=R(open(base+'.uexp','rb').read(),N)
    P=props(r);r.o+=4;r.o+=4;cooked=r.i32();fmtname=r.name();skip=struct.unpack_from('<q',r.b,r.o)[0];r.o+=8
    sx,sy,packed=struct.unpack_from('<iiI',r.b,r.o);r.o+=12;pf=r.fstr();first=r.i32();nm=r.i32()
    ubulk=open(base+'.ubulk','rb').read() if os.path.exists(base+'.ubulk') else b''
    mips=[]
    for i in range(nm):
        mc=r.i32();flags=struct.unpack_from('<I',r.b,r.o)[0];r.o+=4
        if flags&0x2000:cnt,disk,off=struct.unpack_from('<qqq',r.b,r.o);r.o+=24
        else:cnt,disk=struct.unpack_from('<ii',r.b,r.o);off=struct.unpack_from('<q',r.b,r.o+8)[0];r.o+=16
        data=None
        if flags&0x20:pass                       # unused
        elif flags&0x100:data=ubulk[off:off+disk] # in .ubulk
        elif flags&0x40 or True:
            if not flags&0x1: data=r.b[r.o:r.o+disk];r.o+=disk
        mx,my,mz=struct.unpack_from('<iii',r.b,r.o);r.o+=12
        mips.append((mx,my,pf,data,flags))
    return mips
FOURCC={'PF_DXT1':b'DXT1','PF_DXT5':b'DXT5','PF_BC5':b'ATI2'}
def to_image(mx,my,pf,data):
    if pf=='PF_B8G8R8A8':return Image.frombytes('RGBA',(mx,my),data,'raw','BGRA')
    if pf=='PF_G8':return Image.frombytes('L',(mx,my),data)
    if pf in FOURCC:
        hdr=struct.pack('<4sIIIIIII44sIII4sIIIIIIIIII',b'DDS ',124,0x1007|0x80000,my,mx,len(data),0,1,b'\0'*44,32,4,FOURCC[pf][:4] if False else 0x4,b'',0,0,0,0,0,0x1000,0,0,0,0) if False else None
        return dds(mx,my,FOURCC[pf],data)
    if pf=='PF_BC7':return dds(mx,my,b'DX10',data,98)
    raise ValueError(pf)
def dds(w,h,fourcc,data,dxgi=None):
    head=struct.pack('<I',124)+struct.pack('<IIIIII',0x1|0x2|0x4|0x1000|0x80000,h,w,len(data),0,1)+b'\0'*44
    head+=struct.pack('<II4sIIIII',32,0x4,fourcc,0,0,0,0,0)+struct.pack('<IIIII',0x1000,0,0,0,0)
    ext=struct.pack('<IIIII',dxgi,3,0,1,0) if dxgi else b''
    return Image.open(io.BytesIO(b'DDS '+head+ext+data))
if __name__=='__main__':
    mips=read(sys.argv[1]);want=int(sys.argv[3]) if len(sys.argv)>3 else 0
    print([(m[0],m[1],m[2],None if m[3] is None else len(m[3]),hex(m[4])) for m in mips])
    for mx,my,pf,data,fl in mips[want:]:
        if data:to_image(mx,my,pf,data).save(sys.argv[2]);print('saved',mx,my,pf);break
