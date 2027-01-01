from PIL import Image
import os, shutil, json
src_dir=r'E:\daike\带壳截图模板\vivo\X系列\vivo X500 Pro Max'
root=r'E:\daike\shell video\apk_app'
assets=os.path.join(root,'assets','templates')
mapping=[
 ('vivo_vivox500promax_c1','晴天.png'),
 ('vivo_vivox500promax_c2','览霞.png'),
 ('vivo_vivox500promax_c3','大地回声.png'),
 ('vivo_vivox500promax_c4','摄夜.png'),
]
for tid, src_name in mapping:
    src=os.path.join(src_dir, src_name)
    dst_png=os.path.join(assets, f'{tid}.png')
    shutil.copyfile(src, dst_png)
    im=Image.open(src).convert('RGBA')
    # fit into 560x560 transparent square with 8px breathing margin
    box=544
    r=min(box/im.width, box/im.height)
    nw,nh=round(im.width*r), round(im.height*r)
    resized=im.resize((nw,nh), Image.Resampling.LANCZOS)
    canvas=Image.new('RGBA',(560,560),(0,0,0,0))
    canvas.alpha_composite(resized, ((560-nw)//2,(560-nh)//2))
    dst_webp=os.path.join(assets, f'{tid}_display.webp')
    canvas.save(dst_webp,'WEBP',quality=84,method=6)
    print(tid, src_name, im.size, '-> display', os.path.getsize(dst_webp), 'png', os.path.getsize(dst_png))

# update index.json (idempotent)
idx_path=os.path.join(assets,'index.json')
with open(idx_path,encoding='utf-8') as f: idx=json.load(f)
# preserve structure; drop any existing entries for these ids first
ids={m[0] for m in mapping}
idx['templates']=[t for t in idx['templates'] if t.get('id') not in ids]
specs=[
 ('vivo_vivox500promax_c1','vivo X500 Pro Max 晴天','vivo_vivox500promax_c1.png'),
 ('vivo_vivox500promax_c2','vivo X500 Pro Max 览霞','vivo_vivox500promax_c2.png'),
 ('vivo_vivox500promax_c3','vivo X500 Pro Max 大地回声','vivo_vivox500promax_c3.png'),
 ('vivo_vivox500promax_c4','vivo X500 Pro Max 摄夜','vivo_vivox500promax_c4.png'),
]
for slug,name,fn in specs:
    idx['templates'].append({
        'id':slug,'name':name,'file':fn,
        'x':1409,'y':158,'w':1448,'h':3184,'r':178,
        'transparent':True,'wrapCase':True,
    })
with open(idx_path,'w',encoding='utf-8') as f: json.dump(idx,f,ensure_ascii=False,indent=2)
print('index entries',len(idx['templates']))
