# SPDX-License-Identifier: AGPL-3.0-only
# pak_v8.py - write an uncompressed, unencrypted UE pak, version 8 (221-byte footer), the format the 1.14.7 mod paks use.
# Usage: python pak_v8.py <out.pak> <root dir>   (every file under root, stored as its path relative to root, mount ../../../)
#        python pak_v8.py --list <in.pak>         (list a v8 pak: name, size)
import struct,hashlib,sys,os
def fstr(s):b=s.encode()+b'\0';return struct.pack('<i',len(b))+b
def entry(off,data):return struct.pack('<qqqI',off,len(data),len(data),0)+hashlib.sha1(data).digest()+b'\0'+struct.pack('<I',0)
def write(out,files,mount='../../../'):
    body=bytearray();index=bytearray(fstr(mount)+struct.pack('<i',len(files)))
    for name,data in files:
        off=len(body);body+=entry(0,data)+data;index+=fstr(name)+entry(off,data)
    foot=b'\0'*16+b'\0'+struct.pack('<IiQQ',0x5A6F12E1,8,len(body),len(index))+hashlib.sha1(index).digest()+b'\0'*160
    open(out,'wb').write(bytes(body)+bytes(index)+foot)
def read(path):
    b=open(path,'rb').read();f=b[-221:];magic,ver,off,size=struct.unpack_from('<IiQQ',f,17);assert magic==0x5A6F12E1 and ver==8
    ix=b[off:off+size];o=0
    def fs(o):n=struct.unpack_from('<i',ix,o)[0];return ix[o+4:o+4+n-1].decode(),o+4+n
    mount,o=fs(o);cnt=struct.unpack_from('<i',ix,o)[0];o+=4;out=[]
    for _ in range(cnt):
        name,o=fs(o);eo,es,eu,cm=struct.unpack_from('<qqqI',ix,o);o+=48;assert cm==0;o+=5
        out.append((name,b[eo+53:eo+53+es]))
    return mount,out
if __name__=='__main__':
    if sys.argv[1]=='--list':
        m,fl=read(sys.argv[2]);print('mount',m);[print(len(d),n) for n,d in fl]
    else:
        root=sys.argv[2];files=[]
        for dp,_,fn in os.walk(root):
            for f in sorted(fn):p=os.path.join(dp,f);files.append((os.path.relpath(p,root).replace(os.sep,'/'),open(p,'rb').read()))
        write(sys.argv[1],sorted(files));print('wrote',sys.argv[1],len(files),'files')
