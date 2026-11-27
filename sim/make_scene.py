# Synthetic test scene -> RGB565 camera frame (scene_rgb565.hex, 320x240,
# one 16-bit pixel per line, the way the OV2640 sends it: high byte first).
import numpy as np
from PIL import Image, ImageDraw, ImageFont
W,H=640,480                              # drawn at 2x, then scaled down like the camera's DSP
img=Image.new('RGB',(W,H))
d=ImageDraw.Draw(img)
for y in range(H):                       # sky-ish vertical gradient
    t=y/H; d.line([(0,y),(W,y)],fill=(int(90+100*t),int(140+60*t),int(220-80*t)))
d.ellipse([470,40,590,160],fill=(255,210,60))           # sun
sw=[(220,30,30),(30,200,40),(40,60,220),(240,220,40),(40,210,210),(210,40,200),(255,255,255),(20,20,20)]
for i,c in enumerate(sw): d.rectangle([30+i*52,40,74+i*52,100],fill=c)
for yy in range(8):                                      # checkerboard
    for xx in range(8):
        c=(250,250,250) if (xx+yy)%2 else (30,30,30)
        d.rectangle([40+xx*20,140+yy*20,59+xx*20,159+yy*20],fill=c)
d.polygon([(250,330),(330,170),(410,330)],fill=(60,150,70))  # "tree"
d.rectangle([315,330,345,380],fill=(110,70,40))
for k in range(6): d.line([(440+k*25,200),(600,360-k*25)],fill=(250,250,250),width=3)
try: f=ImageFont.truetype("DejaVuSans-Bold.ttf",64)
except Exception: f=ImageFont.load_default()
d.text((420,370),"FPGA",fill=(20,20,60),font=f)
for x in range(W):                                        # gray ramp
    v=int(255*x/(W-1)); d.line([(x,440),(x,479)],fill=(v,v,v))
img=img.resize((320,240),Image.LANCZOS)
img.save('scene_ref.png')
a=np.asarray(img).astype(float)
a=np.clip(a+np.random.default_rng(1).normal(0,2,a.shape),0,255).astype(np.uint32)
p=((a[...,0]>>3)<<11)|((a[...,1]>>2)<<5)|(a[...,2]>>3)
with open('scene_rgb565.hex','w') as fh:
    for v in p.flatten(): fh.write(f"{v:04x}\n")
print("ok")
