import struct,os,wave,array,ctypes
img='/Users/qkzz/xb2-build/work/extract/v917504/RomFS.img'
f=open(img,'rb'); magic,io,isz,count=struct.unpack('<8sQQQ',f.read(32)); f.seek(io); idx=f.read(isz)
ents=[struct.unpack_from('<QQIHBB',idx,i*24) for i in range(count)]; base=count*24
def nm(i): a,b,no,nl,t,fl=ents[i]; return idx[base+no:base+no+nl].decode('utf8','replace')
paths={0:''}
for i in range(count):
    a,b,no,nl,t,fl=ents[i]
    if t==0:
        for j in range(a,a+b): paths[j]=paths[i]+'/'+nm(j)
lib=ctypes.CDLL('/opt/homebrew/lib/libopus.dylib')
lib.opus_decoder_create.restype=ctypes.c_void_p
lib.opus_decoder_create.argtypes=[ctypes.c_int,ctypes.c_int,ctypes.POINTER(ctypes.c_int)]
lib.opus_decode.argtypes=[ctypes.c_void_p,ctypes.c_char_p,ctypes.c_int,ctypes.POINTER(ctypes.c_int16),ctypes.c_int,ctypes.c_int]
os.makedirs('/tmp/xb2voice/all',exist_ok=True)
meta={}
for vid in ('11','12'):
    arr=[(i,paths[i],ents[i][1],ents[i][0]) for i in range(count) if paths[i].startswith('/stream/voice/jp/'+vid+'/')]
    for i,p,sz,off in arr:
        f.seek(off); d=f.read(sz)
        ch=struct.unpack_from('<I',d,0x18)[0]
        err=ctypes.c_int(0); dec=lib.opus_decoder_create(48000,ch,ctypes.byref(err))
        o=struct.unpack_from("<I",d,0x1c)[0]+40; pcm=[]; nfr=0; ok=True
        exp=struct.unpack_from("<I",d,0x4c)[0]
        while nfr<exp:
            n=struct.unpack_from('>I',d,o)[0]
            if n==0 or o+8+n>len(d): ok=False; break
            out=(ctypes.c_int16*5760)(); got=lib.opus_decode(dec,d[o+8:o+8+n],n,out,5760,0)
            if got<0: ok=False; break
            pcm.extend(out[:got]); nfr+=1; o+=8+n
        name=os.path.basename(p).replace('.nop','')
        w=wave.open('/tmp/xb2voice/all/'+name+'.wav','wb'); w.setnchannels(ch); w.setsampwidth(2); w.setframerate(48000); w.writeframes(array.array('h',pcm).tobytes()); w.close()
        meta[name]=dict(vid=vid,sec=round(len(pcm)/48000/ch,2),ch=ch,frames=nfr,ok=ok)
import json; json.dump(meta,open('/tmp/xb2voice/meta.json','w'))
print('decoded',len(meta),'ok',sum(1 for v in meta.values() if v['ok']))
print(list(meta.items())[:3])
